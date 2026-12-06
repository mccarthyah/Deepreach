# Deepreach acceptance tests

Phase 1 checks are implemented in `tests/acceptance_suite.gd` and run headlessly against the pinned Godot release:

```bash
godot --headless --path . --script res://tests/run_tests.gd
# Optional subset (comma-separated tags):
godot --headless --path . --script res://tests/run_tests.gd -- --only=seeds,reach,gas,terrain,bot
```

Exit code is `0` only when every selected check passes. Record the revision, exact Godot version, platform and seed for failures. Physical controller feel and subjective visual/audio polish still require a desktop or browser pass on real hardware.

| Check | Tag | Procedure and expected result |
| --- | --- | --- |
| Startup | `startup` | Import `project.godot` and press F6 with `main.tscn` open or F5 from the project; `test_startup_scene` also instantiates `main.tscn` headlessly, advances physics ticks, and toggles pause via InputMap. Renders and boots without parse, resource or leak errors. |
| Engine & InputMap | `engine` | Verify `4.7.2.stable.official.ed1daf0bf`, 3 ship and 4 material resources, 60 Hz physics setting, 0.2 deadzone, keyboard + controller events on all 14 actions, and zero stick drift at rest. |
| Seed repeatability | `seeds` | Generate seeds 0 through 99 twice with generator v2. Compare SHA-256 layout digests, terrain and durability buffers, dock, vents and wildlife placement. Each pair is identical; all 100 seeds produce distinct layouts. |
| Reachability | `reach` | For seeds 0–99, flood-fill from the dock using 3×3 ship clearance and separately across all open floor. All wildlife and vents are reachable, the 2-cell bedrock boundary is sealed with no open flood escaping, and spacing rules hold. Exercise zero-attempt and forced deterministic fallback separately. |
| Flight | `flight` | Verify smooth acceleration ramp, cardinal and diagonal top-speed bounds (unnormalized diagonal input clamped, no boost), brief coast on release followed by full stop, and 180 ticks pushing into walls/corners in 8 directions on all 3 loadouts with zero penetration. |
| Rescue and extraction | `rescue` | Overlapping dock/grazer range resolves dock first. Board two grazers on Kestrel and attempt a third: it stays in the field with `hold_full` feedback. Interact at the dock twice: only the first scores and frees cargo. Deliver the remaining two to win once with invariants intact. |
| Gas diffusion | `gas` | Sealed 9×9 fixture with one charged cell (0.8) and vents/decay disabled: after one tick center is 0.32, four orthogonal neighbors are 0.12, diagonals are 0, total is conserved within 1e-9, and a solid neighbor blocks flow. Run identical 12 s scripted input at 30 and 120 render FPS: 720 sim ticks, 120 gas ticks, matching ship position, hull, gas, terrain and fog snapshots. |
| Exposure and pause | `exposure` | Safe air and 0.15 gas (below Kestrel's 0.20 threshold) deal no damage; 0.70 gas removes 17.5 hull over 1.0 s. Pausing freezes hull, gas and ship. At zero hull the run ends once, stops gas stepping and reports the delivered count. |
| Terrain | `terrain` | Equal 0.30 s cutter contact at 1.0× opens shale, leaves sinter partially damaged, and leaves bedrock intact after 5 s; sinter opens with further contact. Cutting through into a sealed room updates map memory immediately and admits gas on subsequent gas ticks; a centered ship flies through the 32 px cut while uncut rows still block it. |
| Fog and lighting | `fog` | Walls occlude cells behind them while wall faces are visible; flanking corner solids block diagonal peeks. Flying around a corner reveals cells that persist as `explored` after returning while no longer `seen`; distant rooms stay concealed. `CavernView.light_sample` falls off with distance and is brighter inside the forward lamp cone. |
| Minimap | `map` | Explored geometry persists on the chart. Out-of-sight terrain edits do not update `mapped_material` until revisited; cutting a wall in view updates it immediately. `HUD.build_minimap_snapshot` contains explored cells, dock and ship only — unseen rooms, gas and wildlife stay hidden. |
| Retry | `retry` | After both a loss and a win, same-seed retry restores the initial layout/terrain digests, initial exploration mask, zero cargo/delivered/gas, full hull, active state, tick 0 and field wildlife at home cells. Fresh expedition increments the seed, produces a distinct layout and preserves the selected ship. |
| End-to-end autopilot | `bot` | Gas-aware Dijkstra pilot with collider-checked straight-line smoothing completes full expeditions on seeds 0, 7 and 42 using both Kestrel and Morrow within the tick cap, with all simulation invariants holding. |

## Dock extension checks (`dock`)

- At the dock with an empty hold, cycle Kestrel → Morrow → Flint → Kestrel. Active ship name and hold capacity update `2 → 3 → 2 → 2`.
- Leave the dock and attempt to switch; then return with cargo and try again. Both are denied with `loadout_denied` and Morrow stays selected.
- Board three wildlife on Morrow and attempt a fourth: the fourth stays in the field. Deliver the three (run stays active), board the last one and deliver to win at four.
- Enter the dock at 40 hull with three aboard: unloading restores `40 + 45 = 85` hull. Interacting again with an empty hold adds no hull. Unloading at 92 hull with one aboard caps at 100.

## Phase 2–4 checks

| Check | Tag | Procedure and expected result |
| --- | --- | --- |
| Effective ship stats | `stats` | Each equipment module and all four max-level upgrade tracks modify computed `ShipStats` as specified; hold caps at 6, gas threshold at 75%, sonar multiplier floor at 0.25×; shared cached `.tres` resources remain unmodified. |
| Campaign & biomes | `campaign` | All 6 authored stages generate deterministically without fallback, with distinct digests, expected wildlife/vent counts, reachable spawns/vents/hazards, dock spacing (≥6 cells, ≥8 for cinder), stage-specific hazard sets, and hazard-populated forced fallback. Star rules award 1/2/3/0 correctly for completion, ≥50% hull and par time. |
| Wildlife archetypes | `wildlife` | Slow approach (≈16 px/s) leaves dartlings calm; 200 px/s approach or nearby cutter fire startles them into fleeing away within a 4-cell tether. Lantern grazers require 2 free berths (blocked with 1 aboard, with explanatory prompt) and repair +15 hull per animal rather than per berth unit. |
| Biome hazards | `hazards` | Frost slicks cut launch displacement (<75% of clear floor) and coast drag; cinder fissures burn 6.0 hull/s; thermal surges telegraph before eruption, inject 3× vent gas during the 2 s window, deal 10 hull/s in open line of sight, and deal 0 behind bedrock (`surge_in_cover`). Spore pods rupture on contact into a 0.65 center / 0.3575 neighbor bloom, while 0.12 s of ranged cutter contact disarms them with zero gas and contact safety afterward. |
| Sonar | `sonar` | Pulse marks bearings to field wildlife within 22 cells (excluding beyond-range targets) plus Relay Dock, enforces the 6 s cooldown and 4 s active window, and leaves `explored` and `HUD.build_minimap_snapshot` byte-for-byte unchanged. |
| Endless loop | `endless` | Endless ignores permanent Hangar upgrades and equipment. Delivering the target enters `SECTOR_CLEARED`, freezing clock and gas, accruing `18 × depth × delivered + 40 × depth` salvage and a 3-card distinct boon draft. Descending services ≥20% hull and carries boons; descending step-by-step to depth 4 produces the exact same layout digest and stats as generating depth 4 directly from `(run_seed, boons)`. Extraction transitions to `WON` once. |
| Profile persistence | `save` | Atomic save/reload preserves salvage and upgrades; corrupt JSON is quarantined to `.corrupted` without engine errors; negative/oversized salvage, upgrades, volume and locked selections clamp safely. Campaign settlement is idempotent, unlocks stages/ships/modules across stages 1–6, pays 40% on same-star replays, shelters partial deliveries on losses, caps display residents at 60 while keeping exact deduplicated aggregate totals, and banks 100% / 25% of Endless salvage on extract / loss idempotently. |
| Campaign autopilot | `campaign_bot` | Berth-weight-aware, dartling-cautious Dijkstra pilot clears Stage 2 on Morrow (dartling + 2-berth lantern) and Stage 3 on Kestrel (thermal surges + cinder fissures) with invariants intact. |
| Command Hub flow | `hub` | `main.tscn` boots the Command Hub with isolated save path; all six screens open; locked Stage 2 refuses launch; Stage 1 hides the hub and restricts dock cycling to unlocked ships; pause + abandon returns to the hub with zero rewards; completing Stage 1 settles salvage/Sanctuary/unlocks into the HUD and Confirm launches Stage 2; teardown leaks no objects. |

## Mobile & touch checks (`touch`)

| Check | Tag | Procedure and expected result |
| --- | --- | --- |
| Touch controls, overlays, menus & touch-only rescue | `touch` | Verify `resolve_active` (`on`/`off`/`auto`), `emulate_mouse_from_touch=false`, `emulate_touch_from_mouse=false`, sensor-landscape (`orientation=4`), and `viewport-fit=cover` / `overscroll-behavior` / portrait rotate rules in both `export_presets.cfg` and `tools/web_shell.html`. `button_layout` keeps CUT/BOARD/SONAR/SHIP pairwise disjoint, below HUD and outside the stick zone across `1.0/1.25/1.5×` scales with 14 px and 48/24 px notch insets; pause pill clears surge strip & minimap. Invalid `touch_mode`/`touch_scale` sanitize on load. Live `InputEventScreenTouch`/`InputEventScreenDrag` through `SceneTree` (at 960×540): HUD tap activates Auto without steering; deadzone filters 5 px jitter; diagonal drag clamps to unit length; finger 0 steers while finger 1 holds CUT (cutter active + ship accelerates); sliding finger 1 off CUT stops cutter without dropping steering; `APPLICATION_FOCUS_OUT` cancels all pointers; SHIP/SONAR/BOARD latch once per tap; PAUSE pill pauses; transition lock blocks instant resume; press Resume + drag/release on Restart cancels; fresh Resume tap resumes; Endless boon card tap 1 selects, tap 2 descends to depth 2, Extract wins. Gas-aware pilot driving **only** `TouchControls.handle_touch`/`handle_drag`/`merge_command` clears seed 42 (37 s sim) with invariants intact. Hub: tap Campaign tab opens it, swipe off Stage 1 card does not launch, clean tap launches Stage 1, touch Pause → Abandon returns to Hub, tapping Settings Touch Controls cycles `auto→on` and Touch UI Scale wraps `1.5→1.0`, and `SanctuaryView.select_nearest` selects a swimmer near its drawn pose but not empty water. Zero errors/warnings/leaks. |

## Recorded verification runs

| Date (UTC) | Revision | Engine | Platform | Seeds / fixtures | Result |
| --- | --- | --- | --- | --- | --- |
| 2026-12-06 | `eef8c7b` (Phase 1 implementation) | `4.7.2.stable.official.ed1daf0bf` | Linux x86_64 (e2b sandbox, headless) | 0–99 repeatability & reachability; forced/zero-budget fallback; 30/120 FPS parity on seed 42; retry on 3071/3072; autopilot on 0, 7, 42 (Kestrel & Morrow: 25–57 s) | **14 / 14 PASS** · 3,168 assertions · 21.8 s · 0 script errors (dummy audio playback cleanup warning at exit fixed in `178c67e`) |
| 2026-12-06 | `178c67e` (headless audio guard + 11-stream synthesis check) | `4.7.2.stable.official.ed1daf0bf` | Linux x86_64 (e2b sandbox, headless) | Same matrix as above; default startup seed 3071 | **14 / 14 PASS** · 3,169 assertions · 21.6 s · 0 script errors · 0 warnings · 0 leaked objects |
| 2026-12-06 | `178c67e` exported `index.pck` (110,044 bytes) | `4.7.2.stable.official.ed1daf0bf` | Linux x86_64 headless `--main-pack` boot + HTTP header/MIME check on port 8060 | Default seed 3071 | **PASS** · 0 parse/resource errors; single-threaded `4.7.2.stable.official` web runtime paired; served HTTP 200 |

| 2026-12-06 | `f8a8219` (Phases 2–4 complete game) | `4.7.2.stable.official.ed1daf0bf` | Linux x86_64 (e2b sandbox, headless) | All Phase 1 seeds/fixtures + 6 campaign stages (seeds 3071, 4117, 5203, 6841, 7907, 9091) + hazard fallback + endless run seeds 4242 (depths 1–4) & 777 + campaign autopilot S2/Morrow 48s, S3/Kestrel 55s + hub/save flow | **23 / 23 PASS** · 3,397 assertions · 31.0 s · 0 script errors · 0 warnings · 0 leaked objects |
| 2026-12-06 | `f8a8219` exported `index.pck` (252,980 bytes) | `4.7.2.stable.official.ed1daf0bf` | Linux x86_64 headless `--main-pack` boot (120 frames) + HTTP header/MIME check on port 8060 | Default Command Hub boot | **PASS** · 0 parse/resource errors; single-threaded `4.7.2.stable.official` web runtime paired; served HTTP 200 |

| 2026-12-06 | `c4c90d7` · GitHub Actions run [`47710118333`](https://github.com/mccarthyah/Deepreach/actions/runs/47710118333) | `4.7.2.stable.official.ed1daf0bf` (official editor + export templates `4.7.2.stable`) | GitHub-hosted `ubuntu-latest` x86_64 (`build-and-test`) | Full 23-check matrix (identical suite to `f8a8219`) + `--export-release "Web"` + Pages artifact upload | **PASS** · 1m29s cold cache · deploy gated to `main` / `workflow_dispatch` |
| 2026-12-06 | `289991d` · GitHub Actions run [`47710387826`](https://github.com/mccarthyah/Deepreach/actions/runs/47710387826) | `4.7.2.stable.official.ed1daf0bf` | GitHub-hosted `ubuntu-latest` x86_64 (`build-and-test`) | Full 23-check matrix + `--export-release "Web"` | **PASS** · 52s warm cache |
| 2026-12-06 | Mobile controls working tree (post-`289991d`) | `4.7.2.stable.official.ed1daf0bf` | Linux x86_64 (e2b sandbox, headless, 960×540 window) | All prior fixtures + `touch`: multi-touch live events, notch layouts, focus-out, overlay locks/swipes, boon/Extract, hub taps, Settings rows, lagoon tap-select, touch-only seed 42 (37 s) | **24 / 24 PASS** · 3,452 assertions · 37.2 s · 0 script errors · 0 warnings · 0 leaked objects |
| 2026-12-06 | Mobile exported `index.pck` (278,152 bytes) | `4.7.2.stable.official.ed1daf0bf` | Linux x86_64 headless `--main-pack` boot (120 frames) + HTTP check on port 8060 | Default Command Hub boot + shell grep | **PASS** · 0 errors/warnings; `viewport-fit=cover` + portrait rotate overlay present; HTTP 200 |

*Pending manual sign-off on real hardware: physical gamepad stick/trigger feel, subjective lighting/audio balance, and on-phone/tablet thumb reach, touch latency, notch safe areas and sustained FPS/thermal behavior (no browser engine or mobile device is available inside the headless sandbox).*
