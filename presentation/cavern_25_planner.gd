class_name Cavern25Planner
extends RefCounted
## Pure ExpeditionSim -> 2.5D instance & gas-surface planner.
## Enforces exact fog/memory isolation: seen cells use live grid state, explored
## unseen cells use VisibilityField.mapped_material, unexplored cells emit nothing.

const CHUNK_SIZE := 16
const FULL_PARTICLE_CAP := 260
const LITE_PARTICLE_CAP := 110
const GAS_QUAD_TRIS: Array[int] = [0, 1, 4, 0, 4, 3, 1, 2, 5, 1, 5, 4, 3, 4, 7, 3, 7, 6, 4, 5, 8, 4, 8, 7]

const WALL_KEYS: Array[StringName] = [&"wall_bedrock", &"wall_shale", &"wall_sinter"]
const BUCKET_KEYS: Array[StringName] = [
	&"floor", &"wall_bedrock", &"wall_shale", &"wall_sinter",
	&"frost", &"cinder", &"crack", &"prop_ice", &"prop_crystal", &"prop_fungal",
]

static func sanitize_view_mode(mode: String) -> String:
	return "classic" if mode.to_lower() == "classic" else "2.5d"

static func sanitize_detail_mode(mode: String) -> String:
	var m := mode.to_lower()
	return m if m in ["auto", "full", "lite"] else "auto"

static func cycle_detail_mode(mode: String, step: int = 1) -> String:
	var modes: Array[String] = ["auto", "full", "lite"]
	var idx := maxi(0, modes.find(sanitize_detail_mode(mode)))
	return modes[posmod(idx + step, modes.size())]

static func resolve_detail(mode: String) -> String:
	match sanitize_detail_mode(mode):
		"full":
			return "full"
		"lite":
			return "lite"
		_:
			return (
				"lite"
				if (
					OS.has_feature("mobile")
					or OS.has_feature("android")
					or OS.has_feature("ios")
					or OS.has_feature("web_android")
					or OS.has_feature("web_ios")
				)
				else "full"
			)

static func particle_cap(resolved_detail: String) -> int:
	return LITE_PARTICLE_CAP if resolved_detail == "lite" else FULL_PARTICLE_CAP

static func chunk_grid(grid_size: Vector2i, chunk_size: int = CHUNK_SIZE) -> Vector2i:
	var cs := maxi(1, chunk_size)
	return Vector2i(maxi(1, ceili(float(grid_size.x) / float(cs))), maxi(1, ceili(float(grid_size.y) / float(cs))))

static func all_chunks(grid_size: Vector2i, chunk_size: int = CHUNK_SIZE) -> Array[Vector2i]:
	var dims := chunk_grid(grid_size, chunk_size)
	var out: Array[Vector2i] = []
	for cy in range(dims.y):
		for cx in range(dims.x):
			out.append(Vector2i(cx, cy))
	return out

static func chunk_for_cell(cell: Vector2i, chunk_size: int = CHUNK_SIZE) -> Vector2i:
	var cs := maxi(1, chunk_size)
	return Vector2i(maxi(0, cell.x / cs), maxi(0, cell.y / cs))

static func _chunks_in_rect(min_cell: Vector2i, max_cell: Vector2i, grid_size: Vector2i, chunk_size: int, out: Array[Vector2i]) -> void:
	var lo := min_cell.clamp(Vector2i.ZERO, grid_size - Vector2i.ONE)
	var hi := max_cell.clamp(Vector2i.ZERO, grid_size - Vector2i.ONE)
	if lo.x > hi.x or lo.y > hi.y:
		return
	var c0 := chunk_for_cell(lo, chunk_size)
	var c1 := chunk_for_cell(hi, chunk_size)
	for cy in range(c0.y, c1.y + 1):
		for cx in range(c0.x, c1.x + 1):
			var cc := Vector2i(cx, cy)
			if not out.has(cc):
				out.append(cc)

## Union of chunks overlapped by sight circles around old & new ship cells.
static func chunks_for_origins(
	old_origin: Vector2i,
	new_origin: Vector2i,
	radius: float = GameRules.SIGHT_RADIUS,
	grid_size: Vector2i = GameRules.GRID_SIZE,
	chunk_size: int = CHUNK_SIZE
) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var reach := ceili(radius) + 1
	if old_origin.x >= 0 and old_origin.y >= 0:
		_chunks_in_rect(old_origin - Vector2i(reach, reach), old_origin + Vector2i(reach, reach), grid_size, chunk_size, out)
	_chunks_in_rect(new_origin - Vector2i(reach, reach), new_origin + Vector2i(reach, reach), grid_size, chunk_size, out)
	return out

static func wall_bucket(mat: int) -> StringName:
	match mat:
		CavernGrid.Mat.BEDROCK:
			return &"wall_bedrock"
		CavernGrid.Mat.SINTER:
			return &"wall_sinter"
		CavernGrid.Mat.SHALE:
			return &"wall_shale"
		_:
			return &""

static func cell_state(sim: ExpeditionSim, cell: Vector2i) -> Dictionary:
	if sim == null or sim.grid == null or sim.visibility == null or not sim.grid.inside(cell):
		return {"mode": &"void", "mat": CavernGrid.UNKNOWN_MATERIAL, "ratio": 1.0, "frost": false, "cinder": false, "gas": 0.0}
	var grid := sim.grid
	var i := grid.index(cell)
	if sim.visibility.seen[i] == 1:
		var mat := grid.material[i]
		var solid := mat != CavernGrid.Mat.FLOOR
		var ratio := grid.durability_ratio(cell) if solid and grid.is_cuttable(cell) else 1.0
		var frost := not solid and sim.layout != null and sim.layout.frost_slicks.has(cell)
		var cinder := not solid and sim.layout != null and sim.layout.cinder_fissures.has(cell)
		var gas := sim.gas.concentration[i] if not solid and sim.gas != null and i < sim.gas.concentration.size() else 0.0
		return {"mode": &"seen", "mat": mat, "ratio": ratio, "frost": frost, "cinder": cinder, "gas": gas}
	if sim.visibility.explored[i] == 1:
		var known := sim.visibility.mapped_material[i]
		if known > CavernGrid.Mat.BEDROCK:
			return {"mode": &"void", "mat": CavernGrid.UNKNOWN_MATERIAL, "ratio": 1.0, "frost": false, "cinder": false, "gas": 0.0}
		return {"mode": &"memory", "mat": int(known), "ratio": 1.0, "frost": false, "cinder": false, "gas": 0.0}
	return {"mode": &"void", "mat": CavernGrid.UNKNOWN_MATERIAL, "ratio": 1.0, "frost": false, "cinder": false, "gas": 0.0}

## Neighbor solidity derived strictly from fog-visible knowledge (seen live state,
## else mapped memory, else unknown). Out-of-sight terrain edits can never leak
## into either seen-boundary or memory chunk ambient occlusion.
static func _solid_for_mode(sim: ExpeditionSim, cell: Vector2i, _memory: bool) -> bool:
	var grid := sim.grid
	if not grid.inside(cell):
		return true
	var ni := grid.index(cell)
	if sim.visibility.seen[ni] == 1:
		return grid.material[ni] != CavernGrid.Mat.FLOOR
	if sim.visibility.explored[ni] == 1:
		var known := sim.visibility.mapped_material[ni]
		return known != CavernGrid.Mat.FLOOR and known <= CavernGrid.Mat.BEDROCK
	return false

static func floor_ao(sim: ExpeditionSim, cell: Vector2i, memory: bool) -> float:
	var solid_count := 0
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			if dx == 0 and dy == 0:
				continue
			if _solid_for_mode(sim, cell + Vector2i(dx, dy), memory):
				solid_count += 1
	return clampf(1.0 - float(solid_count) * 0.065, 0.62, 1.0)

static func _tinted(base: Color, tint: Color, mul: float) -> Color:
	var c := base * tint
	c = Color(c.r * mul, c.g * mul, c.b * mul, 1.0)
	return Color(clampf(c.r, 0.0, 1.0), clampf(c.g, 0.0, 1.0), clampf(c.b, 0.0, 1.0), 1.0)

static func plan_chunk(
	sim: ExpeditionSim,
	chunk_coord: Vector2i,
	resolved_detail: String = "full",
	chunk_size: int = CHUNK_SIZE
) -> Dictionary:
	var buckets: Dictionary = {}
	for key in BUCKET_KEYS:
		buckets[key] = []
	if sim == null or sim.grid == null or sim.biome == null:
		return buckets
	var grid := sim.grid
	var biome := sim.biome
	var salt := sim.seed_value
	var cs := maxi(1, chunk_size)
	var x0 := chunk_coord.x * cs
	var y0 := chunk_coord.y * cs
	var x1 := mini(grid.size.x, x0 + cs)
	var y1 := mini(grid.size.y, y0 + cs)
	var full := resolved_detail == "full"

	for y in range(maxi(0, y0), y1):
		for x in range(maxi(0, x0), x1):
			var cell := Vector2i(x, y)
			var st := cell_state(sim, cell)
			var mode: StringName = st["mode"]
			if mode == &"void":
				continue
			var mat: int = st["mat"]
			var memory := mode == &"memory"
			var center := grid.center(cell)
			var def := sim.material_def(mat)
			var shade := 0.93 + Cavern25Math.unit_hash(cell, 1, salt) * 0.12

			if mat == CavernGrid.Mat.FLOOR:
				var jitter := (Cavern25Math.unit_hash(cell, 0, salt) - 0.5) * 2.0 * Cavern25Math.FLOOR_BEVEL_JITTER
				var ao := floor_ao(sim, cell, memory)
				var fcol: Color
				if memory:
					var floor_def := sim.material_def(CavernGrid.Mat.FLOOR)
					var fbase := floor_def.base_color if floor_def != null else biome.floor_color
					fcol = _tinted(_tinted(fbase, biome.wall_tint, 1.0), biome.memory_tint, 0.42 * ao)
				else:
					var parity := 0.97 if (cell.x + cell.y) % 2 == 0 else 1.03
					fcol = _tinted(biome.floor_color, Color.WHITE, ao * shade * parity)
				(buckets[&"floor"] as Array).append({
					"transform": Transform3D(Basis.IDENTITY, Vector3(center.x, jitter, center.y)),
					"color": fcol, "cell": cell, "height": 0.0,
				})
				if not memory and bool(st["frost"]):
					var yaw := float(Cavern25Math.cell_hash(cell, salt) % 4) * PI * 0.5
					(buckets[&"frost"] as Array).append({
						"transform": Transform3D(Basis(Vector3.UP, yaw), Vector3(center.x, jitter + 0.04, center.y)),
						"color": Color(0.80, 0.95, 1.0, 0.62), "cell": cell, "height": 0.0,
					})
				if not memory and bool(st["cinder"]):
					var cyaw := float((Cavern25Math.cell_hash(cell, salt) >> 2) % 4) * PI * 0.5
					(buckets[&"cinder"] as Array).append({
						"transform": Transform3D(Basis(Vector3.UP, cyaw), Vector3(center.x, jitter + 0.06, center.y)),
						"color": Color(1.0, 0.58, 0.26, 0.95), "cell": cell, "height": 0.0,
					})
				continue

			var bucket := wall_bucket(mat)
			if bucket == &"" or def == null:
				continue
			var ratio: float = st["ratio"]
			var h := Cavern25Math.height_for_material(mat)
			var wcol: Color
			if memory:
				wcol = _tinted(_tinted(def.base_color, biome.wall_tint, 1.0), biome.memory_tint, 0.42)
			else:
				var damage_dim := 1.0 - (1.0 - ratio) * 0.16
				wcol = _tinted(def.base_color, biome.wall_tint, shade * damage_dim)
			(buckets[bucket] as Array).append({
				"transform": Transform3D(Basis.IDENTITY, Vector3(center.x, 0.0, center.y)),
				"color": wcol, "cell": cell, "height": h,
			})
			if memory:
				continue

			# Freshly exposed face direction (first open seen neighbor) for cracks/props.
			var open_dir := Vector2i.ZERO
			for off: Vector2i in [Vector2i.DOWN, Vector2i.RIGHT, Vector2i.LEFT, Vector2i.UP]:
				var nc := cell + off
				if not grid.inside(nc):
					continue
				var nst := cell_state(sim, nc)
				if nst["mode"] == &"seen" and int(nst["mat"]) == CavernGrid.Mat.FLOOR:
					open_dir = off
					break

			if ratio < 0.999:
				var dmg := 1.0 - ratio
				var ccol := Color(1.0, 0.78, 0.42, 0.35 + 0.6 * dmg)
				var crack_yaw := float(Cavern25Math.cell_hash(cell, salt) % 4) * PI * 0.5
				(buckets[&"crack"] as Array).append({
					"transform": Transform3D(Basis(Vector3.UP, crack_yaw), Vector3(center.x, h + 0.15, center.y)),
					"color": ccol, "cell": cell, "height": h,
				})
				if open_dir != Vector2i.ZERO:
					var face_pos := Vector3(center.x + float(open_dir.x) * 16.12, h * 0.35, center.y + float(open_dir.y) * 16.12)
					var fbasis: Basis
					if open_dir == Vector2i.DOWN:
						fbasis = Basis(Vector3.RIGHT, PI * 0.5)
					elif open_dir == Vector2i.UP:
						fbasis = Basis(Vector3.RIGHT, -PI * 0.5)
					elif open_dir == Vector2i.RIGHT:
						fbasis = Basis(Vector3.UP, PI * 0.5) * Basis(Vector3.RIGHT, PI * 0.5)
					else:
						fbasis = Basis(Vector3.UP, -PI * 0.5) * Basis(Vector3.RIGHT, PI * 0.5)
					(buckets[&"crack"] as Array).append({
						"transform": Transform3D(fbasis, face_pos),
						"color": ccol, "cell": cell, "height": h,
					})

			if full and open_dir != Vector2i.ZERO and Cavern25Math.unit_hash(cell, 7, salt) < 0.42:
				var edge := Vector3(
					center.x + float(open_dir.x) * 11.5 + float(open_dir.y) * (Cavern25Math.unit_hash(cell, 8, salt) - 0.5) * 12.0,
					h - 1.0,
					center.y + float(open_dir.y) * 11.5 + float(open_dir.x) * (Cavern25Math.unit_hash(cell, 8, salt) - 0.5) * 12.0
				)
				var pyaw := Cavern25Math.unit_hash(cell, 9, salt) * TAU
				var pscale := 0.55 + Cavern25Math.unit_hash(cell, 10, salt) * 0.45
				var pbasis := Basis(Vector3.UP, pyaw).scaled(Vector3(pscale, pscale, pscale))
				var rim_tint := _tinted(def.rim_color, biome.wall_tint, 1.25)
				if String(biome.id) == "mycel":
					(buckets[&"prop_fungal"] as Array).append({
						"transform": Transform3D(pbasis, edge), "color": rim_tint, "cell": cell, "height": h,
					})
				elif String(biome.id) == "lethra":
					(buckets[&"prop_ice"] as Array).append({
						"transform": Transform3D(pbasis, edge), "color": Color(0.78, 0.94, 1.0, 1.0), "cell": cell, "height": h,
					})
				else:
					(buckets[&"prop_crystal"] as Array).append({
						"transform": Transform3D(pbasis, edge), "color": rim_tint, "cell": cell, "height": h,
					})
	return buckets

static func corner_gas(sim: ExpeditionSim, vertex: Vector2i) -> float:
	var grid := sim.grid
	var sum := 0.0
	var weight := 0.0
	for dy in range(-1, 1):
		for dx in range(-1, 1):
			var cell := vertex + Vector2i(dx, dy)
			if not grid.inside(cell):
				continue
			var i := grid.index(cell)
			if not grid.is_solid_cell(cell):
				if sim.visibility.seen[i] == 1:
					sum += sim.gas.concentration[i]
				weight += 1.0
	return sum / weight if weight > 0.0 else 0.0

## Bilinear 3×3 vertex grid per gassy seen open cell; denser gas lifts slightly
## higher above the floor while keeping the same alpha law as Classic 2D.
## Hot-path safe: corner cache + pre-sized indexed Packed*Array writes (no per-quad
## Variant arrays), keeping worst-case 10 Hz gas updates well inside a 60 Hz budget.
static func build_gas_surface(sim: ExpeditionSim, visual_time: float = 0.0) -> Dictionary:
	var empty_v := PackedVector3Array()
	if sim == null or sim.grid == null or sim.gas == null or sim.visibility == null:
		return {
			"vertices": empty_v, "normals": PackedVector3Array(),
			"colors": PackedColorArray(), "uvs": PackedVector2Array(), "indices": PackedInt32Array(),
		}
	var grid := sim.grid
	var gw := grid.size.x
	var gh := grid.size.y
	var seen: PackedByteArray = sim.visibility.seen
	var mats: PackedByteArray = grid.material
	var concs: PackedFloat64Array = sim.gas.concentration
	var cw := gw + 1
	var corners := PackedFloat32Array()
	corners.resize(cw * (gh + 1))
	corners.fill(-1.0)

	var active := PackedInt32Array()
	for y in range(gh):
		for x in range(gw):
			var i := y * gw + x
			if seen[i] == 0 or mats[i] != CavernGrid.Mat.FLOOR:
				continue
			var gc: float = concs[i] if i < concs.size() else 0.0
			if gc < 0.012:
				continue
			active.append(i)
	var count := active.size()
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	verts.resize(count * 9)
	norms.resize(count * 9)
	cols.resize(count * 9)
	uvs.resize(count * 9)
	indices.resize(count * 24)
	if count == 0:
		return {"vertices": verts, "normals": norms, "colors": cols, "uvs": uvs, "indices": indices}

	var gas_col := sim.biome.gas_color if sim.biome != null else Color(0.86, 0.73, 0.25)
	var ship := sim.ship_position
	var heading := sim.heading
	var dock_pos := grid.center(sim.layout.dock) if sim.layout != null else ship
	var half_cs := grid.cell_size * 0.5
	var pulse := 0.96 + 0.04 * sin(visual_time * 1.8)
	for k in range(count):
		var i := active[k]
		var cx := i % gw
		var cy := i / gw
		var gc: float = concs[i]
		var c00 := cy * cw + cx
		var c10 := c00 + 1
		var c01 := c00 + cw
		var c11 := c01 + 1
		var g00 := _cached_corner(corners, c00, cw, gw, gh, mats, seen, concs)
		var g10 := _cached_corner(corners, c10, cw, gw, gh, mats, seen, concs)
		var g01 := _cached_corner(corners, c01, cw, gw, gh, mats, seen, concs)
		var g11 := _cached_corner(corners, c11, cw, gw, gh, mats, seen, concs)
		var center := grid.center(Vector2i(cx, cy))
		var light := Cavern25Math.light_sample(center, ship, heading, dock_pos)
		var alpha_scale := 0.58 * pulse * clampf(light + 0.15, 0.35, 1.0)
		var ox := center.x - half_cs
		var oz := center.y - half_cs
		var vb := k * 9
		for gy in range(3):
			for gx in range(3):
				var vi := vb + gy * 3 + gx
				var conc := _grid_gas_sample(gc, g00, g10, g01, g11, gx, gy)
				var lift := 2.2 + clampf(conc, 0.0, 1.2) * 5.5
				verts[vi] = Vector3(ox + float(gx) * half_cs, lift, oz + float(gy) * half_cs)
				norms[vi] = Vector3.UP
				uvs[vi] = Vector2(float(gx) * 0.5, float(gy) * 0.5)
				var a := clampf(conc * alpha_scale, 0.0, 0.72) if conc >= 0.010 else 0.0
				cols[vi] = Color(gas_col.r, gas_col.g, gas_col.b, a)
		var ib := k * 24
		for t in range(24):
			indices[ib + t] = vb + GAS_QUAD_TRIS[t]
	return {"vertices": verts, "normals": norms, "colors": cols, "uvs": uvs, "indices": indices}
static func _cached_corner(
	corners: PackedFloat32Array, cid: int, cw: int, gw: int, gh: int,
	mats: PackedByteArray, seen: PackedByteArray, concs: PackedFloat64Array
) -> float:
	var cached := corners[cid]
	if cached >= 0.0:
		return cached
	var vx := cid % cw
	var vy := cid / cw
	var sum := 0.0
	var weight := 0.0
	for dy in range(-1, 1):
		var ny := vy + dy
		if ny < 0 or ny >= gh:
			continue
		for dx in range(-1, 1):
			var nx := vx + dx
			if nx < 0 or nx >= gw:
				continue
			var ni := ny * gw + nx
			if mats[ni] == CavernGrid.Mat.FLOOR:
				if seen[ni] == 1:
					sum += concs[ni]
				weight += 1.0
	var value := sum / weight if weight > 0.0 else 0.0
	corners[cid] = value
	return value

static func _grid_gas_sample(gc: float, g00: float, g10: float, g01: float, g11: float, gx: int, gy: int) -> float:
	if gx == 1 and gy == 1:
		return gc
	if gx == 0 and gy == 0:
		return lerpf(gc, g00, 0.75)
	if gx == 2 and gy == 0:
		return lerpf(gc, g10, 0.75)
	if gx == 0 and gy == 2:
		return lerpf(gc, g01, 0.75)
	if gx == 2 and gy == 2:
		return lerpf(gc, g11, 0.75)
	if gy == 0:
		return lerpf(gc, lerpf(g00, g10, 0.5), 0.75)
	if gy == 2:
		return lerpf(gc, lerpf(g01, g11, 0.5), 0.75)
	if gx == 0:
		return lerpf(gc, lerpf(g00, g01, 0.5), 0.75)
	return lerpf(gc, lerpf(g10, g11, 0.5), 0.75)
