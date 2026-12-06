class_name CampaignCatalog
extends RefCounted
## Authored six-stage campaign and deterministic Endless depth scaling.

const STAGE_COUNT := 6
const BIOME_ROTATION: Array[StringName] = [&"lethra", &"emberveil", &"mycel"]

static func missions() -> Array[MissionDef]:
	var list: Array[MissionDef] = []
	list.append(_make(
		1, "First Light Below", &"lethra", 3071, 4, 0, 0, 3, 1.0, 1.0, false, 75.0, 80, &"", &"",
		"Four glowfin grazers are stranded below Relay Dock. Follow your lamp, watch for frost slicks, and ferry two at a time home."
	))
	list.append(_make(
		2, "Fractured Gallery", &"lethra", 4117, 3, 1, 1, 3, 1.05, 1.1, false, 95.0, 110, &"morrow", &"aegis",
		"A heavy lantern grazer needs two free berths, and a skittish dartling bolts from fast ships. Ease off the throttle near wildlife."
	))
	list.append(_make(
		3, "Emberveil Crossing", &"emberveil", 5203, 3, 2, 0, 4, 1.10, 1.0, false, 105.0, 140, &"", &"resonance",
		"Thermal vents surge on a fourteen-second cycle. Rock walls block surge heat — take cover when the amber warning rings close."
	))
	list.append(_make(
		4, "Furnace Mercy", &"emberveil", 6841, 2, 2, 2, 5, 1.15, 1.2, false, 130.0, 180, &"flint", &"overdrive",
		"Two lantern adults and two dartlings lie beyond dense sinter and cinder fissures. Cut deliberate return lanes before loading up."
	))
	list.append(_make(
		5, "The Spore Hollows", &"mycel", 7907, 3, 2, 1, 4, 1.10, 1.0, false, 135.0, 220, &"", &"compressor",
		"Spore pods rupture into lingering gas on contact. Neutralize pods from range with your cutter for bonus salvage and safer routes."
	))
	list.append(_make(
		6, "Heart of the Deep", &"mycel", 9091, 2, 3, 2, 6, 1.20, 1.3, true, 165.0, 300, &"", &"nanoforge",
		"Deep thermal upwellings meet the fungal hollows. Seven animals wait in the farthest galleries — plan berths, cover and return trips."
	))
	return list

static func mission_for_stage(stage: int) -> MissionDef:
	var all := missions()
	return all[clampi(stage, 1, STAGE_COUNT) - 1]

static func _make(
	stage: int,
	title: String,
	biome: StringName,
	seed_value: int,
	calm: int,
	dartling: int,
	lantern: int,
	vents: int,
	vent_mult: float,
	hazard_density: float,
	surges: bool,
	par: float,
	reward: int,
	unlock_ship: StringName,
	unlock_equipment: StringName,
	briefing: String
) -> MissionDef:
	var m := MissionDef.new()
	m.stage = stage
	m.title = title
	m.biome_id = biome
	m.seed_value = seed_value
	m.calm_count = calm
	m.dartling_count = dartling
	m.lantern_count = lantern
	m.vent_count = vents
	m.vent_rate_mult = vent_mult
	m.hazard_density = hazard_density
	m.thermal_surges_override = surges
	m.par_time = par
	m.salvage_reward = reward
	m.unlock_ship = unlock_ship
	m.unlock_equipment = unlock_equipment
	m.briefing = briefing
	return m

## Stable 31-bit seed mixing for Endless depth layouts and boon drafts.
static func endless_seed(run_seed: int, salt: int) -> int:
	var h: int = (int(run_seed) ^ 0x5bd1e995) & 0x7fffffffffffffff
	h = (h * 1103515245 + int(salt) * 12345 + 1013904223) & 0x7fffffffffffffff
	h = (h ^ (h >> 17)) & 0x7fffffff
	return h

static func endless_biome_for_depth(depth: int) -> StringName:
	return BIOME_ROTATION[(maxi(1, depth) - 1) % BIOME_ROTATION.size()]

static func build_endless_config(
	run_seed: int,
	depth: int,
	ship_id: StringName,
	boons: Dictionary = {},
	carry: RunConfig = null
) -> RunConfig:
	var cfg := RunConfig.new() if carry == null else carry.copy_for_next_depth(endless_seed(run_seed, depth))
	var d := maxi(1, depth)
	cfg.mode = &"endless"
	cfg.depth = d
	cfg.endless_run_seed = run_seed
	cfg.mission_title = "Endless Descent · Depth %d" % d
	cfg.briefing = "Secure the sector, draft a boon to descend, or extract to bank salvage."
	cfg.biome_id = endless_biome_for_depth(d)
	cfg.seed_value = endless_seed(run_seed, d)
	cfg.ship_id = ship_id
	# Endless progression is deliberately separate from Hangar permanents.
	cfg.equipment_id = &"standard"
	cfg.upgrade_levels = {}
	cfg.boon_levels = boons.duplicate()

	var total := mini(8, 4 + (d - 1) / 2)
	var lanterns := 0 if d < 2 else mini(2, d / 3)
	var dartlings := 0 if d < 2 else mini(3, d / 2)
	var calm := maxi(1, total - lanterns - dartlings)
	while calm + lanterns + dartlings > total:
		if dartlings > 0:
			dartlings -= 1
		elif lanterns > 0:
			lanterns -= 1
		else:
			break
	var plan: Array[int] = []
	for _i in range(calm):
		plan.append(WildlifeDef.Archetype.GLOWFIN)
	for _i in range(dartlings):
		plan.append(WildlifeDef.Archetype.DARTLING)
	for _i in range(lanterns):
		plan.append(WildlifeDef.Archetype.LANTERN)
	cfg.wildlife_archetypes = plan
	cfg.vent_count = mini(7, 3 + d / 2)
	cfg.vent_rate_mult = minf(2.0, 1.0 + 0.08 * float(d - 1))
	cfg.hazard_density = minf(1.6, 0.7 + 0.12 * float(d))
	cfg.thermal_surges_override = d >= 5 and cfg.biome_id == &"mycel"
	cfg.par_time = 80.0 + 12.0 * float(d)
	cfg.salvage_reward = 40 * d
	return cfg

static func calculate_stars(won: bool, hull: float, hull_max: float, time: float, par_time: float) -> int:
	if not won:
		return 0
	var stars := 1
	if hull_max > 0.0 and hull / hull_max >= 0.5 - 1e-6:
		stars += 1
	if time <= par_time + 1e-6:
		stars += 1
	return stars

static func endless_score(cleared_depths: int, delivered: int, hull: float, extracted: bool) -> int:
	if extracted:
		return 1000 * cleared_depths + 150 * delivered + maxi(0, roundi(hull))
	return 500 * cleared_depths + 100 * delivered
