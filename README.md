# Deepreach

A clean-room, modern top-down sci-fi rescue game built in **Godot 4.7.2** with typed GDScript. Pilot a survey skiff beneath the ice of the moon **Lethra**, cut shortcuts through shale and sinter, manage spreading gas, and ferry four **glowfin grazers** back to **Relay Dock** before your hull gives out.

> **Clean-room note:** Implementation is derived solely from `GAME_DESIGN.md`, `TECHNICAL_DESIGN.md`, `DEVELOPMENT_ROADMAP.md`, and `ACCEPTANCE_TESTS.md`. Provenance, dependency licenses and an accidental-exposure containment log are recorded in `CLEAN_ROOM.md`.

## Run in Godot

Pinned engine: **Godot `4.7.2.stable.official.ed1daf0bf`** (GL Compatibility renderer).

```bash
# Import once (optional from CLI; the editor imports automatically)
godot --headless --path . --import

# Play from the project root
godot --path .
# Or open project.godot in Godot 4.7.2 and press F5.
```

## Controls

All controls route through Godot's `InputMap` (`InputSetup`) into a device-independent `SimCommand`.

| Action | Keyboard | Controller |
| --- | --- | --- |
| Fly / aim cutter | `WASD` or Arrow keys | Left stick or D-pad |
| Board glowfin / unload at dock | `E` | South button (`A` / Cross) |
| Forward cutter (hold) | `Space` | Right trigger (`RT`) or `RB` |
| Cycle ship (at Relay Dock, empty hold) | `Tab` | `LB` |
| Pause / loadout comparison | `Esc` | `Start` |
| Retry same seed | `R` | `X` / Square |
| New expedition (fresh seed) | `N` | `Y` / Triangle |
| Mute / unmute audio | `M` | `Back` / Select |

## How an expedition works

1. **Launch from Relay Dock.** Your ship lamp and forward cone reveal tunnels; explored passages stay dimly remembered in the world and on the sector chart.
2. **Find and board glowfin grazers.** Approach within rescue range and press `E`. Filled berths glow pink on your hull and in the HUD.
3. **Manage gas.** Amber haze spreads from fissure vents at 10 Hz. The HUD gas bar marks your ship's safe filter threshold — hull drains only above it.
4. **Cut shortcuts.** Hold `Space` to cut **brittle shale** quickly (0.25 s at 1× power) or **dense sinter** slowly (0.70 s). **Sealed bedrock** cannot be cut. New openings immediately admit gas and update visibility.
5. **Return and unload.** Press `E` inside Relay Dock to transfer all aboard grazers and repair up to **15 hull per grazer** (cap 100). Deliver all four to win. `R` retries the exact same layout; `N` generates a fresh sector.

### Dock loadouts

| Ship | Hold | Top speed | Cutter | Safe gas threshold | Role |
| --- | --- | --- | --- | --- | --- |
| **Kestrel** | 2 | 265 px/s | 1.00× | 20% | Fast, balanced two-trip scout |
| **Morrow** | 3 | 190 px/s | 0.80× | 20% | Slower ferry; carries three per trip |
| **Flint** | 2 | 215 px/s | 1.65× | 31% | Breacher rig for dense rock and heavier gas |

## Run acceptance tests

The headless suite covers every Phase 1 and dock-extension check in `ACCEPTANCE_TESTS.md`, including 100-seed repeatability/reachability, 30 vs 120 FPS fixed-tick parity, gas conservation, collision, fog/minimap intel rules, and full end-to-end autopilot rescues:

```bash
godot --headless --path . --script res://tests/run_tests.gd
# Run selected checks:
godot --headless --path . --script res://tests/run_tests.gd -- --only=seeds,reach,gas,bot
```

Current baseline (`178c67e`): **14 / 14 checks passing (3,169 assertions, ~22 s, zero warnings/leaks)** on `4.7.2.stable.official.ed1daf0bf`.

## Build and serve the Web preview

`export_presets.cfg` targets the official **single-threaded Godot 4.7.2** web runtime. Provide the editor binary and a directory containing the official 4.7.2 `index.js`, `index.wasm`, `index.audio.worklet.js`, and `index.audio.position.worklet.js`:

```bash
GODOT_BIN=/path/to/Godot_v4.7.2-stable_linux.x86_64 \
GODOT_WEB_RUNTIME_DIR=/path/to/web-runtime \
OUT_DIR=/tmp/deepreach-web \
./tools/build_web_preview.sh

PORT=8060 python3 tools/serve_web.py /tmp/deepreach-web
```

Then open `http://localhost:8060` (or the Arena live-preview URL for port `8060`) and click the canvas to focus keyboard/gamepad input. Build outputs and downloaded toolchains are gitignored (`/build/`, `/google_drive/`, `.godot/`).

## Repository layout

- `sim/` — rendering-independent generation, terrain, gas, fog, wildlife, input commands and fixed-tick `ExpeditionSim`
- `data/` — immutable `MaterialDef` and `ShipLoadout` Godot resources
- `presentation/` — world renderer (`CavernView`), instrument HUD (`HUD`) and procedural audio (`SynthAudio`)
- `expedition.gd`, `main.tscn` — scene controller, camera and `CharacterBody2D` mirror
- `tests/` — headless acceptance runner and fixtures
- `tools/` — InputMap persistence, web export script/shell and preview server
- `GAME_DESIGN.md`, `TECHNICAL_DESIGN.md`, `DEVELOPMENT_ROADMAP.md`, `ACCEPTANCE_TESTS.md`, `CLEAN_ROOM.md` — approved specification, verification log and provenance
