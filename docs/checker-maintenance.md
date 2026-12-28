# Checker maintenance

Read this when you adopt a checker release, change the lock, or debug the checker. Scene work needs only the [native checker preflight](shader-authoring.md#native-checker-preflight).

## What the native preflight checks

`verify-native` parses `library artifact-info --json` and compares repository, version, integer interface, source commit and SHA-256 with the library lock. It then checks `library info --json` using the selected interpreter. JSON key order and escaped slashes do not affect comparison. The native artifact command checks the bundled artifact's checksum; its other identity fields are declarations from the bundled lock. Source correspondence is established separately by `verify-source` during release adoption. The helper succeeds silently, returns 2 with diagnostics on failure, and performs no downloads. `--lock` can select another lock; omitted `--python` defaults to `/usr/bin/python3`.

Each native preflight subprocess has a 30-second deadline. Set `HOLODECK_NATIVE_PREFLIGHT_TIMEOUT_SECONDS` to a positive finite number up to 2,000,000 seconds to override it. Invalid values fail before the tool launches. Timeouts report the operation, command and deadline. An explicit unsupported-command response or the legacy usage text for a build without `library` triggers upgrade guidance. Invalid artifact JSON includes conditional compatibility advice. These deadlines are separate from the standalone checker's backend version, render and probe deadlines.

## Run the checker's own tests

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

CI runs the same tests on Linux without the GPU part. `CHECKER_TESTS_COMMIT` in `.github/workflows/validate.yml` selects the commit that supplies them, so a fix to a test does not need a checker release. `verify-source --commit` accepts that commit instead of the locked one and still requires its `src/` to match the locked artifact. Leave `sourceCommit` in the lock alone for a test-only fix: the native preflight and HolodeckMac compare it with the installed tool. When you adopt a release that contains the fix, set `CHECKER_TESTS_COMMIT` to the new `sourceCommit`.

## Backend ownership and deadlines

The installed `holodeck-shader-tool` owns sample rendering and GPU probes. The external checker disconnects interactive input and bounds each sample render to 120 seconds and each probe batch to 300 seconds. Positive finite `HOLODECK_RENDER_TIMEOUT_SECONDS` and `HOLODECK_PROBE_TIMEOUT_SECONDS` values override those deadlines; version checks retain five seconds. See the root README for CLI resolution requirements and Holodeck's [tooling guide](https://github.com/hbmartin/Holodeck#shader-tooling) for installation and generic probe tests. Portable static validation needs no native CLI; Linux CI verifies the checker artifact against the committed lock and runs CPU unit, real-library and license integration tests from its exact source commit. Native compilation, GPU profiles and composition rendering run only during explicit local verification. Checker code and tests live in the independent HolodeckShaderCheck repository. Shared-source contract and shader-specific regressions are selected by declarative profiles here. Check physical TV and minimum supported OS versions before release and report unavailable checks.
