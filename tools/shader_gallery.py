"""Render reviewed gallery stills and build a static site from the indexed library."""

import argparse
import html
import json
import math
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile


REPOSITORY = "https://github.com/hbmartin/HolodeckShaders"
WIDTH, HEIGHT = 960, 540
DEFAULT_TIME = 3


def read_json(path):
    return json.loads(path.read_text(encoding="utf-8"))


def render(root, index, args):
    preview_times = read_json(root / "gallery/preview-times.json")
    shader_ids = list(dict.fromkeys(args.shader or index["shaders"]))
    unknown = (set(shader_ids) | set(preview_times)) - set(index["shaders"])
    if unknown:
        raise ValueError(f"Unknown indexed shader: {', '.join(sorted(unknown))}")
    for shader_id, time in preview_times.items():
        if type(time) not in (int, float) or not math.isfinite(time) or time < 0:
            raise ValueError(f"Invalid preview timestamp for {shader_id}: {time}")

    encoder = shutil.which("cwebp")
    if encoder is None:
        raise ValueError("Install cwebp (brew install webp) to render gallery stills")

    python = str(args.python)
    tool = str(args.shader_tool)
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
    previews = root / "gallery/previews"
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

        previews.mkdir(parents=True, exist_ok=True)
        for shader_id in shader_ids:
            filename = f"{shader_id}.webp"
            (scratch / filename).replace(previews / filename)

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
            <a href="{source_url}" aria-label="View {name} on GitHub">View source</a>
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


def build(root, index):
    revision = subprocess.check_output(
        ["git", "-C", str(root), "rev-parse", "HEAD"], text=True,
    ).strip()
    prepared = subprocess.check_output(
        [sys.executable, "-I", str(root / "tools/checker_bootstrap.py"), "prepare"],
        text=True,
    )
    checker = json.loads(prepared)["artifactPath"]
    gallery = root / "gallery"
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
            subprocess.run(
                [sys.executable, "-I", checker, "assemble", str(root), "shader", shader_id,
                 "--output", str(sources / f"{shader_id}.metal")],
                check=True,
            )
            preview = gallery / "previews" / f"{shader_id}.webp"
            has_preview = preview.is_file()
            if has_preview:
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


def absolute_path(value):
    path = Path(value)
    if not path.is_absolute():
        raise argparse.ArgumentTypeError("expected an absolute path")
    return path


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--library-root", required=True, type=absolute_path)
    subcommands = parser.add_subparsers(dest="command", required=True)
    render_command = subcommands.add_parser("render", help="render local WebP stills")
    render_command.add_argument("--shader-tool", required=True, type=absolute_path)
    render_command.add_argument("--python", required=True, type=absolute_path)
    render_command.add_argument("--shader", action="append", help="render only this indexed ID (repeatable)")
    subcommands.add_parser("build", help="generate the static gallery in dist/HolodeckShaders")
    args = parser.parse_args()

    try:
        index = read_json(args.library_root / "index.json")
        if args.command == "render":
            render(args.library_root, index, args)
        else:
            build(args.library_root, index)
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        parser.exit(1, f"shader gallery: {error}\n")


if __name__ == "__main__":
    main()
