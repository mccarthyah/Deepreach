# Deepreach technical design

Use Godot 4 and typed GDScript. Pin the exact engine release before accepting deterministic baseline fixtures. Start with the Compatibility renderer and one expedition scene. Keep generation and simulation independent of rendering so headless tests can drive them directly.

## Cavern generation

Start with a 64 × 48 grid of 32-pixel cells. Use a local seeded random generator to place separated irregular chambers. Build a minimum spanning tree on chamber centers and carve widened corridors along its edges. Add a few seeded extra connections for alternate routes. Preserve an uncuttable perimeter. Flood-fill cells with enough clearance for the ship's collider from the dock and place four wildlife targets on reachable floor. Keep the dock and spawns separated from vents. Bound the number of generation attempts and fall back to a deterministic chamber layout if placement fails. Record the seed, generator version and engine version for reproduction.

## Expedition systems

| System | Implementation |
| --- | --- |
| Ship | CharacterBody2D with acceleration, deceleration and collision in physics ticks. Use InputMap actions for movement, rescue, cutter and pause. Cutter aims in the last movement direction. |
| Terrain | Store material and hit points per cell. On destruction, update the grid, collision, visual tile and visibility before the next gas tick. |
| Gas | Update at 10 Hz from the physics clock. Read the old concentration buffer and write the new one. Exchange 0.15 times the concentration difference across each orthogonal open edge, then apply vent injection, decay and clamping. Solid cells block flow. Sample concentration for exposure on each simulation tick. Pause freezes the clock. |
| Rescue | Assign each grazer a stable ID. Keep field, aboard and delivered states mutually exclusive. Interaction within range boards one grazer when space exists, or transfers all cargo when inside the dock. Resolve the dock first if ranges overlap. |
| Fog and lighting | Track visible and explored cells separately. Cast line of sight against solid cells from the ship. Use a soft ship light and a dock beacon. Fog controls what information is visible even when a light overlaps it. |
| Minimap | Draw explored geometry from the shared terrain grid. Reveal edits when the ship sees them. Show the ship and known dock, and keep unseen wildlife and gas hidden. |

Use separate keyboard and controller bindings under the same actions. Start with WASD and left stick for movement, E and south face button for rescue or unloading, Space and right trigger for cutting, and Escape and Start for pause. Keep gameplay actions independent of device bindings so touch controls can drive them later.

Suggested simulation boundaries are a cavern grid, generator, gas field, expedition state and scene presentation. Keep immutable material and wildlife definitions in Godot resources once multiple types need shared data.

## Playable prototype

The current build uses a 48 × 32 grid with 28-pixel cells. It links jittered chamber centers with wide corridors in a fixed traversal order and adds seeded cross-links. Geometry is connected by construction. A single expedition script owns the simulation and drawing. The larger grid, spanning-tree generator, standalone simulation components and resource definitions described above remain design targets.
