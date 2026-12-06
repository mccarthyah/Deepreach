class_name CavernView
extends Node2D
## World-space presentation for ExpeditionSim. Reads simulation state without
## mutating it; owns visual-only particles, biome palettes, hazard overlays,
## lamp falloff, sonar wave and geometric wildlife silhouettes.

const ABYSS := Color("#060b12")
const DOCK_ACCENT := Color("#83f5db")
const VENT_COLOR := Color("#f6be68")
const FROST_COLOR := Color(0.66, 0.93, 1.0)
const CINDER_COLOR := Color(1.0, 0.48, 0.22)
const POD_COLOR := Color(0.78, 0.58, 1.0)
const POD_CORE := Color(0.62, 1.0, 0.80)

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
	var velocity := Vector2.from_angle((-normal).angle() + _rng.randf_range(-0.9, 0.9)) * _rng.randf_range(40.0, 130.0)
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
		if sim.cutter_active and (sim.cutter_target.x >= 0 or sim.cutter_pod_index >= 0):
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
	var biome := sim.biome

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
				_draw_floor(rect, cell, light, biome)
				_draw_floor_hazard(rect, cell, light)
				_draw_gas(rect, cell, light, biome.gas_color)
			else:
				_draw_wall(rect, cell, mat, grid.durability_ratio(cell), light, biome.wall_tint)

	for y in range(min_cell.y, max_cell.y + 1):
		for x in range(min_cell.x, max_cell.x + 1):
			var cell := Vector2i(x, y)
			var i := grid.index(cell)
			var rect := Rect2(Vector2(cell) * cell_size, Vector2(cell_size, cell_size))
			if sim.visibility.explored[i] == 0:
				draw_rect(rect, biome.abyss_color)
			elif sim.visibility.seen[i] == 0:
				var known := sim.visibility.mapped_material[i]
				var def := sim.material_def(known)
				var base := (def.base_color * biome.wall_tint) if def != null else biome.abyss_color
				var col := base * biome.memory_tint * 0.42
				col.a = 1.0
				draw_rect(rect, col)
				if known != CavernGrid.Mat.FLOOR:
					_draw_memory_rim(rect, cell, known)

	if sim.visibility.is_seen(grid, sim.layout.dock):
		_draw_dock(dock_pos)
	for vent in sim.layout.vents:
		if sim.visibility.is_seen(grid, vent):
			_draw_vent(grid.center(vent), vent)
	for i in range(sim.pods.size()):
		var pod := sim.pods[i]
		var cell: Vector2i = pod["cell"]
		if bool(pod["intact"]) and grid.inside(cell) and sim.visibility.seen[grid.index(cell)] == 1:
			_draw_spore_pod(grid.center(cell), pod, i == sim.cutter_pod_index)

	var nearby_grazer := sim.nearest_field_grazer(GameRules.RESCUE_RANGE * 1.9)
	for grazer in sim.wildlife:
		if grazer.status != WildlifeState.Status.FIELD:
			continue
		var cell := grid.world_to_cell(grazer.position)
		if grid.inside(cell) and sim.visibility.seen[grid.index(cell)] == 1:
			_draw_animal(grazer, grazer == nearby_grazer)

	for ring in rings:
		var t := 1.0 - float(ring["life"]) / float(ring["max_life"])
		var col: Color = ring["color"]
		col.a = (1.0 - t) * 0.85
		draw_arc(ring["pos"], lerpf(8.0, float(ring["max_radius"]), t), 0.0, TAU, 40, col, 2.0, true)
	for p in particles:
		var col: Color = p["color"]
		col.a = clampf(float(p["life"]) / float(p["max_life"]), 0.0, 1.0)
		draw_circle(p["pos"], float(p["size"]), col)

	_draw_sonar()
	if sim.cutter_active:
		_draw_cutter()
	_draw_ship()
	if sim.cutter_target.x >= 0 and sim.cutter_active and grid.is_cuttable(sim.cutter_target):
		var ratio := grid.durability_ratio(sim.cutter_target)
		draw_arc(sim.cutter_hit_position, 9.0, -PI * 0.5, -PI * 0.5 + TAU * (1.0 - ratio), 24, Color("#ffd48a"), 2.0, true)
	if sim.cutter_pod_index >= 0 and sim.cutter_pod_index < sim.pods.size():
		var pod := sim.pods[sim.cutter_pod_index]
		var progress := clampf(float(pod["progress"]) / GameRules.POD_DISARM_TIME, 0.0, 1.0)
		draw_arc(sim.cutter_hit_position, 12.0, -PI * 0.5, -PI * 0.5 + TAU * progress, 24, POD_CORE, 2.0, true)

func _draw_floor(rect: Rect2, cell: Vector2i, light: float, biome: BiomeDef) -> void:
	var variation := 0.96 if (cell.x + cell.y) % 2 == 0 else 1.03
	var col := biome.floor_color * (light * variation)
	col.a = 1.0
	draw_rect(rect, col)
	var shadow := Color(0.02, 0.05, 0.08, 0.42 * clampf(light, 0.3, 1.0))
	if sim.grid.is_solid_cell(cell + Vector2i.LEFT):
		draw_rect(Rect2(rect.position, Vector2(4.0, rect.size.y)), shadow)
	if sim.grid.is_solid_cell(cell + Vector2i.UP):
		draw_rect(Rect2(rect.position, Vector2(rect.size.x, 4.0)), shadow)

func _draw_floor_hazard(rect: Rect2, cell: Vector2i, light: float) -> void:
	var c := rect.get_center()
	if sim.layout.frost_slicks.has(cell):
		var col := FROST_COLOR * clampf(light, 0.45, 1.0)
		col.a = 0.20
		draw_rect(rect.grow(-2.0), col)
		var glint := Color(FROST_COLOR, 0.55 * clampf(light, 0.4, 1.0))
		draw_line(c + Vector2(-10, 5), c + Vector2(4, -7), glint, 1.2, true)
		draw_line(c + Vector2(-2, 8), c + Vector2(10, -2), glint, 1.0, true)
	if sim.layout.cinder_fissures.has(cell):
		var pulse := 0.65 + 0.35 * sin(visual_time * 4.0 + float(cell.x))
		_draw_glow(c, 48.0, Color(CINDER_COLOR, 0.25 * pulse))
		var crack := Color(CINDER_COLOR, 0.85 * pulse)
		draw_polyline(PackedVector2Array([
			rect.position + Vector2(2, 22), c + Vector2(-4, 3), c + Vector2(3, -2), rect.position + Vector2(27, 6)
		]), crack, 2.2, true)
		draw_line(c + Vector2(-3, 2), c + Vector2(-9, -8), crack, 1.4, true)

func _draw_wall(rect: Rect2, cell: Vector2i, mat: int, ratio: float, light: float, tint: Color) -> void:
	var def := sim.material_def(mat)
	if def == null:
		return
	var hash_value := absi((cell.x * 73856093) ^ (cell.y * 19349663))
	var shade := 0.93 + float(hash_value % 13) * 0.01
	var base := def.base_color * tint
	base.a = 1.0
	var col := base * (light * shade)
	col.a = 1.0
	draw_rect(rect, col)

	var rim_base := def.rim_color * tint
	rim_base.a = 1.0
	var rim := rim_base * light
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

	var detail := rim_base * (light * 0.55)
	detail.a = 0.55
	var ox := float((hash_value >> 3) % 9) + 4.0
	var oy := float((hash_value >> 7) % 9) + 4.0
	match mat:
		CavernGrid.Mat.SHALE:
			draw_line(rect.position + Vector2(ox, oy + 8.0), rect.position + Vector2(ox + 15.0, oy + 2.0), detail, 1.0)
			draw_line(rect.position + Vector2(ox - 2.0, oy + 15.0), rect.position + Vector2(ox + 12.0, oy + 10.0), detail, 1.0)
		CavernGrid.Mat.SINTER:
			draw_colored_polygon(PackedVector2Array([
				rect.position + Vector2(ox, oy),
				rect.position + Vector2(ox + 8.0, oy + 3.0),
				rect.position + Vector2(ox + 4.0, oy + 10.0),
			]), detail)
		CavernGrid.Mat.BEDROCK:
			draw_rect(rect.grow(-6.0), detail, false, 1.0)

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
		if sim.visibility.explored[ni] == 1 and sim.visibility.mapped_material[ni] == CavernGrid.Mat.FLOOR and known != CavernGrid.Mat.FLOOR:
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
	var sum := 0.0
	var weight := 0.0
	for dy in range(-1, 1):
		for dx in range(-1, 1):
			var cell := vertex + Vector2i(dx, dy)
			if grid.inside(cell) and not grid.is_solid_cell(cell):
				sum += sim.gas.concentration[grid.index(cell)]
				weight += 1.0
	return sum / weight if weight > 0.0 else 0.0

func _draw_gas(rect: Rect2, cell: Vector2i, light: float, gas_color: Color) -> void:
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
			var col := gas_color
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
	var total := sim.required_deliveries
	for i in range(total):
		var angle := -PI * 0.85 + (float(i) / maxf(1.0, float(maxi(1, total - 1)))) * PI * 1.7
		var pip := pos + Vector2.from_angle(angle) * 15.5
		var col := Color("#27505c")
		if i < safe and i < sim.wildlife.size():
			col = sim.wildlife[i].definition().body_color if sim.wildlife[i].status == WildlifeState.Status.DELIVERED else DOCK_ACCENT
		draw_circle(pip, 2.4, col)

func _draw_vent(pos: Vector2, cell: Vector2i) -> void:
	_draw_glow(pos, 70.0, Color(0.96, 0.68, 0.30, 0.22))
	if sim.surge_telegraph:
		var period_phase := sim.surge_progress()
		var period := float(maxi(1, sim.biome.surge_period_ticks))
		var warn_span := float(GameRules.SURGE_TELEGRAPH_TICKS + GameRules.SURGE_ERUPT_TICKS) / period
		var erupt_span := float(GameRules.SURGE_ERUPT_TICKS) / period
		var t := clampf((period_phase - (1.0 - warn_span)) / (warn_span - erupt_span), 0.0, 1.0)
		draw_arc(pos, lerpf(56.0, 18.0, t), 0.0, TAU, 32, Color(1.0, 0.62, 0.25, 0.45 + 0.45 * t), 2.0, true)
	if sim.surge_erupting:
		var wave := fposmod(visual_time * 2.4, 1.0)
		_draw_glow(pos, 180.0, Color(1.0, 0.48, 0.18, 0.35))
		draw_arc(pos, lerpf(18.0, GameRules.SURGE_RADIUS, wave), 0.0, TAU, 40, Color(1.0, 0.55, 0.22, (1.0 - wave) * 0.85), 2.5, true)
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

func _draw_spore_pod(pos: Vector2, pod: Dictionary, targeted: bool) -> void:
	var pulse := 0.5 + 0.5 * sin(visual_time * 3.4 + pos.x * 0.05)
	_draw_glow(pos, 48.0, Color(POD_COLOR, 0.20 + 0.10 * pulse))
	draw_line(pos + Vector2(0, 9), pos + Vector2(0, 2), Color(0.35, 0.55, 0.48), 2.0)
	for leaf in [-1.0, 1.0]:
		draw_colored_polygon(PackedVector2Array([
			pos + Vector2(0, 7), pos + Vector2(leaf * 7.0, 5.0), pos + Vector2(leaf * 3.0, 9.0)
		]), Color(0.30, 0.48, 0.44))
	draw_circle(pos + Vector2(0, -1), 5.5 + pulse * 0.8, POD_COLOR)
	draw_circle(pos + Vector2(0, -1), 2.6, POD_CORE)
	if targeted:
		draw_arc(pos, 12.0, 0.0, TAU, 24, Color(POD_CORE, 0.8), 1.4, true)

func _draw_animal(grazer: WildlifeState, highlighted: bool) -> void:
	var def := grazer.definition()
	var bob := sin(visual_time * 3.0 + grazer.phase) * 2.0
	var pos := grazer.position + Vector2(0.0, bob)
	var fleeing := grazer.flee_cooldown > 0.0
	_draw_glow(pos, def.body_radius * 6.0, Color(def.body_color, 0.22))
	var flap_speed := 11.0 if fleeing else 5.5
	var flap := sin(visual_time * flap_speed + grazer.phase) * 2.5
	draw_set_transform(pos, grazer.facing, Vector2.ONE)
	match grazer.archetype:
		WildlifeDef.Archetype.DARTLING:
			draw_colored_polygon(PackedVector2Array([
				Vector2(-6, 0), Vector2(-15, -5 - flap * 0.4), Vector2(-12, 0), Vector2(-15, 5 + flap * 0.4)
			]), def.fin_color)
			draw_colored_polygon(PackedVector2Array([
				Vector2(9, 0), Vector2(0, -5.2), Vector2(-8, -2.6), Vector2(-8, 2.6), Vector2(0, 5.2)
			]), def.body_color)
			draw_colored_polygon(PackedVector2Array([Vector2(-1, -2), Vector2(-7, -9 - flap), Vector2(4, -3)]), def.fin_color)
			draw_circle(Vector2(5.0, -1.2), 1.8, def.eye_color)
			draw_circle(Vector2(5.5, -1.2), 0.9, Color("#142438"))
		WildlifeDef.Archetype.LANTERN:
			draw_colored_polygon(PackedVector2Array([Vector2(-9, 0), Vector2(-18, -7), Vector2(-15, 0), Vector2(-18, 7)]), def.fin_color)
			draw_colored_polygon(PackedVector2Array([Vector2(-3, -6), Vector2(-11, -15 - flap), Vector2(6, -7)]), def.fin_color)
			draw_colored_polygon(PackedVector2Array([Vector2(-3, 6), Vector2(-11, 15 + flap), Vector2(6, 7)]), def.fin_color)
			draw_circle(Vector2.ZERO, def.body_radius, def.body_color)
			draw_circle(Vector2(3.0, 0.0), 7.0, def.body_color.lightened(0.22))
			draw_arc(Vector2(6, -4), 7.0, -PI * 0.7, -0.1, 10, Color("#ffe9b8"), 1.4, true)
			draw_circle(Vector2(12.0, -5.5), 2.6 + sin(visual_time * 4.0) * 0.5, Color("#fff3c4"))
			draw_circle(Vector2(5.5, -2.0), 2.4, def.eye_color)
			draw_circle(Vector2(6.2, -2.0), 1.1, Color("#332210"))
		_:
			draw_colored_polygon(PackedVector2Array([Vector2(-7, 0), Vector2(-15, -5), Vector2(-13, 0), Vector2(-15, 5)]), def.fin_color)
			draw_colored_polygon(PackedVector2Array([Vector2(-2, -3), Vector2(-8, -11 - flap), Vector2(5, -4)]), def.fin_color)
			draw_colored_polygon(PackedVector2Array([Vector2(-2, 3), Vector2(-8, 11 + flap), Vector2(5, 4)]), def.fin_color)
			draw_circle(Vector2.ZERO, def.body_radius, def.body_color)
			draw_circle(Vector2(2.5, 0.0), 5.0, def.body_color.lightened(0.22))
			draw_circle(Vector2(5.0, -2.0), 2.2, def.eye_color)
			draw_circle(Vector2(5.6, -2.0), 1.0, Color("#2b1830"))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	if fleeing:
		var warn := Color(0.75, 0.94, 1.0, 0.8)
		draw_line(pos + Vector2(0, -14), pos + Vector2(0, -20), warn, 2.0)
		draw_circle(pos + Vector2(0, -23), 1.2, warn)
	if highlighted:
		var can_board := sim.can_board(grazer)
		var col := DOCK_ACCENT if can_board else Color("#ffcd77")
		col.a = 0.55 + 0.35 * sin(visual_time * 6.0)
		var radius := def.body_radius + 8.0
		for quadrant in range(4):
			var start := float(quadrant) * PI * 0.5 + 0.25
			draw_arc(grazer.position, radius, start, start + 0.85, 8, col, 1.8, true)
		if def.berth_cost > 1:
			for slot in range(def.berth_cost):
				draw_circle(grazer.position + Vector2(-3.5 + float(slot) * 7.0, -radius - 6.0), 2.4, col)

func _draw_sonar() -> void:
	if sim.sonar_wave_age < 1.15:
		var t := sim.sonar_wave_age / 1.15
		var col := Color(DOCK_ACCENT, (1.0 - t) * 0.55)
		draw_arc(sim.ship_position, lerpf(16.0, 540.0, t), 0.0, TAU, 64, col, 1.8, true)
	if sim.sonar_active_left <= 0.0:
		return
	var fade := clampf(sim.sonar_active_left / 0.8, 0.0, 1.0)
	for ping in sim.sonar_pings():
		if bool(ping["seen"]) and float(ping["distance"]) < 250.0:
			continue
		var dir: Vector2 = ping["dir"]
		var side := dir.orthogonal()
		var base := sim.ship_position + dir * 34.0
		var col := DOCK_ACCENT if ping["kind"] == &"dock" else GameRules.wildlife_def(int(ping["archetype"])).body_color
		col.a = fade * 0.9
		draw_colored_polygon(PackedVector2Array([base + dir * 6.0, base - dir * 3.0 + side * 4.0, base - dir * 3.0 - side * 4.0]), col)

func _draw_cutter() -> void:
	var start := sim.ship_position + sim.heading * 15.0
	var finish := sim.ship_position + sim.heading * 54.0
	var pod_mode := sim.cutter_pod_index >= 0
	var blocked := false
	if pod_mode:
		finish = sim.cutter_hit_position
	elif sim.cutter_target.x >= 0:
		finish = sim.cutter_hit_position
		blocked = not sim.grid.is_cuttable(sim.cutter_target)
	var flicker := 0.85 + 0.15 * sin(visual_time * 55.0)
	var glow := Color(0.45, 1.0, 0.78, 0.25 * flicker) if pod_mode else Color(1.0, 0.72, 0.32, 0.22 * flicker)
	var mid := Color(0.62, 1.0, 0.84, 0.9 * flicker) if pod_mode else Color(1.0, 0.80, 0.45, 0.85 * flicker)
	var core := Color("#d8fff0") if pod_mode else (Color("#ff9d8a") if blocked else Color("#fff1cf"))
	draw_line(start, finish, glow, 7.0, true)
	draw_line(start, finish, mid, 2.5, true)
	if sim.cutter_target.x >= 0 or pod_mode:
		draw_circle(finish, 3.5 + flicker, core)

func _draw_ship() -> void:
	var pos := sim.ship_position
	var stats := sim.stats
	var angle := sim.heading.angle()
	var speed_frac := clampf(sim.ship_velocity.length() / maxf(1.0, stats.max_speed), 0.0, 1.0)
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

	# Show occupied berth slots along the hull with each animal's color.
	var pod_idx := 0
	for grazer in sim.wildlife:
		if grazer.status != WildlifeState.Status.ABOARD:
			continue
		for slot in range(grazer.berth_cost()):
			var pod_pos := Vector2(-2.0 - float(pod_idx / 2) * 4.5, -6.5 if pod_idx % 2 == 0 else 6.5)
			draw_circle(pod_pos, 2.2, grazer.definition().body_color)
			pod_idx += 1

	var hull_poly := PackedVector2Array([
		Vector2(16, 0), Vector2(-10, 9), Vector2(-6, 0), Vector2(-10, -9)
	])
	draw_colored_polygon(hull_poly, Color("#1c3b46"))
	draw_polyline(_closed(hull_poly), stats.accent, 1.8, true)
	draw_colored_polygon(PackedVector2Array([
		Vector2(9, 0), Vector2(1, -3.2), Vector2(-2, 0), Vector2(1, 3.2)
	]), stats.accent)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	if sim.exposure_rate > 0.0 or sim.hazard_damage_rate > 0.0:
		var warn := Color(1.0, 0.42, 0.22, 0.45 + 0.35 * sin(visual_time * 10.0)) if sim.hazard_damage_rate > 0.0 else Color(1.0, 0.68, 0.25, 0.5)
		draw_arc(pos, 17.0, 0.0, TAU, 28, warn, 2.0, true)
	elif sim.surge_in_cover:
		draw_arc(pos, 17.0, -PI * 0.8, PI * 0.8, 20, Color(DOCK_ACCENT, 0.75), 1.5, true)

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
