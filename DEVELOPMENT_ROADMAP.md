# Deepreach development roadmap

| Milestone | Deliverable | Exit criteria | Status (2026-12-06) |
| --- | --- | --- | --- |
| Bootstrap | Standalone repository, design docs, Godot project and startup scene | Import and launch in the selected Godot 4 release | **Complete** — pinned to `4.7.2.stable.official.ed1daf0bf`; headless import, F5 startup smoke check and exported `.pck` boot pass with zero errors. |
| Phase 1A | Seeded cavern, wall collision, dock spawn and keyboard/controller flight | Generation and movement checks pass | **Complete (automated)** — 64×48 @ 32 px MST generator + bounded fallback; seeds 0–99 repeatable/reachable; 3 loadouts × 8 wall/corner collision pushes clean; physical gamepad feel pending desktop hardware check. |
| Phase 1B | Wildlife pickup, two-berth cargo, unloading, victory and retry | Complete a two-trip expedition with either input device | **Complete (automated)** — stable-ID states, dock-first resolution, single-fire win/loss, same-seed retry and fresh seed; gas-aware autopilot completes seeds 0, 7 and 42 on Kestrel and Morrow in 25–57 s. |
| Phase 1C | Gas vents, exposure, material damage and cut-throughs | Fixed-step and terrain interaction checks pass | **Complete (automated)** — conservative 10 Hz double buffer, 30/120 FPS snapshot parity, filter-threshold exposure, shale/sinter/bedrock cut timing and same-tick gas admission. |
| Phase 1D | Fog, lighting, minimap, HUD and original feedback cues | All Phase 1 checks pass on desktop | **Implemented; desktop visual/audio sign-off pending** — 14/14 headless checks (3,168 assertions) pass, including corner occlusion, light falloff and minimap intel rules; live single-threaded Web preview available. |
| Phase 2 | Ship classes, equipment and upgrades | Distinct loadouts support different rescue routes and expedition decisions | **Started** — Kestrel/Morrow/Flint resources and dock switching implemented with all dock extension checks passing; equipment and upgrade systems remain. |
| Phase 3 | Biomes, missions and sanctuary | Successful rescues persist in the sanctuary and new biomes add distinct hazards | Planned |
| Phase 4 | Campaign and endless mode | Both modes have independent progression and tested save handling | Planned |
| Mobile | Touch controls, scalable HUD and device profiling | An entire expedition is playable on representative touch devices | Planned — touch adapters should emit `SimCommand` through the existing action layer. |

Record each test run with the revision, engine release, platform and seed. Treat prototype numbers in the designs as tuning defaults.
