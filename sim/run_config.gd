class_name RunConfig
extends RefCounted
## Complete expedition setup passed from the Command Hub (or tests) into
## ExpeditionSim.configure_run.

var mode: StringName = &"campaign" # &"campaign", &"endless", &"quick"
var stage: int = 1
var mission_title: String = "First Light Below"
var briefing: String = ""
var biome_id: StringName = &"lethra"
var seed_value: int = GameRules.DEFAULT_SEED
var depth: int = 1
var ship_id: StringName = &"kestrel"
var allowed_ships: Array[StringName] = [] # Empty = unrestricted (fixtures/quick).
var equipment_id: StringName = &"standard"
var upgrade_levels: Dictionary = {}
var boon_levels: Dictionary = {}
var wildlife_archetypes: Array[int] = [0, 0, 0, 0]
var vent_count: int = 3
var vent_rate_mult: float = 1.0
var hazard_density: float = 1.0
var thermal_surges_override: bool = false
var par_time: float = 75.0
var salvage_reward: int = 80
var starting_hull: float = -1.0
var run_serial: int = 0

# Endless run accumulator carried across depths.
var endless_accrued_salvage: int = 0
var endless_cleared_depths: int = 0
var endless_total_delivered: int = 0
var endless_run_seed: int = GameRules.DEFAULT_SEED
var endless_manifest: Array[Dictionary] = []

func to_cavern_request() -> CavernRequest:
	var req := CavernRequest.new()
	req.seed_value = seed_value
	req.biome = GameRules.biome_by_id(biome_id)
	req.wildlife_archetypes = wildlife_archetypes.duplicate()
	req.vent_count = vent_count
	req.hazard_density = hazard_density
	req.thermal_surges_override = thermal_surges_override
	return req

func copy_for_next_depth(next_seed: int) -> RunConfig:
	var next := RunConfig.new()
	next.mode = mode
	next.stage = stage
	next.mission_title = mission_title
	next.briefing = briefing
	next.biome_id = biome_id
	next.seed_value = next_seed
	next.depth = depth + 1
	next.ship_id = ship_id
	next.allowed_ships = allowed_ships.duplicate()
	next.equipment_id = equipment_id
	next.upgrade_levels = upgrade_levels.duplicate()
	next.boon_levels = boon_levels.duplicate()
	next.wildlife_archetypes = wildlife_archetypes.duplicate()
	next.vent_count = vent_count
	next.vent_rate_mult = vent_rate_mult
	next.hazard_density = hazard_density
	next.thermal_surges_override = thermal_surges_override
	next.par_time = par_time
	next.salvage_reward = salvage_reward
	next.starting_hull = starting_hull
	next.run_serial = run_serial
	next.endless_accrued_salvage = endless_accrued_salvage
	next.endless_cleared_depths = endless_cleared_depths
	next.endless_total_delivered = endless_total_delivered
	next.endless_run_seed = endless_run_seed
	next.endless_manifest = endless_manifest.duplicate(true)
	return next

func clone() -> RunConfig:
	var copy := copy_for_next_depth(seed_value)
	copy.depth = depth
	return copy

func delivered_manifest(wildlife: Array[WildlifeState]) -> Array[Dictionary]:
	var manifest: Array[Dictionary] = []
	for grazer in wildlife:
		if grazer.status != WildlifeState.Status.DELIVERED:
			continue
		var source := "Stage %d" % stage if mode == &"campaign" else "Depth %d" % depth
		manifest.append({
			"uid": "r%d:%s:%d:%d:%d" % [run_serial, mode, seed_value, depth, grazer.id],
			"archetype": grazer.archetype,
			"biome": String(biome_id),
			"source": source,
		})
	return manifest
