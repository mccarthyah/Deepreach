class_name CavernGenerator
extends RefCounted
## Seeded 64x48 cavern generator: separated irregular chambers, minimum
## spanning tree corridors, seeded loop links, clearance flood fill, biome
## hazards and a bounded deterministic fallback. Uses only local RNG state.

const TARGET_CHAMBERS := 12
const MIN_CHAMBERS := 10
const DEFAULT_MAX_ATTEMPTS := 12
const PLACEMENT_TRIES := 320
const EXTRA_LINKS := 3
const VENT_COUNT := 3

const MIN_VENT_DOCK_DIST := 11.0
const MIN_VENT_PAIR_DIST := 9.0
const MIN_WILDLIFE_DOCK_DIST := 14.0
const MIN_WILDLIFE_VENT_DIST := 6.0
const MIN_WILDLIFE_PAIR_DIST := 8.0

const FALLBACK_CENTERS: Array[Vector2i] = [
	Vector2i(7, 7), Vector2i(22, 8), Vector2i(39, 8), Vector2i(55, 9),
	Vector2i(55, 23), Vector2i(38, 22), Vector2i(21, 23), Vector2i(8, 24),
	Vector2i(10, 39), Vector2i(27, 39), Vector2i(44, 38), Vector2i(55, 37),
]
const FALLBACK_WILDLIFE_SLOTS: Array[int] = [4, 8, 10, 2, 1, 5, 7, 11]
const FALLBACK_VENT_SLOTS: Array[int] = [3, 6, 9]

class Chamber:
	var center: Vector2i
	var radii: Vector2i
	var phase_a: float
	var phase_b: float

	func _init(c: Vector2i, r: Vector2i, pa: float, pb: float) -> void:
		center = c
		radii = r
		phase_a = pa
		phase_b = pb

## Phase 1-compatible wrapper: Lethra rock mix, 4 glowfins, 3 vents, no hazards.
## Consumes RNG in the exact v2 order so baseline layouts remain unchanged.
static func generate(
	seed_value: int,
	max_attempts: int = DEFAULT_MAX_ATTEMPTS,
	force_fallback: bool = false,
	grid_size: Vector2i = GameRules.GRID_SIZE
) -> CavernLayout:
	var req := CavernRequest.new()
	req.seed_value = seed_value
	req.hazard_density = 0.0
	req.max_attempts = max_attempts
	req.force_fallback = force_fallback
	req.grid_size = grid_size
	return generate_request(req)

static func generate_request(request: CavernRequest) -> CavernLayout:
	var rng := RandomNumberGenerator.new()
	rng.seed = request.seed_value
	if not request.force_fallback:
		for attempt in range(maxi(0, request.max_attempts)):
			var layout := _try_generate(request, rng)
			if layout != null:
				layout.attempts_used = attempt + 1
				layout.used_fallback = false
				return layout
	return _generate_fallback(request, rng, maxi(0, request.max_attempts))

static func _new_rock_grid(rng: RandomNumberGenerator, grid_size: Vector2i, shale_ratio: float) -> CavernGrid:
	var grid := CavernGrid.new()
	grid.setup(grid_size, GameRules.CELL_SIZE)
	for y in range(grid_size.y):
		for x in range(grid_size.x):
			var cell := Vector2i(x, y)
			if not grid.inside_interior(cell):
				grid.set_material(cell, CavernGrid.Mat.BEDROCK)
			else:
				var mat := CavernGrid.Mat.SHALE if rng.randf() < shale_ratio else CavernGrid.Mat.SINTER
				grid.set_material(cell, mat)
	return grid

static func _try_generate(request: CavernRequest, rng: RandomNumberGenerator) -> CavernLayout:
	var grid_size := request.grid_size
	if grid_size.x < 32 or grid_size.y < 28:
		return null
	var chambers: Array[Chamber] = []
	var dock_center := Vector2i(rng.randi_range(7, 10), rng.randi_range(7, 10))
	chambers.append(Chamber.new(dock_center, Vector2i(3, 3), rng.randf() * TAU, rng.randf() * TAU))
	for _slot in range(1, TARGET_CHAMBERS):
		var placed := false
		for _try in range(PLACEMENT_TRIES):
			var radii := Vector2i(rng.randi_range(2, 4), rng.randi_range(2, 4))
			var margin := maxi(radii.x, radii.y) + GameRules.BORDER_THICKNESS + 1
			var candidate := Vector2i(
				rng.randi_range(margin, grid_size.x - margin - 1),
				rng.randi_range(margin, grid_size.y - margin - 1)
			)
			if _chamber_separated(candidate, radii, chambers):
				chambers.append(Chamber.new(candidate, radii, rng.randf() * TAU, rng.randf() * TAU))
				placed = true
				break
		if not placed:
			break
	if chambers.size() < MIN_CHAMBERS:
		return null
	return _finish_candidate(request, rng, chambers)

static func _chamber_separated(center: Vector2i, radii: Vector2i, existing: Array[Chamber]) -> bool:
	var reach := float(maxi(radii.x, radii.y))
	for other in existing:
		var min_dist := reach + float(maxi(other.radii.x, other.radii.y)) + 3.5
		if Vector2(center - other.center).length() < min_dist:
			return false
	return true

static func _finish_candidate(
	request: CavernRequest,
	rng: RandomNumberGenerator,
	chambers: Array[Chamber]
) -> CavernLayout:
	var biome := request.resolved_biome()
	var grid_size := request.grid_size
	var grid := _new_rock_grid(rng, grid_size, biome.shale_ratio)
	for chamber in chambers:
		_carve_chamber(grid, chamber)
	var edges := _minimum_spanning_edges(chambers, rng)
	var edge_set := {}
	for edge in edges:
		edge_set[Vector2i(edge.x, edge.y)] = true
		_carve_corridor(grid, chambers[edge.x].center, chambers[edge.y].center, rng)

	var extra_pairs: Array[Vector2i] = []
	for i in range(chambers.size()):
		for j in range(i + 2, chambers.size()):
			if edge_set.has(Vector2i(i, j)):
				continue
			var dist := Vector2(chambers[i].center - chambers[j].center).length()
			if dist >= 9.0 and dist <= 28.0:
				extra_pairs.append(Vector2i(i, j))
	_shuffle_pairs(extra_pairs, rng)
	for k in range(mini(EXTRA_LINKS, extra_pairs.size())):
		var pair := extra_pairs[k]
		_carve_corridor(grid, chambers[pair.x].center, chambers[pair.y].center, rng)

	var dock := chambers[0].center
	var reachable := grid.flood_clear(dock)
	for chamber in chambers:
		if reachable[grid.index(chamber.center)] == 0:
			return null
	var target_vents := clampi(request.vent_count, 0, 7)
	var vents := _place_vents(grid, reachable, dock, chambers, rng, target_vents)
	if vents.size() < target_vents:
		return null
	var target_wildlife := clampi(request.wildlife_archetypes.size(), 1, 8)
	var wildlife := _place_wildlife(grid, reachable, dock, vents, chambers, rng, target_wildlife)
	if wildlife.size() < target_wildlife:
		return null
	if not grid.seal_boundary():
		return null

	var layout := CavernLayout.new()
	layout.grid = grid
	layout.dock = dock
	layout.vents = vents
	layout.wildlife_cells = wildlife
	layout.chamber_centers = _centers_of(chambers)
	layout.seed_value = request.seed_value
	layout.engine_version = GameRules.engine_string()
	_populate_biome_fields(layout, request, biome, rng)
	return layout

static func _populate_biome_fields(
	layout: CavernLayout,
	request: CavernRequest,
	biome: BiomeDef,
	rng: RandomNumberGenerator
) -> void:
	layout.biome_id = biome.id
	layout.gas_decay = biome.gas_decay
	layout.vent_rate_mult = biome.vent_rate_mult
	layout.thermal_surges = biome.thermal_surges or request.thermal_surges_override
	layout.wildlife_archetypes = request.wildlife_archetypes.duplicate()
	while layout.wildlife_archetypes.size() < layout.wildlife_cells.size():
		layout.wildlife_archetypes.append(0)
	if request.hazard_density <= 0.0:
		return
	var density := clampf(request.hazard_density, 0.0, 2.0)
	var used := {}
	var reachable := layout.grid.flood_clear(layout.dock)
	layout.frost_slicks = _pick_hazards(
		layout, reachable, rng, roundi(float(biome.frost_slick_count) * density), 6.0, used
	)
	layout.cinder_fissures = _pick_hazards(
		layout, reachable, rng, roundi(float(biome.cinder_fissure_count) * density), 8.0, used
	)
	layout.spore_pods = _pick_hazards(
		layout, reachable, rng, roundi(float(biome.spore_pod_count) * density), 6.0, used
	)

static func _pick_hazards(
	layout: CavernLayout,
	reachable: PackedByteArray,
	rng: RandomNumberGenerator,
	count: int,
	min_dock_dist: float,
	used: Dictionary
) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	if count <= 0:
		return result
	var grid := layout.grid
	var candidates: Array[Vector2i] = []
	for i in range(grid.cell_count()):
		if reachable[i] == 0:
			continue
		var cell := grid.cell_of(i)
		if Vector2(cell - layout.dock).length() < min_dock_dist:
			continue
		var blocked := false
		for vent in layout.vents:
			if Vector2(cell - vent).length() < 2.5:
				blocked = true
				break
		if blocked:
			continue
		for home in layout.wildlife_cells:
			if Vector2(cell - home).length() < 2.5:
				blocked = true
				break
		if not blocked:
			candidates.append(cell)
	_shuffle_pairs(candidates, rng)
	for cell in candidates:
		if result.size() >= count:
			break
		if used.has(cell):
			continue
		var too_close := false
		for prior: Vector2i in used.keys():
			if Vector2(cell - prior).length() < 3.0:
				too_close = true
				break
		if too_close:
			continue
		used[cell] = true
		result.append(cell)
	return result

static func _carve_chamber(grid: CavernGrid, chamber: Chamber) -> void:
	var rx := chamber.radii.x
	var ry := chamber.radii.y
	for y in range(-ry - 1, ry + 2):
		for x in range(-rx - 1, rx + 2):
			var nx := float(x) / float(rx)
			var ny := float(y) / float(ry)
			var angle := atan2(ny, nx)
			var wobble := 1.0 + 0.16 * sin(angle * 3.0 + chamber.phase_a) + 0.10 * cos(angle * 2.0 + chamber.phase_b)
			if nx * nx + ny * ny <= wobble:
				grid.carve(chamber.center + Vector2i(x, y))
	_open_patch(grid, chamber.center, 1)

static func _open_patch(grid: CavernGrid, cell: Vector2i, radius: int) -> void:
	for y in range(-radius, radius + 1):
		for x in range(-radius, radius + 1):
			grid.carve(cell + Vector2i(x, y))

static func _carve_corridor(grid: CavernGrid, from: Vector2i, to: Vector2i, rng: RandomNumberGenerator) -> void:
	var cursor := from
	_open_patch(grid, cursor, 1)
	if rng.randf() < 0.5:
		_carve_axis(grid, cursor, Vector2i(to.x, cursor.y))
		_carve_axis(grid, Vector2i(to.x, cursor.y), to)
	else:
		_carve_axis(grid, cursor, Vector2i(cursor.x, to.y))
		_carve_axis(grid, Vector2i(cursor.x, to.y), to)

static func _carve_axis(grid: CavernGrid, from: Vector2i, to: Vector2i) -> void:
	var cursor := from
	_open_patch(grid, cursor, 1)
	while cursor.x != to.x:
		cursor.x += signi(to.x - cursor.x)
		_open_patch(grid, cursor, 1)
	while cursor.y != to.y:
		cursor.y += signi(to.y - cursor.y)
		_open_patch(grid, cursor, 1)

static func _minimum_spanning_edges(chambers: Array[Chamber], rng: RandomNumberGenerator) -> Array[Vector2i]:
	var count := chambers.size()
	var visited: Array[bool] = []
	var best: Array[float] = []
	var parent: Array[int] = []
	var tie: Array[float] = []
	for i in range(count):
		visited.append(false)
		best.append(INF)
		parent.append(-1)
		tie.append(rng.randf())
	best[0] = 0.0
	var edges: Array[Vector2i] = []
	for _step in range(count):
		var chosen := -1
		for i in range(count):
			if visited[i]:
				continue
			if chosen == -1 or best[i] < best[chosen] - 1e-9 or (is_equal_approx(best[i], best[chosen]) and tie[i] < tie[chosen]):
				chosen = i
		if chosen == -1:
			break
		visited[chosen] = true
		if parent[chosen] >= 0:
			var a := mini(parent[chosen], chosen)
			var b := maxi(parent[chosen], chosen)
			edges.append(Vector2i(a, b))
		for j in range(count):
			if visited[j]:
				continue
			var dist := Vector2(chambers[chosen].center - chambers[j].center).length_squared()
			if dist < best[j]:
				best[j] = dist
				parent[j] = chosen
	return edges

static func _shuffle_pairs(items: Array[Vector2i], rng: RandomNumberGenerator) -> void:
	for i in range(items.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp := items[i]
		items[i] = items[j]
		items[j] = tmp

static func _shuffle_ints(items: Array[int], rng: RandomNumberGenerator) -> void:
	for i in range(items.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp := items[i]
		items[i] = items[j]
		items[j] = tmp

static func _place_vents(
	grid: CavernGrid,
	reachable: PackedByteArray,
	dock: Vector2i,
	chambers: Array[Chamber],
	rng: RandomNumberGenerator,
	target: int = VENT_COUNT,
	initial: Array[Vector2i] = []
) -> Array[Vector2i]:
	var vents: Array[Vector2i] = initial.duplicate()
	var order: Array[int] = []
	for i in range(1, chambers.size()):
		order.append(i)
	_shuffle_ints(order, rng)
	for idx in order:
		if vents.size() >= target:
			break
		var center := chambers[idx].center
		for _try in range(8):
			var candidate := center + Vector2i(rng.randi_range(-1, 1), rng.randi_range(-1, 1))
			if _valid_vent(grid, reachable, dock, vents, candidate):
				vents.append(candidate)
				break
	if vents.size() < target:
		for _try in range(900):
			if vents.size() >= target:
				break
			var candidate := Vector2i(
				rng.randi_range(2, grid.size.x - 3),
				rng.randi_range(2, grid.size.y - 3)
			)
			if _valid_vent(grid, reachable, dock, vents, candidate, target > 3):
				vents.append(candidate)
	return vents

static func _valid_vent(
	grid: CavernGrid,
	reachable: PackedByteArray,
	dock: Vector2i,
	vents: Array[Vector2i],
	cell: Vector2i,
	relaxed: bool = false
) -> bool:
	if not grid.inside_interior(cell, 1) or reachable[grid.index(cell)] == 0:
		return false
	if Vector2(cell - dock).length() < MIN_VENT_DOCK_DIST:
		return false
	var pair_min := 6.0 if relaxed else MIN_VENT_PAIR_DIST
	for vent in vents:
		if Vector2(cell - vent).length() < pair_min:
			return false
	return true

static func _place_wildlife(
	grid: CavernGrid,
	reachable: PackedByteArray,
	dock: Vector2i,
	vents: Array[Vector2i],
	chambers: Array[Chamber],
	rng: RandomNumberGenerator,
	target: int = GameRules.WILDLIFE_COUNT,
	initial: Array[Vector2i] = []
) -> Array[Vector2i]:
	var wildlife: Array[Vector2i] = initial.duplicate()
	var order: Array[int] = []
	for i in range(1, chambers.size()):
		order.append(i)
	_shuffle_ints(order, rng)
	for idx in order:
		if wildlife.size() >= target:
			break
		var center := chambers[idx].center
		for _try in range(10):
			var candidate := center + Vector2i(rng.randi_range(-1, 1), rng.randi_range(-1, 1))
			if _valid_wildlife(grid, reachable, dock, vents, wildlife, candidate, target):
				wildlife.append(candidate)
				break
	if wildlife.size() < target:
		for _try in range(1200):
			if wildlife.size() >= target:
				break
			var candidate := Vector2i(
				rng.randi_range(2, grid.size.x - 3),
				rng.randi_range(2, grid.size.y - 3)
			)
			if _valid_wildlife(grid, reachable, dock, vents, wildlife, candidate, target):
				wildlife.append(candidate)
	return wildlife

static func _valid_wildlife(
	grid: CavernGrid,
	reachable: PackedByteArray,
	dock: Vector2i,
	vents: Array[Vector2i],
	wildlife: Array[Vector2i],
	cell: Vector2i,
	target: int = GameRules.WILDLIFE_COUNT
) -> bool:
	if not grid.inside_interior(cell, 1) or reachable[grid.index(cell)] == 0:
		return false
	if cell == dock or Vector2(cell - dock).length() < MIN_WILDLIFE_DOCK_DIST:
		return false
	for vent in vents:
		if Vector2(cell - vent).length() < MIN_WILDLIFE_VENT_DIST:
			return false
	var pair_min := MIN_WILDLIFE_PAIR_DIST if target <= 4 else 6.0
	for other in wildlife:
		if Vector2(cell - other).length() < pair_min:
			return false
	return true

static func _centers_of(chambers: Array[Chamber]) -> Array[Vector2i]:
	var centers: Array[Vector2i] = []
	for chamber in chambers:
		centers.append(chamber.center)
	return centers

static func _generate_fallback(
	request: CavernRequest,
	rng: RandomNumberGenerator,
	attempts_used: int
) -> CavernLayout:
	var grid_size := request.grid_size
	var biome := request.resolved_biome()
	var grid := _new_rock_grid(rng, grid_size, biome.shale_ratio)
	var chambers: Array[Chamber] = []
	for i in range(FALLBACK_CENTERS.size()):
		var base := FALLBACK_CENTERS[i]
		var scale := Vector2i(
			clampi(base.x, 6, grid_size.x - 7),
			clampi(base.y, 6, grid_size.y - 7)
		)
		var jitter := Vector2i.ZERO
		if i != 0 and grid_size == GameRules.GRID_SIZE:
			jitter = Vector2i(rng.randi_range(-1, 1), rng.randi_range(-1, 1))
		var radii := Vector2i(3, 3) if i % 2 == 0 else Vector2i(4, 3)
		chambers.append(Chamber.new(scale + jitter, radii, rng.randf() * TAU, rng.randf() * TAU))
	for chamber in chambers:
		_carve_chamber(grid, chamber)
	for i in range(chambers.size()):
		var next_idx := (i + 1) % chambers.size()
		_carve_corridor(grid, chambers[i].center, chambers[next_idx].center, rng)
	for spoke in [Vector2i(0, 5), Vector2i(1, 6), Vector2i(2, 10), Vector2i(6, 9)]:
		_carve_corridor(grid, chambers[spoke.x].center, chambers[spoke.y].center, rng)

	var dock := chambers[0].center
	var reachable := grid.flood_clear(dock)
	var target_vents := clampi(request.vent_count, 0, 7)
	var vent_seed: Array[Vector2i] = []
	if target_vents == 3:
		for slot in FALLBACK_VENT_SLOTS:
			vent_seed.append(chambers[slot].center)
	var vents := _place_vents(grid, reachable, dock, chambers, rng, target_vents, vent_seed)
	var target_wildlife := clampi(request.wildlife_archetypes.size(), 1, 8)
	var wildlife_seed: Array[Vector2i] = []
	for slot in FALLBACK_WILDLIFE_SLOTS:
		if wildlife_seed.size() >= target_wildlife:
			break
		var cell := chambers[slot].center
		if _valid_wildlife(grid, reachable, dock, vents, wildlife_seed, cell, target_wildlife):
			wildlife_seed.append(cell)
	var wildlife := _place_wildlife(grid, reachable, dock, vents, chambers, rng, target_wildlife, wildlife_seed)

	var layout := CavernLayout.new()
	layout.grid = grid
	layout.dock = dock
	layout.vents = vents
	layout.wildlife_cells = wildlife
	layout.chamber_centers = _centers_of(chambers)
	layout.seed_value = request.seed_value
	layout.engine_version = GameRules.engine_string()
	layout.attempts_used = attempts_used
	layout.used_fallback = true
	_populate_biome_fields(layout, request, biome, rng)
	return layout
