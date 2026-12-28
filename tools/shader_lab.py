#!/usr/bin/env python3
"""Scaffold, look at, measure, and finish a shader without rewriting helper scripts.

Renders are samples for authoring. They are not evidence of Apple TV performance or of motion in the app.
"""
import argparse
from concurrent.futures import ThreadPoolExecutor
import contextlib
import fcntl
import json
import math
import os
from pathlib import Path
import re
import shutil
import statistics
import subprocess
import sys
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]
TOOL_NAME = "holodeck-shader-tool"
APP_TOOLS = "HolodeckMac.app/Contents/Resources/Tools"
INDEX = "index.json"
AUTHORING = "authoring.json"
TIMES = "gallery/preview-times.json"
PROVENANCE = "gallery/preview-provenance.json"
# Every scene has lines in these files, so a commit takes only the lines of the scene being finished.
SHARED_FILES = (INDEX, AUTHORING, TIMES, PROVENANCE)
# HolodeckMac lowers its resolution when frames average more GPU time than this. See docs/shader-authoring.md.
MAC_LIMIT_MS = 25.0
# The most specific entry point wins, as in the player.
ENTRY_POINTS = ("fragmentShaderWithEnvironment", "fragmentShaderWithInput", "fragmentShader")
ENVIRONMENT_FLAGS = ("--day-seconds", "--year-fraction", "--sun-altitude", "--sun-azimuth")
# Adding this to a time asks a measured source to repeat its work. It is a power of two, so times stay accurate.
REPEAT_OFFSET = 8192


class LabError(Exception):
    pass


# Library files

def valid_id(value):
    return len(value) <= 100 and re.fullmatch(r"[a-z0-9]+(?:-[a-z0-9]+)*", value) is not None


def shader_id_argument(value):
    if not valid_id(value):
        raise argparse.ArgumentTypeError(f"{value!r} is not lowercase words joined by hyphens")
    return value


def body_path(shader_id):
    return f"shaders/{shader_id}/body.metal"


def still_path(shader_id):
    return f"gallery/previews/{shader_id}.webp"


def read_json(path):
    return json.loads(Path(path).read_text(encoding="utf-8"))


def dump_json(name, document):
    # authoring.json keeps its existing order. The other shared files are sorted.
    return json.dumps(document, indent=2, sort_keys=name != AUTHORING, ensure_ascii=False) + "\n"


def write_file(path, data):
    """Replace a file in one step. The new file gets the user's normal permissions."""
    temporary = path.with_name(f".{path.name}.{os.getpid()}.tmp")
    try:
        with open(temporary, "xb") as output:
            output.write(data)
        os.replace(temporary, path)
    except FileExistsError:
        raise
    except BaseException:
        temporary.unlink(missing_ok=True)
        raise


@contextlib.contextmanager
def shared_files_lock(root):
    """Keep other sessions and gallery renders from changing the shared files between a read and a write."""
    with open(root / "gallery/.render.lock", "rb") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        yield


def update_json(root, name, change):
    """Reread and change a shared file. The caller holds shared_files_lock."""
    path = root / name
    text = path.read_text(encoding="utf-8")
    updated = dump_json(name, change(json.loads(text)))
    if updated != text:
        write_file(path, updated.encode("utf-8"))


def with_source(authoring, shader_id, upstreams):
    """Register a body in alphabetical position, away from the list end where parallel edits collide."""
    path = body_path(shader_id)
    sources = list(authoring["sourceRequirements"].items())
    if path in authoring["sourceRequirements"]:
        sources = [(name, upstreams if name == path else value) for name, value in sources]
    else:
        position = next((i for i, (name, _) in enumerate(sources) if name.startswith("shaders/") and name > path),
                        len(sources))
        sources.insert(position, (path, upstreams))
    return dict(authoring, sourceRequirements=dict(sources))


def with_index_entry(index, shader_id, collections):
    known = [collection["id"] for collection in index.get("collections", [])]
    unknown = sorted(set(collections) - set(known))
    if unknown:
        raise LabError(f"Unknown collection {', '.join(unknown)}. Choose from: {', '.join(known)}")
    shaders = index["shaders"] if shader_id in index["shaders"] else [*index["shaders"], shader_id]
    updated = [
        dict(collection, shaderIDs=[*collection["shaderIDs"], shader_id])
        if collection["id"] in collections and shader_id not in collection["shaderIDs"] else collection
        for collection in index.get("collections", [])
    ]
    if not any(shader_id in collection["shaderIDs"] for collection in updated):
        raise LabError(f"{shader_id} is in no collection. Pass --collection with one of: {', '.join(known)}")
    return dict(index, shaders=shaders, collections=updated)


def with_entry(entries, shader_id, value):
    others = {name: entry for name, entry in entries.items() if name != shader_id}
    return others if value is None else {**others, shader_id: value}


def assemble(root, shader_id):
    """Return the source as the checker assembles it, and the number of lines before the body."""
    metadata_path = root / "shaders" / shader_id / "metadata.json"
    if not metadata_path.is_file():
        raise LabError(f"No shader at {metadata_path.parent}")
    *before, last = read_json(metadata_path)["shared"]
    prefix = "".join((root / f"shared/{name}.metal").read_bytes().decode("utf-8") for name in before)
    body = (root / body_path(shader_id)).read_bytes().decode("utf-8")
    suffix = (root / f"shared/{last}.metal").read_bytes().decode("utf-8")
    return prefix + body + suffix, prefix.count("\n")


# Native rendering

def find_tool(explicit=None):
    choice = explicit if explicit is not None else os.environ.get("HOLODECK_SHADER_TOOL")
    if choice is not None:
        if not os.path.isabs(choice) or not os.access(choice, os.X_OK) or os.path.isdir(choice):
            raise LabError(f"The selected shader tool is not an absolute executable path: {choice!r}")
        return choice
    candidates = [TOOL_NAME, f"/Applications/{APP_TOOLS}/{TOOL_NAME}",
                  os.path.expanduser(f"~/Applications/{APP_TOOLS}/{TOOL_NAME}")]
    found = next(filter(None, map(shutil.which, candidates)), None)
    if found is None:
        raise LabError(f"Install HolodeckMac in /Applications, or put {TOOL_NAME} and its resource bundle on PATH")
    return os.path.abspath(found)


def preflight(root, tool):
    result = subprocess.run(
        [sys.executable, "-I", str(root / "tools/checker_bootstrap.py"), "verify-native",
         "--tool", tool, "--python", os.path.abspath(sys.executable)],
        capture_output=True, text=True, stdin=subprocess.DEVNULL,
    )
    if result.returncode:
        raise LabError(f"The native checker preflight failed:\n{result.stderr.strip()}")


def compiler_message(output, body_start):
    """Keep the first copy of the compiler's message and count lines from the start of the body."""
    message = output.split('" UserInfo=')[0].strip()

    def body_line(match):
        line = int(match[1]) - body_start
        return f"body.metal:{line}:" if line > 0 else match[0]

    return re.sub(r"program_source:(\d+):", body_line, message)


def render(tool, source, output, size, seconds, *, body_start=0, environment=()):
    result = subprocess.run(
        [tool, "render", str(source), str(output), "--width", str(size[0]), "--height", str(size[1]),
         "--time", repr(float(seconds)), *environment],
        capture_output=True, text=True, stdin=subprocess.DEVNULL, timeout=120,
    )
    if result.returncode or not output.is_file():
        raise LabError(f"Render failed at {seconds:g} s:\n{compiler_message(result.stderr or result.stdout, body_start)}")
    return output


def render_all(jobs):
    """Run render jobs four at a time and return their outputs in order."""
    with ThreadPoolExecutor(4) as pool:
        futures = [pool.submit(job) for job in jobs]
        try:
            return [future.result() for future in futures]
        except BaseException:
            for future in futures:
                future.cancel()
            raise


def wrap_entry(source, *, overrides=None, repeats=0):
    """Return a scratch source whose entry point can take simulated input or repeat its work.

    The original entry point becomes a function that takes its uniforms by value. The new one sets the
    overrides, given as {(buffer, field): Metal expression}, and calls it.
    """
    found = {}
    for match in re.finditer(r"\bfragment\s+float4\s+(\w+)\s*\(([^{};]*)\)\s*\{", source):
        found[match[1]] = match
    name = next((entry for entry in ENTRY_POINTS if entry in found), None)
    if name is None:
        raise LabError("The source has no recognized fragment entry point")
    match = found[name]
    bound, copies, arguments, names, position = [], [], [], {}, None
    for text in match[2].split(","):
        parameter = re.fullmatch(r"\s*(?:constant\s+)?(\w+)\s*&?\s*(\w+)\s*\[\[\s*(stage_in|buffer\((\d+)\))\s*\]\]\s*", text)
        if parameter is None:
            raise LabError(f"Cannot simulate input for the {name} parameter {text.strip()!r}")
        kind, variable, attribute, buffer = parameter.groups()
        if buffer is None:
            bound.append(f"{kind} lab_{variable} [[{attribute}]]")
            position = f"lab_{variable}.position.x"
        else:
            bound.append(f"constant {kind} &bound_{variable} [[{attribute}]]")
            copies.append(f"    {kind} lab_{variable} = bound_{variable};\n")
            names[int(buffer)] = f"lab_{variable}"
        arguments.append((f"{kind} {variable}", f"lab_{variable}"))
    for (buffer, field), expression in (overrides or {}).items():
        if buffer not in names:
            raise LabError("This shader does not take Siri Remote input")
        copies.append(f"    {names[buffer]}.{field} = {expression};\n")
    if position is None or 0 not in names:
        raise LabError(f"{name} does not take a stage input and buffer 0")
    clock = f"{names[0]}.time"
    if repeats:
        # Shift the pixel and the clock slightly each time so the compiler cannot reuse the first result.
        repeated = (
            f"    int count = 1;\n"
            f"    if ({clock} >= {REPEAT_OFFSET / 2}) {{ {clock} -= {REPEAT_OFFSET}.0; count = {repeats + 1}; }}\n"
            f"    float4 total = float4(0.0);\n"
            f"    for (int i = 0; i < count; ++i) {{\n"
            f"        total += labScene({', '.join(call for _, call in arguments)});\n"
            f"        {position} += 0.001;\n"
            f"        {clock} += 0.000001;\n"
            f"    }}\n"
            # Both variants save the same black image, so PNG encoding cannot bias the difference.
            f"    return float4(total.rgb / float(count) * 0.0001, 1.0);\n"
        )
    else:
        repeated = f"    return labScene({', '.join(call for _, call in arguments)});\n"
    # Keep the line count so compiler messages still point at the right line of the body.
    signature = f"static float4 labScene({', '.join(declared for declared, _ in arguments)}) {{"
    signature += "\n" * match[0].count("\n")
    return (source[:match.start()] + signature + source[match.end():]
            + f"\nfragment float4 {name}({', '.join(bound)}) {{\n{''.join(copies)}{repeated}}}\n")


def environment_arguments(args):
    """Return the native tool's options for the local clock and sun values that were set."""
    values = [(flag, getattr(args, flag.strip("-").replace("-", "_"))) for flag in ENVIRONMENT_FLAGS]
    return [text for flag, value in values if value is not None for text in (flag, repr(value))]


def input_overrides(position, press):
    overrides = {}
    if position is not None:
        overrides[1, "position"] = f"float2({position[0]!r}, {position[1]!r})"
    if press is not None:
        overrides[1, "rippleOrigin"] = f"float2({press[0]!r}, {press[1]!r})"
        overrides[1, "rippleStartTime"] = f"float({press[2]!r})"
    return overrides


# Images

def pillow():
    try:
        from PIL import Image, ImageChops, ImageDraw, ImageFont, ImageStat
    except ImportError as error:
        raise LabError(f"Contact sheets and motion checks need Pillow, which {sys.executable} does not have. "
                       "Run this with a Python that has it, or install the pillow package.") from error
    return Image, ImageChops, ImageDraw, ImageFont, ImageStat


def contact_sheet(cells, output, *, columns=None, crop=None, width=1920):
    """Write labeled images to one PNG. Cells are (label, path) pairs. Crop uses fractions of the frame."""
    Image, _, ImageDraw, ImageFont, _ = pillow()
    columns = min(len(cells), columns or min(4, math.ceil(math.sqrt(len(cells)))))
    font = ImageFont.load_default()
    tiles = []
    for label, path in cells:
        with Image.open(path) as opened:
            image = opened.convert("RGB")
        if crop:
            left, top, wide, high = crop
            image = image.crop((round(left * image.width), round(top * image.height),
                                round((left + wide) * image.width), round((top + high) * image.height)))
        tile_width = width // columns
        image = image.resize((tile_width, max(1, round(image.height * tile_width / image.width))), Image.LANCZOS)
        draw = ImageDraw.Draw(image)
        draw.rectangle((0, 0, 8 + draw.textlength(label, font=font), 15), fill="black")
        draw.text((4, 2), label, fill="white", font=font)
        tiles.append(image)
    tile_width, tile_height = tiles[0].size
    sheet = Image.new("RGB", (tile_width * columns, tile_height * math.ceil(len(tiles) / columns)))
    for number, tile in enumerate(tiles):
        sheet.paste(tile, (number % columns * tile_width, number // columns * tile_height))
    output.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(output)
    return output


def find_jumps(steps, *, neighbours=4, ratio=3.0, floor=1.0):
    """Return the positions where a frame changes far more than the frames around it do."""
    jumps = []
    for position, step in enumerate(steps):
        nearby = steps[max(0, position - neighbours):position] + steps[position + 1:position + 1 + neighbours]
        if nearby and step > ratio * statistics.median(nearby) + floor:
            jumps.append(position)
    return jumps


# Commands

def command_preflight(root, args):
    tool = find_tool(args.tool)
    preflight(root, tool)
    print(f"tool:   {tool}\npython: {os.path.abspath(sys.executable)}\nThe native checker matches the library lock")


def command_new(root, args):
    destination = root / "shaders" / args.id
    metadata = read_json(root / "templates/shader/metadata.json")
    metadata.update(id=args.id, name=args.name)
    if args.material:
        metadata["shared"] = ["common", "material", "fragment"]
    body = (root / "templates/shader/body.metal").read_text(encoding="utf-8")
    body = body.replace("__ID__", args.id).replace("__NAME__", args.name)
    unknown = sorted(set(args.upstream) - set(read_json(root / AUTHORING)["upstreamRequirements"]))
    if unknown:
        raise LabError(f"Add {', '.join(unknown)} to upstreamRequirements in {AUTHORING} first")
    try:
        # This fails for an existing file, directory, or symlink, including a broken one.
        destination.mkdir()
    except FileExistsError as error:
        raise LabError(f"{destination} already exists") from error
    write_file(destination / "metadata.json", dump_json("metadata.json", metadata).encode("utf-8"))
    write_file(destination / "body.metal", body.encode("utf-8"))
    with shared_files_lock(root):
        update_json(root, AUTHORING, lambda authoring: with_source(authoring, args.id, args.upstream))
    print(f"Created shaders/{args.id} and registered its body in {AUTHORING}")


def command_sheet(root, args):
    pillow()
    tool = find_tool(args.tool)
    preflight(root, tool)
    source, body_start = assemble(root, args.id)
    environment = environment_arguments(args)
    with scratch_directory(root) as scratch:
        labels, jobs = [], []
        for row, position in enumerate(args.position or [None]):
            overrides = input_overrides(position, args.press)
            path = scratch / f"source-{row}.metal"
            path.write_bytes((wrap_entry(source, overrides=overrides) if overrides else source).encode("utf-8"))
            for column, seconds in enumerate(args.times):
                labels.append(f"{seconds:g} s" + ("" if position is None else f"  at {position[0]:g},{position[1]:g}"))
                output = scratch / f"{row}-{column}.png"
                jobs.append(lambda path=path, output=output, seconds=seconds: render(
                    tool, path, output, args.size, seconds, body_start=body_start, environment=environment))
        frames = render_all(jobs)
        columns = args.columns or (len(args.times) if args.position and len(args.position) > 1 else None)
        output = args.out or root / ".cache/lab" / args.id / "sheet.png"
        print(contact_sheet(list(zip(labels, frames)), output, columns=columns, crop=args.crop))


def command_motion(root, args):
    Image, ImageChops, _, _, ImageStat = pillow()
    tool = find_tool(args.tool)
    preflight(root, tool)
    count = round(args.duration * args.fps) + 1
    if args.fps <= 0 or not 3 <= count <= 1500:
        raise LabError(f"{count} frames is outside 3 to 1500. Change --duration or --fps")
    source, body_start = assemble(root, args.id)
    times = [args.start + frame / args.fps for frame in range(count)]
    with scratch_directory(root) as scratch:
        path = scratch / "source.metal"
        path.write_bytes(source.encode("utf-8"))
        seam = [args.start, args.start + args.loop] if args.loop else []
        frames = render_all([
            lambda number=number, seconds=seconds: render(
                tool, path, scratch / f"{number}.png", (480, 270), seconds, body_start=body_start)
            for number, seconds in enumerate(times + seam)
        ])
        images = []
        for frame in frames:
            with Image.open(frame) as opened:
                images.append(opened.convert("RGB"))

        def difference(first, second):
            return statistics.fmean(ImageStat.Stat(ImageChops.difference(first, second)).mean)

        steps = [difference(first, second) for first, second in zip(images[:count], images[1:count])]
        typical = statistics.median(steps)
        flat = [times[i] for i in range(count) if max(ImageStat.Stat(images[i]).stddev) < 1.0]
        jumps = sorted(find_jumps(steps), key=lambda i: -steps[i])
        print(f"{count} frames at {args.fps:g} fps from {times[0]:g} to {times[-1]:g} s. "
              f"Typical change per frame: {typical:.2f} of 255")
        print("Flat frames: " + (", ".join(f"{seconds:g} s" for seconds in flat[:12]) or "none"))
        print(f"Sudden changes: {len(jumps) or 'none'}")
        for i in jumps[:8]:
            print(f"  {times[i]:.3f} to {times[i + 1]:.3f} s: {steps[i]:.2f}")
        if seam:
            change = difference(images[-2], images[-1])
            print(f"Loop seam at {args.loop:g} s: {change:.2f}, {'matches' if change <= typical + 1.0 else 'does not match'}")
        if jumps:
            chosen = [i for jump in sorted(jumps[:8]) for i in (jump, jump + 1)]
        else:
            chosen = sorted({round(i * (count - 1) / 11) for i in range(12)})
        output = args.out or root / ".cache/lab" / args.id / "motion.png"
        print(contact_sheet([(f"{times[i]:.3f} s", frames[i]) for i in chosen], output, columns=4))
    print("A cut or flash can be intentional. Judge the sheet, then watch the motion in HolodeckMac.")


def command_cost(root, args):
    tool = find_tool(args.tool)
    preflight(root, tool)
    samples = [(shader_id, seconds) for shader_id, times in [args.reference, *args.shaders] for seconds in times]
    samples = list(dict.fromkeys(samples))
    if any(seconds >= REPEAT_OFFSET / 2 for _, seconds in samples):
        raise LabError(f"Measure times below {REPEAT_OFFSET // 2} s")
    readings = {sample: [] for sample in samples}
    environment = environment_arguments(args)
    with scratch_directory(root) as scratch:
        starts = {}
        for shader_id in {shader_id for shader_id, _ in samples}:
            source, starts[shader_id] = assemble(root, shader_id)
            (scratch / f"{shader_id}.metal").write_bytes(wrap_entry(source, repeats=args.repeats).encode("utf-8"))

        def elapsed(shader_id, seconds):
            begin = time.perf_counter()
            render(tool, scratch / f"{shader_id}.metal", scratch / "frame.png", (3840, 2160), seconds,
                   body_start=starts[shader_id], environment=environment)
            return time.perf_counter() - begin

        # Take one reading of every sample per pass, so a change in the Mac's speed affects them all.
        # The first pass reads high while the GPU speeds up, so discard it.
        for number in range(args.passes + 1):
            for shader_id, seconds in samples:
                once = elapsed(shader_id, seconds)
                repeated = elapsed(shader_id, seconds + REPEAT_OFFSET)
                if number:
                    readings[shader_id, seconds].append(1000 * (repeated - once) / args.repeats)
    print(f"GPU time per 3840x2160 frame on this Mac, median of {args.passes} passes. This is not an Apple TV reading.")
    baseline = statistics.median(readings[samples[0]])
    over = []
    for sample in samples:
        median = statistics.median(readings[sample])
        note = "reference" if sample == samples[0] else f"{median / baseline:.1f}x reference"
        if median > MAC_LIMIT_MS:
            over.append(sample)
            note += f", over the {MAC_LIMIT_MS:g} ms limit"
        print(f"  {sample[0]:28} {sample[1]:>7g} s {median:7.1f} ms  "
              f"({min(readings[sample]):.1f} to {max(readings[sample]):.1f})  {note}")
    if max(readings[samples[0]]) > 1.25 * min(readings[samples[0]]):
        print("The reference varied by more than 25%, so these readings are unreliable. Close other GPU work and repeat.")
    elif over:
        print("Reduce the cost before you add detail.")
    else:
        print("Within the limit. Stop optimizing.")


# Finishing

def git(root, *arguments, index=None, data=None):
    environment = dict(os.environ)
    if index is not None:
        environment["GIT_INDEX_FILE"] = str(index)
    result = subprocess.run(["git", "-C", str(root), *arguments], env=environment, input=data, capture_output=True)
    if result.returncode:
        raise LabError(f"git {arguments[0]} failed: {result.stderr.decode('utf-8', 'replace').strip()}")
    return result.stdout.decode("utf-8", "replace").rstrip("\n")


def git_value(root, *arguments):
    """Return a value that may be unset, or an empty string."""
    result = subprocess.run(["git", "-C", str(root), *arguments], capture_output=True, text=True)
    return "" if result.returncode else result.stdout.strip()


def scene_only(name, base, work, shader_id):
    """Return the committed document with only this scene's entries taken from the working copy."""
    if name in (TIMES, PROVENANCE):
        return with_entry(base, shader_id, work.get(shader_id))
    if name == AUTHORING:
        upstreams = work["sourceRequirements"][body_path(shader_id)]
        merged = with_source(base, shader_id, upstreams)
        added = {key: work["upstreamRequirements"][key] for key in upstreams if key not in base["upstreamRequirements"]}
        if added:
            merged["upstreamRequirements"] = dict(sorted({**base["upstreamRequirements"], **added}.items()))
        return merged
    wanted = {collection["id"]: collection for collection in work["collections"]
              if shader_id in collection["shaderIDs"]}
    collections = []
    for collection in base["collections"]:
        members = collection["shaderIDs"]
        if collection["id"] in wanted:
            members = members if shader_id in members else [*members, shader_id]
        else:
            members = [member for member in members if member != shader_id]
        if members:
            collections.append(dict(collection, shaderIDs=members))
    known = {collection["id"] for collection in base["collections"]}
    collections += [dict(collection, shaderIDs=[shader_id]) for key, collection in wanted.items() if key not in known]
    shaders = base["shaders"] if shader_id in base["shaders"] else [*base["shaders"], shader_id]
    return dict(base, shaders=shaders, collections=collections)


def settle_order(before, after, work):
    """Follow the committed order in a working list, then keep uncommitted entries. Leave a reordered list alone."""
    if [item for item in work if item in before] != [item for item in before if item in work]:
        return work
    return [item for item in after if item in work] + [item for item in work if item not in after]


def settle_index(before, after, work):
    """Stop uncommitted entries of other scenes from showing up as a reordering of this scene's entries."""
    def members(document):
        return {collection["id"]: collection["shaderIDs"] for collection in document["collections"]}

    old, new = members(before), members(after)
    return dict(work, shaders=settle_order(before["shaders"], after["shaders"], work["shaders"]), collections=[
        dict(collection, shaderIDs=settle_order(old.get(collection["id"], []), new.get(collection["id"], []),
                                                collection["shaderIDs"]))
        for collection in work["collections"]
    ])


def stage_bytes(root, index, name, data):
    blob = git(root, "hash-object", "-w", "--stdin", data=data)
    git(root, "update-index", "--add", "--cacheinfo", f"100644,{blob},{name}", index=index)


def stage_scene(root, base, shader_id, documents, include, index):
    """Stage the base commit plus this scene in a separate Git index."""
    git(root, "read-tree", base, index=index)
    paths = [f"shaders/{shader_id}", *include]
    if (root / still_path(shader_id)).exists():
        paths.append(still_path(shader_id))
    git(root, "add", "-A", "--", *paths, index=index)
    for name in SHARED_FILES:
        committed = json.loads(git(root, "show", f"{base}:{name}"))
        text = dump_json(name, scene_only(name, committed, documents[name], shader_id))
        stage_bytes(root, index, name, text.encode("utf-8"))


def check_scene_is_filled_in(root, shader_id):
    if not (root / "shaders" / shader_id / "metadata.json").is_file():
        raise LabError(f"No shader at {root / 'shaders' / shader_id}")
    metadata = read_json(root / "shaders" / shader_id / "metadata.json")
    template = read_json(root / "templates/shader/metadata.json")
    unfinished = [field for field in ("description", "colors") if metadata.get(field) == template[field]]
    if (root / body_path(shader_id)).read_bytes() == (root / "templates/shader/body.metal").read_bytes():
        unfinished.append("body.metal")
    if unfinished:
        raise LabError(f"shaders/{shader_id} still has the template's {' and '.join(unfinished)}")


def run_together(commands, cwd, environment):
    """Run independent commands at the same time and report every failure."""
    processes = [(label, subprocess.Popen(command, cwd=cwd, env=environment, stdin=subprocess.DEVNULL,
                                          stdout=subprocess.PIPE, stderr=subprocess.STDOUT))
                 for label, command in commands]
    with ThreadPoolExecutor(len(processes)) as pool:
        outputs = list(pool.map(lambda item: item[1].communicate()[0].decode("utf-8", "replace"), processes))
    failures = [f"{label} failed:\n{output.strip()[-4000:]}"
                for (label, process), output in zip(processes, outputs) if process.returncode]
    if failures:
        raise LabError("\n\n".join(failures))


def branch_to_push(root):
    branch = git_value(root, "symbolic-ref", "--quiet", "--short", "HEAD")
    if not branch:
        raise LabError("Check out a branch before you commit")
    return branch


def require_pushable(root, branch):
    """Refuse to publish commits that this command did not make."""
    git(root, "fetch", "--quiet", "origin")
    remote = f"refs/remotes/origin/{branch}"
    if not git_value(root, "rev-parse", "--verify", "--quiet", remote):
        return
    behind = git(root, "rev-list", "--count", f"HEAD..{remote}")
    if behind != "0":
        raise LabError(f"{branch} is {behind} commits behind origin. Update it first")
    waiting = git(root, "log", "--format=%h %s", f"{remote}..HEAD")
    if waiting:
        raise LabError(f"These commits are not on origin yet. Push or drop them first:\n{waiting}")


def command_finish(root, args):
    if args.push and not args.message:
        raise LabError("--push needs --message")
    shared = [path for path in args.include if path in SHARED_FILES]
    if shared:
        raise LabError(f"{', '.join(shared)} already contributes this scene's entries. Remove it from --include")
    check_scene_is_filled_in(root, args.id)
    tool = find_tool(args.tool)
    if os.path.basename(tool) != TOOL_NAME:
        raise LabError(f"The gallery renderer needs an executable named {TOOL_NAME}")
    branch = branch_to_push(root) if args.message else None
    if args.push:
        require_pushable(root, branch)
    base = git(root, "rev-parse", "HEAD")

    def prepare(name, document):
        if name == AUTHORING:
            return with_source(document, args.id, document["sourceRequirements"].get(body_path(args.id), []))
        if name == INDEX:
            return with_index_entry(document, args.id, args.collection)
        if name == TIMES and args.still_time is not None:
            whole = args.still_time.is_integer()
            return with_entry(document, args.id, int(args.still_time) if whole else args.still_time)
        return document

    documents = {name: prepare(name, read_json(root / name)) for name in SHARED_FILES}
    with scratch_directory(root) as scratch:
        # Check exactly what the commit would contain. Another session's unfinished scene cannot block it.
        index, candidate = scratch / "index", scratch / "library"
        stage_scene(root, base, args.id, documents, args.include, index)
        git(root, "checkout-index", "--all", f"--prefix={candidate}/", index=index)
        python = os.path.abspath(sys.executable)
        environment = dict(os.environ, PATH=os.pathsep.join([os.path.dirname(tool), os.environ.get("PATH", "")]))
        preflight(candidate, tool)
        print("Compiling, running the GPU checks, and rendering the still...", flush=True)
        run_together([
            # The gallery render also compiles every asset.
            ("Compile and still", [python, "-I", "tools/shader_gallery.py", "render", "--shader", args.id]),
            ("GPU validation", [tool, "library", "validate", str(candidate), "--gpu-only", "--python", python]),
        ], candidate, environment)
        still = (candidate / still_path(args.id)).read_bytes()
        record = read_json(candidate / PROVENANCE)[args.id]

        current = root / still_path(args.id)
        reviewed = current.is_file() and current.read_bytes() == still
        with shared_files_lock(root):
            for name in (AUTHORING, INDEX, TIMES):
                update_json(root, name, lambda document, name=name: prepare(name, document))
            current.parent.mkdir(exist_ok=True)
            write_file(current, still)
            update_json(root, PROVENANCE, lambda records: with_entry(records, args.id, record))
        print(f"Compile, GPU checks, index, and still are ready: {still_path(args.id)}")
        if not args.message:
            print("Review the still, then run this again with --message to commit")
            return 0
        if not reviewed:
            print("The still is new or changed. Review it, then run the same command again to commit")
            return 3
        # Add the still to the files that were checked. Do not read the working copy again, because it may have changed.
        records = with_entry(json.loads(git(root, "show", f"{base}:{PROVENANCE}")), args.id, record)
        stage_bytes(root, index, still_path(args.id), still)
        stage_bytes(root, index, PROVENANCE, dump_json(PROVENANCE, records).encode("utf-8"))
        commit = commit_tree(root, branch, base, git(root, "write-tree", index=index), args.message)
    print(f"Committed {commit[:10]} on {branch}")
    remaining = git(root, "status", "--short")
    if remaining:
        print(f"Left uncommitted:\n{remaining}")
    if args.push:
        git(root, "push", "origin", f"{commit}:refs/heads/{branch}")
        print(f"Pushed {branch}. Waiting for CI...", flush=True)
        return wait_for_ci(root, commit)
    return 0


def commit_tree(root, branch, base, tree, message):
    """Commit a checked tree. Other staged and unstaged work stays as it is."""
    if tree == git(root, "rev-parse", f"{base}^{{tree}}"):
        raise LabError("Nothing to commit. The branch already contains this scene")
    signing = ["-S"] if git_value(root, "config", "--bool", "commit.gpgsign") == "true" else []
    commit = git(root, "commit-tree", *signing, "-p", base, "-F", "-", tree, data=message.encode("utf-8"))
    # This fails if another session has committed since the checks ran, so its commit cannot be lost.
    git(root, "update-ref", "-m", f"commit: {message.splitlines()[0]}", f"refs/heads/{branch}", commit, base)
    before, after = (json.loads(git(root, "show", f"{revision}:{INDEX}")) for revision in (base, commit))
    with shared_files_lock(root):
        update_json(root, INDEX, lambda work: settle_index(before, after, work))
    changed = git(root, "diff-tree", "-r", "--no-commit-id", "--name-only", "-z", commit).split("\0")
    git(root, "reset", "--quiet", "--", *filter(None, changed))
    return commit


def wait_for_ci(root, commit, *, timeout=900, poll=10):
    deadline = time.monotonic() + timeout
    runs = []
    while time.monotonic() < deadline:
        result = subprocess.run(
            ["gh", "run", "list", "--commit", commit, "--json", "name,status,conclusion,url"],
            cwd=root, capture_output=True, text=True, stdin=subprocess.DEVNULL,
        )
        if result.returncode:
            raise LabError(f"Cannot read CI runs: {result.stderr.strip()}")
        runs = json.loads(result.stdout)
        if runs and all(run["status"] == "completed" for run in runs):
            for run in runs:
                print(f"{run['conclusion']}: {run['name']}  {run['url']}")
            return 0 if all(run["conclusion"] in ("success", "skipped", "neutral") for run in runs) else 1
        time.sleep(poll)
    state = ", ".join(f"{run['name']} is {run['status']}" for run in runs) or "no runs have started"
    raise LabError(f"CI did not finish within {timeout / 60:g} minutes: {state}")


def command_ci(root, args):
    return wait_for_ci(root, git(root, "rev-parse", "--verify", f"{args.commit}^{{commit}}"))


# Command line

@contextlib.contextmanager
def scratch_directory(root):
    cache = root / ".cache"
    cache.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=cache, prefix="lab-") as directory:
        yield Path(directory)


def finite(text):
    value = float(text)
    if not math.isfinite(value):
        raise argparse.ArgumentTypeError(f"{text!r} is not a finite number")
    return value


def numbers(count, separators=","):
    def parse(text):
        try:
            values = tuple(finite(part) for part in re.split(f"[{separators}]", text))
        except ValueError as error:
            raise argparse.ArgumentTypeError(f"{text!r} is not a list of numbers") from error
        if count is not None and len(values) != count:
            raise argparse.ArgumentTypeError(f"{text!r} needs {count} numbers")
        return values
    return parse


def size_argument(text):
    match = re.fullmatch(r"([1-9]\d*)x([1-9]\d*)", text)
    if match is None:
        raise argparse.ArgumentTypeError(f"{text!r} is not WIDTHxHEIGHT")
    return int(match[1]), int(match[2])


def crop_argument(text):
    left, top, width, height = crop = numbers(4)(text)
    if min(left, top) < 0 or min(width, height) <= 0 or left + width > 1.0001 or top + height > 1.0001:
        raise argparse.ArgumentTypeError(f"{text!r} is not X,Y,WIDTH,HEIGHT as fractions of the frame")
    return crop


def sample_argument(text):
    shader_id, _, times = text.partition("@")
    return shader_id_argument(shader_id), numbers(None)(times) if times else (3.0,)


def parser():
    result = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    result.add_argument("--root", type=Path, default=ROOT, help="library checkout (default: this one)")
    commands = result.add_subparsers(dest="command", required=True)

    def add(name, handler, description, *, native=True):
        child = commands.add_parser(name, help=description, description=description)
        child.set_defaults(handler=handler)
        if native:
            child.add_argument("--tool", help=f"absolute {TOOL_NAME} path (default: HOLODECK_SHADER_TOOL, PATH, HolodeckMac)")
        return child

    add("preflight", command_preflight, "find the native tool and check it against the library lock")

    new = add("new", command_new, "copy the shader template and register its body", native=False)
    new.add_argument("id", type=shader_id_argument)
    new.add_argument("--name", required=True)
    new.add_argument("--material", action="store_true", help="include shared/material.metal")
    new.add_argument("--upstream", action="append", default=[], help="upstream notice ID the body must carry (repeatable)")

    sheet = add("sheet", command_sheet, "render several moments into one labeled contact sheet")
    sheet.add_argument("id", type=shader_id_argument)
    sheet.add_argument("--times", type=numbers(None), default=(0.0, 3.0, 10.0), help="seconds, such as 0,3,10")
    sheet.add_argument("--size", type=size_argument, default=(960, 540), help="frame size before cropping")
    sheet.add_argument("--crop", type=crop_argument, help="X,Y,WIDTH,HEIGHT as fractions of the frame, from the top left")
    sheet.add_argument("--columns", type=int, choices=range(1, 13), metavar="1-12")
    sheet.add_argument("--position", type=numbers(2), action="append",
                       help="Siri Remote X,Y from 0 to 1, from the top left (repeatable, one row each)")
    sheet.add_argument("--press", type=numbers(3, ",@"), metavar="X,Y@SECONDS", help="Play/Pause origin and time")
    sheet.add_argument("--out", type=Path)

    motion = add("motion", command_motion, "scan a frame sequence for sudden changes, flat frames, and a loop seam")
    motion.add_argument("id", type=shader_id_argument)
    motion.add_argument("--duration", type=finite, default=20.0)
    motion.add_argument("--start", type=finite, default=0.0)
    motion.add_argument("--fps", type=finite, default=12.0)
    motion.add_argument("--loop", type=finite, help="loop length in seconds, to compare its two ends")
    motion.add_argument("--out", type=Path)

    cost = add("cost", command_cost, "compare GPU time at 4K with a reference scene on this Mac")
    cost.add_argument("shaders", nargs="+", type=sample_argument, metavar="ID[@SECONDS,...]")
    cost.add_argument("--reference", type=sample_argument, default=("black-parade", (10.0,)), metavar="ID@SECONDS")
    cost.add_argument("--passes", type=int, choices=range(1, 11), default=3, metavar="1-10")
    cost.add_argument("--repeats", type=int, choices=range(4, 201), default=40, metavar="4-200")

    for child in (sheet, cost):
        for flag in ENVIRONMENT_FLAGS:
            child.add_argument(flag, type=finite, help="local clock or sun value for an environment scene")

    finish = add("finish", command_finish, "index, validate, render the still, and optionally commit, push, and wait for CI")
    finish.add_argument("id", type=shader_id_argument)
    finish.add_argument("--collection", action="append", default=[], help="collection to join (repeatable)")
    finish.add_argument("--still-time", type=finite, help="frame time of the gallery still, in seconds")
    finish.add_argument("--include", action="append", default=[], metavar="PATH", help="other file to commit with the scene")
    finish.add_argument("--message", help="commit the scene with this message once its still has been reviewed")
    finish.add_argument("--push", action="store_true", help="push the branch and wait for CI")

    ci = add("ci", command_ci, "wait for a pushed commit's CI runs and fail if one fails", native=False)
    ci.add_argument("commit", nargs="?", default="HEAD")
    return result


def main(arguments=None):
    args = parser().parse_args(arguments)
    try:
        return args.handler(args.root.resolve(), args) or 0
    except (LabError, OSError, ValueError, KeyError, subprocess.SubprocessError) as error:
        print(f"shader-lab: {error}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
