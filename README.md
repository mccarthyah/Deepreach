# Deepreach

A clean-room, modern top-down sci-fi rescue game built in **Godot 4.7.2** with typed GDScript. Pilot a survey skiff beneath the ice and basalt of the moon **Lethra**, cut shortcuts through shale and sinter, manage spreading gas and biome hazards, and bring stranded wildlife home to your persistent **Sanctuary**.

> **Clean-room note:** Implementation is derived solely from `GAME_DESIGN.md`, `TECHNICAL_DESIGN.md`, `DEVELOPMENT_ROADMAP.md`, and `ACCEPTANCE_TESTS.md`. Provenance, dependency licenses and an accidental-exposure containment log are recorded in `CLEAN_ROOM.md`.

## What's in the game

- **Command Hub** — six keyboard/controller/mouse/touch-friendly screens: Command, Campaign, Hangar, Sanctuary, Field Guide and Settings.
- **Full touch & mobile play** — landscape phones and tablets can play the entire game touch-only: floating left thumbstick, multi-touch right-thumb CUT / contextual BOARD-UNLOAD / SONAR / SHIP cluster, top-center PAUSE pill, tap-safe Pause / Boon Draft / Results overlays, notch safe-area margins, `1.0× / 1.25× / 1.5×` touch UI scale, and a portrait "Rotate device" prompt in both web shells.
- **6-stage Campaign** across **3 biomes**:
  - **Lethra Sub-Ice** — frictionless **frost slicks** (low traction and coast drag).
  - **Emberveil Rift** — **thermal surges** every 14 s (rock walls block surge heat) and burning **cinder fissures**.
  - **Mycel Hollows** — **spore pods** that rupture into lingering gas on contact; disarm them from range with your cutter for bonus salvage.
  - Earn up to **3 stars** per stage (complete, finish at ≥50% hull, beat par time) and salvage for upgrades.
- **Three wildlife archetypes**:
  - **Glowfin grazers** (1 berth) drift calmly.
  - **Dartlings** (1 berth) flee ships approaching faster than 105 px/s or firing the cutter nearby — ease off the throttle.
  - **Lantern grazers** (2 berths) are heavy adults that need two free berths.
- **Hangar** — three ships (Kestrel, Morrow, Flint), six equipment modules (Aegis Baffle, Resonance Cutter, Overdrive Coils, Cargo Compressor, Dock Nanoforge), and four 3-level permanent upgrade tracks (Thrusters, Cutter, Scrubber, Plating) with live effective-stat previews.
- **Endless Descent** — **separate progression**: base ship stats only, escalating depths, seeded **3-card boon drafts**, and a risk/reward choice after each sector: **Descend** deeper (+20% hull service) or **Extract** to bank 100% of accrued salvage (hull loss banks only 25%).
- **Sanctuary Lagoon** — every animal you transfer at Relay Dock (even on a failed run) joins an animated bioluminescent lagoon with a deterministic name, tint, origin biome and lifetime rescue counts.
- **2.5D depth presentation (default)** — true 3D cavern played on the exact same 2D simulation plane: extruded chamfered bedrock / stepped shale / crystalline sinter with cutaway curbs in front of your skiff, beveled floor plates over an abyss bed, distinct 3D Kestrel / Morrow / Flint hulls with banking, hover bob, berth glow and thrusters, articulated wildlife, real skiff lamp + forward spotlight + dock light (no shadow maps), lifted corner-bilinear gas haze, 3D cutter/sonar/delivery VFX, and biome dressing (frost glaze, cinder fissures & surges, spore pods). Press **`V`** in a cave (or **Pause → View / FX**, or **Settings → View Mode / 3D Detail**) to switch live between **2.5D Depth** and **Classic 2D** (`Auto` detail picks Lite on mobile web, Full on desktop) without touching simulation, fog or minimap state. In 2.5D, smoothly zoom **85%–180%** with the **mouse wheel**, **`+` / `-`**, or a **two-finger pinch** (`0` resets to 100%), and press **`C`** (or **Pause → Cam**) to toggle between **Tactical** (`600 px`, `58°` at 100%) and a closer **north-up Chase** third-person framing (`275 px`, `38°` at 100%, down to `155 px` / `34°` at 180%). Both stay strictly north-up so WASD, stick and Sector Chart never rotate; an adaptive pitch-widened cutaway plus sightline ray-clearance keeps south wall caps from hiding the skiff, and preset + zoom persist in your local profile.
- **Sonar pulse** — bearings to nearby wildlife and Relay Dock without revealing unexplored map cells.
- **Safe persistent saves** — schema-1 JSON with atomic temp/backup rename, corruption quarantine, value clamping and idempotent reward settlement (`user://deepreach_profile_v1.json`; IndexedDB-backed on Web).

## Run in Godot

Pinned engine: **Godot `4.7.2.stable.official.ed1daf0bf`** (GL Compatibility renderer).

```bash
# Import once (optional from CLI; the editor imports automatically)
godot --headless --path . --import

# Play from the project root
godot --path .
# Or open project.godot in Godot 4.7.2 and press F5.
# F6 on presentation/expedition_scene.tscn runs a standalone quick expedition without saving.
```

## Controls

All controls route through Godot's `InputMap` (`InputSetup`) into a device-independent `SimCommand`.

### Menus

| Action | Keyboard / Mouse | Controller |
| --- | --- | --- |
| Navigate | Arrow keys / `WASD` / Mouse hover & click | Left stick or D-pad |
| Confirm / Select | `Enter`, `E`, `Space`, or Left click | South button (`A` / Cross) |
| Switch hub tab | `1`–`6`, `Q` / `Tab` | `LB` / `RB` |
| Back to Command Hub | `Esc` | `B` / Circle |

### Expedition

| Action | Keyboard | Controller |
| --- | --- | --- |
| Fly / aim cutter | `WASD` or Arrow keys | Left stick or D-pad |
| Board wildlife / unload at dock / confirm boon | `E` | South button (`A` / Cross) |
| Forward cutter (hold) / disarm spore pods | `Space` | Right trigger (`RT`) or `RB` |
| Sonar pulse | `Q` | Right-stick click (`R3`) |
| Cycle unlocked ship (at Relay Dock, empty hold) | `Tab` | `LB` |
| Endless: Extract & bank salvage (at boon draft) | `Tab` | `LB` |
| Endless: Pick boon card directly | `1` / `2` / `3` | `◀ ▶` + `A` |
| Pause / resume / abandon to hub | `Esc` | `Start` |
| Restart mission | `R` | `X` / Square |
| Results / Pause: Hub (or new sector in quick mode) | `N` | `Y` / Triangle |
| Mute / unmute audio | `M` | `Back` / Select |
| Toggle **2.5D Depth ↔ Classic 2D** live | `V` | Pause menu → **View** / **FX** |
| 2.5D: smooth zoom in / out (`85%–180%`) | Mouse wheel (trackpad-safe) or `+` / `=` / `-` (numpad `+` / `-`) | Pause menu → **−** / **+** |
| 2.5D: reset zoom to `100%` | `0` (or numpad `0`) | Pause menu → **−** / **+** |
| 2.5D: **Tactical ↔ Chase** north-up preset | `C` | Pause menu → **Cam** |
| Paused: move focus / activate focused button | `↑ ↓ ← →` / `WASD`, then `E` (`Esc` always resumes) | Left stick / D-pad, then `A` / Cross (default focus **Resume**) |

### Touch (landscape phones & tablets)

Hold your device in **landscape** (a rotate prompt appears in portrait on mobile browsers). In **Settings → Touch Controls**, `Auto` (default) shows touch controls immediately on mobile browsers/devices or on the first screen touch on hybrid laptops; `On` forces them visible (also lets a mouse drive the virtual stick for testing); `Off` hides them. **Touch UI Scale** adjusts control size (`1.0×`, `1.25×` default, `1.5×`). **View Mode** (`2.5D Depth` default / `Classic 2D`) and **3D Detail** (`Auto` / `Full` / `Lite`) apply live to a running expedition too. Keyboard, mouse and gamepad continue to work alongside touch.

| Action | Touch |
| --- | --- |
| Menus: select & confirm | Tap a tab, card, ship/module/upgrade row or Settings row (press + release inside the same item; swiping away cancels) |
| Sanctuary: inspect resident | Tap a filter/biome button, or tap directly near a swimmer in the lagoon |
| Fly / aim cutter | Touch & drag anywhere in the **lower-left zone** — a floating thumbstick appears under your thumb (18% deadzone, diagonal clamped to 1× speed) |
| Forward cutter / disarm pods | **Hold CUT** (bottom-right) with your right thumb while steering with your left; sliding your thumb off CUT stops cutting immediately |
| Board wildlife / unload at dock | Tap contextual **BOARD / UNLOAD** button (lights up and shows berth cost when in range; shows `FULL` / `2 BERTHS` if hold space is insufficient) |
| Sonar pulse | Tap **SONAR** (radial ring shows cooldown and remaining seconds) |
| Cycle ship at Relay Dock | Tap **SHIP** (Campaign/Quick only; active at the dock with an empty hold) |
| 2.5D: pinch zoom | Place **two fingers** on open cave / lower play area (not on CUT / BOARD / SONAR / SHIP) and spread or pinch (`85%–180%`, 6 px travel deadband); the floating stick releases cleanly so the skiff coasts, and normal left-steer + right-action two-thumb play never triggers pinch |
| Pause / resume / restart / abandon / view / FX / camera / mute | Tap **❚❚ PAUSE** (below the top mission bar), then tap **Resume**, **Restart**, **2.5D Depth / Classic 2D** (`View`), **3D FX** (`Auto/Full/Lite`), **Cam** (`Tactical/Chase`), **−** / **+** (`Zoom`), **Abandon**, or **Sound** |
| Endless boon draft | Tap a boon card once to select, tap it again (or **Descend**) to descend; tap **Extract & Bank** to bank 100% salvage |
| Results | Tap **Next Mission** / **Retry** / **Command Hub** on the results card |

## How an expedition works

1. **Launch from Relay Dock.** Your ship lamp and forward cone reveal tunnels; explored passages stay dimly remembered in the world and on the sector chart.
2. **Find wildlife.** Press `Q` for a sonar pulse showing bearings to animals within 22 cells. Approach within 38 px and press `E` — slowly for dartlings, and with 2 free berths for lantern grazers.
3. **Manage gas and hazards.** Amber haze spreads from vents at 10 Hz. The HUD gas bar marks your ship's safe filter threshold — hull drains only above it. Watch the surge strip in thermal biomes and cut spore pods from range.
4. **Cut shortcuts.** Hold `Space` to cut **brittle shale** quickly (0.25 s at 1× power) or **dense sinter** slowly (0.70 s). **Sealed bedrock** cannot be cut. New openings immediately admit gas and update visibility.
5. **Return and unload.** Press `E` inside Relay Dock to transfer all aboard animals and repair hull per animal (default +15, cap = max hull).
   - **Campaign:** deliver every animal to finish the stage, earn stars/salvage, and unlock the next stage.
   - **Endless:** securing the sector opens a boon draft — pick a boon to descend deeper, or press `Tab` / `LB` to extract and bank your salvage.

## Run acceptance tests

The headless suite covers all Phase 1–4 + mobile + 2.5D checks in `ACCEPTANCE_TESTS.md`: 100-seed repeatability/reachability, 30 vs 120 FPS fixed-tick parity, gas conservation, collision, fog/minimap/sonar intel rules, biome hazards, wildlife archetypes, effective stats, save clamping/quarantine/idempotency, Command Hub flow, real multi-touch event dispatch + overlays + menu taps + a touch-only full expedition, full-flight autopilots on both free seeds and hazard campaign stages, `view25` (54 procedural meshes winding/normal/AABB-checked against Godot conventions, fog/memory & sight-edge AO isolation, indexed gas bounds, live `V`/Pause/Settings switching and sim non-mutation), and `zoom25` (bit-exact default framing/cutaway parity, north-up/zero-roll bounds across 85–180% Tactical & Chase, exhaustive placeable-cell sightline clearance, synthetic ray-limit & broadened Chase window, fractional wheel accumulation, live wheel/`+ −`/`0`/`C` & `Camera3D` glide, Classic 2D no-op, two-finger pinch vs steer+CUT non-interference & focus-out cancel, 9-button pause focus navigation, and debounced single-write profile persistence):

```bash
godot --headless --path . --script res://tests/run_tests.gd
# Run selected checks:
godot --headless --path . --script res://tests/run_tests.gd -- --only=campaign,wildlife,hazards,endless,save,hub,touch,view25,zoom25
```

Deployed baseline (`d5d7b2a`, PR #4 2.5D world presentation on the canonical `HTML5` export profile; CI runs `48080811898` / `48081189306`, `main` deploy run `48081438190`): **25 / 25 checks passing (3,560 assertions, ~38 s locally / 81 s CI including HTML5 release export, zero warnings/leaks)** on `4.7.2.stable.official.ed1daf0bf`.

Current baseline (`660e923`, PR #5 smooth 2.5D zoom + north-up Chase on the canonical `HTML5` export profile; CI runs [`48187950953`](https://github.com/mccarthyah/Deepreach/actions/runs/48187950953) / [`48188216586`](https://github.com/mccarthyah/Deepreach/actions/runs/48188216586), `main` deploy run [`48188447025`](https://github.com/mccarthyah/Deepreach/actions/runs/48188447025)): **26 / 26 checks passing (3,682 assertions, ~39.7 s locally / 78 s CI including HTML5 release export, zero errors/warnings/leaks)** on `4.7.2.stable.official.ed1daf0bf`; canonical `HTML5` preview pack `index.pck` `388,040 B` (`index.wasm` `39,514,754 B`) booted 120 headless frames cleanly and served HTTP 200 on port 8060.

## Play online (GitHub Pages)

Live deployment: **https://mccarthyah.github.io/Deepreach/**

`.github/workflows/deploy-pages.yml` builds and publishes the game with GitHub Actions (`build_type=workflow`, no `gh-pages` branch or committed binaries needed):

1. Downloads the official pinned **Godot `4.7.2-stable`** Linux editor and export templates from `godotengine/godot` releases (cached by build hash) and fails fast if the engine hash differs from `4.7.2.stable.official.ed1daf0bf`.
2. Imports resources and runs the full **25-check headless acceptance suite** — a failing test blocks deployment.
3. Exports the project's canonical **`HTML5`** preset (`--export-release "HTML5"`: Godot 4 `platform="Web"`, `variant/thread_support=false`, which works on GitHub Pages without custom COOP/COEP headers) plus `.nojekyll`, and deploys via `actions/upload-pages-artifact` + `actions/deploy-pages`.

Pushes to `main` deploy automatically once merged; pushes to `arena/fc32786e-deepreach` run the full build + test + Web export validation gate. Maintainers can also run **Actions → Test & Deploy to GitHub Pages → Run workflow** on `main`. If Pages is ever reset in repository settings, set **Settings → Pages → Build and deployment → Source: GitHub Actions**.

## HTML5 export & local Web preview

`export_presets.cfg` defines **one** export preset — **`HTML5`** (`[preset.0]`, Godot 4's `platform="Web"` HTML5 exporter) — shared by the editor, GitHub Pages CI and local previews so export settings never drift:

- **From the Godot editor:** install the official `4.7.2.stable` export templates, open **Project → Export → HTML5**, and **Export Project…** to `build/web/index.html` (gitignored), then copy `tools/web_icons/*.png` beside it if you want the favicon served locally.
- **From the CLI (same as CI):**
  ```bash
  godot --headless --path . --export-release "HTML5" build/web/index.html
  ```
- **Profile guarantees:** single-threaded (`variant/thread_support=false`), `variant/extensions_support=false`, PWA service worker **off** (prevents stale `.pck`/`.wasm` caching), `html/canvas_resize_policy=2`, `html/focus_canvas_on_start=true`, mobile safe-area/rotate rules and favicon links (`favicon-16/32/48.png` + `apple-touch-icon.png`) via `html/head_include`, and `tests/*`, `tools/*`, `.github/*` and docs excluded from the pack. The favicon PNGs live in `tools/web_icons/` and are copied beside `index.html` by both the Pages workflow and `build_web_preview.sh` (the `engine` acceptance check pins the links and PNG dimensions). The `engine` acceptance check fails if a second preset appears or if CI/preview scripts stop referencing `"HTML5"`. There is no separate JS/HTML game port — HTML/CSS only boots Godot's canvas around the same `.pck`.

For the lightweight local/Arena preview (`tools/build_web_preview.sh`, which packs via `--export-pack "HTML5"` without needing `.tpz` zips installed), provide the editor binary and a directory containing the official 4.7.2 `index.js`, `index.wasm`, `index.audio.worklet.js`, and `index.audio.position.worklet.js`:

```bash
GODOT_BIN=/path/to/Godot_v4.7.2-stable_linux.x86_64 \
GODOT_WEB_RUNTIME_DIR=/path/to/web-runtime \
OUT_DIR=/tmp/deepreach-web \
./tools/build_web_preview.sh

PORT=8060 python3 tools/serve_web.py /tmp/deepreach-web
```

Then open `http://localhost:8060` (or the Arena live-preview URL for port `8060`) and click the viewport to focus keyboard/gamepad input — or open it on a phone/tablet in landscape to play with touch controls. Build outputs and downloaded toolchains are gitignored (`/build/`, `/google_drive/`, `.godot/`).

## Repository layout

- `sim/` — rendering-independent generation, terrain, gas, fog, wildlife, hazards, effective `ShipStats`, `RunConfig` and fixed-tick `ExpeditionSim`
- `meta/` — campaign missions, endless scaling, upgrade/boon catalogs, resident name forge and atomic `ProfileSave`
- `data/` — immutable `MaterialDef`, `ShipLoadout`, `BiomeDef`, `EquipmentDef` and `WildlifeDef` resources
- `presentation/` — 2.5D world stack (`Cavern25View`, `Cavern25Planner`, `MeshForge`, `Cavern25Math`) alongside Classic 2D renderer (`CavernView`), instrument HUD (`HUD`), touch adapter (`TouchControls`), Command Hub (`MenuScreen`), lagoon (`SanctuaryView`), procedural audio (`SynthAudio`) and `expedition_scene.tscn`
- `main.gd`, `main.tscn`, `expedition.gd` — game shell, save ownership and expedition controller
- `tests/` — headless acceptance runner and fixtures
- `tools/` — InputMap persistence, web export script/shell and preview server
- `GAME_DESIGN.md`, `TECHNICAL_DESIGN.md`, `DEVELOPMENT_ROADMAP.md`, `ACCEPTANCE_TESTS.md`, `CLEAN_ROOM.md` — specification, verification log and provenance
