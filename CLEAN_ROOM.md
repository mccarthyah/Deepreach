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

