"""Render reviewed gallery stills and build a static site from the indexed library."""

import argparse
from contextlib import contextmanager, ExitStack
import hashlib
import html
import json
import os
from pathlib import Path
import re
import reprlib
import shutil
import signal
import stat
import subprocess
import sys
import tempfile


REPOSITORY = "https://github.com/hbmartin/HolodeckShaders"
WIDTH, HEIGHT = 960, 540
DEFAULT_TIME = 3
MAX_METAL_TIME = 3.4028234663852886e38
STEP_SUMMARY_LIMIT = 1024 * 1024
CHECKER_SUMMARY_LIMIT = 2 * 1024
PROVENANCE_FILENAME = "preview-provenance.json"
DUPLICATE_TIMESTAMP = object()
SHADER_ID_PATTERN = re.compile(r"[a-z0-9]+(?:-[a-z0-9]+)*")
KEY_REPR = reprlib.Repr()
KEY_REPR.maxstring = 120


@contextmanager
def open_input_directory(root, path):
    if path.is_absolute() or ".." in path.parts:
        raise OSError(f"{path}: expected a checkout-relative directory")
    flags = os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW
    descriptor = os.open(root, flags)
    try:
        for part in path.parts:
            child = os.open(part, flags, dir_fd=descriptor)
            os.close(descriptor)
            descriptor = child
        yield descriptor
    finally:
        os.close(descriptor)


@contextmanager
def open_regular_input(directory, name):
    descriptor = os.open(name, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=directory)
    try:
        if not stat.S_ISREG(os.fstat(descriptor).st_mode):
            raise OSError(f"{name!r}: expected a regular file")
        with os.fdopen(descriptor, "rb", closefd=False) as source:
            yield source
    finally:
        os.close(descriptor)


def read_json(root, path, *, object_pairs_hook=None, parse_int=int):
    with open_input_directory(root, path.parent) as directory:
        with open_regular_input(directory, path.name) as source:
            contents = source.read().decode("utf-8")
    try:
        return json.loads(contents, object_pairs_hook=object_pairs_hook, parse_int=parse_int)
    except RecursionError as error:
        raise ValueError("JSON nesting is too deep") from error


def unique_object(pairs):
    values = {}
    for key, value in pairs:
        if key in values:
            raise ValueError(f"duplicate key {KEY_REPR.repr(key)}")
        values[key] = value
    return values


def timestamp_object(pairs):
    values = {}
    for key, value in pairs:
        values[key] = DUPLICATE_TIMESTAMP if key in values else value
    return values


def read_preview_config(root, path, *, object_pairs_hook=unique_object, parse_int=int):
    try:
        config = read_json(root, path, object_pairs_hook=object_pairs_hook, parse_int=parse_int)
        if not isinstance(config, dict):
            raise ValueError("expected a JSON object")
    except FileNotFoundError:
        raise
    except OSError as error:
        raise OSError(f"{path}: {error}") from error
    except ValueError as error:
        raise ValueError(f"{path.name}: {error}") from error
    return config


def valid_timestamp(value):
    return type(value) in (int, float) and 0 <= value <= MAX_METAL_TIME


def read_preview_times(root, indexed, *, warn=None):
    path = Path("gallery/preview-times.json")
    # The native renderer consumes floating-point seconds. Parsing numbers this way
    # also lets the build diagnose arbitrarily large integers one entry at a time.
    times = read_preview_config(root, path, object_pairs_hook=timestamp_object, parse_int=float)
    unknown = set(times) - set(indexed)
    if unknown:
        message = f"{path.name}: unknown indexed shaders: {format_keys(unknown)}"
        if warn is None:
            raise ValueError(message)
        warn(message)
        for shader_id in unknown:
            del times[shader_id]

    for shader_id, time in times.items():
        if valid_timestamp(time):
            continue
        if time is DUPLICATE_TIMESTAMP:
            reason = f"duplicate key {shader_id!r}"
        else:
            reason = f"timestamp for {shader_id!r} must be a nonnegative number within the finite Metal float range"
        message = f"{path.name}: {reason}"
        if warn is None:
            raise ValueError(message)
        warn(f"{message}. Skipping the frame time check for {shader_id}.")
        times[shader_id] = None
    return times


def read_provenance(root):
    try:
        return read_preview_config(root, Path("gallery") / PROVENANCE_FILENAME)
    except FileNotFoundError:
        return {}


def file_hash(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def render(root, index, args):
    gallery = root / "gallery"
    indexed = index["shaders"]
    requested = set(args.shader or indexed)
    preview_times = read_preview_times(root, indexed)
    unknown = requested - set(indexed)
    if unknown:
        raise ValueError(f"Unknown indexed shader: {', '.join(sorted(unknown))}")
    shader_ids = [shader_id for shader_id in indexed if shader_id in requested]
    try:
        provenance = read_provenance(root)
    except ValueError as error:
        if len(shader_ids) != len(indexed):
            raise ValueError(
                f"{error}. Rebuild preview provenance with a full render. "
                "Omit --shader or list every indexed ID with repeated --shader flags."
            ) from error
        warn(f"{error}. Rebuilding preview provenance with a full render.")
        provenance = {}

    installed_tool = shutil.which("holodeck-shader-tool")
    if installed_tool is None:
        raise ValueError("Install holodeck-shader-tool and its matching resource bundle on PATH")
    encoder = shutil.which("cwebp")
    if encoder is None:
        raise ValueError("Install cwebp (brew install webp) to render gallery stills")

    python = str(Path(sys.executable).absolute())
    tool = str(Path(installed_tool).absolute())
    print(f"Using Holodeck shader tool: {tool}", flush=True)
    subprocess.run(
        [python, "-I", str(root / "tools/checker_bootstrap.py"),
         "verify-native", "--tool", tool, "--python", python],
        check=True,
    )
    subprocess.run(
        [tool, "library", "validate", str(root), "--compile", "--python", python],
        check=True,
    )

    cache = root / ".cache/gallery"
    cache.mkdir(parents=True, exist_ok=True)
    previews = gallery / "previews"
    with tempfile.TemporaryDirectory(dir=cache) as directory:
        scratch = Path(directory)
        for shader_id in shader_ids:
            time = preview_times.get(shader_id, DEFAULT_TIME)
            rendered = scratch / shader_id
            subprocess.run(
                [tool, "library", "render", str(root), "shader", shader_id,
                 "--times", str(time), "--width", str(WIDTH), "--height", str(HEIGHT),
                 "--output-dir", str(rendered), "--python", python],
                check=True,
            )
            assembled = rendered / "source.metal"
            if not assembled.is_file():
                raise ValueError(f"{shader_id}: native renderer did not produce source.metal")
            # A fresh output directory and a single requested time yield one PNG.
            images = list(rendered.glob("*.png"))
            if len(images) != 1:
                raise ValueError(f"{shader_id}: native renderer did not produce exactly one PNG")
            preview = scratch / f"{shader_id}.webp"
            subprocess.run(
                [encoder, "-quiet", "-q", "85", "-sharp_yuv", str(images[0]), "-o", str(preview)],
                check=True,
            )

            provenance[shader_id] = {
                "sourceSha256": file_hash(assembled),
                "timeSeconds": time,
                "previewSha256": file_hash(preview),
            }

        staged_manifest = scratch / PROVENANCE_FILENAME
        staged_manifest.write_text(
            json.dumps(provenance, indent=2, sort_keys=True) + "\n", encoding="utf-8",
        )
        previews.mkdir(parents=True, exist_ok=True)
        for shader_id in shader_ids:
            filename = f"{shader_id}.webp"
            staged = scratch / filename
            existing = previews / filename
            if not existing.is_file() or staged.read_bytes() != existing.read_bytes():
                staged.replace(existing)
        staged_manifest.replace(gallery / PROVENANCE_FILENAME)

    print(f"Rendered {len(shader_ids)} gallery stills in {previews}")


def read_gallery_metadata(root, path, *, has_preview):
    try:
        metadata = read_json(root, path, object_pairs_hook=unique_object)
    except (OSError, ValueError) as error:
        raise ValueError(f"{path}: {error}") from error

    if not isinstance(metadata, dict):
        raise ValueError(f"{path}: expected a JSON object")
    required_fields = ("name", "shared") if has_preview else ("name", "shared", "colors")
    for field in required_fields:
        if field not in metadata:
            raise ValueError(f"{path}: missing field {field!r}")
    for field in ("name", "description"):
        value = metadata.get(field, "")
        if not isinstance(value, str):
            raise ValueError(f"{path}: {field} must be a string")
        try:
            value.encode("utf-8")
        except UnicodeEncodeError as error:
            raise ValueError(f"{path}: {field} must be valid UTF-8 text") from error
    shared = metadata["shared"]
    if not isinstance(shared, list) or not all(isinstance(part, str) for part in shared):
        raise ValueError(f"{path}: shared must be a list of strings")
    if not has_preview:
        colors = metadata["colors"]
        if not isinstance(colors, list) or len(colors) != 2 or any(
            not isinstance(rgb, list) or len(rgb) != 3 or any(
                type(channel) not in (int, float) or not 0 <= channel <= 1 for channel in rgb
            ) for rgb in colors
        ):
            raise ValueError(f"{path}: colors must contain two RGB triplets with channels from 0 to 1")
    return metadata


def card(metadata, shader_id, has_preview, revision):
    name = html.escape(metadata["name"])
    description = html.escape(metadata.get("description", ""))
    id_attr = html.escape(shader_id, quote=True)
    source_url = html.escape(f"{REPOSITORY}/blob/{revision}/shaders/{shader_id}/body.metal", quote=True)
    download_url = html.escape(f"sources/{shader_id}.metal", quote=True)
    if has_preview:
        preview_url = html.escape(f"previews/{shader_id}.webp", quote=True)
        preview = (
            f'<img src="{preview_url}" alt="" width="{WIDTH}" height="{HEIGHT}" '
            'loading="lazy" decoding="async">'
        )
    else:
        colors = [" ".join(str(round(channel * 255)) for channel in rgb)
                  for rgb in metadata["colors"]]
        first, second = colors
        preview = (
            f'<div class="pending" style="--first:rgb({first});--second:rgb({second})">'
            '<span>Preview pending</span></div>'
        )

    return f"""      <article class="shader" id="{id_attr}">
        <div class="preview">{preview}</div>
        <div class="details">
          <h2>{name}</h2>
          <p>{description}</p>
          <div class="links">
            <a class="download" href="{download_url}" download
               aria-label="Download {name} Metal source"><span aria-hidden="true">↓</span> .metal</a>
            <a href="{source_url}" aria-label="View {name} shader body on GitHub">View shader body</a>
          </div>
        </div>
      </article>"""


def page(index, cards):
    collections = [("All", index["shaders"])]
    collections.extend((collection["name"], collection["shaderIDs"])
                       for collection in index.get("collections", []))
    filters = "\n".join(
        f'        <button type="button" aria-pressed="{str(position == 0).lower()}" '
        f'data-shaders="{html.escape(" ".join(shader_ids), quote=True)}">{html.escape(name)}</button>'
        for position, (name, shader_ids) in enumerate(collections)
    )
    card_markup = "\n".join(cards)
    total = len(cards)
    count = f"{total} shader{'s' if total != 1 else ''}"
    return f"""<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <meta name="description" content="Browse the Holodeck shader catalog and download the assembled Metal source.">
  <meta name="color-scheme" content="dark">
  <title>Holodeck Shader Gallery</title>
  <link rel="stylesheet" href="style.css">
  <script src="gallery.js" defer></script>
</head>
<body>
  <header class="masthead">
    <div class="container masthead-inner">
      <a href="./" class="brand"><span class="mark" aria-hidden="true"></span>Holodeck</a>
      <a class="repository" href="{REPOSITORY}">GitHub <span aria-hidden="true">↗</span></a>
    </div>
  </header>
  <main class="container">
    <div class="intro">
      <h1>Shader Gallery</h1>
      <p>Explore Holodeck’s scenes and download the Metal source.</p>
    </div>
    <div class="toolbar">
      <nav class="filters" aria-label="Shader collections" hidden>
{filters}
      </nav>
      <p class="count" role="status">{count}</p>
    </div>
    <div class="grid">
{card_markup}
    </div>
  </main>
</body>
</html>
"""


def warn(message):
    print(f"shader gallery warning: {message}", file=sys.stderr)


def preview_issue(assembled, preview, record, expected_time):
    record = record if isinstance(record, dict) else {}
    source_digest = record.get("sourceSha256")
    preview_digest = record.get("previewSha256")
    time = record.get("timeSeconds")
    if not valid_timestamp(time) or not all(
        isinstance(digest, str) and re.fullmatch(r"[0-9a-f]{64}", digest)
        for digest in (source_digest, preview_digest)
    ):
        return "preview provenance is missing or invalid"
    if source_digest != file_hash(assembled):
        return "preview source differs from the download"
    if preview_digest != file_hash(preview):
        return "preview image differs from its recorded hash"
    if expected_time is not None and time != expected_time:
        return "preview timestamp changed"
    return None


def uncommitted_inputs(root, metadata_by_id):
    paths = ["index.json", "shader_checker.lock.json"]
    shared = set()
    for shader_id, metadata in metadata_by_id.items():
        paths.extend((f"shaders/{shader_id}/body.metal", f"shaders/{shader_id}/metadata.json"))
        shared.update(metadata["shared"])
    paths.extend(f"shared/{part}.metal" for part in sorted(shared))
    return subprocess.check_output(
        ["git", "-C", str(root), "--literal-pathspecs", "status", "--porcelain=v1",
         "--untracked-files=all", "--", *paths],
    )


def write_warning_summary(warnings, *, failed=False, failure_detail=None):
    summary_path = os.environ.get("GITHUB_STEP_SUMMARY")
    if not summary_path:
        return
    failure_sections = []
    if failed:
        failure_sections.append("Gallery build failed. The preview check was incomplete. See the step log for details.")
        if failure_detail:
            failure_sections.append("<pre>" + html.escape(failure_detail) + "</pre>")
    sections = list(failure_sections)
    if warnings:
        sections.append("<pre>" + html.escape("\n".join(warnings)) + "</pre>")
    elif not failed:
        sections.append("No gallery warnings.")

    def formatted_summary(parts):
        return ("### Shader gallery preview check\n\n" + "\n\n".join(parts) + "\n\n").encode("utf-8")

    try:
        with Path(summary_path).open("ab") as summary:
            remaining = STEP_SUMMARY_LIMIT - os.fstat(summary.fileno()).st_size
            content = formatted_summary(sections)
            if len(content) > remaining:
                notice = "The full gallery report exceeds the GitHub Actions summary size limit. See the step log."
                content = formatted_summary([*failure_sections, notice])
                if len(content) > remaining:
                    content = formatted_summary([*failure_sections[:1], notice])
            if len(content) <= remaining:
                summary.write(content)
            else:
                warn("Could not fit the gallery report notice in the GitHub Actions summary. See the step log.")
    except (OSError, UnicodeError) as error:
        warn(f"Could not write the GitHub Actions summary: {error}")


def valid_id(value):
    return isinstance(value, str) and len(value) <= 100 and SHADER_ID_PATTERN.fullmatch(value) is not None


def format_keys(keys):
    return ", ".join(key if valid_id(key) else KEY_REPR.repr(key) for key in sorted(keys))


def unique_shader_ids(shader_ids, field, report_warning):
    unique = []
    seen = set()
    for position, shader_id in enumerate(shader_ids):
        if shader_id in seen:
            message = f"{field}[{position}]: duplicate shader ID {shader_id!r}"
            if report_warning is None:
                raise ValueError(message)
            report_warning(f"{message}. Keeping the first occurrence.")
            continue
        seen.add(shader_id)
        unique.append(shader_id)
    return unique


def read_gallery_index(root, *, report_warning=None):
    path = Path("index.json")
    try:
        index = read_json(root, path, object_pairs_hook=unique_object)
    except (OSError, ValueError) as error:
        raise ValueError(f"{path.name}: {error}") from error
    if not isinstance(index, dict):
        raise ValueError(f"{path.name}: expected a JSON object")

    shader_ids = index.get("shaders")
    if not isinstance(shader_ids, list) or not shader_ids:
        raise ValueError(f"{path.name}: shaders must be a nonempty list of shader IDs")
    for position, shader_id in enumerate(shader_ids):
        if not valid_id(shader_id):
            raise ValueError(
                f"{path.name}: shaders[{position}] must be a lowercase hyphen-separated shader ID"
                f" of at most 100 characters, got {reprlib.repr(shader_id)}"
            )
    index["shaders"] = unique_shader_ids(shader_ids, f"{path.name}: shaders", report_warning)
    indexed = set(index["shaders"])

    default = index.get("defaultShaderID")
    if not isinstance(default, str) or default not in indexed:
        raise ValueError(f"{path.name}: defaultShaderID must identify an indexed shader")

    collections = index.get("collections", [])
    if not isinstance(collections, list):
        raise ValueError(f"{path.name}: collections must be a list")
    collection_ids = set()
    for position, collection in enumerate(collections):
        entry = f"{path.name}: collections[{position}]"
        if not isinstance(collection, dict):
            raise ValueError(f"{entry} must be an object")
        collection_id = collection.get("id")
        if not valid_id(collection_id):
            raise ValueError(
                f"{entry}.id must be a lowercase hyphen-separated ID of at most 100 characters,"
                f" got {reprlib.repr(collection_id)}"
            )
        if collection_id == "all":
            raise ValueError(f"{entry}.id: 'all' is reserved")
        if collection_id in collection_ids:
            raise ValueError(f"{entry}.id: duplicate collection ID {collection_id!r}")
        collection_ids.add(collection_id)
        name = collection.get("name")
        if not isinstance(name, str) or not name.strip():
            raise ValueError(f"{entry}.name must be a nonempty string")
        members = collection.get("shaderIDs")
        if not isinstance(members, list) or not members or any(
            not isinstance(shader_id, str) or shader_id not in indexed for shader_id in members
        ):
            raise ValueError(f"{entry}.shaderIDs must be a nonempty list of indexed shader IDs")
        collection["shaderIDs"] = unique_shader_ids(members, f"{entry}.shaderIDs", report_warning)

    return index


def build(root, *, checker_artifact=None):
    warnings = []

    def build_warning(message):
        warn(message)
        warnings.append(message)

    failed = True
    failure_detail = None
    try:
        index = read_gallery_index(root, report_warning=build_warning)
        build_site(root, index, build_warning, checker_artifact)
        failed = False
    except AssemblyError as error:
        failure_detail = error.summary
        raise
    finally:
        write_warning_summary(warnings, failed=failed, failure_detail=failure_detail)


def replace_site(site, destination, report_warning):
    if not destination.exists():
        site.replace(destination)
        return

    backup = Path(tempfile.mkdtemp(prefix=".gallery-backup-", dir=destination.parent))
    try:
        destination.replace(backup)
    except OSError:
        backup.rmdir()
        raise

    try:
        site.replace(destination)
    except OSError as install_error:
        try:
            backup.replace(destination)
        except OSError as restore_error:
            raise OSError(
                f"Could not install gallery: {install_error}. "
                f"Could not restore the previous site from {backup}: {restore_error}"
            ) from restore_error
        raise

    try:
        shutil.rmtree(backup)
    except OSError as error:
        report_warning(f"Could not remove previous gallery backup at {backup}: {error}")


def process_status(returncode):
    if returncode >= 0:
        return f"exit status {returncode}"
    try:
        return f"terminated by {signal.Signals(-returncode).name}"
    except ValueError:
        return f"terminated by signal {-returncode}"


class AssemblyError(ValueError):
    def __init__(self, shader_id, error):
        message = f"Could not assemble shader {shader_id!r} ({process_status(error.returncode)})"
        super().__init__(message)
        stderr = (error.stderr or "").encode("utf-8")
        excerpt = stderr[:CHECKER_SUMMARY_LIMIT].decode("utf-8", errors="ignore").rstrip()
        self.summary = f"{message}\n{excerpt}" if excerpt else message
        if len(stderr) > CHECKER_SUMMARY_LIMIT:
            self.summary += "\n[Checker output truncated. See the step log.]"


def copy_previews(root, indexed, destination, report_warning):
    path = Path("gallery/previews")
    copied = set()
    orphans = set()
    with ExitStack() as directory_context:
        try:
            directory = directory_context.enter_context(open_input_directory(root, path))
            filenames = sorted(name for name in os.listdir(directory) if name.endswith(".webp"))
        except FileNotFoundError:
            return copied, orphans
        except OSError as error:
            report_warning(f"Skipping previews in {path}: {error}")
            return copied, orphans

        for name in filenames:
            shader_id = Path(name).stem
            with ExitStack() as file_context:
                try:
                    source = file_context.enter_context(open_regular_input(directory, name))
                except OSError as error:
                    report_warning(f"Skipping preview {str(path / name)!r}: {error}")
                    continue

                if shader_id in indexed:
                    with (destination / name).open("wb") as target:
                        shutil.copyfileobj(source, target)
                    copied.add(shader_id)
                else:
                    orphans.add(shader_id)
    return copied, orphans


def build_site(root, index, build_warning, checker_artifact):
    revision = subprocess.check_output(
        ["git", "-C", str(root), "rev-parse", "HEAD"], text=True,
    ).strip()
    gallery = root / "gallery"
    indexed = index["shaders"]
    try:
        preview_times = read_preview_times(root, indexed, warn=build_warning)
    except (OSError, ValueError) as error:
        build_warning(f"{error}. Skipping preview timestamp comparisons.")
        preview_times = None
    try:
        provenance = read_provenance(root)
    except (OSError, ValueError) as error:
        build_warning(f"Cannot read preview provenance: {error}")
        provenance = {}

    destination = root / "dist/HolodeckShaders"
    destination.parent.mkdir(exist_ok=True)

    with tempfile.TemporaryDirectory(prefix=".gallery-", dir=destination.parent) as directory:
        scratch = Path(directory)
        site = scratch / "site"
        sources = site / "sources"
        previews = site / "previews"
        sources.mkdir(parents=True)
        previews.mkdir()
        copied_previews, orphans = copy_previews(root, set(indexed), previews, build_warning)
        orphans.update(set(provenance) - set(indexed))
        if orphans:
            build_warning(f"Remove preview files or provenance for unindexed shaders: {format_keys(orphans)}.")

        bootstrap = [sys.executable, "-I", str(root / "tools/checker_bootstrap.py")]
        if checker_artifact is None:
            prepared = subprocess.check_output([*bootstrap, "prepare"], text=True)
            checker_artifact = Path(json.loads(prepared)["artifactPath"])
            checker_origin = "the prepared cache"
        else:
            checker_origin = "--checker-artifact"
        checker = scratch / "checker.pyz"
        shutil.copyfile(checker_artifact, checker)
        try:
            subprocess.run([*bootstrap, "verify-artifact", "--artifact", str(checker)], check=True)
        except subprocess.CalledProcessError as error:
            raise ValueError(
                f"Could not verify checker from {checker_origin}: {checker_artifact}"
                f" ({process_status(error.returncode)})"
            ) from error

        cards = []
        metadata_by_id = {}

        for shader_id in indexed:
            assembled = sources / f"{shader_id}.metal"
            has_preview = shader_id in copied_previews
            metadata_path = Path("shaders") / shader_id / "metadata.json"
            metadata = read_gallery_metadata(root, metadata_path, has_preview=has_preview)
            try:
                result = subprocess.run(
                    [sys.executable, "-I", str(checker), "assemble", str(root), "shader", shader_id,
                     "--output", str(assembled)],
                    check=True,
                    stderr=subprocess.PIPE,
                    encoding="utf-8",
                    errors="replace",
                )
            except subprocess.CalledProcessError as error:
                if error.stderr:
                    sys.stderr.write(error.stderr)
                raise AssemblyError(shader_id, error) from error
            if result.stderr:
                sys.stderr.write(result.stderr)
            if has_preview:
                published_preview = previews / f"{shader_id}.webp"
                time = None if preview_times is None else preview_times.get(shader_id, DEFAULT_TIME)
                issue = preview_issue(assembled, published_preview, provenance.get(shader_id), time)
                if issue:
                    build_warning(f"{shader_id}: {issue}. Rerender the still.")
            metadata_by_id[shader_id] = metadata
            cards.append(card(metadata, shader_id, has_preview, revision))

        if uncommitted_inputs(root, metadata_by_id):
            build_warning(f"Local shader inputs have uncommitted changes. Shader body links reference {revision}.")

        (site / "index.html").write_text(page(index, cards), encoding="utf-8")
        for asset in ("style.css", "gallery.js"):
            shutil.copyfile(gallery / asset, site / asset)
        replace_site(site, destination, build_warning)

    print(f"Built {len(cards)} shader cards in {destination}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    subcommands = parser.add_subparsers(dest="command", required=True)
    render_command = subcommands.add_parser("render", help="render local WebP stills")
    render_command.add_argument("--shader", action="append", help="render only this indexed ID (repeatable)")
    build_command = subcommands.add_parser("build", help="generate the static gallery in dist/HolodeckShaders")
    build_command.add_argument("--checker-artifact", type=Path, help="use a prepared checker that matches the lock")
    args = parser.parse_args()

    root = Path(__file__).resolve().parents[1]
    try:
        if args.command == "render":
            render(root, read_gallery_index(root), args)
        else:
            build(root, checker_artifact=args.checker_artifact)
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        parser.exit(1, f"shader gallery: {error}\n")


if __name__ == "__main__":
    main()
