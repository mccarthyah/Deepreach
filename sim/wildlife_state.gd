class_name WildlifeState
extends RefCounted
## One glowfin grazer with a stable ID and mutually exclusive lifecycle state.

enum Status {
	FIELD = 0,
	ABOARD = 1,
	DELIVERED = 2,
}

var id: int = 0
var home_cell: Vector2i = Vector2i.ZERO
var home_position: Vector2 = Vector2.ZERO
var position: Vector2 = Vector2.ZERO
var status: Status = Status.FIELD
var phase: float = 0.0

func setup(grazer_id: int, cell: Vector2i, world_center: Vector2, phase_offset: float) -> void:
	id = grazer_id
	home_cell = cell
	home_position = world_center
	phase = phase_offset
	reset()

func reset() -> void:
	status = Status.FIELD
	position = home_position

## Deterministic grazing orbit around the home cell; pure function of sim time.
func update_position(grid: CavernGrid, sim_time: float, drift_enabled: bool) -> void:
	if status != Status.FIELD:
		return
	if not drift_enabled:
		position = home_position
		return
	var candidate := home_position + Vector2(
		sin(sim_time * 0.55 + phase) * 15.0,
		cos(sim_time * 0.43 + phase * 1.7) * 13.0
	)
	if not grid.circle_overlaps_solid(candidate, 5.0):
		position = candidate
	else:
		position = home_position
