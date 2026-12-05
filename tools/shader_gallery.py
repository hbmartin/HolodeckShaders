"""Render reviewed gallery stills and build a static site from the indexed library."""

import argparse
import hashlib
import html
import json
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile


REPOSITORY = "https://github.com/hbmartin/HolodeckShaders"
WIDTH, HEIGHT = 960, 540
DEFAULT_TIME = 3
MAX_METAL_TIME = 3.4028234663852886e38
PROVENANCE_FILENAME = "preview-provenance.json"


def read_json(path):
    return json.loads(path.read_text(encoding="utf-8"))


def unique_object(pairs):
    values = {}
    for key, value in pairs:
        if key in values:
            raise ValueError(f"duplicate key {key!r}")
        values[key] = value
    return values


def read_preview_config(path):
    try:
        config = json.loads(path.read_text(encoding="utf-8"), object_pairs_hook=unique_object)
        if not isinstance(config, dict):
            raise ValueError("expected a JSON object")
    except ValueError as error:
        raise ValueError(f"{path.name}: {error}") from error
    return config


def valid_timestamp(value):
    return type(value) in (int, float) and 0 <= value <= MAX_METAL_TIME


def read_preview_times(gallery, indexed):
    path = gallery / "preview-times.json"
    times = read_preview_config(path)
    unknown = set(times) - set(indexed)
    if unknown:
        raise ValueError(f"{path.name}: unknown indexed shaders: {', '.join(sorted(unknown))}")
    for shader_id, time in times.items():
        if not valid_timestamp(time):
            raise ValueError(
                f"{path.name}: timestamp for {shader_id!r} must be a nonnegative number "
                "within the finite Metal float range"
            )
    return times


def read_provenance(gallery):
    try:
        return read_preview_config(gallery / PROVENANCE_FILENAME)
    except FileNotFoundError:
        return {}


def source_hash(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def render(root, index, args):
    gallery = root / "gallery"
    requested = set(args.shader or [])
    indexed = index["shaders"]
    preview_times = read_preview_times(gallery, indexed)
    provenance = read_provenance(gallery)
    unknown = requested - set(indexed)
    if unknown:
        raise ValueError(f"Unknown indexed shader: {', '.join(sorted(unknown))}")

    shader_ids = [shader_id for shader_id in indexed if not requested or shader_id in requested]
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
            # A fresh output directory and a single requested time yield one PNG.
            (png,) = rendered.glob("*.png")
            subprocess.run(
                [encoder, "-quiet", "-q", "85", "-sharp_yuv", str(png),
                 "-o", str(scratch / f"{shader_id}.webp")],
                check=True,
            )

            provenance[shader_id] = {
                "sourceSha256": source_hash(rendered / "source.metal"),
                "timeSeconds": time,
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


def card(metadata, shader_id, has_preview, revision):
    name = html.escape(metadata["name"])
    description = html.escape(metadata.get("description", ""))
    source_url = f"{REPOSITORY}/blob/{revision}/shaders/{shader_id}/body.metal"
    if has_preview:
        preview = (
            f'<img src="previews/{shader_id}.webp" alt="" width="{WIDTH}" height="{HEIGHT}" '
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

    return f"""      <article class="shader" id="{shader_id}">
        <div class="preview">{preview}</div>
        <div class="details">
          <h2>{name}</h2>
          <p>{description}</p>
          <div class="links">
            <a class="download" href="sources/{shader_id}.metal" download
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
        f'data-shaders="{" ".join(shader_ids)}">{html.escape(name)}</button>'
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


def warn_if_stale(shader_id, assembled, record, expected_time):
    record = record if isinstance(record, dict) else {}
    digest = record.get("sourceSha256")
    time = record.get("timeSeconds")
    if (
        not isinstance(digest, str)
        or not re.fullmatch(r"[0-9a-f]{64}", digest)
        or not valid_timestamp(time)
    ):
        warn(f"{shader_id}: preview provenance is missing or invalid. Rerender the still.")
    elif digest != source_hash(assembled):
        warn(f"{shader_id}: preview source differs from the download. Rerender the still.")
    elif expected_time is not None and time != expected_time:
        warn(f"{shader_id}: preview timestamp changed. Rerender the still.")


def build(root, index):
    revision = subprocess.check_output(
        ["git", "-C", str(root), "rev-parse", "HEAD"], text=True,
    ).strip()
    dirty = subprocess.check_output(
        ["git", "-C", str(root), "status", "--porcelain=v1", "--untracked-files=all", "--",
         "shaders", "shared", "index.json", "shader_checker.lock.json"],
    )
    if dirty:
        warn(f"Local shader inputs have uncommitted changes. Shader body links reference {revision}.")

    prepared = subprocess.check_output(
        [sys.executable, "-I", str(root / "tools/checker_bootstrap.py"), "prepare"],
        text=True,
    )
    checker = json.loads(prepared)["artifactPath"]
    gallery = root / "gallery"
    try:
        preview_times = read_preview_times(gallery, index["shaders"])
    except (OSError, ValueError) as error:
        warn(f"{error}. Skipping preview timestamp comparisons.")
        preview_times = None
    try:
        provenance = read_provenance(gallery)
    except (OSError, ValueError) as error:
        warn(f"Cannot read preview provenance: {error}")
        provenance = {}

    destination = root / "dist/HolodeckShaders"
    destination.parent.mkdir(exist_ok=True)

    with tempfile.TemporaryDirectory(prefix=".gallery-", dir=destination.parent) as directory:
        site = Path(directory) / "site"
        sources = site / "sources"
        previews = site / "previews"
        sources.mkdir(parents=True)
        previews.mkdir()
        cards = []

        for shader_id in index["shaders"]:
            assembled = sources / f"{shader_id}.metal"
            subprocess.run(
                [sys.executable, "-I", checker, "assemble", str(root), "shader", shader_id,
                 "--output", str(assembled)],
                check=True,
            )
            preview = gallery / "previews" / f"{shader_id}.webp"
            has_preview = preview.is_file()
            if has_preview:
                time = None if preview_times is None else preview_times.get(shader_id, DEFAULT_TIME)
                warn_if_stale(shader_id, assembled, provenance.get(shader_id), time)
                shutil.copyfile(preview, previews / preview.name)
            metadata = read_json(root / "shaders" / shader_id / "metadata.json")
            cards.append(card(metadata, shader_id, has_preview, revision))

        (site / "index.html").write_text(page(index, cards), encoding="utf-8")
        for asset in ("style.css", "gallery.js"):
            shutil.copyfile(gallery / asset, site / asset)
        if destination.exists():
            shutil.rmtree(destination)
        site.replace(destination)

    print(f"Built {len(cards)} shader cards in {destination}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    subcommands = parser.add_subparsers(dest="command", required=True)
    render_command = subcommands.add_parser("render", help="render local WebP stills")
    render_command.add_argument("--shader", action="append", help="render only this indexed ID (repeatable)")
    subcommands.add_parser("build", help="generate the static gallery in dist/HolodeckShaders")
    args = parser.parse_args()

    root = Path(__file__).resolve().parents[1]
    try:
        index = read_json(root / "index.json")
        if args.command == "render":
            render(root, index, args)
        else:
            build(root, index)
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        parser.exit(1, f"shader gallery: {error}\n")


if __name__ == "__main__":
    main()
