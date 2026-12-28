# Authoring and selection

1. Start with the [shader library guide](shader-library.md). Browse by technique or search the asset specifications, then read the relevant contracts and finished shaders.
2. Use the authoring skill to copy a matching template into a valid unused asset directory. Check for existing files and symlinks, refuse overwrites, and replace all ID/name placeholders. Refine names, descriptions, code and contracts before reuse.
3. Copy and adapt recipe functions and their required license notices into the shader body; use canonical shared helpers where appropriate. Retain attribution and describe changes. Follow the Licensing section of `docs/shader-library.md`; metadata and references do not accompany published sources. Record related snippet/reference IDs in metadata.reuse.
4. Complete the [native checker preflight](#native-checker-preflight), then run native `library validate ROOT --compile` with the same tool and interpreter and an explicit library root. This validates all authoring assets, including temporary template instances, and locally compiles every complete shader, snippet example and shader/snippet template for macOS and tvOS.
   Register new copyable source paths and MIT/CC provenance in `authoring.json`. Portable `holodeck-shader-check validate ROOT` performs static and CPU profile checks without the native CLI. Run native `library validate ROOT --gpu` locally for actual shared-source uniform/clamp, scene geometry/seed, and long-uptime GPU probes. Checker implementation and integration tests live in HolodeckShaderCheck. Linux CI requires the CPU library and license tests; the GPU-only combined-recipe composition test remains explicit local verification. Use the exact locked source checkout as described below.
5. Render samples with the selected executable's `library render ROOT shader my-scene --times 0,3,10` (or `library render ROOT snippet my-technique`), reusing the exact executable and absolute `--python` interpreter from the preflight. Optional `--width`/`--height` select dimensions. Artifacts go to ignored `.cache/library/`. Review actual animation and target-device performance in the app before selecting a scene.
6. When editorially ready, add the finished shader ID to the ordered `shaders` array in `index.json` and any appropriate collections. Commit source and metadata. In an updated HolodeckMac, select the library folder in **Settings → Shader Library**, then press **Reload Shaders**. HolodeckMac generates previews. Keep them out of the repository.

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

Offscreen rendering uses a fixed spring afternoon at 16:00 with values `{57600, 0.25, 0.39, 4.36}`. Use these for a matching fallback. [Saguaro Sunrise](../shaders/saguaro-sunrise/body.metal) keeps its timed dawn loop in `shade` instead, so older players still see the sun rise. After native preflight, test other conditions with the updated tool's direct render command on an assembled source. For example, from the library root:

```sh
mkdir -p .cache/library
cat shared/common.metal shaders/solar-inlet/body.metal shared/fragment.metal > .cache/library/inlet.metal
"$task_shader_tool" render .cache/library/inlet.metal .cache/library/night.png \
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

`verify-native` parses `library artifact-info --json` and compares repository, version, integer interface, source commit and SHA-256 with the library lock. It then checks `library info --json` using the selected interpreter. JSON key order and escaped slashes do not affect comparison. The native artifact command checks the bundled artifact's checksum; its other identity fields are declarations from the bundled lock. Source correspondence is established separately by `verify-source` during release adoption. The helper succeeds silently, returns 2 with diagnostics on failure, and performs no downloads. `--lock` can select another lock; omitted `--python` defaults to `/usr/bin/python3`.

Each native preflight subprocess has a 30-second deadline. Set `HOLODECK_NATIVE_PREFLIGHT_TIMEOUT_SECONDS` to a positive finite number up to 2,000,000 seconds to override it. Invalid values fail before the tool launches. Timeouts report the operation, command and deadline. An explicit unsupported-command response or the legacy usage text for a build without `library` triggers upgrade guidance. Invalid artifact JSON includes conditional compatibility advice. These deadlines are separate from the standalone checker's backend version, render and probe deadlines.

Reuse these exact tool and interpreter selections for later native commands:

```sh
"$task_shader_tool" library validate "$task_library_root" --gpu --python "$task_shader_python"
"$task_shader_tool" library render "$task_library_root" shader my-scene --times 0,3,10 --python "$task_shader_python"
```

## Validation and delivery

To run checker integration/GPU tests locally, prepare the artifact from this library root and save its validated metadata in ignored storage:

```sh
(
    set -eu
    mkdir -p .cache
    task_checker_pin=$(mktemp .cache/checker-pin.XXXXXX)
    trap 'rm -f "$task_checker_pin"' EXIT
    python3 -I tools/checker_bootstrap.py prepare > "$task_checker_pin"
    mv "$task_checker_pin" .cache/checker-pin.json
)
```

Continue only if preparation succeeds; failure preserves any previous pin file. Read `repository`, `sourceCommit` and `artifactPath` from that JSON. Fetch `https://github.com/<repository>.git` into an unused scratch checkout, check out exactly `sourceCommit` with a detached HEAD, then verify it before running tests. Populate all required Git objects before running `verify-source`, which disables Git remote transports and fails if a required object is missing locally. Verification rejects staged or unstaged tracked changes, including edits hidden by Git index flags. Only root `README.md` and `.md` files beneath `docs/` may differ in LF/CRLF line endings, and only when both versions are UTF-8 without NUL. All code, fixtures, configuration and other tracked contents remain byte-exact. Custom filter transformations are not accepted, and configured fsmonitor hooks are disabled. Extra files, directories (even empty ones) and symlinks under `src/`, `tests/` and `tools/` are rejected, except untracked regular `.DS_Store` files. Scratch files are permitted elsewhere. Existing bytecode caches must be removed by the user or avoided through a fresh checkout; the verifier never deletes files. Use the tool, interpreter and library selections from the native preflight above, with bytecode writes disabled so the checkout can be verified again afterward:

```sh
python3 -I tools/checker_bootstrap.py verify-source --source /absolute/checker/checkout --artifact /absolute/prepared/checker.pyz &&
python3 -I "$task_library_root/tools/checker_bootstrap.py" verify-native --tool "$task_shader_tool" --python "$task_shader_python" &&
HOLODECK_LIBRARY_ROOT="$task_library_root" HOLODECK_SHADER_TOOL="$task_shader_tool" PYTHONDONTWRITEBYTECODE=1 "$task_shader_python" -I -B /absolute/checker/checkout/tools/run_tests.py --gpu
```

These integration tests retain specific asset-ID assumptions; use a coordinated library/checker pair when intentionally changing those assets. Generated renders stay in ignored storage.

Library validation includes unlisted shaders. HolodeckMac loads only index.shaders; snippets, originals, documentation and reuse links remain authoring-only. Reload the selected folder after edits. Holodeck's [local library workflow](https://github.com/hbmartin/Holodeck/blob/main/docs/shader-catalog-workflow.md) covers in-app previews, caching, and delivery to Apple TV.

External authoring validation checks structure and preserves raw UTF-8 source bytes, including line endings. It does not enforce source or catalog byte-size budgets. Holodeck enforces its runtime limits (2 MiB manifest, 1 MiB per assembled source, 16 MiB total indexed sources), so successful authoring validation or compilation does not guarantee that the app can load a catalog. Reload in HolodeckMac to verify delivery. Size-limit failures identify the file or shader, actual bytes and allowed bytes, and preserve the previous publication. Preview generation requires a HolodeckMac build from commit `93ec2ee` or later; older builds require preview files this repo no longer stores.

Sample renders stay in ignored `.cache/library/` and never alter the app cache or source folder. Follow the [web gallery workflow](shader-gallery.md) to render reviewed WebP stills and record their provenance for the public site. Keep raw renders and generated site output out of Git.

The installed `holodeck-shader-tool` owns sample rendering and GPU probes. The external checker disconnects interactive input and bounds each sample render to 120 seconds and each probe batch to 300 seconds. Positive finite `HOLODECK_RENDER_TIMEOUT_SECONDS` and `HOLODECK_PROBE_TIMEOUT_SECONDS` values override those deadlines; version checks retain five seconds. See the root README for CLI resolution requirements and Holodeck's [tooling guide](https://github.com/hbmartin/Holodeck#shader-tooling) for installation and generic probe tests. Portable static validation needs no native CLI; Linux CI verifies the checker artifact against the committed lock and runs CPU unit, real-library and license integration tests from its exact source commit. Native compilation, GPU profiles and composition rendering run only during explicit local verification. Checker code and tests live in the independent HolodeckShaderCheck repository. Shared-source contract and shader-specific regressions are selected by declarative profiles here. Check physical TV and minimum supported OS versions before release and report unavailable checks.
