# Deepreach game design

Deepreach is a top-down sci-fi rescue game. A survey pilot descends beneath the ice of the moon Lethra to evacuate glowfin grazers from caverns filling with gas.

## Phase 1 expedition

Launch from Relay Dock, follow the ship lamp into uncharted passages, approach wildlife and use the rescue action to load it. Return to the dock and interact to transfer cargo to safety. A two-berth hold and four grazers make the player plan at least two trips. Delivering all four completes the expedition. If exposure depletes the ship's hull, the expedition ends and the results show how many grazers reached safety. Offer a retry with the same seed and a new expedition with a fresh seed.

The ship accelerates, coasts briefly and brakes as input falls away. Gas concentration drives hull damage above a safe threshold. Mark exposure on the HUD and tint gas in visible space. A forward cutter can remove brittle shale and denser sinter at different rates. Sealed bedrock defines the cavern boundary. Cutting a shortcut can expose a return route to gas.

Keep the ship, rescue targets and extraction beacon separately identifiable by silhouette. Give the minimap explored passages, the ship and the known dock. Use an original palette, silhouettes, sound cues and wildlife behavior. Confirm pickup, full cargo, and safe delivery with distinct HUD feedback.

## Later development

Expand expeditions with ship classes, equipment, upgrades, biomes and mission variants. The sanctuary gives delivered wildlife a persistent home. A campaign links authored objectives across generated sectors. Endless mode uses a separate progression and escalating conditions. Desktop keyboard and controller come first. Touch controls and mobile builds follow.

## Dock loadouts

Kestrel is the fastest ship and has two berths. Morrow trades speed for a third berth. Flint keeps two berths and carries a stronger cutter and gas filter. Change ships at Relay Dock with an empty hold. Each delivered grazer restores up to 15 hull points during unloading.

## Phase 2–4 complete game specification (2026-12-06)

Deepreach's full loop links a Command Hub, six-mission campaign, persistent Sanctuary, Hangar progression and a separately balanced Endless Descent mode. All menus work with keyboard and controller.

### Command Hub and flow

Launching `main.tscn` opens the Command Hub over an animated sub-ice lagoon. Tabs/screens: Campaign, Endless Descent, Hangar, Sanctuary, How to Play and Settings. Campaign and Endless launch the expedition scene; completing, extracting, failing or abandoning returns through a results/boon panel to the Hub with progress saved immediately. Pause during an expedition offers Resume, Restart and Abandon to Hub (abandoned runs grant no rewards).

### Wildlife archetypes

| Archetype | Berth cost | Behavior | Readability |
| --- | --- | --- | --- |
| Glowfin grazer | 1 | Calm deterministic grazing orbit near home. | Rose-pink body and fins. |
| Dartling | 1 | Skittish: when the ship approaches within 130 px faster than 105 px/s or fires the cutter nearby, darts away up to 115 px/s within 4 cells of home, sliding along walls. Approach slowly or cut off its lane. | Sky-blue slender body, rapid tail beat. |
| Lantern grazer | 2 | Slow, heavy drift near home; requires two free berths to board. | Larger amber-gold body with lantern lure. |

### Biomes and hazards

| Biome | Palette / rock | Gas tuning | Hazards (placed on reachable clear floor away from dock, vents and spawns) |
| --- | --- | --- | --- |
| Lethra Sub-Ice | Teal tunnels, violet shale/sinter | Baseline decay `0.997` | **Frost slicks:** pale ice sheets cut acceleration to 55% and passive drag to 18% while occupied. |
| Emberveil Rift | Basalt indigo, ember rims, more sinter | Vent rate `×1.15` | **Cinder fissures:** glowing floor cracks deal 6 hull/s while occupied. **Thermal surges:** every 14 s vents telegraph for 2.5 s, then erupt for 2 s at `3×` injection; within 96 px of an erupting vent deals 10 hull/s unless a solid cell blocks line of sight. |
| Mycel Hollows | Deep teal-indigo, bioluminescent violet/mint, more shale | Slower decay `0.9985` | **Spore pods:** contact within 12 px ruptures a `+0.65` gas bloom into open cells within 1 cell. Holding the cutter on a pod for 0.12 s from range disarms it harmlessly and counts toward bonus salvage. |

Hazards never overwrite the dock, vents or wildlife home cells and stay at least 6 cells from the dock (8 for cinder fissures) and 2 cells from wildlife.

### Sonar pulse

`Q` / right-stick click emits a sonar pulse (6 s cooldown, 4 s active). While active, bearing pips around the ship point toward field wildlife within 22 cells and Relay Dock. Sonar never marks unexplored terrain or reveals gas concentrations.

### Hangar: equipment and upgrades

Ships unlock through campaign milestones (Kestrel from start; Morrow after Stage 2; Flint after Stage 4). One equipment module may be fitted in the Hangar (all but Standard unlock through campaign milestones):

| Module | Unlock | Effect |
| --- | --- | --- |
| Standard Issue | Start | No modifiers. |
| Aegis Baffle | Stage 2 | `+8%` gas threshold, `−8%` speed. |
| Resonance Cutter | Stage 3 | `+35%` cutter power, `−10%` speed. |
| Overdrive Coils | Stage 4 | `+14%` speed, `+15%` acceleration, `−10` max hull. |
| Cargo Compressor | Stage 5 | `+1` hold capacity, `−10%` speed, `−12%` acceleration. |
| Dock Nanoforge | Stage 6 | `+10` dock repair per grazer, `+0.8` hull/s regeneration when local gas is at or below the filter threshold. |

Four permanent upgrade tracks apply in Campaign (each 3 levels; costs 60 / 120 / 220 salvage): Thrusters (`+5%` speed and acceleration/level), Cutter Array (`+12%` cutter/level), Gas Scrubber (`+3%` threshold/level), Hull Plating (`+10` max hull/level). Effective stats are computed into an immutable-per-run `ShipStats` rather than mutating shared `.tres` resources.

### Campaign

Six authored `MissionDef` entries use fixed seeds through the procedural generator with authored objectives and tuning. Stars per stage (max 3): 1 for completion, +1 if finishing hull is at least 50% of max, +1 if finishing at or under par time. First clear grants full salvage and milestone unlocks; replays grant 40% base salvage plus 15 per newly earned star and 5 per disarmed spore pod. Partial deliveries on a failed run still enter the Sanctuary and grant 10 salvage each.

| Stage | Title | Biome | Seed | Wildlife (calm / dartling / lantern) | Vents | Par | Reward & unlock |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | First Light Below | Lethra | 3071 | 4 / 0 / 0 | 3 | 75 s | 80 salvage |
| 2 | Fractured Gallery | Lethra | 4117 | 3 / 1 / 1 (5) | 3 | 95 s | 110 salvage · Morrow + Aegis Baffle |
| 3 | Emberveil Crossing | Emberveil | 5203 | 3 / 2 / 0 (5) | 4 | 105 s | 140 salvage · Resonance Cutter |
| 4 | Furnace Mercy | Emberveil | 6841 | 2 / 2 / 2 (6) | 5 | 130 s | 180 salvage · Flint + Overdrive Coils |
| 5 | The Spore Hollows | Mycel | 7907 | 3 / 2 / 1 (6) | 4 | 135 s | 220 salvage · Cargo Compressor |
| 6 | Heart of the Deep | Mycel | 9091 | 2 / 3 / 2 (7) | 6 | 165 s | 300 salvage · Dock Nanoforge (thermal surges active) |

### Sanctuary

Every delivered animal is recorded in `ProfileSave` with a deterministic name, archetype, origin biome, tint variant and source stage/depth. Aggregate biome/archetype counts are unbounded; up to 60 named representative residents are retained for lagoon rendering (up to 36 drawn swimmers). The Sanctuary screen filters by All / Lethra / Emberveil / Mycel and shows resident details and lifetime rescue totals.

### Endless Descent

Endless uses **separate progression**: permanent Hangar upgrades and equipment are not applied; the pilot picks any unlocked ship at base stats. Each depth generates from `hash(run_seed, depth)` with escalating wildlife count (`4 + floor((depth−1)/2)`, cap 8), vents (`3 + floor(depth/2)`, cap 7), vent rate and hazard density; biomes rotate Lethra → Emberveil → Mycel.

Delivering the sector's target opens a **Boon Draft**: choose 1 of 3 seeded run-only boons (from thrusters, cutter, scrubber, plating, expanded hold, nanorepair, sonar capacitor, dock surplus) to **Descend** with +20% max-hull service, or **Extract** to bank full salvage and end safely. Salvage accrues per delivered animal (`18 × depth`) plus depth-clear bonus (`40 × depth`); death banks only 25% of accrued salvage. Score = `1000 × cleared_depths + 150 × delivered + round(hull)` on extract, or `500 × cleared_depths + 100 × delivered` on loss. Best depth, best score, runs and extracted totals persist separately from Campaign.

### Mobile & touch controls specification (2026-12-06)

An entire expedition — including Command Hub, flight, rescue, cutting, sonar, loadout swaps, pause, Endless boon drafts and results screens — must be playable with touch alone in landscape orientation.

- **Touch mode setting:** `Auto` (default), `On`, `Off`. `Auto` shows in-game touch controls on mobile platforms (`android`, `ios`, `web_android`, `web_ios`) immediately, and on hybrid desktop/web devices activates on the first real screen-touch/drag during an expedition. Physical keyboard/gamepad input continues to work simultaneously; touch vectors and actions merge into `SimCommand`.
- **Flight — floating left thumbstick:** First touch in the lower-left flight zone (`x < 45%` width, `y ≥ max(top_inset + 152 px, 34% height)`, inside safe area, below the HUD status/surge panels) anchors a floating stick base at the touch point (clamped away from edges). Drag vector divided by radius (`56 px × UI scale`) sets thrust; deadzone `0.18`, clamped magnitude `≤ 1.0` so diagonal touch never boosts speed. Releasing, cancelling, or losing app focus zeroes thrust; other fingers are unaffected. A faint resting ring hints at the zone when idle; the bottom-left keyboard hint row is hidden while touch controls are active.
- **Right thumb action cluster** (bottom-right inside safe area, multi-touch tracked by finger ID; layout verified non-overlapping at all UI scales and up to 48 px notch insets):
  - **CUT** — largest hold button; active while the owning finger stays inside (+6 px tolerance; sliding further off releases cutter immediately).
  - **BOARD / UNLOAD** — contextual edge action (`E` equivalent). Highlights when a boardable animal or loaded dock is in range; label shows `BOARD` (with berth cost), `UNLOAD`, `FULL` / `2 BERTHS`, `DOCK`, or `RESCUE`.
  - **SONAR** — edge action (`Q` equivalent) with radial cooldown sweep, remaining seconds, and pulse highlight.
  - **SHIP** — edge action (`Tab` equivalent) shown in Campaign/Quick only; brightens at Relay Dock with an empty hold.
  - **❚❚ PAUSE** — compact pill at top-center directly below the mission bar (`Rect2(452, 124, 96, 26)` at 960×540, clear of surge strip and minimap); always tappable even before Auto mode detects touch.
- **Overlay tap targets** (touch and mouse): Pause card exposes tappable **Resume**, **Restart**, **Abandon to Hub** (or New Sector standalone) and **Sound** buttons; Endless boon draft cards select on first tap and confirm descent on second tap (or via **Descend** button), with a dedicated **Extract & Bank** button; results card buttons trigger Next Mission / Retry / New Endless / Command Hub identically to keyboard/controller. All overlay actions require press-down and release inside the same button, and honor a short post-transition input lock so the finger that opened an overlay cannot instantly trigger a button.
- **Touch UI scale:** `1.0×`, `1.25×` (default), `1.5×` multiplies joystick radius and button sizes, automatically shrunk further if a very small viewport's usable safe area is under `430×300` logical px.
- **Menus:** Hub tabs, cards, Hangar previews/fit buttons, Sanctuary filters/residents and Settings rows (including Touch Controls mode and Touch UI Scale) activate on touch release inside the same hotspot that received the touch press, cancelling if dragged >24 px or outside the rect (prevents accidental launches/purchases from stray swipes). Tapping near a swimmer in the Sanctuary lagoon selects that resident. `emulate_mouse_from_touch` and `emulate_touch_from_mouse` are disabled project-wide so taps never double-fire.
- **Orientation & browser gestures:** Sensor-landscape (`window/handheld/orientation=4`, allowing either landscape side around charging cables/notches) requested on handheld builds; web shells (`export_presets.cfg` `html/head_include` and `tools/web_shell.html`) set `viewport-fit=cover`, `overscroll-behavior: none`, disable text selection / long-press callout, and show a "Rotate to landscape" overlay on coarse-pointer portrait screens.

### 2.5D world presentation specification (2026-12-06)

Deepreach's default expedition view becomes a **true 3D world played on a 2D plane ("2.5D")**, while all simulation rules, collision, sight radii, gas diffusion, wildlife behavior, scoring, controls and minimap semantics stay identical. One Godot project serves editor/desktop and the canonical `HTML5` export; there is no separate web renderer.

- **Camera & orientation:** North-up perspective `Camera3D` pitched **58° below horizontal** (no yaw rotation, zero roll) so screen-up is still grid-north, screen-right is grid-east, and WASD/controller/touch directions match both Classic 2D and the minimap. Nominal focus distance **600 px** at vertical `FOV 48°` targets `y = 4 px` with a slight northward framing bias (`-34 px` Z) plus the existing heading/velocity lookahead, keeping the skiff just below center with comparable playfield scale to 2D. Speed adds at most **+2.5° FOV**; screen shake obeys the Screen Shake setting.
- **Plane & elevation mapping:** Sim `(x, y)` maps to world `(x, height, y)`. Floor sits near `y = 0` with purely visual micro-relief (`±0.6 px`); the skiff hovers around `y = 7.5 px`, wildlife around `y = 6–10 px` by archetype, and gas haze layers span `y ≈ 2–18 px`. Elevation never changes collision, range checks, LOS or damage.
- **Extruded cavern terrain:**
  - **Sealed bedrock:** tallest blocks (`26 px` nominal cap) with chamfered caps and darker horizontal strata — reads as uncuttable cavern boundary.
  - **Brittle shale:** medium stepped slate blocks (`20 px`) with layered ledges; cutter damage darkens/fractures the block and adds warm crack glow driven by `1 - durability_ratio` before it breaks into open floor.
  - **Dense sinter:** faceted crystalline blocks (`23 px`) with specular bevels and small crystal prisms on exposed faces; damage fractures/dims the crystal cap.
  - **Open floor:** beveled low plates with corner ambient occlusion from neighboring solids over a darker **abyss bed** (`y = -7 px`) so tunnel floors feel carved into a deep ice/rock body. Cut cells immediately become floor in visible space and expose lit cut faces on neighboring blocks.
- **Foreground cutaway (readability rule):** Tall foreground blocks between the camera and the skiff — cells south of the skiff (`cell_center.y > ship.y + 4`) within `|dx| ≤ 84 px` and `dy ≤ 132 px` — smoothly lower their rendered cap height toward a **6 px lit curb** (weight ramps smoothly to 1 at the core, never raises any block, never drops below 6 px, and never affects cells north of or beside the ship outside the window). Collision and minimap remain unchanged; the curb preserves exact wall footprint readability while ensuring foreground rock cannot hide the skiff or an adjacent rescue target.
- **Lighting & shadows:** Soft biome-tinted ambient + directional key light, a skiff **omni lamp** (`~230 px`) and **forward spotlight** (`~340 px`) matching Classic 2D's radial/cone falloff, and a **dock light** enabled only while Relay Dock is currently seen. No real-time shadow maps are used (keeps single-threaded WebGL2 / mobile fast); depth reads through beveled normals, specular highlights, baked corner AO, emissive accents with soft halo sprites, and floor **contact/blob shadows** under the skiff, wildlife and spore pods.
- **Biome depth dressing:**
  - **Lethra Sub-Ice:** glassy **frost-slick glaze** plates with pale-cyan specular glints, icy cap highlights and small ice shards on exposed rock edges (Full detail).
  - **Emberveil Rift:** warm basalt tint, raised emissive **cinder-fissure** crack ribbons with heat motes, vent nozzles with rising embers, surge **telegraph** contracting ring/column charge and **eruption** ground shockwave + heat plume on seen vents (damage/LOS rules remain simulation-owned).
  - **Mycel Hollows:** violet-teal bioluminescent tint, fungal shelf caps on exposed rock (Full detail, kept low enough never to block lanes) and stalked translucent **spore pods** with pulsing cores, target halo while disarming, and 3D spore burst on rupture.
- **3D actors:**
  - **Skiffs:** distinct silhouettes per loadout — **Kestrel** sleek arrow scout with twin nacelles, **Morrow** wide twin-pontoon ferry with three visible berth cradles, **Flint** armored breacher wedge with reinforced cutter prow. Visual-only banking into lateral motion, pitch under thrust/braking, hover bob, speed/thrust-scaled exhaust plumes, occupied berths glowing in each aboard animal's color, exposure/hazard warning halo and surge-in-cover arc.
  - **Wildlife:** **Glowfin** rounded body with flapping dorsal/ventral fins and forked tail; **Dartling** slim dart with fast-beating swept fins and startle marker while fleeing; **Lantern grazer** heavy bell/ray body with wide pectoral fins and a swaying emissive lure bulb. Nearby targets show the same boardability/2-berth ring & berth pips as Classic 2D, and only currently seen field wildlife render.
- **Interactables & VFX:** Raised octagonal **Relay Dock** pad with four pylons, rotating horizontal + vertical holographic rings, delivered-count pips colored by sheltered resident, and soft beacon halo when seen. **Cutter** renders a tapered 3D beam (amber for rock, red core on uncuttable bedrock, mint for pod disarm) with impact flare, sparks and progress ring. **Sonar** emits an expanding ground wave plus a brief vertical skiff pulse and hovering bearing chevrons around the skiff for out-of-sight pings — zero map/fog revelation, identical to `sonar_pings()`. Pickup, delivery, victory, defeat and pod events spawn pooled 3D sparks and expanding ground rings.
- **Gas in 3D:** Visible gas renders as a lifted floor-hugging 3D haze sheet over open seen cells using the same corner-bilinear blend as Classic 2D (denser gas rises from `y ≈ 2.2` toward `~8 px`, giving visible depth over floor plates). Opacity scales with concentration, pulse and local lamp level; gas is never drawn in unseen or solid cells, and hull damage still depends only on `ExpeditionSim`. Full detail additionally raises the spark/burst pool for ruptures and vent motes; Lite keeps the same gas readability with a leaner FX budget.
- **Fog of war & memory parity:** Each cell renders in exactly one of three states: **Unseen & unexplored → void** (only abyss bed); **currently seen → live** `grid.material` / durability / hazards / gas; **explored but not currently seen → memory** geometry built strictly from `visibility.mapped_material`, dimmed with `biome.memory_tint`, with no live gas, wildlife, pods or out-of-sight terrain edits. Minimap rules are unchanged.
- **View & detail settings (live-switchable):**
  - **View Mode:** `2.5D` (**default**, including existing saves without the key) or `Classic 2D` (preserves the original `CavernView` renderer). Switch via **Settings → View Mode**, **`V`** during an expedition, or **Pause → View**. Switching never resets or mutates simulation state, clock, seed, cargo or minimap memory.
  - **3D Detail:** `Auto` (**default**: `Full` on desktop/web, `Lite` on `mobile`/`android`/`ios`/`web_android`/`web_ios`), `Full`, `Lite`. `Lite` omits decorative rock-edge props, two of the four vent ember motes and animated abyss caustics and lowers the visual particle cap (`Full ≤ 260`, `Lite ≤ 110`) while keeping all gameplay-critical silhouettes, cutaway, hazards, gas haze and lights. Switch via **Settings → 3D Detail** or **Pause → FX**.
  - Inactive renderer (`World25` or `WorldView`) is hidden and un-processed so only one world view runs per frame. Command Hub UI remains crisp 2D `CanvasLayer`; the Sanctuary lagoon gains consistent depth cues: back-to-front depth sorting, depth-scaled soft under-shadows, distance haze on deeper swimmers, upper-rim/underbody shading, drifting caustic lines, ridge highlights and angled light shafts (resident poses and tap selection remain unchanged).

### 2.5D zoom & close chase camera specification (2026-12-08)

Players can smoothly zoom the 2.5D camera in for ship/wildlife detail and optionally switch to a lower, closer **Chase** preset. Both remain strictly **north-up** (zero yaw rotation, zero roll) so WASD, gamepad stick, touch thumbstick and the Sector Chart always agree on direction; simulation rules, collision (`r = 9`), sight (`8.25` cells DDA), rescue (`38 px`), cutter (`62 px`), sonar, hazards and minimap intel are untouched, and Classic 2D behavior is unchanged.

- **Framing presets:**
  - **Tactical (default):** identical to the PR #4 baseline at 100% zoom — distance `600 px`, pitch `58°`, target `y = 4`, north framing bias `-34 px`, vertical FOV `48°` (+ up to `2.5°` at full speed). Continuous zoom `0.85×–1.80×` scales distance by `600 / zoom` (clamped `[320, 720]`) while gently easing pitch from `60°` (zoomed out) through `58°` (1.00×) down to `50°` (1.80×, ~333 px) and easing north bias toward `-24 px`.
  - **Chase (opt-in close 3rd-person):** lower, closer north-up chase framing — base distance `275 / zoom` (clamped `[155, 340]`), pitch `42°` (zoomed out) → `38°` (1.00×) → `34°` (1.80×), north bias `-18°` → `-8 px` so the skiff stays comfortably above bottom-center prompts/toasts. Still north-up: heading rotates the skiff, lamp cone and cutter, never the world axes.
  - Preset switches and discrete zoom steps glide via exponential damping (~10/s) rather than snapping; launch, retry, depth descend and renderer switches snap cleanly to the saved framing. Minimum camera elevation stays well above every 26 px wall cap, so the lens never enters rock.
- **Adaptive foreground cutaway:** The south-of-skiff cutaway window widens and deepens as pitch lowers (scaled by `tan(58°) / tan(pitch)`, capped at 2.1×: default `(84, 132) px` exactly preserved at 58°, up to ~`(120, 260) px` in Chase). At close Chase distances (`155–275 px`, `34–38°`) that broader window also keeps near-lens south caps from looming across the lower frame (e.g. `+140 px` south lowers to curb in Chase vs. full `26 px` under the PR #4 window). In addition, a pure geometric **ray-clearance** pass caps any feathered foreground block that would cross the sightline from the camera to the skiff body (`y = 8.5`) or near-hull apron (`y = 2.0`, `+10 px` south) with a `3 px` margin, blended smoothly laterally (`24→42 px`), near (body `8→18 px`, apron `4→16 px`) and far (`t = 0.78→0.92` toward the lens), and never below a `3.5 px` curb (nor above the block's base height). At the default Tactical 100% frame this produces bit-identical PR #4 heights (`0.0` max delta); across both presets every physically placeable south wall cell clears both sightlines. Collision, fog and minimap footprints never change.
- **Inputs (2.5D, active expedition or paused):**
  - **Mouse wheel up / down:** zoom in / out by `5%` per notch while unpaused (ignored on boon draft / results overlays).
  - **Keyboard:** `=` / `+` (and numpad `+`) zoom in, `-` (and numpad `-`) zoom out in exact `5%` integer steps (`17/20 … 36/20`), key-repeat allowed; **`C`** toggles **Tactical ↔ Chase** (no echo); **`0`** (or numpad `0`) returns zoom to **100%** on the current preset (no echo). **`V`** still toggles 2.5D ↔ Classic 2D.
  - **Touch pinch:** two simultaneous non-button gameplay touches start a pinch (`≥ 24 px` initial span, `6 px` travel deadband), cleanly release any floating thumbstick so the skiff coasts, scale zoom continuously (clamped `0.85×–1.80×`, `1%` precision), draw a small two-point pinch readout at the gesture midpoint, and end when either finger lifts (remaining finger must re-press to steer, preventing stick jumps). Normal two-thumb play (**left steer + right CUT / BOARD / SONAR / SHIP**) never enters pinch because action-button pointers are excluded. Focus loss, pause and overlays cancel pinch safely. Pause buttons provide tap access to **Cam**, **Zoom −** and **Zoom +**.
  - **Gamepad & Pause navigation:** the Pause card gains directional focus (`↑↓←→` / D-pad / left stick) with default focus on **Resume** (`index 0`), so `E` / South button still resumes immediately by default while every pause action — Resume, Restart, Abandon, Sound, View, FX, Cam, Zoom −, Zoom + — is reachable without a mouse or keyboard.
- **HUD & discoverability:**
  - A compact camera readout sits directly under the Relay Dock bearing card (`Rect2(w-224, 238, 208, 20)`): hidden at default Tactical 100% after a brief change hint, persistently dimmed whenever zoom ≠ 100% or Chase is active (e.g. `CHASE · 125% · 0 reset`), and brightened for ~1.4 s after any change without spamming gameplay toasts.
  - Pause card grows from `500×356` to `500×392`, preserving action order `[0..5]` (`resume`, `retry`, `abandon`, `toggle_mute`, `toggle_view`, `cycle_detail`) and appending `[6] cycle_camera` (`C`), `[7] zoom_out` (`−`), `[8] zoom_in` (`+`). Camera buttons show `2.5D only` and are inert in Classic 2D. Field Guide documents wheel / `+ −` / `0` / `C` and two-finger pinch.
- **Persistence:** `settings.camera_25d` (`"tactical"` default | `"chase"`) and `settings.zoom_25d` (`1.0` default, clamped `0.85–1.80`, `0.01` snap, non-finite guarded) persist in schema-1 `ProfileSave`. Continuous wheel/key-repeat and pinch updates apply live immediately but debounce disk writes (~0.55 s after the last change, flushed promptly on preset toggle, pause/resume/abandon, retry/launch and hub return) so IndexedDB/temp-rename saves never churn per frame or per wheel notch.

### Persistence and settings

`user://deepreach_profile_v1.json` (schema 1) stores salvage, campaign stars/best times, unlocks, selected ship/module, upgrade levels, Sanctuary residents and aggregate counts, Endless records, and settings (volume 0–1, mute, screen shake, view mode `2.5d`/`classic`, 3D detail `auto`/`full`/`lite`, 2.5D camera preset `tactical`/`chase` & zoom `0.85–1.80`, touch mode auto/on/off, touch UI scale 1.0/1.25/1.5, intro seen). Writes go to `.tmp`, back up any prior file to `.bak`, then rename into place; corrupt JSON is preserved as `.corrupted` and replaced with sanitized defaults. Unknown IDs and out-of-range values are clamped on load; missing view/camera keys default to `2.5d`, `auto`, `tactical` and `1.0`.

