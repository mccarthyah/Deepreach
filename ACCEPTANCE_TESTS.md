# Deepreach acceptance tests

Phase 1 checks are pending implementation. Run simulation checks headlessly and confirm input and presentation in a desktop build. Record the revision, exact Godot version, platform and seed for failures.

| Check | Procedure and expected result |
| --- | --- |
| Startup | Import project.godot and press F6 with main.tscn open or F5 from the project. The Deepreach startup scene renders without parse or resource errors. |
| Seed repeatability | Generate seeds 0 through 99 twice with the same generator and engine versions. Compare terrain, material, dock, vent and wildlife placement. Each pair is identical. At least two seeds produce distinct layouts. |
| Reachability | For every seed above, compute reachable floor from the dock using ship clearance. All wildlife and the spawn are reachable with a sealed boundary. Exercise the bounded fallback separately. |
| Flight | Hold and release cardinal and diagonal movement using each device. Observe smooth acceleration and deceleration, bounded speed, no diagonal boost, no drift at stick center and no wall penetration. |
| Rescue and extraction | Board two grazers and attempt a third. The third stays in the field. Interact at the dock twice. Only the first interaction scores and frees cargo. Deliver the remaining two to win. |
| Gas diffusion | Start a sealed fixture with one charged cell and disable vents and decay. After one tick only orthogonal open neighbors gain concentration. Verify conservation within floating-point tolerance and bounds. Compare fixed-tick snapshots at 30 and 120 render FPS. |
| Exposure and pause | Hold the ship in safe air and then above the exposure threshold. Hull drops only above the threshold. While paused gas and hull stay fixed. At zero hull the run ends once and reports the delivered count. |
| Terrain | Apply equal cutter time to shale, sinter and bedrock. Shale opens before sinter and bedrock holds. Verify the cleared passage admits gas on the next tick and allows the ship through when wide enough. |
| Fog and lighting | Fly past a corner then return. Walls occlude newly visible cells. Explored floor persists, undiscovered floor is concealed and the ship light makes nearby terrain readable. |
| Minimap | Explore one branch and cut a wall in view. The map marks visited geometry, updates the visible opening and tracks the ship and dock. Unseen rooms, gas and wildlife stay hidden. |
| Retry | After winning or losing, retry the same seed and start a fresh expedition. Verify terrain edits, exploration, cargo, hull and gas reset. Same-seed retry reconstructs the initial layout. |

## Dock extension checks

- At the dock with an empty hold, cycle Kestrel, Morrow, Flint and back to Kestrel. The HUD updates the ship and hold capacity.
- Leave the dock and attempt to switch. Return with cargo and try again. In both cases the active ship stays selected.
- Board three wildlife on Morrow and attempt a fourth. Deliver the three, then board the last one. Verify the expedition still completes at four delivered.
- Enter the dock with damage and unload. Hull increases by 15 per delivered grazer up to 100. Interacting again with an empty hold adds no hull.
