# Shader gallery

The [public gallery](https://hbmartin.github.io/HolodeckShaders/) follows the order and collections in `index.json`. GitHub Pages serves the reviewed stills and assembled Metal files. HolodeckMac continues to generate its own in-app previews.

## Render and review stills

Use the installed Holodeck shader tool with its matching resource bundle, Xcode with the Metal Toolchain component, Python 3.9 or later, and `cwebp` (Homebrew package `webp`). From the library root, choose absolute paths for the tool and interpreter:

```sh
task_library_root="$PWD"
task_shader_tool=/absolute/path/to/holodeck-shader-tool
task_shader_python=/absolute/path/to/python3

"$task_shader_python" -I tools/shader_gallery.py --library-root "$task_library_root" render \
  --shader-tool "$task_shader_tool" --python "$task_shader_python"
```

The command completes the [native preflight](shader-authoring.md#native-checker-preflight), runs compile validation, and renders each indexed scene at 960×540. Add `--shader aurora` to render one scene, or repeat `--shader` to select several. The default sample is three seconds. Add an ID and a numeric timestamp in seconds to `gallery/preview-times.json` when another frame is more representative.

Build and serve the gallery locally. The site builder fetches the pinned portable checker from GitHub and works on macOS and Linux.

```sh
python3 -I tools/shader_gallery.py --library-root "$PWD" build
python3 -m http.server --bind 127.0.0.1 --directory dist 8000
```

Open [the local gallery](http://127.0.0.1:8000/HolodeckShaders/). Commit the reviewed WebP stills from `gallery/previews/` with the matching source changes. Refresh stills when a shader, one of its declared shared sources, or its timestamp changes. Remove its still and timestamp override when a shader leaves the index. Raw renders and the generated site stay in ignored storage. A card with no still shows its metadata palette and keeps its download available.

## Publish

Set **Settings → Pages → Source** to **GitHub Actions** before merging the gallery workflow. The **Publish shader gallery** workflow builds and deploys the site on each push to `main`. Check the deployment link in the workflow run after the first merge and confirm a collection filter and a Metal download work on the public site.
