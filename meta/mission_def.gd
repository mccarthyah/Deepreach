class_name MissionDef
extends Resource
## Authored campaign objective layered over deterministic procedural terrain.

@export var stage: int = 1
@export var title: String = "First Light Below"
@export_multiline var briefing: String = ""
@export var biome_id: StringName = &"lethra"
@export var seed_value: int = GameRules.DEFAULT_SEED
@export var calm_count: int = 4
@export var dartling_count: int = 0
@export var lantern_count: int = 0
@export var vent_count: int = 3
@export var vent_rate_mult: float = 1.0
@export var hazard_density: float = 1.0
@export var thermal_surges_override: bool = false
@export var par_time: float = 75.0
@export var salvage_reward: int = 80
@export var unlock_ship: StringName = &""
@export var unlock_equipment: StringName = &""

func wildlife_plan() -> Array[int]:
	var plan: Array[int] = []
	for _i in range(maxi(0, calm_count)):
		plan.append(WildlifeDef.Archetype.GLOWFIN)
	for _i in range(maxi(0, dartling_count)):
		plan.append(WildlifeDef.Archetype.DARTLING)
	for _i in range(maxi(0, lantern_count)):
		plan.append(WildlifeDef.Archetype.LANTERN)
	return plan

func total_wildlife() -> int:
	return maxi(0, calm_count) + maxi(0, dartling_count) + maxi(0, lantern_count)

func objective_text() -> String:
	var parts: Array[String] = []
	if calm_count > 0:
		parts.append("%d glowfin%s" % [calm_count, "" if calm_count == 1 else "s"])
	if dartling_count > 0:
		parts.append("%d dartling%s" % [dartling_count, "" if dartling_count == 1 else "s"])
	if lantern_count > 0:
		parts.append("%d lantern%s" % [lantern_count, "" if lantern_count == 1 else "s"])
	return "Rescue %d (%s)" % [total_wildlife(), ", ".join(parts)]

func to_run_config(ship_id: StringName, equipment_id: StringName, upgrades: Dictionary) -> RunConfig:
	var cfg := RunConfig.new()
	cfg.mode = &"campaign"
	cfg.stage = stage
	cfg.mission_title = title
	cfg.briefing = briefing
	cfg.biome_id = biome_id
	cfg.seed_value = seed_value
	cfg.depth = stage
	cfg.ship_id = ship_id
	cfg.equipment_id = equipment_id
	cfg.upgrade_levels = upgrades.duplicate()
	cfg.wildlife_archetypes = wildlife_plan()
	cfg.vent_count = vent_count
	cfg.vent_rate_mult = vent_rate_mult
	cfg.hazard_density = hazard_density
	cfg.thermal_surges_override = thermal_surges_override
	cfg.par_time = par_time
	cfg.salvage_reward = salvage_reward
	return cfg
