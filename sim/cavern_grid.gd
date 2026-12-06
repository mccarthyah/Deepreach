class_name CavernGrid
extends RefCounted
## Rendering-independent terrain grid with material HP, ship-clearance queries,
## deterministic circle-vs-cell collision and integer-DDA line of sight.

enum Mat {
	FLOOR = 0,
	SHALE = 1,
	SINTER = 2,
	BEDROCK = 3,
}

const UNKNOWN_MATERIAL := 255
const CARDINALS: Array[Vector2i] = [
	Vector2i(1, 0),
	Vector2i(-1, 0),
	Vector2i(0, 1),
	Vector2i(0, -1),
]

var size: Vector2i = GameRules.GRID_SIZE
var cell_size: float = GameRules.CELL_SIZE
var material := PackedByteArray()
var max_durability := PackedFloat64Array()
var durability := PackedFloat64Array()

func setup(grid_size: Vector2i = GameRules.GRID_SIZE, tile_size: float = GameRules.CELL_SIZE) -> void:
	size = grid_size
	cell_size = tile_size
	var count := size.x * size.y
	material.resize(count)
	max_durability.resize(count)
	durability.resize(count)
	material.fill(Mat.BEDROCK)
	max_durability.fill(0.0)
	durability.fill(0.0)

func clone() -> CavernGrid:
	var copy := CavernGrid.new()
	copy.size = size
	copy.cell_size = cell_size
	copy.material = material.duplicate()
	copy.max_durability = max_durability.duplicate()
	copy.durability = durability.duplicate()
	return copy

func cell_count() -> int:
	return size.x * size.y

func inside(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.y >= 0 and cell.x < size.x and cell.y < size.y

func inside_interior(cell: Vector2i, margin: int = GameRules.BORDER_THICKNESS) -> bool:
	return (
		cell.x >= margin
		and cell.y >= margin
		and cell.x < size.x - margin
		and cell.y < size.y - margin
	)

func index(cell: Vector2i) -> int:
	return cell.y * size.x + cell.x

func cell_of(i: int) -> Vector2i:
	return Vector2i(i % size.x, i / size.x)

func center(cell: Vector2i) -> Vector2:
	return (Vector2(cell) + Vector2(0.5, 0.5)) * cell_size

func world_to_cell(point: Vector2) -> Vector2i:
	return Vector2i(floori(point.x / cell_size), floori(point.y / cell_size))

func cell_rect(cell: Vector2i) -> Rect2:
	return Rect2(Vector2(cell) * cell_size, Vector2(cell_size, cell_size))

func material_at(cell: Vector2i) -> int:
	if not inside(cell):
		return Mat.BEDROCK
	return material[index(cell)]

func is_solid_index(i: int) -> bool:
	return material[i] != Mat.FLOOR

func is_solid_cell(cell: Vector2i) -> bool:
	if not inside(cell):
		return true
	return material[index(cell)] != Mat.FLOOR

func is_cuttable(cell: Vector2i) -> bool:
	if not inside(cell):
		return false
	var mat := material[index(cell)]
	return mat == Mat.SHALE or mat == Mat.SINTER

static func default_durability(mat: int) -> float:
	match mat:
		Mat.SHALE:
			return 0.25
		Mat.SINTER:
			return 0.70
		_:
			return 0.0

func set_material(cell: Vector2i, mat: int, hp: float = -1.0) -> void:
	if not inside(cell):
		return
	var i := index(cell)
	var full := default_durability(mat) if hp < 0.0 else hp
	material[i] = mat
	max_durability[i] = full
	durability[i] = full

func durability_ratio(cell: Vector2i) -> float:
	if not inside(cell):
		return 1.0
	var i := index(cell)
	if max_durability[i] <= 0.0:
		return 1.0
	return clampf(durability[i] / max_durability[i], 0.0, 1.0)

## Applies cutter damage. Returns true only on the call that opens the cell.
func apply_cutter(cell: Vector2i, power: float, dt: float) -> bool:
	if not is_cuttable(cell):
		return false
	var i := index(cell)
	durability[i] = maxf(0.0, durability[i] - maxf(0.0, power) * dt)
	if durability[i] <= 1e-6:
		material[i] = Mat.FLOOR
		durability[i] = 0.0
		max_durability[i] = 0.0
		return true
	return false

## Opens a cell during generation without cutter rules.
func carve(cell: Vector2i) -> void:
	if inside_interior(cell):
		set_material(cell, Mat.FLOOR)

func seal_boundary(thickness: int = GameRules.BORDER_THICKNESS) -> bool:
	for y in range(size.y):
		for x in range(size.x):
			var cell := Vector2i(x, y)
			if not inside_interior(cell, thickness) and material_at(cell) != Mat.BEDROCK:
				return false
	return true

## A cell has ship clearance when its 3x3 neighborhood is open interior floor.
## Generated corridors and chambers therefore admit the circular ship collider
## with room to maneuver around corners.
func has_clearance(cell: Vector2i) -> bool:
	if not inside_interior(cell, 1):
		return false
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			if is_solid_cell(cell + Vector2i(dx, dy)):
				return false
	return true

## Flood fill across 3x3-clear floor from a starting cell.
func flood_clear(start: Vector2i) -> PackedByteArray:
	var reached := PackedByteArray()
	reached.resize(cell_count())
	reached.fill(0)
	if not has_clearance(start):
		return reached
	var queue := PackedInt32Array()
	queue.append(index(start))
	reached[index(start)] = 1
	var head := 0
	while head < queue.size():
		var current := cell_of(queue[head])
		head += 1
		for offset in CARDINALS:
			var next_cell := current + offset
			if not inside_interior(next_cell, 1):
				continue
			var ni := index(next_cell)
			if reached[ni] == 1 or not has_clearance(next_cell):
				continue
			reached[ni] = 1
			queue.append(ni)
	return reached

## Flood fill across any open floor (used to verify a sealed perimeter).
func flood_open(start: Vector2i) -> PackedByteArray:
	var reached := PackedByteArray()
	reached.resize(cell_count())
	reached.fill(0)
	if is_solid_cell(start):
		return reached
	var queue := PackedInt32Array()
	queue.append(index(start))
	reached[index(start)] = 1
	var head := 0
	while head < queue.size():
		var current := cell_of(queue[head])
		head += 1
		for offset in CARDINALS:
			var next_cell := current + offset
			if not inside(next_cell):
				continue
			var ni := index(next_cell)
			if reached[ni] == 1 or is_solid_index(ni):
				continue
			reached[ni] = 1
			queue.append(ni)
	return reached

## Finds the first solid cell between start_distance and max_distance ahead.
func raycast_solid(origin: Vector2, direction: Vector2, start_distance: float, max_distance: float) -> Vector2i:
	if direction.length_squared() < 0.0001:
		return Vector2i(-1, -1)
	var dir := direction.normalized()
	var distance := start_distance
	while distance <= max_distance:
		var cell := world_to_cell(origin + dir * distance)
		if is_solid_cell(cell):
			return cell
		distance += 2.0
	return Vector2i(-1, -1)

## Deterministic sub-stepped circle vs solid-cell-AABB resolution.
## Out-of-grid cells act as solid tiles so the ship can never leave the world.
func move_circle(position: Vector2, velocity: Vector2, dt: float, radius: float = GameRules.SHIP_RADIUS) -> Dictionary:
	var pos := position
	var vel := velocity
	var motion := vel * dt
	var steps := maxi(1, ceili(motion.length() / 4.0))
	var step_motion := motion / float(steps)
	var collided := false
	var radius_sq := radius * radius
	for _step in range(steps):
		pos += step_motion
		for _pass in range(3):
			var pushed := false
			var min_cell := world_to_cell(pos - Vector2(radius, radius)) - Vector2i.ONE
			var max_cell := world_to_cell(pos + Vector2(radius, radius)) + Vector2i.ONE
			for cy in range(min_cell.y, max_cell.y + 1):
				for cx in range(min_cell.x, max_cell.x + 1):
					var cell := Vector2i(cx, cy)
					if inside(cell) and not is_solid_cell(cell):
						continue
					var rect := cell_rect(cell)
					var closest := Vector2(
						clampf(pos.x, rect.position.x, rect.end.x),
						clampf(pos.y, rect.position.y, rect.end.y)
					)
					var offset := pos - closest
					var dist_sq := offset.length_squared()
					if dist_sq >= radius_sq:
						continue
					var normal := Vector2.ZERO
					var penetration := 0.0
					if dist_sq > 1e-10:
						var dist := sqrt(dist_sq)
						normal = offset / dist
						penetration = radius - dist
					else:
						var to_left := pos.x - rect.position.x
						var to_right := rect.end.x - pos.x
						var to_top := pos.y - rect.position.y
						var to_bottom := rect.end.y - pos.y
						var min_exit := minf(minf(to_left, to_right), minf(to_top, to_bottom))
						if min_exit == to_left:
							normal = Vector2.LEFT
							penetration = to_left + radius
						elif min_exit == to_right:
							normal = Vector2.RIGHT
							penetration = to_right + radius
						elif min_exit == to_top:
							normal = Vector2.UP
							penetration = to_top + radius
						else:
							normal = Vector2.DOWN
							penetration = to_bottom + radius
					pos += normal * (penetration + 0.0001)
					var inward := vel.dot(normal)
					if inward < 0.0:
						vel -= normal * inward
					pushed = true
					collided = true
			if not pushed:
				break
	return {"position": pos, "velocity": vel, "collided": collided}

func circle_overlaps_solid(pos: Vector2, radius: float = GameRules.SHIP_RADIUS) -> bool:
	var radius_sq := radius * radius - 1e-5
	var min_cell := world_to_cell(pos - Vector2(radius, radius)) - Vector2i.ONE
	var max_cell := world_to_cell(pos + Vector2(radius, radius)) + Vector2i.ONE
	for cy in range(min_cell.y, max_cell.y + 1):
		for cx in range(min_cell.x, max_cell.x + 1):
			var cell := Vector2i(cx, cy)
			if inside(cell) and not is_solid_cell(cell):
				continue
			var rect := cell_rect(cell)
			var closest := Vector2(
				clampf(pos.x, rect.position.x, rect.end.x),
				clampf(pos.y, rect.position.y, rect.end.y)
			)
			if pos.distance_squared_to(closest) < radius_sq:
				return true
	return false

## Integer-only supercover DDA between cell centers. Solid cells between origin
## and target block sight; the target wall face itself is visible. Exact grid
## corner crossings are blocked when either flanking cell is solid.
func line_of_sight(origin: Vector2i, target: Vector2i) -> bool:
	if not inside(origin) or not inside(target):
		return false
	if origin == target:
		return true
	var dx := target.x - origin.x
	var dy := target.y - origin.y
	var adx := absi(dx)
	var ady := absi(dy)
	var sx := signi(dx)
	var sy := signi(dy)
	var cx := origin.x
	var cy := origin.y
	if adx == 0:
		for _step in range(1, ady):
			cy += sy
			if is_solid_cell(Vector2i(cx, cy)):
				return false
		return true
	if ady == 0:
		for _step in range(1, adx):
			cx += sx
			if is_solid_cell(Vector2i(cx, cy)):
				return false
		return true
	var ix := 0
	var iy := 0
	while ix < adx or iy < ady:
		var tx := (2 * ix + 1) * ady
		var ty := (2 * iy + 1) * adx
		if tx < ty:
			ix += 1
			cx += sx
		elif tx > ty:
			iy += 1
			cy += sy
		else:
			if is_solid_cell(Vector2i(cx + sx, cy)) or is_solid_cell(Vector2i(cx, cy + sy)):
				return false
			ix += 1
			iy += 1
			cx += sx
			cy += sy
		if ix == adx and iy == ady:
			return true
		if is_solid_cell(Vector2i(cx, cy)):
			return false
	return true

func terrain_digest() -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	var header := PackedInt32Array([size.x, size.y, int(cell_size)]).to_byte_array()
	ctx.update(header)
	ctx.update(material)
	var quantized := PackedInt32Array()
	quantized.resize(max_durability.size())
	for i in range(max_durability.size()):
		quantized[i] = roundi(max_durability[i] * 10000.0)
	ctx.update(quantized.to_byte_array())
	return ctx.finish().hex_encode()
