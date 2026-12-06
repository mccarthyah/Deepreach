# Deepreach technical design

Use Godot 4 and typed GDScript. Pin the exact engine release before accepting deterministic baseline fixtures. Start with the Compatibility renderer and one expedition scene. Keep generation and simulation independent of rendering so headless tests can drive them directly.

## Toolchain and version pins

- **Engine:** Godot `4.7.2.stable.official.ed1daf0bf` (`GameRules.ENGINE_BUILD_PIN`). `Expedition` warns at startup if run on another release, and the acceptance suite fails the pin check on another release.
- **Renderer / viewport:** GL Compatibility, 960 × 540 logical viewport, `canvas_items` stretch with `keep` aspect.
- **Clocks:** 60 Hz physics and simulation tick (`GameRules.SIM_DT = 1/60`). Gas steps every 6 simulation ticks (10 Hz) using integer tick counts rather than floating-point timers.
- **Content versions:** `GENERATOR_VERSION = 2`, `SIM_VERSION = 1` in `sim/game_rules.gd`. Every `CavernLayout` records its seed, generator version and engine string; `layout_digest()` and `terrain_digest()` provide SHA-256 reproduction fingerprints.

## Cavern generation

Start with a 64 × 48 grid of 32-pixel cells. Use a local seeded random generator to place separated irregular chambers. Build a minimum spanning tree on chamber centers and carve widened corridors along its edges. Add a few seeded extra connections for alternate routes. Preserve an uncuttable perimeter. Flood-fill cells with enough clearance for the ship's collider from the dock and place four wildlife targets on reachable floor. Keep the dock and spawns separated from vents. Bound the number of generation attempts and fall back to a deterministic chamber layout if placement fails. Record the seed, generator version and engine version for reproduction.

## Expedition systems

| System | Implementation |
| --- | --- |
| Ship | `ExpeditionSim` integrates acceleration, active counter-thrust braking and passive coast drag on fixed 60 Hz ticks. `CavernGrid.move_circle` resolves sub-stepped circle-vs-cell collision against the shared terrain grid and mirrors the result onto the scene `CharacterBody2D`. Input arrives only as `SimCommand` built from InputMap actions. Cutter aims in the last movement direction. |
| Terrain | `CavernGrid` stores material ID, max durability and remaining durability per cell. Cutting opens brittle shale (0.25 s at 1.0× power) before dense sinter (0.70 s); bedrock is uncuttable. On destruction, material, collision queries and `VisibilityField` update immediately before the next gas tick. |
| Gas | `GasField` steps at 10 Hz from integer simulation ticks. It zeroes solid cells, reads only the old concentration buffer and writes the new buffer while exchanging `0.15 × (a − b)` across each orthogonal open edge once, then applies vent injection (`+0.22`), decay (`×0.997`) and `[0, 1]` clamping. With vents and decay disabled, exchange conserves total open gas. Exposure samples the ship cell after each gas step and damages hull only above the loadout's filter threshold (`35 hull/s` per unit excess). Pause freezes ticks, gas and hull. |
| Rescue | `WildlifeState` gives each grazer a stable ID (`0..3`) and mutually exclusive `FIELD`, `ABOARD`, `DELIVERED` states. `interact()` resolves Relay Dock first when ranges overlap, unloading all aboard grazers and repairing up to 15 hull each (cap 100). Away from the dock it boards the nearest grazer within 38 px if a berth is free. Delivering all four wins once; zero hull loses once and records the delivered count. |
| Fog and lighting | `VisibilityField` tracks `seen`, persistent `explored`, and `mapped_material` separately. Integer-only supercover DDA between cell centers blocks sight on intermediate solids and flanking corner solids while showing wall faces. Recomputes only when the ship changes cell or terrain opens. `CavernView.light_sample` combines ambient, radial ship light, forward lamp cone and dock beacon over seen cells; explored-but-unseen cells render as dim memory and mask light bleed. |
| Minimap | `HUD.build_minimap_snapshot` exposes only explored geometry (`mapped_material`), the known dock and ship position/heading. Unseen terrain edits stay stale on the chart until revisited; wildlife and gas are never included. |

Keyboard and controller bindings live in `project.godot` under shared actions managed by `InputSetup`: WASD/arrows and left stick/D-pad for movement, E and south face button for rescue/unload, Space and right trigger (plus RB) for cutting, Tab and LB for dock loadouts, Escape and Start for pause, R/X to retry the same seed, N/Y for a fresh seed, and M/Back to mute. Deadzone is `0.2` and `SimCommand.sanitized_move` clamps length to `1.0` so diagonal input never boosts speed. Touch controls can emit `SimCommand` later without changing simulation code.

### Approved refinement: deterministic grid collision

The early table draft called for `CharacterBody2D.move_and_slide` to own collision. Phase 1 instead resolves the circular collider (radius 9 px) directly against `CavernGrid` in 4 px substeps and mirrors position/velocity onto the `CharacterBody2D` node in `main.tscn`. This keeps `ExpeditionSim` a pure `RefCounted` with no `PhysicsServer2D` dependency, makes 30 FPS and 120 FPS render schedules produce identical fixed-tick snapshots, and keeps collision and gas occlusion on the exact same grid. Dynamic physics bodies in later phases can sit behind the same `SimCommand` boundary.

## Phase 1 implementation map

| Path | Responsibility |
| --- | --- |
| `data/material_def.gd`, `data/materials/*.tres` | Immutable terrain resources (durability, cuttable flag, world/rim/minimap palette). |
| `data/ship_loadout.gd`, `data/ships/*.tres` | Immutable Kestrel, Morrow and Flint loadouts (speed, acceleration, coast drag, hold, cutter power, gas threshold, accent). |
| `sim/game_rules.gd` | Engine/content version pins, tuning constants and resource loaders. |
| `sim/cavern_grid.gd` | Terrain buffers, cutter HP, 3×3 ship-clearance and open flood fills, raycast, circle collision, integer DDA LOS, terrain digest. |
| `sim/cavern_generator.gd`, `sim/cavern_layout.gd` | Separated wobbled-ellipse chambers, Prim MST with seeded tie-breaks, 3-wide L-corridors, 3 loop links, vent/wildlife spacing rules, 12-attempt bound and deterministic fallback. |
| `sim/gas_field.gd` | Conservative double-buffered 10 Hz diffusion, vents, decay and clamping. |
| `sim/visibility_field.gd` | `seen`, `explored` and minimap `mapped_material` snapshot. |
| `sim/wildlife_state.gd` | Stable-ID grazer lifecycle and deterministic grazing orbit. |
| `sim/sim_command.gd`, `sim/input_setup.gd` | Device-independent command struct and InputMap bindings/reader. |
| `sim/expedition_sim.gd` | Fixed-tick orchestration, `advance_frame` accumulator, flight, cutter, dock-first interaction, loadout rules, exposure, single-fire end states and invariant checker. |
| `expedition.gd`, `main.tscn` | Scene controller, camera lookahead, `CharacterBody2D` mirror and event routing. |
| `presentation/cavern_view.gd` | Viewport-culled world drawing, LOS-masked lighting, corner-smoothed gas haze, silhouettes, cutter beam and particles. |
| `presentation/hud.gd` | Hull/gas bars with filter tick, berth/safe pips, minimap, dock bearing, toasts, prompts, pause loadout comparison and results card. |
| `presentation/synth_audio.gd` | Startup-synthesized 22.05 kHz 16-bit PCM cues and looping cutter hum; explicit teardown on `_exit_tree`. |
| `tests/` | Dependency-free headless harness (`TestRunner`), acceptance suite and end-to-end gas-aware autopilot. |
| `tools/` | `configure_inputmap.gd` (regenerates default bindings; re-add explicit default-valued `[physics]` / `window/stretch/aspect` lines afterward because `ProjectSettings.save()` omits engine defaults), `build_web_preview.sh`, `web_shell.html`, `serve_web.py`. |

## Phase 2–4 architecture additions (2026-12-06)

- **Entry composition:** `main.tscn` now hosts `DeepreachGame` (`main.gd`, extends `Node`), which owns `ProfileSave`, the `MenuScreen` (`CanvasLayer` UI) and at most one active `Expedition` instance loaded from `presentation/expedition_scene.tscn`. `expedition_scene.tscn` remains directly runnable with F6 (defaults to Campaign Stage 1 / quick config when no parent game controller exists).
- **Simulation config:** `RunConfig` packages mode, `MissionDef` (optional), `BiomeDef`, seed/depth, ship ID, `EquipmentDef`, permanent upgrade levels (zeroed in Endless), accumulated Endless boon levels, hazard density, vent tuning and wildlife archetype plan. `CavernRequest` carries generation-time parameters into `CavernGenerator.generate_request`. `CavernGenerator.generate(seed, ...)` remains a zero-hazard wrapper preserving Phase 1 (generator v2) terrain/layout digests; `GENERATOR_VERSION = 3` covers hazard and archetype placement when `hazard_density > 0` or non-default archetypes are requested.
- **Effective ship stats:** `ShipStats.compute(base, equipment, upgrades, boons)` returns a fresh `RefCounted` value object. Shared `.tres` resources loaded with `CACHE_MODE_REUSE` are never mutated. Dock ship cycling rebuilds `ShipStats` while preserving current hull fraction within the new `hull_max` only on a fresh run; mid-run dock swaps with an empty hold keep current hull clamped to the new maximum.
- **Hazards:** Floor-overlay arrays (`frost_slicks`, `cinder_fissures`, `spore_pods`) live on `CavernLayout` and are placed on clearance-reachable floor away from dock/vents/wildlife using the attempt's local RNG. Spore pod intact/disarmed flags live in `ExpeditionSim`. Thermal surge timing derives from integer `tick_count` (`period = 840 ticks`, telegraph last 150 ticks, eruption last 120 ticks) so surges are render-FPS independent. Cinder contact and eruption damage integrate on simulation ticks; `line_of_sight` against solids grants surge cover.
- **Endless state machine:** `RunState` gains `SECTOR_CLEARED = 3`. Endless sector completion freezes flight/gas and exposes a 3-choice seeded boon draft (`UpgradeCatalog.roll_boons(run_seed, depth)`). Choosing a boon calls `descend_next_depth(boon_id)` which builds the next depth in place while carrying hull (+20% max-hull service) and boons; `extract_endless()` transitions to `WON` with banked rewards. Campaign completion still transitions directly to `WON`.
- **Meta & persistence:** `ProfileSave` (`meta/profile_save.gd`) is a rendering-independent `RefCounted` with explicit path injection for headless tests, schema validation/clamping, atomic temp/backup/rename writes and `.corrupted` quarantine. `CampaignCatalog`, `UpgradeCatalog` and `NameForge` are deterministic static catalogs with no global RNG use.
- **Menu input:** `MenuScreen` and in-run draft/results panels share edge-triggered action polling with analog-stick repeat (0.38 s initial, 0.12 s repeat) on top of `ui_*` and gameplay actions; `InputSetup` adds left-stick axes and WASD defaults to `ui_*` navigation when missing.

## Web preview export

`export_presets.cfg` defines a single-threaded `Web` preset matching the official Godot `4.7.2.stable.official` non-threaded web runtime (`variant/thread_support=false`). Tests, tools and Markdown docs are excluded from the pack. `tools/build_web_preview.sh` exports `index.pck`, copies the four official runtime files (`index.js`, `index.wasm`, both audio worklets) from `GODOT_WEB_RUNTIME_DIR`, and instantiates `tools/web_shell.html` with exact byte sizes. `tools/serve_web.py` binds `0.0.0.0` (default port `8060`) with COOP/COEP and no-store headers for proxied previews.
