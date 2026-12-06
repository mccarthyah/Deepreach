class_name CavernView
extends Node2D
## World-space presentation for ExpeditionSim. Reads simulation state without
## mutating it; owns visual-only particles, lamp falloff and geometric art.

const ABYSS := Color("#060b12")
const MEMORY_TINT := Color(0.42, 0.52, 0.66, 1.0)
const GAS_COLOR := Color(0.86, 0.73, 0.25)
const DOCK_ACCENT := Color("#83f5db")
const GLOWFIN_BODY := Color("#eea0cd")
const GLOWFIN_FIN := Color(0.97, 0.77, 0.89, 0.78)
const VENT_COLOR := Color("#f6be68")

var sim: ExpeditionSim
var visual_time: float = 0.0
var particles: Array[Dictionary] = []
var rings: Array[Dictionary] = []

var _glow_texture: GradientTexture2D
var _rng := RandomNumberGenerator.new()

func _ready() -> void:
	_rng.randomize()
	var gradient := Gradient.new()
	gradient.set_color(0, Color(1, 1, 1, 0.85))
	gradient.set_color(1, Color(1, 1, 1, 0.0))
	gradient.add_point(0.35, Color(1, 1, 1, 0.32))
	_glow_texture = GradientTexture2D.new()
	_glow_texture.gradient = gradient
	_glow_texture.fill = GradientTexture2D.FILL_RADIAL
	_glow_texture.fill_from = Vector2(0.5, 0.5)
	_glow_texture.fill_to = Vector2(1.0, 0.5)
	_glow_texture.width = 128
	_glow_texture.height = 128

func bind_simulation(simulation: ExpeditionSim) -> void:
	sim = simulation
	particles.clear()
	rings.clear()
	queue_redraw()

func clear_transients() -> void:
	particles.clear()
	rings.clear()

func burst_at(world_pos: Vector2, color: Color, count: int = 14, speed: float = 95.0) -> void:
	for i in range(count):
		var angle := _rng.randf() * TAU
		var velocity := Vector2.from_angle(angle) * _rng.randf_range(speed * 0.25, speed)
		var life := _rng.randf_range(0.28, 0.65)
		particles.append({
			"pos": world_pos,
			"vel": velocity,
			"life": life,
			"max_life": life,
			"color": color,
			"size": _rng.randf_range(1.5, 3.2),
		})

func spark_at(world_pos: Vector2, normal: Vector2) -> void:
	if particles.size() > 180:
		return
	var base_angle := (-normal).angle()
	var velocity := Vector2.from_angle(base_angle + _rng.randf_range(-0.9, 0.9)) * _rng.randf_range(40.0, 130.0)
	particles.append({
		"pos": world_pos,
		"vel": velocity,
		"life": 0.22,
		"max_life": 0.22,
		"color": Color("#ffd48a"),
		"size": 1.8,
	})

func ring_at(world_pos: Vector2, color: Color, max_radius: float = 48.0) -> void:
	rings.append({
		"pos": world_pos,
		"color": color,
		"life": 0.55,
		"max_life": 0.55,
		"max_radius": max_radius,
	})

func _process(delta: float) -> void:
	if sim == null:
		return
	if not sim.paused and sim.run_state == ExpeditionSim.RunState.ACTIVE:
		visual_time += delta
		for i in range(particles.size() - 1, -1, -1):
			var p := particles[i]
			p["life"] = float(p["life"]) - delta
			if float(p["life"]) <= 0.0:
				particles.remove_at(i)
				continue
			p["pos"] = (p["pos"] as Vector2) + (p["vel"] as Vector2) * delta
			p["vel"] = (p["vel"] as Vector2) * maxf(0.0, 1.0 - 3.2 * delta)
		for i in range(rings.size() - 1, -1, -1):
			rings[i]["life"] = float(rings[i]["life"]) - delta
			if float(rings[i]["life"]) <= 0.0:
				rings.remove_at(i)
		if sim.cutter_active and sim.cutter_target.x >= 0:
			spark_at(sim.cutter_hit_position, sim.heading)
	queue_redraw()

## Pure light field used by drawing and headless lighting checks.
static func light_sample(point: Vector2, ship_pos: Vector2, ship_heading: Vector2, dock_pos: Vector2) -> float:
	var ambient := 0.30
	var offset := point - ship_pos
	var dist := offset.length()
	var radial := clampf(1.0 - dist / 230.0, 0.0, 1.0)
	radial = radial * radial * 0.62
	var cone := 0.0
	if dist > 1.0 and dist < 340.0:
		var alignment := offset.normalized().dot(ship_heading)
		var cone_shape := smoothstep(0.35, 0.96, alignment)
		cone = cone_shape * pow(clampf(1.0 - dist / 340.0, 0.0, 1.0), 1.4) * 0.55
	var dock_light := 0.0
	var dock_dist := point.distance_to(dock_pos)
	if dock_dist < 150.0:
		dock_light = pow(1.0 - dock_dist / 150.0, 2.0) * 0.45
	return clampf(ambient + radial + cone + dock_light, 0.18, 1.25)

func _visible_cells() -> Array[Vector2i]:
	var grid := sim.grid
	var inv := get_global_transform_with_canvas().affine_inverse()
	var world_view: Rect2 = inv * get_viewport().get_visible_rect()
	world_view = world_view.grow(GameRules.CELL_SIZE * 2.0)
	var min_cell := grid.world_to_cell(world_view.position).clamp(Vector2i.ZERO, grid.size - Vector2i.ONE)
	var max_cell := grid.world_to_cell(world_view.end).clamp(Vector2i.ZERO, grid.size - Vector2i.ONE)
	return [min_cell, max_cell]

func _draw() -> void:
	if sim == null or sim.grid == null:
		return
	var grid := sim.grid
	var cell_size := grid.cell_size
	var bounds := _visible_cells()
	var min_cell: Vector2i = bounds[0]
	var max_cell: Vector2i = bounds[1]
	var dock_pos := grid.center(sim.layout.dock)

	# Pass 1: currently visible terrain, lit by ship lamp and dock beacon.
	for y in range(min_cell.y, max_cell.y + 1):
		for x in range(min_cell.x, max_cell.x + 1):
			var cell := Vector2i(x, y)
			var i := grid.index(cell)
			if sim.visibility.seen[i] == 0:
				continue
			var rect := Rect2(Vector2(cell) * cell_size, Vector2(cell_size, cell_size))
			var light := light_sample(rect.get_center(), sim.ship_position, sim.heading, dock_pos)
			var mat := grid.material[i]
			if mat == CavernGrid.Mat.FLOOR:
				_draw_floor(rect, cell, light)
				_draw_gas(rect, cell, light)
			else:
				_draw_wall(rect, cell, mat, grid.durability_ratio(cell), light)

	# Pass 2: fog and explored memory. Drawing after lighting masks light bleed
	# around corners while preserving charted passages in cool low light.
	for y in range(min_cell.y, max_cell.y + 1):
		for x in range(min_cell.x, max_cell.x + 1):
			var cell := Vector2i(x, y)
			var i := grid.index(cell)
			var rect := Rect2(Vector2(cell) * cell_size, Vector2(cell_size, cell_size))
			if sim.visibility.explored[i] == 0:
				draw_rect(rect, ABYSS)
			elif sim.visibility.seen[i] == 0:
				var known := sim.visibility.mapped_material[i]
				var def := sim.material_def(known)
				var base := def.base_color if def != null else ABYSS
				var col := base * MEMORY_TINT * 0.42
				col.a = 1.0
				draw_rect(rect, col)
				if known != CavernGrid.Mat.FLOOR:
					_draw_memory_rim(rect, cell, known)

	# Pass 3: world entities visible in line of sight.
	if sim.visibility.is_seen(grid, sim.layout.dock):
		_draw_dock(dock_pos)
	for vent in sim.layout.vents:
		if sim.visibility.is_seen(grid, vent):
			_draw_vent(grid.center(vent), vent)
	var nearby_grazer := sim.nearest_field_grazer(GameRules.RESCUE_RANGE * 1.9)
	for grazer in sim.wildlife:
		if grazer.status != WildlifeState.Status.FIELD:
			continue
		var cell := grid.world_to_cell(grazer.position)
		if grid.inside(cell) and sim.visibility.seen[grid.index(cell)] == 1:
			_draw_glowfin(grazer, grazer == nearby_grazer)

	# Pass 4: transient effects, cutter and ship.
	for ring in rings:
		var t := 1.0 - float(ring["life"]) / float(ring["max_life"])
		var col: Color = ring["color"]
		col.a = (1.0 - t) * 0.85
		draw_arc(ring["pos"], lerpf(8.0, float(ring["max_radius"]), t), 0.0, TAU, 40, col, 2.0, true)
	for p in particles:
		var col: Color = p["color"]
		col.a = clampf(float(p["life"]) / float(p["max_life"]), 0.0, 1.0)
		draw_circle(p["pos"], float(p["size"]), col)

	if sim.cutter_active:
		_draw_cutter()
	_draw_ship()
	if sim.cutter_target.x >= 0 and sim.cutter_active and grid.is_cuttable(sim.cutter_target):
		var ratio := grid.durability_ratio(sim.cutter_target)
		draw_arc(sim.cutter_hit_position, 9.0, -PI * 0.5, -PI * 0.5 + TAU * (1.0 - ratio), 24, Color("#ffd48a"), 2.0, true)

func _draw_floor(rect: Rect2, cell: Vector2i, light: float) -> void:
	var def := sim.material_def(CavernGrid.Mat.FLOOR)
	var variation := 0.96 if (cell.x + cell.y) % 2 == 0 else 1.03
	var col := def.base_color * (light * variation)
	col.a = 1.0
	draw_rect(rect, col)
	# Contact shadows from adjacent solid tiles give the tunnels depth.
	var shadow := Color(0.02, 0.05, 0.08, 0.42 * clampf(light, 0.3, 1.0))
	if sim.grid.is_solid_cell(cell + Vector2i.LEFT):
		draw_rect(Rect2(rect.position, Vector2(4.0, rect.size.y)), shadow)
	if sim.grid.is_solid_cell(cell + Vector2i.UP):
		draw_rect(Rect2(rect.position, Vector2(rect.size.x, 4.0)), shadow)

func _draw_wall(rect: Rect2, cell: Vector2i, mat: int, ratio: float, light: float) -> void:
	var def := sim.material_def(mat)
	if def == null:
		return
	var hash_value := absi((cell.x * 73856093) ^ (cell.y * 19349663))
	var shade := 0.93 + float(hash_value % 13) * 0.01
	var col := def.base_color * (light * shade)
	col.a = 1.0
	draw_rect(rect, col)

	var rim := def.rim_color * light
	rim.a = 0.85
	var thickness := 3.0 if mat == CavernGrid.Mat.BEDROCK else 2.0
	if not sim.grid.is_solid_cell(cell + Vector2i.LEFT):
		draw_rect(Rect2(rect.position, Vector2(thickness, rect.size.y)), rim)
	if not sim.grid.is_solid_cell(cell + Vector2i.RIGHT):
		draw_rect(Rect2(Vector2(rect.end.x - thickness, rect.position.y), Vector2(thickness, rect.size.y)), rim)
	if not sim.grid.is_solid_cell(cell + Vector2i.UP):
		draw_rect(Rect2(rect.position, Vector2(rect.size.x, thickness)), rim)
	if not sim.grid.is_solid_cell(cell + Vector2i.DOWN):
		draw_rect(Rect2(Vector2(rect.position.x, rect.end.y - thickness), Vector2(rect.size.x, thickness)), rim)

	var detail := def.rim_color * (light * 0.55)
	detail.a = 0.55
	var ox := float((hash_value >> 3) % 9) + 4.0
	var oy := float((hash_value >> 7) % 9) + 4.0
	match mat:
		CavernGrid.Mat.SHALE:
			draw_line(rect.position + Vector2(ox, oy + 8.0), rect.position + Vector2(ox + 15.0, oy + 2.0), detail, 1.0)
			draw_line(rect.position + Vector2(ox - 2.0, oy + 15.0), rect.position + Vector2(ox + 12.0, oy + 10.0), detail, 1.0)
		CavernGrid.Mat.SINTER:
			var facet := PackedVector2Array([
				rect.position + Vector2(ox, oy),
				rect.position + Vector2(ox + 8.0, oy + 3.0),
				rect.position + Vector2(ox + 4.0, oy + 10.0),
			])
			draw_colored_polygon(facet, detail)
		CavernGrid.Mat.BEDROCK:
			var inset := rect.grow(-6.0)
			draw_rect(inset, detail, false, 1.0)

	if ratio < 0.999:
		var damage := 1.0 - ratio
		var crack := Color(1.0, 0.78, 0.42, 0.35 + 0.6 * damage)
		var c := rect.get_center()
		draw_polyline(PackedVector2Array([
			rect.position + Vector2(3.0, 8.0), c + Vector2(-3.0, -2.0), c + Vector2(4.0, 3.0), rect.end - Vector2(4.0, 5.0)
		]), crack, 1.5, true)
		if damage > 0.45:
			draw_polyline(PackedVector2Array([
				Vector2(rect.end.x - 5.0, rect.position.y + 2.0), c + Vector2(2.0, -5.0), c + Vector2(-4.0, 1.0), Vector2(rect.position.x + 2.0, rect.end.y - 6.0)
			]), crack, 1.5, true)

func _draw_memory_rim(rect: Rect2, cell: Vector2i, known: int) -> void:
	var rim := Color(0.24, 0.30, 0.40, 0.45)
	for offset in CavernGrid.CARDINALS:
		var neighbor := cell + offset
		if not sim.grid.inside(neighbor):
			continue
		var ni := sim.grid.index(neighbor)
		var neighbor_known: int = sim.visibility.mapped_material[ni]
		if sim.visibility.explored[ni] == 1 and neighbor_known == CavernGrid.Mat.FLOOR and known != CavernGrid.Mat.FLOOR:
			match offset:
				Vector2i.LEFT:
					draw_line(rect.position, rect.position + Vector2(0, rect.size.y), rim, 1.0)
				Vector2i.RIGHT:
					draw_line(Vector2(rect.end.x, rect.position.y), rect.end, rim, 1.0)
				Vector2i.UP:
					draw_line(rect.position, Vector2(rect.end.x, rect.position.y), rim, 1.0)
				Vector2i.DOWN:
					draw_line(Vector2(rect.position.x, rect.end.y), rect.end, rim, 1.0)

func _corner_gas(grid: CavernGrid, vertex: Vector2i) -> float:
	# Average the up-to-four open cells meeting at a grid vertex for smooth haze.
	var sum := 0.0
	var weight := 0.0
	for dy in range(-1, 1):
		for dx in range(-1, 1):
			var cell := vertex + Vector2i(dx, dy)
			if grid.inside(cell) and not grid.is_solid_cell(cell):
				sum += sim.gas.concentration[grid.index(cell)]
				weight += 1.0
	return sum / weight if weight > 0.0 else 0.0

func _draw_gas(rect: Rect2, cell: Vector2i, light: float) -> void:
	var grid := sim.grid
	var g00 := _corner_gas(grid, cell)
	var g10 := _corner_gas(grid, cell + Vector2i(1, 0))
	var g01 := _corner_gas(grid, cell + Vector2i(0, 1))
	var g11 := _corner_gas(grid, cell + Vector2i(1, 1))
	var gc := sim.gas.concentration[grid.index(cell)]
	if maxf(maxf(g00, g10), maxf(g01, g11)) < 0.015 and gc < 0.015:
		return
	var pulse := 0.94 + 0.06 * sin(visual_time * 1.8 + float(cell.x) * 0.7 + float(cell.y) * 0.5)
	var half := rect.size.x * 0.5
	for sy in range(2):
		for sx in range(2):
			var u := float(sx) * 0.5
			var v := float(sy) * 0.5
			var bilinear := lerpf(lerpf(g00, g10, u), lerpf(g01, g11, u), v)
			var concentration := lerpf(gc, bilinear, 0.75)
			if concentration < 0.012:
				continue
			var col := GAS_COLOR
			col.a = clampf(concentration * 0.58 * pulse * clampf(light + 0.15, 0.35, 1.0), 0.0, 0.72)
			draw_rect(Rect2(rect.position + Vector2(sx * half, sy * half), Vector2(half + 0.5, half + 0.5)), col)

func _draw_dock(pos: Vector2) -> void:
	var pulse := 0.5 + 0.5 * sin(visual_time * 2.6)
	_draw_glow(pos, 190.0, Color(0.35, 0.95, 0.82, 0.22 + 0.08 * pulse))
	var outer := _regular_polygon(pos, 30.0, 8, PI / 8.0)
	draw_colored_polygon(outer, Color("#153842"))
	draw_polyline(_closed(outer), Color("#2f6c78"), 2.0, true)
	var inner := _regular_polygon(pos, 21.0, 8, PI / 8.0)
	draw_polyline(_closed(inner), DOCK_ACCENT * Color(1, 1, 1, 0.75), 1.5, true)
	for arm in range(4):
		var angle := float(arm) * PI * 0.5 + visual_time * 0.8
		draw_arc(pos, 26.0, angle, angle + 0.55, 10, DOCK_ACCENT, 2.5, true)
	draw_circle(pos, 7.0 + pulse * 1.5, Color("#2d6470"))
	draw_circle(pos, 3.5, DOCK_ACCENT)
	var safe := sim.delivered_count()
	for i in range(GameRules.WILDLIFE_COUNT):
		var angle := -PI * 0.75 + float(i) * (PI * 0.5)
		var pip := pos + Vector2.from_angle(angle) * 15.5
		draw_circle(pip, 2.6, GLOWFIN_BODY if i < safe else Color("#27505c"))

func _draw_vent(pos: Vector2, cell: Vector2i) -> void:
	_draw_glow(pos, 70.0, Color(0.96, 0.68, 0.30, 0.22))
	var star := PackedVector2Array()
	for i in range(12):
		var radius := 11.0 if i % 2 == 0 else 5.0
		star.append(pos + Vector2.from_angle(float(i) * TAU / 12.0) * radius)
	draw_colored_polygon(star, Color("#3d2b25"))
	draw_circle(pos, 4.5 + sin(visual_time * 5.0 + cell.x) * 1.0, VENT_COLOR)
	for mote in range(4):
		var phase := fposmod(visual_time * 0.7 + float(mote) * 0.25 + float(cell.y) * 0.13, 1.0)
		var drift := Vector2(sin(phase * 5.0 + mote) * 7.0, -phase * 22.0)
		var col := VENT_COLOR
		col.a = (1.0 - phase) * 0.75
		draw_circle(pos + drift, 1.8 + phase * 1.5, col)

func _draw_glowfin(grazer: WildlifeState, highlighted: bool) -> void:
	var bob := sin(visual_time * 3.0 + grazer.phase) * 2.0
	var pos := grazer.position + Vector2(0.0, bob)
	_draw_glow(pos, 52.0, Color(0.95, 0.58, 0.80, 0.22))
	var sway := sin(visual_time * 2.2 + grazer.phase) * 0.35
	var flap := sin(visual_time * 5.5 + grazer.phase) * 2.5
	draw_set_transform(pos, sway, Vector2.ONE)
	var tail := PackedVector2Array([Vector2(-7, 0), Vector2(-15, -5), Vector2(-13, 0), Vector2(-15, 5)])
	draw_colored_polygon(tail, GLOWFIN_FIN)
	draw_colored_polygon(PackedVector2Array([Vector2(-2, -3), Vector2(-8, -11 - flap), Vector2(5, -4)]), GLOWFIN_FIN)
	draw_colored_polygon(PackedVector2Array([Vector2(-2, 3), Vector2(-8, 11 + flap), Vector2(5, 4)]), GLOWFIN_FIN)
	draw_circle(Vector2.ZERO, 8.5, GLOWFIN_BODY)
	draw_circle(Vector2(2.5, 0.0), 5.0, Color("#f8c4e2"))
	draw_circle(Vector2(5.0, -2.0), 2.2, Color("#fff2d8"))
	draw_circle(Vector2(5.6, -2.0), 1.0, Color("#2b1830"))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if highlighted:
		var in_range := sim.ship_position.distance_to(grazer.position) <= GameRules.RESCUE_RANGE
		var col := DOCK_ACCENT if in_range and sim.carried_count() < sim.cargo_capacity() else Color("#ffcd77")
		col.a = 0.55 + 0.35 * sin(visual_time * 6.0)
		draw_arc(grazer.position, 16.0, 0.2, 1.2, 8, col, 1.8, true)
		draw_arc(grazer.position, 16.0, PI + 0.2, PI + 1.2, 8, col, 1.8, true)
		draw_arc(grazer.position, 16.0, PI * 0.5 + 0.4, PI * 0.5 + 1.0, 8, col, 1.8, true)
		draw_arc(grazer.position, 16.0, PI * 1.5 + 0.4, PI * 1.5 + 1.0, 8, col, 1.8, true)

func _draw_cutter() -> void:
	var start := sim.ship_position + sim.heading * 15.0
	var finish := sim.ship_position + sim.heading * 54.0
	var blocked := false
	if sim.cutter_target.x >= 0:
		finish = sim.cutter_hit_position
		blocked = not sim.grid.is_cuttable(sim.cutter_target)
	var flicker := 0.85 + 0.15 * sin(visual_time * 55.0)
	var core := Color("#fff1cf") if not blocked else Color("#ff9d8a")
	draw_line(start, finish, Color(1.0, 0.72, 0.32, 0.22 * flicker), 7.0, true)
	draw_line(start, finish, Color(1.0, 0.80, 0.45, 0.85 * flicker), 2.5, true)
	if sim.cutter_target.x >= 0:
		draw_circle(finish, 3.5 + flicker, core)

func _draw_ship() -> void:
	var pos := sim.ship_position
	var ship := sim.current_ship()
	var angle := sim.heading.angle()
	var speed_frac := clampf(sim.ship_velocity.length() / maxf(1.0, ship.max_speed), 0.0, 1.0)
	_draw_glow(pos, 110.0, Color(0.55, 1.0, 0.92, 0.10))

	draw_set_transform(pos, angle, Vector2.ONE)
	var thrust := maxf(sim.last_thrust, speed_frac * 0.5)
	if thrust > 0.05 and sim.run_state == ExpeditionSim.RunState.ACTIVE and not sim.paused:
		var flame := 8.0 + thrust * 12.0 + sin(visual_time * 40.0) * 2.5
		draw_colored_polygon(PackedVector2Array([
			Vector2(-9, -3.5), Vector2(-9 - flame, 0.0), Vector2(-9, 3.5)
		]), Color(0.45, 0.98, 0.90, 0.45))
		draw_colored_polygon(PackedVector2Array([
			Vector2(-9, -1.8), Vector2(-9 - flame * 0.6, 0.0), Vector2(-9, 1.8)
		]), Color(0.85, 1.0, 0.96, 0.85))

	# Visible cargo pods along the hull show how many berths are occupied.
	var aboard := sim.carried_count()
	for i in range(aboard):
		var pod_pos := Vector2(-3.0 - float(i % 2) * 5.0, -6.5 if i % 2 == 0 else 6.5)
		if i == 2:
			pod_pos = Vector2(-8.5, 0.0)
		draw_circle(pod_pos, 2.4, GLOWFIN_BODY)

	var hull_poly := PackedVector2Array([
		Vector2(16, 0), Vector2(-10, 9), Vector2(-6, 0), Vector2(-10, -9)
	])
	draw_colored_polygon(hull_poly, Color("#1c3b46"))
	draw_polyline(_closed(hull_poly), ship.accent, 1.8, true)
	draw_colored_polygon(PackedVector2Array([
		Vector2(9, 0), Vector2(1, -3.2), Vector2(-2, 0), Vector2(1, 3.2)
	]), ship.accent)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	if sim.exposure_rate > 0.0:
		var warn := Color(1.0, 0.55, 0.25, 0.45 + 0.35 * sin(visual_time * 10.0))
		draw_arc(pos, 17.0, 0.0, TAU, 28, warn, 2.0, true)

func _draw_glow(center: Vector2, diameter: float, color: Color) -> void:
	var half := Vector2(diameter, diameter) * 0.5
	draw_texture_rect(_glow_texture, Rect2(center - half, Vector2(diameter, diameter)), false, color)

static func _regular_polygon(center: Vector2, radius: float, sides: int, rotation: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in range(sides):
		pts.append(center + Vector2.from_angle(rotation + TAU * float(i) / float(sides)) * radius)
	return pts

static func _closed(points: PackedVector2Array) -> PackedVector2Array:
	var copy := points.duplicate()
	if not copy.is_empty():
		copy.append(copy[0])
	return copy
