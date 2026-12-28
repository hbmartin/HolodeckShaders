# Shader library

The shader library brings together reusable techniques, upstream references, and finished shaders to study. The app catalog includes the shaders selected in [`index.json`](../index.json).

## Start here

- **Find a technique.** [Browse by technique](#browse-by-technique) or [search all asset specifications](#search-asset-specifications).
- **Trace an upstream source.** Follow a shader's `reuse.references` or a snippet's attribution. See [References and provenance](#references-and-provenance) to record a source and [Licensing](#licensing) before adapting it.
- **Start a new asset.** Choose the [shader](../templates/shader/), [snippet](../templates/snippet/), or [reference](../templates/reference/) template. Follow the [authoring workflow](shader-authoring.md) for shaders and snippets, or the [reference workflow](#references-and-provenance) for upstream sources.
- **Verify or publish a shader.** Follow [validation and delivery](shader-authoring.md#validation-and-delivery), including the [native checker preflight](shader-authoring.md#native-checker-preflight) for native checks. See [discovery and curation](shader-authoring.md#discovery-and-curation) when selecting a finished shader for the catalog.

## Discovery

### Browse by technique

These are starting points. Open the linked specifications to find the source and provenance. For snippets, read the accompanying `README.md` contract and `example.metal` before adapting code.

| Technique | Snippets | Finished shader | Upstream reference |
| --- | --- | --- | --- |
| Noise and warping | [Value Noise](../snippets/value-noise/snippet.json) (shared helper), [Simplex Noise 3D](../snippets/simplex-noise-3d/snippet.json) | [Force Shield](../shaders/force-shield/metadata.json) | [Ashima WebGL Noise](../references/ashima-webgl-noise/reference.json) |
| Grids and geometry | [Grid Lines](../snippets/grid-lines/snippet.json), [Box Room](../snippets/box-room/snippet.json) | [Holodeck Grid](../shaders/holodeck-grid/metadata.json) | [Holodeck Scene](../references/holodeck-scene/reference.json) (inspiration only) |
| Light and particles | [Ember Sparks](../snippets/ember-sparks/snippet.json), [Glowing Ribbons](../snippets/glowing-ribbons/snippet.json) | [Ember Drift](../shaders/ember-drift/metadata.json) | [Sparks From Fire](../references/sparks-from-fire/reference.json) |
| Materials and color | [Studio Material](../snippets/studio-material/snippet.json) (shared helper), [Cosine Palette](../snippets/cosine-palette/snippet.json) (shared helper) | [Chrome](../shaders/chrome/metadata.json) | — |
| Screen effects | [CRT Overlay](../snippets/crt-overlay/snippet.json) | — | [VHS Overlay](../references/vhs-overlay/reference.json) |

A `shared-helper` snippet documents a canonical implementation in `shared/`. A `recipe` snippet includes `code.metal` functions you can copy with their required notices after checking the [license](#licensing). For example validation, the checker assembles the declared shared helpers, any recipe code, the example body, and the standard fragment wrapper. A shader's `reuse` fields identify related assets.

### Search asset specifications

Run these commands from the library root. Replace the search pattern with a name, symbol, tag, or phrase. The first command lists matching specifications. The second lists all specifications.

```sh
rg -il -g 'snippets/*/snippet.json' -g 'references/*/reference.json' -g 'shaders/*/metadata.json' \
  -- 'noise|fbm|hdSimplex3' snippets references shaders
rg --files -g 'snippets/*/snippet.json' -g 'references/*/reference.json' -g 'shaders/*/metadata.json' \
  snippets references shaders
```

Read reference guidance in `reference.json`, including optional Markdown `notes`. Resolve paths in asset specifications relative to the selected library root. For agent workflows, use the [Holodeck authoring skill](../skills/holodeck-authoring/SKILL.md). The [vendored Metal skills](../vendor/metal-skills/) cover generic Metal integration.

## References and provenance

Add references manually:

1. Copy `templates/reference/` into a new `references/my-source/` directory after checking that the destination is unused and not a symlink. Replace all template ID/name placeholders; refuse overwrites.
2. Fill in language, source URL, author, license, requirements, and adaptation notes. Optional `notes` contains longer Markdown guidance, credits, and tables. Read these fields directly. Per-reference `README.md` files are rejected: migrate their guidance into `notes`. The root `references/README.md` and inventoried upstream READMEs inside `original/` remain valid. Keep unknown provenance explicitly unknown. Do not record local input paths.
3. For a permissively licensed original, copy the selected files unchanged into `references/my-source/original/`. Keep required upstream license files. Do not copy repository metadata or editor/cache files. Symlinks are forbidden at the reference asset directory and throughout its contents, including metadata, notices and originals; broken links are also rejected. Other licenses and unlicensed inspiration use metadata only with an empty inventory.
4. Record each original-relative filename and its SHA-256 in `reference.json`'s `files` object. On Mac, `shasum -a 256 <file>` prints the checksum.
5. Run library validation, then stage reference metadata and originals together with `git add references/my-source`. Inspect `git diff --cached --name-status -- references/my-source` and confirm every inventoried original is staged or already tracked with the expected bytes. If an intended original is missing, use `git check-ignore -v -- references/my-source/original/filename` to check ignore rules; remove environment artifacts rather than adding them. Validation rejects symlinks, missing/extra original files and changed bytes on disk; it does not inspect the Git index or ignore rules, import files, or stage anything. PR CI validates a fresh checkout and can catch omitted originals before merge.

Originals remain unchanged; adapt into a separate shader or snippet. Legacy `origin.importedFrom` values remain ignored without rewriting metadata. Validation requires no Git checkout.

The original canonical shaders under `shaders/` (Plasma, Aurora, Waves and Kaleidoscope) have no separate originals in `references/`. Later scenes adapted from external work link their provenance through `metadata.reuse.references`.

## Licensing

Check `origin.license` before copying a snippet and the reference before adapting an original. Adapted catalog bodies start with an attribution comment (title, author, URL, license, changes) because published sources travel to the app. Share-alike terms propagate: code derived from a CC BY-NC-SA snippet or reference keeps that license, so prefer permissive snippets when a choice exists. Sources without a license are clean-room inspiration only: record them as metadata-only references and never copy their code. `references/` preserves original files only for permissive licenses (MIT, CC0, CC BY, Unlicense); non-commercial, share-alike or unlicensed sources keep URL, author, license and notes with an empty file inventory.

Keep required license notices inside every copyable recipe and adapted shader body. MIT-derived code includes the complete upstream copyright, permission and warranty notice; a license name or repository URL alone is insufficient. CC BY and CC BY-NC-SA adaptations retain their credits and change descriptions and include the applicable canonical license URI (for example, `https://creativecommons.org/licenses/by/3.0/` or `https://creativecommons.org/licenses/by-nc-sa/3.0/`). Preserve relevant notices for each source when combining adaptations. Reference originals, recipe metadata and documentation are authoring-only, so notices there do not accompany a published Metal source. Copy the notices along with the recipe functions when adapting them.

The declarative notice inventory in `authoring.json` records every shader body, recipe, example and declared shared component in `sourceRequirements`, with explicit empty records for original sources and multiple upstream IDs for combined adaptations. `upstreamRequirements` records each supported upstream license and its required notice path or canonical CC URI. Register new sources and MIT/CC references deliberately; never generate empty records from asset discovery. Normal external validation checks both independent source notices and inherited assembly notices and cross-checks declared MIT/CC metadata. It does not infer undeclared provenance from code or treat `reuse` links as dependencies. Keep file-level notices above function-specific documentation so the documentation remains next to its function.

`authoring.json` uses schema version 1 with exactly `schemaVersion`, `sourceRequirements`, `upstreamRequirements`, and `regressionProfiles`. The profiles are `shared-runtime-v1`, `holodeck-grid-v1`, and `matrix-corridor-v1`; implementations live in the checker, not this repository. Unknown profiles and missing required assets fail explicitly. CPU checks run in ordinary validation; `--gpu` additionally runs actual shared-source and scene GPU checks. Metadata, provenance and inventory validation always run. Schema or profile changes require a coordinated checker update.

## Specifications

`snippet.json` schema 1 requires id/name/summary, tags/searchTerms, kind (`shared-helper` or `recipe`), source `{path, symbols}`, requiredShared (`["common"]` or `["common","material"]`), examplePath and origin `{shaderIDs, attribution, license}`. Paths are relative to the selected library root. Shared sources must be declared helpers; recipe source and example must be inside their own asset directory. Documents specify Interface, Coordinates, Tuning, Limitations and Cost. Estimates must be labeled; measured results must name device, resolution and configuration.

`reference.json` schema 1 requires id/name/summary/language, tags/searchTerms, origin `{url, author, license}`, requirements, adaptationNotes and files `{original-relative-path: sha256}`. Optional `notes` is a nonempty Markdown string for longer prose with no length cap. Read the JSON directly, including when investigating missing or changed originals; full external validation checks metadata shape, inventory and bytes. An empty original inventory is allowed for a newly scaffolded or metadata-only reference.

Shader metadata may include authoring-only `reuse: {snippets: [ids], references: [ids]}`. These are related assets, not build dependencies. They are validated but never copied into the published manifest.

When `templates/` is present, external validation checks each shader, snippet and reference template by instantiating it in a disposable library. Invalid metadata, missing required files, unresolved placeholders and symlinks fail validation. Template checks leave the selected library and reference originals unchanged; `--compile` also compiles the instantiated shader and snippet for both SDKs locally.
