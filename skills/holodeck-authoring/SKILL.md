---
name: holodeck-authoring
description: "Create, adapt, inspect, and verify assets in a Holodeck shader library checkout. Use for Holodeck's shade contract, reusable snippets, reference provenance, and catalog selection; generic Metal integration belongs to the existing Metal skills."
---

# Holodeck authoring

Locate the library checkout from the user's request or working directory. Confirm its `index.json`, `authoring.json`, `shared/`, and asset folders. An installed copy of this skill is not the library root. Use the chosen root explicitly in all tool commands.

Read `docs/shader-library.md` and `docs/shader-authoring.md` in that checkout before creating or adapting a shader. They own the runtime, licensing, reference-inventory, and editorial contracts; do not duplicate or infer a different contract.

## Find and compose

Search names, tags, search terms and declared symbols with `rg` in `snippets/`, `references/`, and `shaders/`. Read relevant JSON specifications, snippet contracts and complete examples directly. Reference guidance is in `reference.json` fields, including optional Markdown `notes`. Read originals only when needed and permitted by their recorded license.

For new assets, copy the matching directory from `templates/` into a new, valid unused ID directory. Check that the destination does not exist or resolve through a symlink before copying; refuse overwrites. Replace `__ID__` and `__NAME__` in all template files and refine the code, metadata and contract. Leave a new shader unlisted until selected. References are added manually with explicit provenance and SHA-256 inventories; preserve upstream bytes and notices.

Use canonical shared helpers. `reuse` links identify related assets and never assemble dependencies. Preserve each copied source's required notices independently, even if the same notice occurs in a shared helper. Register every new copyable source deliberately in `authoring.json`'s `sourceRequirements`; an original source uses an explicit empty list. Do not generate empty provenance records from discovery. Add supported upstream notice requirements when needed. Preserve existing obligations and regression profiles.

## Verify

Before compilation, GPU checks or rendering, open `docs/shader-authoring.md` inside the selected library checkout and complete its "Native checker preflight" section using that checkout's `tools/checker_bootstrap.py verify-native`. Resolve these paths against the chosen library root, never the installed skill directory or discovery link. This is the authoritative procedure for bundle identity, required native capability and interpreter selection. Reuse the exact selected native executable and absolute Python interpreter for subsequent commands; the executable version alone is insufficient.

For snippet rendering, replace `shader my-scene` with `snippet my-technique` in the documented commands. A standalone verified `holodeck-shader-check` wheel or zipapp can run portable `validate ROOT` without the native tool, Git, Xcode or Metal. See the root README for installation guidance.

Linux CI validates structure, provenance and CPU profiles but does not compile Metal. For local checker integration/GPU tests, follow the locked-source checkout and source-verification instructions in `docs/shader-authoring.md`; do not run a different checker checkout implicitly.

Inspect rendered samples and actual animation in Holodeck. Compilation, GPU probes, visual review, and target-device performance are separate evidence. Only IDs in `index.json` enter the app catalog. Add editorially selected shaders to its ordered list and appropriate collections, then reload the folder in HolodeckMac to verify delivery limits and previews.

Keep raw renders in ignored cache or explicit scratch output. For the public gallery, follow `docs/shader-gallery.md` in the selected library checkout and track the reviewed WebP stills with their provenance. Keep generated sites, app previews, historical reports, and upstream cache/editor artifacts out of Git. Report reused assets, checks performed, and unavailable physical-device or minimum-OS verification accurately.

When Holodeck's managed request worker owns a checkout, follow its narrower request scope and host verification instructions. The host performs GPU tests, review, commits and publication; do not run a competing authoring workflow in its leased checkout.
