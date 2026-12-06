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

### Persistence and settings

`user://deepreach_profile_v1.json` (schema 1) stores salvage, campaign stars/best times, unlocks, selected ship/module, upgrade levels, Sanctuary residents and aggregate counts, Endless records, and settings (volume 0–1, mute, screen shake, intro seen). Writes go to `.tmp`, back up any prior file to `.bak`, then rename into place; corrupt JSON is preserved as `.corrupted` and replaced with sanitized defaults. Unknown IDs and out-of-range values are clamped on load.

