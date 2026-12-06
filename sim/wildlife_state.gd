class_name WildlifeState
extends RefCounted
## One rescue target with a stable ID, archetype and mutually exclusive
## lifecycle state. Movement is deterministic on the fixed simulation clock.

enum Status {
	FIELD = 0,
	ABOARD = 1,
	DELIVERED = 2,
}

var id: int = 0
var archetype: int = WildlifeDef.Archetype.GLOWFIN
var home_cell: Vector2i = Vector2i.ZERO
var home_position: Vector2 = Vector2.ZERO
var position: Vector2 = Vector2.ZERO
var velocity: Vector2 = Vector2.ZERO
var facing: float = 0.0
var status: Status = Status.FIELD
var phase: float = 0.0
var flee_cooldown: float = 0.0
var _def: WildlifeDef

func setup(
	grazer_id: int,
	cell: Vector2i,
	world_center: Vector2,
	phase_offset: float,
	animal_archetype: int = WildlifeDef.Archetype.GLOWFIN
) -> void:
	id = grazer_id
	home_cell = cell
	home_position = world_center
	phase = phase_offset
	archetype = animal_archetype
	_def = GameRules.wildlife_def(archetype)
	reset()

func definition() -> WildlifeDef:
	if _def == null:
		_def = GameRules.wildlife_def(archetype)
	return _def

func berth_cost() -> int:
	return maxi(1, definition().berth_cost)

func reset() -> void:
	status = Status.FIELD
	position = home_position
	velocity = Vector2.ZERO
	facing = 0.0
	flee_cooldown = 0.0

func display_name() -> String:
	return definition().display_name

## Deterministic tick for field wildlife: calm grazers orbit home; dartlings
## dart away from fast ships or nearby cutter fire within a 4-cell tether.
func tick(
	grid: CavernGrid,
	sim_time: float,
	dt: float,
	drift_enabled: bool,
	ship_pos: Vector2,
	ship_speed: float,
	cutter_firing: bool
) -> void:
	if status != Status.FIELD:
		return
	var def := definition()
	flee_cooldown = maxf(0.0, flee_cooldown - dt)
	if def.skittish and drift_enabled:
		var to_animal := position - ship_pos
		var threatened := (
			to_animal.length() <= GameRules.DARTLING_TRIGGER_RANGE
			and (ship_speed > GameRules.DARTLING_SAFE_SPEED or (cutter_firing and to_animal.length() <= 95.0))
			and grid.line_of_sight(grid.world_to_cell(ship_pos), grid.world_to_cell(position))
		)
		if threatened:
			flee_cooldown = 0.55
		if flee_cooldown > 0.0:
			var away := to_animal.normalized() if to_animal.length_squared() > 0.01 else Vector2.from_angle(phase)
			# Bias along open cardinal/diagonal lanes so dartlings slide around walls.
			var desired := away * GameRules.DARTLING_FLEE_SPEED
			var result := grid.move_circle(position, desired, dt, def.body_radius * 0.7)
			var candidate: Vector2 = result["position"]
			if candidate.distance_to(home_position) <= GameRules.DARTLING_TETHER_CELLS * grid.cell_size:
				velocity = (candidate - position) / maxf(dt, 0.0001)
				position = candidate
				if velocity.length_squared() > 4.0:
					facing = velocity.angle()
				return
			flee_cooldown = 0.0

	velocity = Vector2.ZERO
	if not drift_enabled:
		position = home_position
		return
	var candidate_pos := home_position + Vector2(
		sin(sim_time * 0.55 + phase) * def.orbit_radius.x,
		cos(sim_time * 0.43 + phase * 1.7) * def.orbit_radius.y
	)
	if not grid.circle_overlaps_solid(candidate_pos, def.body_radius * 0.6):
		position = candidate_pos
	else:
		position = home_position
	facing = sin(sim_time * 0.6 + phase) * 0.35

## Backwards-compatible pure orbit helper used by simple fixtures.
func update_position(grid: CavernGrid, sim_time: float, drift_enabled: bool) -> void:
	tick(grid, sim_time, GameRules.SIM_DT, drift_enabled, Vector2(-99999, -99999), 0.0, false)
