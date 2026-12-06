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
| Engine & InputMap | `engine` | Verify `4.7.2.stable.official.ed1daf0bf`, 3 ship and 4 material resources, 60 Hz physics setting, 0.2 deadzone, keyboard + controller events on all 11 actions, and zero stick drift at rest. |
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

## Recorded verification runs

| Date (UTC) | Revision | Engine | Platform | Seeds / fixtures | Result |
| --- | --- | --- | --- | --- | --- |
| 2026-12-06 | `eef8c7b` (Phase 1 implementation) | `4.7.2.stable.official.ed1daf0bf` | Linux x86_64 (e2b sandbox, headless) | 0–99 repeatability & reachability; forced/zero-budget fallback; 30/120 FPS parity on seed 42; retry on 3071/3072; autopilot on 0, 7, 42 (Kestrel & Morrow: 25–57 s) | **14 / 14 PASS** · 3,168 assertions · 21.8 s · 0 script errors (dummy audio playback cleanup warning at exit fixed in `178c67e`) |
| 2026-12-06 | `178c67e` (headless audio guard + 11-stream synthesis check) | `4.7.2.stable.official.ed1daf0bf` | Linux x86_64 (e2b sandbox, headless) | Same matrix as above; default startup seed 3071 | **14 / 14 PASS** · 3,169 assertions · 21.6 s · 0 script errors · 0 warnings · 0 leaked objects |
| 2026-12-06 | `178c67e` exported `index.pck` (110,044 bytes) | `4.7.2.stable.official.ed1daf0bf` | Linux x86_64 headless `--main-pack` boot + HTTP header/MIME check on port 8060 | Default seed 3071 | **PASS** · 0 parse/resource errors; single-threaded `4.7.2.stable.official` web runtime paired; served HTTP 200 |

*Pending manual sign-off on desktop hardware: physical gamepad stick/trigger feel and subjective lighting/audio balance.*
