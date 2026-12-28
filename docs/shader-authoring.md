# Authoring and selection

`tools/shader_lab.py` covers the repeated steps. Run it with a Python that has Pillow, which contact sheets and motion checks need. It selects the native tool from `--tool`, `HOLODECK_SHADER_TOOL`, PATH, or HolodeckMac.app, and runs the [native checker preflight](#native-checker-preflight) before it renders. Each command has `--help`.

1. **Search.** Look through the library and inspect relevant contracts and complete shaders.
2. **Scaffold.** `shader_lab.py new my-scene --name "My Scene"` copies the shader template, refuses an existing path or symlink, and registers the body in `authoring.json`. Add `--material` for the shared material helpers and `--upstream ID` for each notice that the body must carry. For snippets and references, copy the matching template by hand under the same rules and register new copyable sources and MIT/CC provenance in `authoring.json`.
3. **Get a rough version on screen within about five minutes.** Block in the composition, camera, and main motion with simple shapes. Look at it with `shader_lab.py sheet my-scene --times 0,3,10` before you write detail. A wrong composition is cheap to change at this point.
4. **Measure the rough version.** `shader_lab.py cost my-scene@3,10` compares it with a reference scene. See [Frame budget](#frame-budget). Measure the most expensive moments again when the detail is in.
5. **Add detail, one area at a time.** Check each area with `sheet --crop X,Y,WIDTH,HEIGHT`. Copy and adapt recipe functions with their required license notices, and use canonical shared helpers where appropriate. Retain attribution and describe changes. Follow the Licensing section of `docs/shader-library.md`; metadata and references do not accompany published sources. Record related snippet and reference IDs in `metadata.reuse`.
6. **Check the motion.** `shader_lab.py motion my-scene --duration 30` scans the sequence for sudden changes and flat frames. Add `--loop SECONDS` to compare the two ends of a loop. For Siri Remote input use `sheet --position X,Y` and `--press X,Y@SECONDS`. For local time and sun use `--sun-altitude` and the related options. A clean scan does not replace watching the scene in HolodeckMac.
7. **Finish.** When the scene is editorially selected, run `shader_lab.py finish my-scene --collection ID --still-time SECONDS`. See [Finish a scene](#finish-a-scene).

Portable `holodeck-shader-check validate ROOT` performs static and CPU profile checks without the native CLI. Native `library validate ROOT --compile` checks every authoring asset, including unlisted shaders and temporary template instances, and compiles each complete shader, snippet example and template for macOS and tvOS. `--gpu` also runs shared-source uniform/clamp, scene geometry/seed, and long-uptime probes. Native `library render ROOT shader my-scene --times 0,3,10` (or `snippet my-technique`) writes full-size samples to ignored `.cache/library/`.

## Frame budget

| Player | What it does |
| --- | --- |
| Apple TV | Draws at 30 fps in the view's full resolution. It asks for an optimization after ten consecutive seconds below 27 fps. |
| HolodeckMac | Draws at 30 fps. It lowers the resolution when GPU time averages above 25 ms for two consecutive seconds, and raises it again below 16 ms. |

Keep every measured moment at or below **25 ms** in `shader_lab.py cost`, which measures a 3840×2160 frame on the Mac you run it on. When a scene is above that, reduce its cost before you add detail. When it is below, stop optimizing.

This is a provisional limit from an M4 Pro. No reading on an Apple TV relates it to that device yet, so a scene within the limit can still be too slow there. Report the Mac reading as a Mac reading. After someone measures a scene on an Apple TV, record the device, the frame rate, and that scene's `cost` reading here.

Readings from an M4 Pro on 2026-12-28, for scale: `plasma` 0.2 ms, `lattice-drop` 3.3 ms, `saguaro-sunrise` 4.3 ms, `grand-tour` 9.7 ms, `black-parade` 10 ms (the reference), and `bonk-boulevard` about 41 ms.

The command renders each frame once and then with 40 extra repeats of the shader, and divides the difference by 40, so process start, compilation, and PNG encoding cancel out. Do not run other GPU work at the same time. Repeat the measurement if it reports an unsteady reference.

## Finish a scene

`finish` rejects metadata and a body that still match the template. It adds the scene to `index.json` and the collections you name, sets the still's time, compiles, runs the GPU checks, and renders the gallery still. Being technically ready does not select a scene, so run it only for a scene that belongs in the catalog.

Review the still. Then run the same command with `--message "Add My Scene"` to commit, and add `--push` to push the current branch and wait for CI. The command commits only a still that already existed before the run, so a new or changed still always gets a review first. It fails when CI fails. `shader_lab.py ci COMMIT` waits for any other pushed commit.

Several sessions can work in one checkout. `finish` checks and commits the current commit plus this scene, not the working folder. Another session's unfinished scene does not block it, and that session's lines in the shared JSON files stay uncommitted. Pass `--include PATH` for another file that belongs to the scene. It refuses to push when the branch is behind origin or has other unpushed commits.

After you commit, reload the selected folder in HolodeckMac. The app generates its own previews. The [web gallery guide](shader-gallery.md) covers stills for changes that `finish` does not make, such as an edited shared source or a removed scene.

## Runtime contract

Bodies implement `float3 shade(float2 p, float time, float2 pixel)`. p is `(pixel-resolution/2)/resolution.y` with Y flipped upward; its vertical range is approximately -0.5 to 0.5 and horizontal range depends on aspect ratio. pixel uses Metal raster coordinates, with Y downward. time is seconds. Return RGB; the wrapper clamps to [0,1], returns alpha 1 and renders to an sRGB target. The 16-byte buffer-0 layout is float2 resolution, float time, float padding. Existing vertexShader/fragmentShader names must remain compatible.

An interactive body can also define `fragmentShaderWithInput`. Keep the standard `shade` function for the shared wrapper and older renderers. The interactive entry point receives the same buffer 0 plus a 24-byte fragment buffer 1 containing `float2 position`, `float2 rippleOrigin`, `float rippleStartTime`, and `float padding`. Positions are normalized with the origin at the top left. The latest Play/Pause press sets the ripple origin and start time in shader seconds. A negative start time means no press has occurred. Mac playback and previews use centered positions and a negative start time. See [Ripple Light](../shaders/ripple-light/body.metal) for a complete example.

Texture channels, audio input, previous-frame buffers, and additional passes require explicit integration. Helpers should state whether they return masks, distances, RGB light or complete colors.

### Local clock, season and sun

[Solar Inlet](../shaders/solar-inlet/body.metal) implements the [Holodeck environment contract](https://github.com/hbmartin/Holodeck/pull/124). Define `fragmentShaderWithEnvironment` with the same stage input, buffer 0 and interaction buffer 1 as `fragmentShaderWithInput`. Add `constant ShaderEnvironmentUniforms &env [[buffer(2)]]` as the fourth parameter. Declare these four floats in order for a 16-byte buffer.

```metal
struct ShaderEnvironmentUniforms {
    float daySeconds;
    float yearFraction;
    float sunAltitude;
    float sunAzimuth;
};
```

- `daySeconds` is local wall time. It wraps from nearly 86400 to zero at midnight and can jump with clock changes. Use a periodic function for daily motion and buffer 0 time for continuous animation.
- `yearFraction` wraps at 1. Midwinter is 0 and midsummer is 0.5. Holodeck already shifts the phase by half a year south of the equator.
- `sunAltitude` measures radians above the horizon. Negative values indicate night. `sunAzimuth` increases clockwise from north in radians.

The player prefers the environment entry point, then the input entry point, then the ordinary fragment wrapper. Keep `float3 shade(float2 p, float time, float2 pixel)` for older players. Return clamped RGB and alpha 1 from the optional entry point. Environment scenes capture Play/Pause even if they ignore buffer 1. Solar Inlet maps the press to a wave on the lake.

Apple TV asks for location when an environment scene first plays. Without a fix, it uses the representative city for the time zone, as Mac playback always does. The player supplies solar angles and keeps coordinates private. Allow for minute-sized steps in solar updates.

Offscreen rendering uses a fixed spring afternoon at 16:00 with values `{57600, 0.25, 0.39, 4.36}`. Use these for a matching fallback. [Saguaro Sunrise](../shaders/saguaro-sunrise/body.metal) keeps its timed dawn loop in `shade` instead, so older players still see the sun rise. Test other conditions with the contact sheet:

```sh
python3 tools/shader_lab.py sheet solar-inlet --times 3,10 \
    --day-seconds 79200 --year-fraction 0.5 --sun-altitude -0.6 --sun-azimuth 5.2
```

## Discovery and curation

Optional discovery is `{tags: [strings], moods: [strings], motion: string}`. Initial moods are calm, dreamy, energetic; motion is slow, steady, fast. These describe the experience, not performance. Vocabulary additions require updating producer validation and these instructions; apps preserve open string values.

Optional index.collections entries contain id/name/description and ordered shaderIDs. IDs are lowercase hyphen-separated and `all` is reserved. Members must be published shader IDs, unique within each collection and nonempty; collections may overlap. All uses index.shaders order. Plasma remains the initial default.

Select scenes for distinctive visual experience, sustained motion quality, representative previews and acceptable measured performance at target resolution. Compile success alone does not select a shader for the catalog. Record device-specific performance evidence without claiming measurements on untested devices.

## Native checker preflight

Install a Holodeck build containing `bd006a0` or later with its matching resource bundle; the executable's `1.1.0` version alone does not establish support for `library artifact-info`. Set absolute paths for the library, native tool and Python interpreter (Python 3.9 or later). Run this preflight before the first native command, and repeat it whenever those selections, the resource bundle or the library lock change:

```sh
task_library_root=/absolute/library/root
task_shader_tool=/absolute/holodeck-shader-tool
task_shader_python=/absolute/python3

python3 -I "$task_library_root/tools/checker_bootstrap.py" verify-native --tool "$task_shader_tool" --python "$task_shader_python" &&
"$task_shader_tool" library validate "$task_library_root" --compile --python "$task_shader_python"
```

The helper succeeds silently and returns 2 with diagnostics on failure. `python3 tools/shader_lab.py preflight` finds the tool, runs the same check, and prints both selections. See [checker maintenance](checker-maintenance.md#what-the-native-preflight-checks) for what it compares and its deadlines.

Reuse these exact tool and interpreter selections for later native commands:

```sh
"$task_shader_tool" library validate "$task_library_root" --gpu --python "$task_shader_python"
"$task_shader_tool" library render "$task_library_root" shader my-scene --times 0,3,10 --python "$task_shader_python"
```

## Validation and delivery

Library validation includes unlisted shaders. HolodeckMac loads only index.shaders; snippets, originals, documentation and reuse links remain authoring-only. Reload the selected folder after edits. Holodeck's [local library workflow](https://github.com/hbmartin/Holodeck/blob/main/docs/shader-catalog-workflow.md) covers in-app previews, caching, and delivery to Apple TV.

External authoring validation checks structure and preserves raw UTF-8 source bytes, including line endings. It does not enforce source or catalog byte-size budgets. Holodeck enforces its runtime limits (2 MiB manifest, 1 MiB per assembled source, 16 MiB total indexed sources), so successful authoring validation or compilation does not guarantee that the app can load a catalog. Reload in HolodeckMac to verify delivery. Size-limit failures identify the file or shader, actual bytes and allowed bytes, and preserve the previous publication. Preview generation requires a HolodeckMac build from commit `93ec2ee` or later; older builds require preview files this repo no longer stores.

Sample renders stay in ignored `.cache/library/` and never alter the app cache or source folder. Follow the [web gallery workflow](shader-gallery.md) to render reviewed WebP stills and record their provenance for the public site. Keep raw renders and generated site output out of Git.

The installed `holodeck-shader-tool` owns sample rendering and GPU probes. Portable static validation needs no native CLI. Linux CI does not compile Metal, so native compilation and GPU checks run only on a Mac. Check physical TV and minimum supported OS versions before release and report unavailable checks. See [checker maintenance](checker-maintenance.md) for deadlines, checker releases, and the checker's own tests.
