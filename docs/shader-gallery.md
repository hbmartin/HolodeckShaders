# Shader gallery

The [public gallery](https://hbmartin.github.io/HolodeckShaders/) follows the order and collections in `index.json`. GitHub Pages serves the reviewed stills and assembled Metal files. HolodeckMac continues to generate its own in-app previews.

## Render and review stills

Use Xcode with the Metal Toolchain component, Python 3.9 or later, and `cwebp` (Homebrew package `webp`). Put the intended Holodeck shader tool's directory first on your PATH when you have multiple installations. Keep the matching resource bundle beside the executable. The render command prints the selected absolute executable path and uses it for preflight, compilation, and rendering. Run the command from the library root with the absolute path to your chosen Python interpreter.

```sh
/absolute/path/to/python3 -I tools/shader_gallery.py render
```

The command completes the [native preflight](shader-authoring.md#native-checker-preflight), runs compile validation, and renders each indexed scene at 960×540. Add `--shader aurora` to render one scene, or repeat `--shader` to select several. The default sample is three seconds. Add an indexed ID and a nonnegative numeric timestamp in seconds to `gallery/preview-times.json` when another frame is more representative.

Build and serve the gallery locally. The site builder works on macOS and Linux and fetches the pinned portable checker from GitHub by default. To use a prepared checker, pass `build --checker-artifact PATH`. The build verifies its SHA-256 against the library lock and allows up to 30 seconds to assemble each shader.

```sh
python3 -I tools/shader_gallery.py build
python3 -m http.server --bind 127.0.0.1 --directory dist/HolodeckShaders 8000
```

Open [the local gallery](http://127.0.0.1:8000/). The local server uses `/`. Check links and assets under `/HolodeckShaders/` when verifying the GitHub Pages deployment. If backup cleanup warns after a successful build, you can delete the reported backup once you confirm the new site works.

Commit the reviewed WebP stills from `gallery/previews/` and the updated `gallery/preview-provenance.json` with the matching source changes. The render command records each selected still's assembled-source hash, WebP hash, and frame time. Refresh stills when a shader, one of its declared shared sources, or its timestamp changes. Remove its still, provenance record, and any timestamp override when a shader leaves the index. Raw renders and the generated site stay in ignored storage.

Render requires `gallery/` and any existing `gallery/previews/` to be real directories in the checkout. Keep `.cache/gallery` and `gallery/previews/` on the same filesystem so render can move finished stills into place. If `gallery/previews/` does not exist yet, render creates it in `gallery/`, so `gallery/` must then be on that filesystem. Before running the native tool, render checks existing output types and filesystem placement, confirms that it can create files in `gallery/`, and takes and releases the exclusive lock on the tracked `gallery/.render.lock`. If another render is publishing, render waits for it to finish before starting native work. It warns when an existing `gallery/previews/` is not writable, because the render then fails after native work if any selected still is new or changed.

After rendering, the command writes and syncs a temporary provenance file before installing stills. It requests `F_FULLFSYNC` when available and uses `fsync` when that operation is unsupported. A selected still that is a regular file with identical bytes stays in place and needs only read access. A selected still that is a symlink is always replaced, so it needs write access. If a new or changed still cannot be installed, render reports the affected path. When earlier stills were already installed and the lock is still current, render updates provenance for those stills and for all selected byte-identical stills, including ones later in the catalog. The failed still and later pending new or changed stills keep any previous entries, and render names those with missing or invalid provenance. If render has installed stills and then cannot install provenance, it warns, names those stills, and asks you to run the same render again. If a rename reports an error after the file is already in place, as can happen on a network filesystem, render warns and continues. Render renames provenance into place last and warns if the final sync of `gallery/` fails. A late rename failure can leave stills and provenance out of step.

Render flushes earlier diagnostics before taking the publication lock. During publication, it defers Ctrl-C, `SIGTERM`, and `SIGHUP` starting just before the first rename. It attempts the final sync of `gallery/` after installing provenance, releases the lock, and cleans up temporary files before writing publication warnings, including any stills that provenance may not record. The subprocess that writes those warnings gets up to one second once reporting begins with a held stop or an error restoring the signal mask. If a stop arrives while the subprocess is writing, the one-second budget starts then. A blocked subprocess can be stopped mid-warning. If the subprocess cannot start, render attempts a direct write after restoring the signal handlers only when there is no held stop or mask restoration error.

Render runs deferred Python signal handlers before acting on the first captured signal with a fatal default action. With the default handlers, the CLI exits with the usual signal status. Earlier diagnostics, native rendering, waits for the publication lock, and direct fallback writes remain interruptible. A warning that render cannot write does not change the outcome of the render or its exit status. If stdin, stdout, or stderr is closed when the command starts, it opens `/dev/null` in its place, so the native tools cannot write diagnostics into files they create.

Renders in the same checkout can run native work in parallel. Before publishing, each render takes an exclusive lock and reads the current provenance. A render that must wait for another render to finish publishing says so. The filesystem containing `gallery/` must support advisory exclusive file locking. Render opens `gallery/.render.lock` for reading and writing when permitted, and can use read-only access on filesystems that support exclusive locks on a read-only descriptor.

Render checks the lock file before native work and before each still or provenance rename. If a check detects removal or replacement, render stops and names any stills it already installed. Each check and rename is a separate filesystem operation. Keep the tracked lock file in place so all renders use the same file. Wait for all gallery renders to exit before updating the checkout or cleaning render scratch and temporary files. After that wait, restore the lock file from the checkout if it is missing, then rerun the failed render.

Render creates a missing `gallery/previews/` when installing the stills. If a selected still is a symlink, render replaces the link itself with the new WebP. Render every indexed shader to replace a provenance symlink or rebuild a provenance file that cannot be parsed as a JSON object with unique keys. A full render warns before native work when it will rebuild provenance. Run `render` without `--shader` or list every indexed ID with repeated `--shader` flags.

The build warns when a still has missing or mismatched provenance and keeps it visible. It also reports preview files and records for shaders that have left the index. A card with a missing or rejected still shows its metadata palette and keeps its download available. Every shader requires a valid metadata palette. **View shader body** links to the build's Git commit. Local builds warn about uncommitted shader inputs, and links from unpublished commits may become available after push.

Both commands require unique JSON keys in `index.json`, a nonempty shader list, a default shader from that list, and valid, unique collection IDs. Each collection must have at least one member, and each member must be an indexed shader ID. If a shader ID repeats in the catalog list or within a collection, `build` warns and keeps the first occurrence in order. `render` rejects the repeat before native preflight, and full library validation also rejects it.

Pages uses the gallery builder’s catalog checks. The separate library validation workflow also requires a nonempty description of at most 2,000 characters for each collection. It caps collection names at 200 characters, collections at 100, indexed shaders at 500, and members per collection at 500.

## Publish

Set **Settings → Pages → Source** to **GitHub Actions** for the first deployment. The **Publish shader gallery** workflow builds and deploys the site on each push to `main`. Preview warnings appear in the Pages run summary. On pull requests the Python 3.15 job runs the gallery check when checker preparation succeeds and the run has not been canceled. Its job summary includes preview warnings even if a validation step after checker preparation failed. Preview warnings are advisory. A gallery build error fails the Python 3.15 validation check on pull requests and stops the Pages deployment on `main`. If the build fails, its summary reports that the check was incomplete and lists any warnings collected before the failure. Check the deployment link in the workflow run and confirm a collection filter and a Metal download work on the public site.
