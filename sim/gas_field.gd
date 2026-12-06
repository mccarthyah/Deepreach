class_name GasField
extends RefCounted
## Conservative double-buffered gas diffusion stepped at 10 Hz by ExpeditionSim.
## Reads only the old concentration buffer during edge exchange; solid cells
## block flow and hold zero concentration.

var size: Vector2i = GameRules.GRID_SIZE
var concentration := PackedFloat64Array()
var _next := PackedFloat64Array()
var vents: Array[Vector2i] = []

var diffusion: float = GameRules.GAS_DIFFUSION
var decay: float = GameRules.GAS_DECAY
var vent_rate: float = GameRules.VENT_INJECTION
var vents_enabled: bool = true
var decay_enabled: bool = true
var steps_run: int = 0

func setup(grid_size: Vector2i = GameRules.GRID_SIZE, vent_cells: Array[Vector2i] = []) -> void:
	size = grid_size
	var count := size.x * size.y
	concentration.resize(count)
	_next.resize(count)
	concentration.fill(0.0)
	_next.fill(0.0)
	vents = vent_cells.duplicate()
	steps_run = 0

func clear() -> void:
	concentration.fill(0.0)
	_next.fill(0.0)
	steps_run = 0

func step(grid: CavernGrid, vent_injection_mult: float = 1.0) -> void:
	var count := concentration.size()
	for i in range(count):
		_next[i] = 0.0 if grid.is_solid_index(i) else concentration[i]

	for y in range(size.y):
		for x in range(size.x):
			var i := y * size.x + x
			if grid.is_solid_index(i):
				continue
			if x + 1 < size.x:
				_exchange(i, i + 1, grid)
			if y + 1 < size.y:
				_exchange(i, i + size.x, grid)

	if vents_enabled:
		var injection := vent_rate * maxf(0.0, vent_injection_mult)
		for vent in vents:
			if grid.inside(vent) and not grid.is_solid_cell(vent):
				_next[grid.index(vent)] += injection

	for i in range(count):
		if grid.is_solid_index(i):
			_next[i] = 0.0
			continue
		var value := _next[i]
		if decay_enabled:
			value *= decay
		_next[i] = clampf(value, 0.0, 1.0)

	var swap := concentration
	concentration = _next
	_next = swap
	steps_run += 1

func _exchange(a: int, b: int, grid: CavernGrid) -> void:
	if grid.is_solid_index(b):
		return
	var transfer := diffusion * (concentration[a] - concentration[b])
	_next[a] -= transfer
	_next[b] += transfer

func at_cell(grid: CavernGrid, cell: Vector2i) -> float:
	if not grid.inside(cell):
		return 0.0
	return concentration[grid.index(cell)]

func sample_world(grid: CavernGrid, point: Vector2) -> float:
	return at_cell(grid, grid.world_to_cell(point))

func total_open_gas(grid: CavernGrid) -> float:
	var total := 0.0
	for i in range(concentration.size()):
		if not grid.is_solid_index(i):
			total += concentration[i]
	return total
