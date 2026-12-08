# Deepreach provenance and implementation isolation

## Bootstrap record

- 2026-12-06. The current request supplied the sole high-level game specification used for this bootstrap. Deepreach's setting, wildlife, tuning, algorithms and starter scene were drafted for this project. The bootstrap includes no imported game assets or audio.
- The setup chat contained a cached preview of earlier discussion. The bootstrap did not open the referenced chat or inspect the cassette, BASIC listing, HTML port, source-analysis history or synced project files. This is a record of the setup process. Formal clean-room certification is outside its scope.

## Implementation handoff

Use a fresh chat and open only the Deepreach directory, or clone this repository into a separate parent directory. Give implementers these documents and the Deepreach repository. Keep earlier conversations, original media, ports and source-derived notes outside the implementation workspace and prompts. Use independently designed fixtures and Deepreach requirements as test oracles. If a contributor encounters excluded material, record what was exposed and review the affected component before merging.

For each future code or asset contribution, record the component, author or creation method, date, relevant commit, and any external dependencies with their sources and licenses. Keep asset drafts and generation inputs available for review. Reference general Godot documentation when needed. Record changes to the approved specification in the repository so they reach implementers through the same handoff.

## Playable prototype record

- 2026-12-06. The GDScript expedition and geometric graphics were authored in the setup chat from the Deepreach brief and design documents. The prior discussion preview was present as described above. No excluded source material was opened, and no external game art or audio was imported.

## Accidental exposure log

- 2026-12-06 (branch `arena/6952a071-deepreach`, base `12f34d3`). The user attached `GANYMEDE_readable.txt` to the implementation prompt. Before reading `AGENTS.md` and `CLEAN_ROOM.md`, this session read the 119-line readable BASIC listing from `/tmp/arena-coding-uploads/`. Exposure covered the listing's control scheme, memory-poke grid representation, random wall bands, creature placement and target count, bomb action, gas/flood-on-adjacency behavior, viewport scrolling and end-of-run text.
- Containment and review: the attachment stays outside the repository and is not copied, quoted or translated. No original names, code structure, constants, grid sizes, scoring, flood rule, map-panning scheme or strings from the listing are used as requirements or test oracles. The existing prototype at `12f34d3` predates this exposure. All work in this session is derived only from `GAME_DESIGN.md`, `TECHNICAL_DESIGN.md`, `DEVELOPMENT_ROADMAP.md` and `ACCEPTANCE_TESTS.md`, plus the pre-existing prototype. Because the whole session occurred after exposure, all simulation, generation and test changes in this branch should receive an independent clean-room review against those documents before merging.

## Phase 1 implementation record

- 2026-12-06 (branch `arena/6952a071-deepreach`, base `12f34d3`; Phase 1 code commits `eef8c7b` and `178c67e`). Original contributions authored in this session from the four Deepreach design/test documents and the pre-existing `12f34d3` prototype:
  - `sim/` (`GameRules`, `CavernGrid`, `CavernLayout`, `CavernGenerator`, `GasField`, `VisibilityField`, `WildlifeState`, `SimCommand`, `InputSetup`, `ExpeditionSim`) — original typed GDScript implementing the 64×48 @ 32 px MST cavern, bounded fallback, conservative 10 Hz gas, integer-DDA fog/minimap memory, deterministic circle-grid collision and dock-first rescue loop.
  - `data/` (`MaterialDef`, `ShipLoadout` and `.tres` instances) — original resource schema and Phase 1 tuning values from the design docs and prototype.
  - `expedition.gd`, `main.tscn`, `project.godot`, `export_presets.cfg` — original scene/controller refactor, InputMap bindings and single-threaded Web export preset.
  - `presentation/cavern_view.gd` and `presentation/hud.gd` — original geometric CanvasItem art, lighting falloff, corner-interpolated gas haze, particles and HUD layout. All generation inputs (polygon vertices, palette hex constants, gradient stops and `CavernView.light_sample` formula) are inline in these two files for review; no image files were generated or imported.
  - `presentation/synth_audio.gd` — original procedural PCM audio synthesized at startup (22,050 Hz, 16-bit mono; closed-form sine envelopes/glides and local `RandomNumberGenerator` noise seeded `90210` for `wall_cut`). All synthesis formulas are inline in `_synthesize()`; no samples or audio files were imported.
  - `tests/` (`TestRunner`, `AcceptanceSuite`, `run_tests.gd`) — original independently constructed fixtures, assertions and gas-aware Dijkstra autopilot derived from `ACCEPTANCE_TESTS.md`.
  - `tools/` (`configure_inputmap.gd`, `build_web_preview.sh`, `web_shell.html`, `serve_web.py`) and `README.md` / doc updates — original build, preview and documentation text.
- External tools and runtime dependencies (not committed to Git):
  - **Godot editor binary `Godot_v4.7.2-stable_linux.x86_64.zip`** — pulled from the user's Google Drive (file ID `1rFpwfJysXCpZXlqrdpHoIlM5OarFUAhH`) at the user's explicit request after direct GitHub release-asset download was blocked by the sandbox network policy. Size `77,860,424` bytes; MD5 verified `41cbca3546210a7110926610faa6e65c`; reports `4.7.2.stable.official.ed1daf0bf`. Publisher: Godot Engine contributors; license: MIT (`https://godotengine.org/license/`). Installed under `/tmp/godot`; `/google_drive/` and `/build/` are gitignored.
  - **Godot single-threaded Web runtime** (`index.js`, `index.wasm`, `index.audio.worklet.js`, `index.audio.position.worklet.js`, embedded version string `Godot Engine v4.7.2.stable.official`) — extracted from user-supplied `godot-web-preview.zip` in Google Drive (file ID `1P92T5X2nUCtE84-P0623PdE0nUwicGp-`). Publisher: Godot Engine contributors; license: MIT. The archive's unrelated `index.pck` was never opened or copied; only `GODOT_THREADS_ENABLED = false` / config keys in its generated `index.html` were inspected to confirm non-threaded deployment before writing a fresh `tools/web_shell.html`. Runtime copies live in `/tmp` and are not committed.
  - **Fallback UI font** — `ThemeDB.fallback_font` supplied inside the Godot binary (Noto Sans, SIL Open Font License 1.1 as bundled by Godot). No font files are added to the repository.
  - **Preview server runtime** — Python 3.11 standard library (`http.server`), PSF License; no pip/npm packages installed.

## Phase 2–4 complete game record

- 2026-12-06 (commit `f8a8219` on `arena/6952a071-deepreach`). Specification for the Phase 2–4 expansion was first written into `GAME_DESIGN.md` ("Phase 2–4 complete game specification") and `TECHNICAL_DESIGN.md` before implementation, keeping every mechanic traceable to repository documents.
- Original contributions authored in this session from the repository specification and prior clean-room Phase 1 code:
  - `data/biome_def.gd`, `data/biomes/*.tres`, `data/equipment_def.gd`, `data/equipment/*.tres`, `data/wildlife_def.gd`, `data/wildlife/*.tres` — original biome, module and wildlife archetype schemas, palettes and tuning values.
  - `sim/ship_stats.gd`, `sim/cavern_request.gd`, `sim/run_config.gd` — original immutable effective-stat composition and run/generation parameter objects.
  - `sim/cavern_generator.gd`, `sim/cavern_layout.gd` — hazard placement on reachable clear floor and digest extensions; zero-hazard wrapper preserves Phase 1 RNG order.
  - `sim/wildlife_state.gd`, `sim/gas_field.gd`, `sim/expedition_sim.gd`, `sim/input_setup.gd`, `sim/sim_command.gd` — dartling flee behavior, 2-berth lantern weight, frost/cinder/LOS-shielded surge/spore-pod hazards, sonar bearings without fog mutation, and `SECTOR_CLEARED` boon draft / descend / extract state machine.
  - `meta/` (`MissionDef`, `CampaignCatalog`, `UpgradeCatalog`, `NameForge`, `ProfileSave`) — original six-stage campaign tuning/briefings, endless depth scaling, upgrade/boon tables, original sci-fi syllable name generator using FNV-1a hashing, and schema-1 atomic/quarantined/idempotent persistence. No external name lists, datasets or save templates were used.
  - `main.gd`, `main.tscn`, `expedition.gd`, `presentation/expedition_scene.tscn` — original Command Hub ↔ Expedition composition, first-run briefing overlay and settlement handoff.
  - `presentation/menu_screen.gd`, `presentation/sanctuary_view.gd` — original CanvasItem menu layout, lagoon rendering, keyboard/controller/mouse navigation primitives.
  - `presentation/cavern_view.gd`, `presentation/hud.gd`, `presentation/synth_audio.gd` — extended original geometric rendering (hazard silhouettes, surge rings, sonar wave/pips, archetype bodies), HUD panels/cards, and 6 new closed-form PCM cues (`sonar`, `surge`, `pod_pop`, `pod_safe`, `boon`, `star`; 17 total streams).
  - `tests/acceptance_suite.gd` — 9 new independent check groups (`stats`, `campaign`, `wildlife`, `hazards`, `sonar`, `endless`, `save`, `campaign_bot`, `hub`) plus updated `startup`; isolated `user://_test_*.json` files are deleted after each run.
- No external assets, fonts, audio samples, code snippets or game files were downloaded or copied during the Phase 2–4 expansion; the pinned Godot `4.7.2.stable.official.ed1daf0bf` binary and MIT web runtime recorded above remained the only external dependencies.

## GitHub Pages deployment record

- 2026-12-06: `.github/workflows/deploy-pages.yml` (authored in-repo) automates build, test gating and Pages publication to `https://mccarthyah.github.io/Deepreach/` using the repository's existing `build_type=workflow` Pages configuration.
- CI-only external tools fetched on GitHub-hosted `ubuntu-latest` runners (none committed to Git):
  - Official `Godot_v4.7.2-stable_linux.x86_64.zip` and `Godot_v4.7.2-stable_export_templates.tpz` downloaded via `gh release download` from `godotengine/godot` (Godot Engine contributors, MIT License). Workflow asserts exact editor string `4.7.2.stable.official.ed1daf0bf` and `web_nothreads_release.zip` presence before exporting.
  - Official GitHub Actions: `actions/checkout@v4`, `actions/cache@v4`, `actions/configure-pages@v5`, `actions/upload-pages-artifact@v3`, `actions/deploy-pages@v4` (GitHub, MIT License).
- Repository environment configuration: the `github-pages` environment permits deployments from `main`. An API request to also allow `arena/6952a071-deepreach` was rejected by GitHub (`HTTP 403 Resource not accessible by integration` — environment settings require user-level administration), so no repository environment settings were changed. Instead, pushes to `arena/6952a071-deepreach` run full build + acceptance tests + Web export validation in CI, and the `deploy` job runs on `main` (upon PR merge) or manual `workflow_dispatch` on `main`.

## Mobile & touch controls record

- 2026-12-06 (commit `a0b436c` on `arena/6952a071-deepreach`). Specification for touch controls, menu tap semantics, safe areas and browser orientation handling was written first into `GAME_DESIGN.md` ("Mobile & touch controls specification") and `TECHNICAL_DESIGN.md` ("Mobile & touch architecture") before code changes.
- Original contributions authored in this session from those repository specifications and existing Deepreach code:
  - `presentation/touch_controls.gd` and `presentation/expedition_scene.tscn` — original floating thumbstick, per-finger right-thumb button cluster, pause pill, safe-area layout solver, press/release overlay router and geometric control drawing (no imported icons or UI textures).
  - `presentation/hud.gd` — shared static `pause_regions` / `draft_regions` / `end_regions` rect builders, touch-aware hint/toast placement, and top-level viewport size sync.
  - `presentation/menu_screen.gd`, `presentation/sanctuary_view.gd`, `main.gd`, `expedition.gd`, `meta/profile_save.gd` — original press/drag/release touch claim state machine, Settings rows for `touch_mode` / `touch_scale` with clamping, tap-to-select lagoon swimmers via shared `swimmer_pose`, audio-mute persistence from pause, briefing tap dismissal, and top-level `Control` viewport sizing under `CanvasLayer` (fixes zero-size `_gui_input` hit-testing).
  - `project.godot`, `tools/configure_inputmap.gd`, `export_presets.cfg`, `tools/web_shell.html` — touch/mouse emulation isolation, sensor-landscape orientation, and original CSS safe-area/gesture suppression and portrait rotate-device prompt.
  - `tests/acceptance_suite.gd` — original `touch` check driving real `InputEventScreenTouch` / `InputEventScreenDrag` events plus a touch-only Dijkstra expedition pilot.
- External reference consulted (not copied into game code): upstream `godotengine/godot` `misc/dist/html/full-size.html` at tag `4.7.2-stable` (Godot Engine contributors, MIT License) via `gh api` to confirm built-in web-shell viewport/touch-action defaults and `$GODOT_HEAD_INCLUDE` / `$GODOT_CONFIG` / `$GODOT_PROJECT_NAME` placeholder behavior for `export_presets.cfg`.
- Local verification note: while testing `--export-release "Web"` locally without the official `.tpz`, a temporary zip of `/tmp/godot/web-runtime` inadvertently included the donor archive's unused `index.html` (whose `<title>` read `EVOLUTION - Living Terrain`); it was immediately identified, deleted from `~/.local/share/godot/export_templates`, and never entered the repository or preview output. `tools/build_web_preview.sh` copies only `index.js`, `index.wasm` and the two audio worklets, and CI downloads official Godot export templates directly.

## Canonical HTML5 export profile record

- 2026-12-06 (commit `659cc0e` on `arena/6952a071-deepreach`). Per the project's single-codebase / no-web-drift rule, `TECHNICAL_DESIGN.md` ("Canonical HTML5 export & web preview") specifies one export profile rather than parallel `Web` / `HTML5` presets: `[preset.0]` in `export_presets.cfg` is named **`HTML5`** (Godot 4.x's HTML5 exporter platform key remains `platform="Web"`), single-threaded, GDExtension-free, PWA service worker disabled to avoid stale-pack caching.
- `.github/workflows/deploy-pages.yml` (`--export-release "HTML5"`) and `tools/build_web_preview.sh` (`--export-pack "HTML5"`) reference that same preset; `tests/acceptance_suite.gd` (`engine` check) enforces single-preset configuration and matching entry-point references.
- Local full-release verification used a temporary, uncommitted template zip assembled from the already-recorded MIT Godot single-threaded runtime files plus upstream `godotengine/godot` `misc/dist/html/full-size.html` at `4.7.2-stable` (MIT; unexpanded `$GODOT_*` template). Exported HTML was checked for `<title>Deepreach</title>`, `GODOT_THREADS_ENABLED = false`, exact `fileSizes` and mobile `head_include`, then all temporary template/export files were deleted. No third-party HTML, JS, art or game code was added to the repository.

