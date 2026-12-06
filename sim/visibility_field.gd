class_name VisibilityField
extends RefCounted
## Tracks currently visible cells, persistent explored cells and the terrain
## snapshot known to the minimap. Unseen edits never leak onto the minimap.

var size: Vector2i = GameRules.GRID_SIZE
var seen := PackedByteArray()
var explored := PackedByteArray()
var mapped_material := PackedByteArray()
var last_origin := Vector2i(-9999, -9999)
var revision: int = 0

func setup(grid_size: Vector2i = GameRules.GRID_SIZE) -> void:
	size = grid_size
	var count := size.x * size.y
	seen.resize(count)
	explored.resize(count)
	mapped_material.resize(count)
	reset()

func reset() -> void:
	seen.fill(0)
	explored.fill(0)
	mapped_material.fill(CavernGrid.UNKNOWN_MATERIAL)
	last_origin = Vector2i(-9999, -9999)
	revision = 0

## Recomputes visibility when the ship changes cell or terrain dirties sight.
func update(grid: CavernGrid, origin: Vector2i, radius: float = GameRules.SIGHT_RADIUS, force: bool = false) -> bool:
	if not force and origin == last_origin:
		return false
	last_origin = origin
	seen.fill(0)
	var reach := ceili(radius)
	var limit := floori(radius * radius)
	for dy in range(-reach, reach + 1):
		for dx in range(-reach, reach + 1):
			if dx * dx + dy * dy > limit:
				continue
			var target := origin + Vector2i(dx, dy)
			if not grid.inside(target):
				continue
			if grid.line_of_sight(origin, target):
				var i := grid.index(target)
				seen[i] = 1
				explored[i] = 1
				mapped_material[i] = grid.material[i]
	revision += 1
	return true

func is_seen(grid: CavernGrid, cell: Vector2i) -> bool:
	return grid.inside(cell) and seen[grid.index(cell)] == 1

func is_explored(grid: CavernGrid, cell: Vector2i) -> bool:
	return grid.inside(cell) and explored[grid.index(cell)] == 1

func explored_count() -> int:
	var total := 0
	for value in explored:
		total += value
	return total
