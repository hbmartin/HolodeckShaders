# Shader authoring

Start with the [shader library guide](docs/shader-library.md) before creating or adapting shaders. Use its technique view or search to find assets, then read their specifications, contracts, and examples. Follow the [Holodeck authoring skill](skills/holodeck-authoring/SKILL.md) when working in the checkout.

Respect the runtime coordinate/uniform contract. Compose documented recipes deliberately; `reuse` links describe related techniques, not executable dependencies. Check snippet and reference licenses before copying code (see Licensing in `docs/shader-library.md`). Keep production shared helpers canonical and preserve original reference files.

Complete the native checker preflight in the selected library checkout's `docs/shader-authoring.md` before native operations. Run the selected executable's `library validate ROOT --compile` (or `--gpu` for actual regression probes) and `library render ROOT`, always reusing the exact selected executable and absolute `--python` interpreter. Use an explicit library root and inspect motion in the app. Report the assets reused and any unverified requirements. Only IDs explicitly listed in `index.json` enter the local app catalog; technical verification does not imply editorial selection.

Holodeck owns generated previews and GPU tooling. Use the installed `holodeck-shader-tool` for sample rendering and probes; portable static checks use the independent `holodeck-shader-check` package without the native CLI. Register copyable sources and upstream obligations in `authoring.json`; preserve the schema and versioned regression profiles. Do not commit previews, publication output, or historical verification reports. Add references manually with explicit provenance and checksum inventory; preserve originals.
