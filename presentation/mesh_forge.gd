class_name MeshForge
extends RefCounted
## Original procedural 3D mesh builders for Deepreach 2.5D.
## Every builder returns plain surface arrays first so headless tests can verify
## finiteness, unit normals, index bounds, clockwise front-face winding and AABBs
## without a GPU. `to_mesh()` is the thin ArrayMesh wrapper.

class Surf:
	extends RefCounted
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()

	func vertex_count() -> int:
		return vertices.size()

	func _push(p: Vector3, n: Vector3, col: Color) -> void:
		var nn := n.normalized() if n.length_squared() > 1e-10 else Vector3.UP
		vertices.append(p)
		normals.append(nn)
		colors.append(col)
		var an := nn.abs()
		if an.y >= an.x and an.y >= an.z:
			uvs.append(Vector2(p.x, p.z) * 0.0625)
		elif an.x >= an.z:
			uvs.append(Vector2(p.z, p.y) * 0.0625)
		else:
			uvs.append(Vector2(p.x, p.y) * 0.0625)

	## Adds a polygon fan oriented so (b-a)x(c-a) opposes `outward`
	## (Godot clockwise front-face convention, matching BoxMesh).
	func face(pts: Array[Vector3], outward: Vector3, col: Color, cols: Array[Color] = []) -> void:
		if pts.size() < 3:
			return
		var out_n := outward.normalized()
		if out_n.length_squared() < 0.5:
			out_n = Vector3.UP
		var flip := false
		for k in range(1, pts.size() - 1):
			var cross := (pts[k] - pts[0]).cross(pts[k + 1] - pts[0])
			if cross.length_squared() > 1e-10:
				flip = cross.dot(out_n) > 0.0
				break
		for k in range(1, pts.size() - 1):
			var order := [0, k + 1, k] if flip else [0, k, k + 1]
			var base := vertices.size()
			for idx: int in order:
				var c: Color = cols[idx] if idx < cols.size() else col
				_push(pts[idx], out_n, c)
			indices.append(base)
			indices.append(base + 1)
			indices.append(base + 2)

	## Smooth-shaded triangle with explicit vertex normals; flips winding if needed.
	func smooth_tri(a: Vector3, b: Vector3, c: Vector3, na: Vector3, nb: Vector3, nc: Vector3, ca: Color, cb: Color, cc: Color) -> void:
		var avg := (na + nb + nc)
		var cross := (b - a).cross(c - a)
		var base := vertices.size()
		if cross.dot(avg) > 0.0:
			_push(a, na, ca)
			_push(c, nc, cc)
			_push(b, nb, cb)
		else:
			_push(a, na, ca)
			_push(b, nb, cb)
			_push(c, nc, cc)
		indices.append(base)
		indices.append(base + 1)
		indices.append(base + 2)

	## Side quads + top cap (+ optional bottom cap) between matching N-point rings.
	## Rings must follow the same angular order around +Y: (cos t, y, sin t).
	func prism(bottom: Array[Vector3], top: Array[Vector3], side_col: Color, top_col: Color, top_shade: float = 1.0, cap_bottom: bool = false) -> void:
		var count := mini(bottom.size(), top.size())
		if count < 3:
			return
		var center_b := Vector3.ZERO
		var center_t := Vector3.ZERO
		for i in range(count):
			center_b += bottom[i]
			center_t += top[i]
		center_b /= float(count)
		center_t /= float(count)
		for i in range(count):
			var j := (i + 1) % count
			var mid := (bottom[i] + bottom[j]) * 0.5
			var outward := Vector3(mid.x - center_b.x, 0.0, mid.z - center_b.z)
			if outward.length_squared() < 1e-8:
				outward = (top[j] - bottom[i]).cross(top[i] - bottom[i])
			face([bottom[i], bottom[j], top[j], top[i]], outward, side_col)
		var top_cols: Array[Color] = []
		for p in top:
			var lift := 1.0 - clampf((p - center_t).length() * 0.006, 0.0, 0.08)
			top_cols.append(MeshForge._mul_rgb(top_col, top_shade * lift))
		face(top, Vector3.UP, top_col, top_cols)
		if cap_bottom:
			face(bottom, Vector3.DOWN, MeshForge._mul_rgb(side_col, 0.6))

	func ellipsoid(center: Vector3, radii: Vector3, segments: int, rings: int, col: Color, tip_col: Color = Color.TRANSPARENT) -> void:
		var seg := maxi(6, segments)
		var r_count := maxi(3, rings)
		var r_safe := Vector3(maxf(0.05, radii.x), maxf(0.05, radii.y), maxf(0.05, radii.z))
		var inv_sq := Vector3(1.0 / (r_safe.x * r_safe.x), 1.0 / (r_safe.y * r_safe.y), 1.0 / (r_safe.z * r_safe.z))
		for ri in range(r_count):
			var phi0 := PI * float(ri) / float(r_count)
			var phi1 := PI * float(ri + 1) / float(r_count)
			for si in range(seg):
				var th0 := TAU * float(si) / float(seg)
				var th1 := TAU * float(si + 1) / float(seg)
				var d00 := Vector3(sin(phi0) * cos(th0), cos(phi0), sin(phi0) * sin(th0))
				var d10 := Vector3(sin(phi1) * cos(th0), cos(phi1), sin(phi1) * sin(th0))
				var d11 := Vector3(sin(phi1) * cos(th1), cos(phi1), sin(phi1) * sin(th1))
				var d01 := Vector3(sin(phi0) * cos(th1), cos(phi0), sin(phi0) * sin(th1))
				var dirs := [d00, d10, d11, d01]
				var pts: Array[Vector3] = []
				var nrm: Array[Vector3] = []
				var cls: Array[Color] = []
				for d: Vector3 in dirs:
					var local := Vector3(d.x * r_safe.x, d.y * r_safe.y, d.z * r_safe.z)
					pts.append(center + local)
					nrm.append(Vector3(local.x * inv_sq.x, local.y * inv_sq.y, local.z * inv_sq.z).normalized())
					var blend := clampf(d.x * 0.5 + 0.5, 0.0, 1.0)
					cls.append(col.lerp(tip_col, blend * 0.65) if tip_col.a > 0.0 else col)
				if ri == 0:
					smooth_tri(pts[0], pts[1], pts[2], nrm[0], nrm[1], nrm[2], cls[0], cls[1], cls[2])
				elif ri == r_count - 1:
					smooth_tri(pts[0], pts[1], pts[3], nrm[0], nrm[1], nrm[3], cls[0], cls[1], cls[3])
				else:
					smooth_tri(pts[0], pts[1], pts[2], nrm[0], nrm[1], nrm[2], cls[0], cls[1], cls[2])
					smooth_tri(pts[0], pts[2], pts[3], nrm[0], nrm[2], nrm[3], cls[0], cls[2], cls[3])

	func data() -> Dictionary:
		return {
			"vertices": vertices, "normals": normals, "colors": colors,
			"uvs": uvs, "indices": indices,
		}

static func _mul_rgb(col: Color, factor: float) -> Color:
	return Color(col.r * factor, col.g * factor, col.b * factor, col.a)

## Clipped-corner octagon ring in XZ around (cx, y, cz).
static func oct_ring(cx: float, y: float, cz: float, hx: float, hz: float, clip: float, rot: float = 0.0) -> Array[Vector3]:
	var c := clampf(clip, 0.05, minf(hx, hz) * 0.6)
	var raw: Array[Vector2] = [
		Vector2(-hx + c, -hz), Vector2(hx - c, -hz),
		Vector2(hx, -hz + c), Vector2(hx, hz - c),
		Vector2(hx - c, hz), Vector2(-hx + c, hz),
		Vector2(-hx, hz - c), Vector2(-hx, -hz + c),
	]
	var ring: Array[Vector3] = []
	var cs := cos(rot)
	var sn := sin(rot)
	for p in raw:
		ring.append(Vector3(cx + p.x * cs - p.y * sn, y, cz + p.x * sn + p.y * cs))
	return ring

static func circle_ring(center: Vector3, rx: float, rz: float, segments: int, phase: float = 0.0) -> Array[Vector3]:
	var ring: Array[Vector3] = []
	for i in range(segments):
		var a := phase + TAU * float(i) / float(segments)
		ring.append(center + Vector3(cos(a) * rx, 0.0, sin(a) * rz))
	return ring

static func box_surface(size: Vector3, chamfer: float = 0.0, top_inset: float = 0.0, col_top: Color = Color.WHITE, col_side: Color = Color(0.8, 0.8, 0.8), col_bevel: Color = Color(0.9, 0.9, 0.9)) -> Dictionary:
	var s := Surf.new()
	var hx := size.x * 0.5
	var hz := size.z * 0.5
	var h := maxf(0.1, size.y)
	if chamfer <= 0.01 and top_inset <= 0.01:
		var b := oct_ring(0.0, 0.0, 0.0, hx, hz, minf(hx, hz) * 0.05)
		var t := oct_ring(0.0, h, 0.0, hx, hz, minf(hx, hz) * 0.05)
		s.prism(b, t, col_side, col_top)
		return s.data()
	var clip := maxf(0.4, chamfer * 1.4)
	var ch := minf(chamfer, h * 0.45)
	var b := oct_ring(0.0, 0.0, 0.0, hx, hz, clip)
	var shoulder := oct_ring(0.0, h - ch, 0.0, hx, hz, clip)
	var top := oct_ring(0.0, h, 0.0, maxf(0.2, hx - top_inset), maxf(0.2, hz - top_inset), maxf(0.2, clip - top_inset * 0.4))
	for i in range(8):
		var j := (i + 1) % 8
		var mid := (b[i] + b[j]) * 0.5
		var n_side := Vector3(mid.x, 0.0, mid.z).normalized()
		var shade := 0.86 + 0.14 * clampf(-n_side.x - n_side.z, -1.0, 1.0) * 0.5
		s.face([b[i], b[j], shoulder[j], shoulder[i]], n_side, _mul_rgb(col_side, shade))
		var n_bevel := (Vector3(mid.x, 0.0, mid.z).normalized() + Vector3.UP * (top_inset + 0.4)).normalized()
		s.face([shoulder[i], shoulder[j], top[j], top[i]], n_bevel, col_bevel)
	s.face(top, Vector3.UP, col_top)
	return s.data()

static func torus_surface(radius: float, tube: float, major_seg: int = 36, minor_seg: int = 6, col: Color = Color.WHITE) -> Dictionary:
	var s := Surf.new()
	var ms := maxi(8, major_seg)
	var ns := maxi(3, minor_seg)
	for i in range(ms):
		var a0 := TAU * float(i) / float(ms)
		var a1 := TAU * float(i + 1) / float(ms)
		for j in range(ns):
			var b0 := TAU * float(j) / float(ns)
			var b1 := TAU * float(j + 1) / float(ns)
			var quad: Array[Vector3] = []
			var norms: Array[Vector3] = []
			for pair: Vector2 in [Vector2(a0, b0), Vector2(a1, b0), Vector2(a1, b1), Vector2(a0, b1)]:
				var ca := cos(pair.x)
				var sa := sin(pair.x)
				var n := Vector3(ca * cos(pair.y), sin(pair.y), sa * sin(pair.y))
				norms.append(n)
				quad.append(Vector3(ca * radius, 0.0, sa * radius) + n * tube)
			var avg_out := (norms[0] + norms[1] + norms[2] + norms[3])
			var qn := (quad[1] - quad[0]).cross(quad[3] - quad[0])
			if qn.length_squared() < 1e-12:
				continue
			var outward := -qn.normalized() if qn.dot(avg_out) > 0.0 else qn.normalized()
			s.face(quad, outward, col)
	return s.data()

static func ring_surface(inner_r: float, outer_r: float, segments: int, col_inner: Color, col_outer: Color, y: float = 0.0, arc: float = TAU) -> Dictionary:
	var s := Surf.new()
	var seg := maxi(3, segments)
	for i in range(seg):
		var t0 := arc * float(i) / float(seg)
		var t1 := arc * float(i + 1) / float(seg)
		var pts: Array[Vector3] = [
			Vector3(cos(t0) * inner_r, y, sin(t0) * inner_r),
			Vector3(cos(t1) * inner_r, y, sin(t1) * inner_r),
			Vector3(cos(t1) * outer_r, y, sin(t1) * outer_r),
			Vector3(cos(t0) * outer_r, y, sin(t0) * outer_r),
		]
		s.face(pts, Vector3.UP, col_inner, [col_inner, col_inner, col_outer, col_outer])
	return s.data()

static func disc_fade_surface(radius: float, segments: int, col_center: Color, col_edge: Color, y: float = 0.0) -> Dictionary:
	var s := Surf.new()
	var seg := maxi(6, segments)
	var c := Vector3(0.0, y, 0.0)
	for i in range(seg):
		var a0 := TAU * float(i) / float(seg)
		var a1 := TAU * float(i + 1) / float(seg)
		s.face([c, Vector3(cos(a0) * radius, y, sin(a0) * radius), Vector3(cos(a1) * radius, y, sin(a1) * radius)], Vector3.UP, col_center, [col_center, col_edge, col_edge])
	return s.data()

## Thin jagged emissive crack ribbon lying just above the floor.
static func crack_surface(span: float, width: float, col: Color, y: float = 0.35) -> Dictionary:
	var s := Surf.new()
	var pts_xz := [
		Vector2(-0.46, 0.22), Vector2(-0.18, 0.05), Vector2(-0.04, 0.10),
		Vector2(0.10, -0.08), Vector2(0.26, -0.02), Vector2(0.46, -0.20),
	]
	var edge := Color(col.r, col.g, col.b, 0.0)
	for i in range(pts_xz.size() - 1):
		var a: Vector2 = pts_xz[i] * span
		var b: Vector2 = pts_xz[i + 1] * span
		var perp := (b - a).normalized().orthogonal() * width
		var p0 := Vector3(a.x + perp.x, y, a.y + perp.y)
		var p1 := Vector3(b.x + perp.x, y, b.y + perp.y)
		var m0 := Vector3(a.x, y + 0.12, a.y)
		var m1 := Vector3(b.x, y + 0.12, b.y)
		var q0 := Vector3(a.x - perp.x, y, a.y - perp.y)
		var q1 := Vector3(b.x - perp.x, y, b.y - perp.y)
		s.face([p0, p1, m1, m0], Vector3.UP, col, [edge, edge, col, col])
		s.face([m0, m1, q1, q0], Vector3.UP, col, [col, col, edge, edge])
	return s.data()

# --- Terrain & biome meshes (white/neutral vertex colors; instance color tints) ---

static func floor_plate() -> Dictionary:
	return box_surface(Vector3(31.6, 1.2, 31.6), 0.55, 0.8, Color(1.0, 1.0, 1.0), Color(0.42, 0.46, 0.50), Color(0.78, 0.84, 0.88))

static func wall_block(mat: int) -> Dictionary:
	var h := Cavern25Math.height_for_material(mat)
	match mat:
		CavernGrid.Mat.BEDROCK:
			var s := Surf.new()
			_append(s, box_surface(Vector3(32.0, h, 32.0), 2.2, 1.8, Color(1.0, 1.0, 1.0), Color(0.72, 0.76, 0.84), Color(0.88, 0.92, 0.98)))
			# Recessed strata belt around mid-height for heavy bulkhead read.
			_append(s, box_surface_at(Vector3(32.25, 1.4, 32.25), 0.4, 0.2, Color(0.42, 0.46, 0.55), Color(0.38, 0.42, 0.50), Color(0.45, 0.50, 0.60), h * 0.38))
			_append(s, box_surface_at(Vector3(32.15, 1.0, 32.15), 0.3, 0.2, Color(0.52, 0.56, 0.65), Color(0.44, 0.48, 0.56), Color(0.52, 0.56, 0.65), h * 0.68))
			return s.data()
		CavernGrid.Mat.SHALE:
			var s2 := Surf.new()
			# Three stepped slate tiers with alternating lips.
			_append(s2, box_surface_at(Vector3(31.8, 8.0, 31.8), 1.0, 0.9, Color(0.86, 0.84, 0.90), Color(0.66, 0.62, 0.72), Color(0.82, 0.80, 0.88), 0.0))
			_append(s2, box_surface_at(Vector3(31.2, 6.5, 30.4), 0.9, 1.2, Color(0.94, 0.92, 0.98), Color(0.72, 0.68, 0.78), Color(0.90, 0.88, 0.95), 7.4, Vector3(0.4, 0.0, -0.3)))
			_append(s2, box_surface_at(Vector3(29.6, h - 13.2, 30.8), 1.1, 1.6, Color(1.0, 1.0, 1.0), Color(0.76, 0.72, 0.82), Color(0.95, 0.93, 1.0), 13.2, Vector3(-0.3, 0.0, 0.4)))
			return s2.data()
		CavernGrid.Mat.SINTER:
			var s3 := Surf.new()
			_append(s3, box_surface(Vector3(31.8, h - 3.0, 31.8), 2.6, 2.4, Color(0.96, 0.95, 1.0), Color(0.72, 0.68, 0.82), Color(0.95, 0.92, 1.0)))
			for spec: Vector4 in [Vector4(-5.5, -4.0, 5.5, 3.2), Vector4(4.5, 3.5, 6.5, 2.8), Vector4(5.0, -6.0, 3.8, 2.2)]:
				var base := oct_ring(spec.x, h - 3.4, spec.y, spec.w, spec.w * 0.8, 0.6, spec.x * 0.2)
				var mid := oct_ring(spec.x, h - 3.4 + spec.z * 0.55, spec.y, spec.w * 0.72, spec.w * 0.56, 0.4, spec.x * 0.2)
				var tip := Vector3(spec.x + 0.6, h - 3.4 + spec.z, spec.y - 0.4)
				for i in range(base.size()):
					var j := (i + 1) % base.size()
					var out_n := Vector3(base[i].x - spec.x, 1.2, base[i].z - spec.y).normalized()
					s3.face([base[i], base[j], mid[j], mid[i]], out_n, Color(0.86, 0.88, 1.0))
					var fn := Vector3(mid[i].x - spec.x, 1.8, mid[i].z - spec.y).normalized()
					s3.face([mid[i], mid[j], tip], fn, Color(1.0, 1.0, 1.0))
			return s3.data()
		_:
			return box_surface(Vector3(32.0, maxf(2.0, h), 32.0), 1.5, 1.5)

static func box_surface_at(size: Vector3, chamfer: float, inset: float, ct: Color, cs: Color, cb: Color, y: float, offset: Vector3 = Vector3.ZERO) -> Dictionary:
	var d := box_surface(size, chamfer, inset, ct, cs, cb)
	translate_data(d, offset + Vector3(0.0, y, 0.0))
	return d

static func frost_glaze() -> Dictionary:
	var d := box_surface(Vector3(28.0, 0.45, 28.0), 0.3, 2.2, Color(0.85, 0.97, 1.0, 0.42), Color(0.55, 0.80, 0.90, 0.18), Color(0.95, 1.0, 1.0, 0.55))
	translate_data(d, Vector3(0.0, 0.12, 0.0))
	return d

static func cinder_crack() -> Dictionary:
	return crack_surface(32.0, 2.2, Color(1.0, 0.55, 0.24, 0.95), 0.30)

static func damage_crack() -> Dictionary:
	return crack_surface(26.0, 1.5, Color(1.0, 0.80, 0.45, 0.9), 0.0)

static func crystal_prism() -> Dictionary:
	var s := Surf.new()
	var base := oct_ring(0.0, 0.0, 0.0, 2.6, 2.2, 0.5, 0.3)
	var mid := oct_ring(0.0, 4.5, 0.0, 1.9, 1.6, 0.4, 0.3)
	var tip := Vector3(0.4, 8.5, -0.3)
	for i in range(8):
		var j := (i + 1) % 8
		s.face([base[i], base[j], mid[j], mid[i]], Vector3(base[i].x, 0.8, base[i].z).normalized(), Color(0.82, 0.86, 1.0))
		s.face([mid[i], mid[j], tip], Vector3(mid[i].x, 1.5, mid[i].z).normalized(), Color(1.0, 1.0, 1.0))
	return s.data()

static func ice_shard() -> Dictionary:
	var d := crystal_prism()
	scale_data(d, Vector3(0.85, 0.78, 0.85))
	return d

static func fungal_shelf() -> Dictionary:
	var s := Surf.new()
	s.ellipsoid(Vector3(0.0, 1.0, 0.0), Vector3(5.2, 1.8, 4.2), 10, 4, Color(0.78, 0.66, 0.96), Color(0.95, 0.85, 1.0))
	_append(s, box_surface(Vector3(1.8, 2.2, 1.8), 0.3, 0.2, Color(0.55, 0.72, 0.68), Color(0.42, 0.58, 0.54), Color(0.5, 0.66, 0.62)))
	return s.data()

# --- Interactables ---

static func dock_pad() -> Dictionary:
	var s := Surf.new()
	var b := oct_ring(0.0, 0.2, 0.0, 30.0, 30.0, 12.0, PI / 8.0)
	var t := oct_ring(0.0, 2.2, 0.0, 29.0, 29.0, 11.5, PI / 8.0)
	s.prism(b, t, Color(0.16, 0.34, 0.40), Color(0.11, 0.25, 0.30))
	var ib := oct_ring(0.0, 2.2, 0.0, 21.0, 21.0, 9.0, PI / 8.0)
	var it := oct_ring(0.0, 2.7, 0.0, 20.5, 20.5, 8.8, PI / 8.0)
	s.prism(ib, it, Color(0.30, 0.62, 0.66), Color(0.16, 0.38, 0.43))
	return s.data()

static func dock_pylon() -> Dictionary:
	var s := Surf.new()
	var b := oct_ring(0.0, 0.0, 0.0, 2.4, 2.4, 0.6)
	var t := oct_ring(0.0, 10.0, 0.0, 1.6, 1.6, 0.5)
	s.prism(b, t, Color(0.25, 0.46, 0.52), Color(0.55, 0.95, 0.86))
	s.ellipsoid(Vector3(0.0, 10.6, 0.0), Vector3(1.3, 1.3, 1.3), 8, 4, Color(0.55, 0.98, 0.88))
	return s.data()

static func octahedron(radius: float, col: Color = Color.WHITE) -> Dictionary:
	var s := Surf.new()
	var top := Vector3(0.0, radius, 0.0)
	var bot := Vector3(0.0, -radius, 0.0)
	var eq := [Vector3(radius, 0, 0), Vector3(0, 0, radius), Vector3(-radius, 0, 0), Vector3(0, 0, -radius)]
	for i in range(4):
		var a: Vector3 = eq[i]
		var b: Vector3 = eq[(i + 1) % 4]
		var out_n := (a + b).normalized()
		s.face([top, a, b], (out_n + Vector3.UP).normalized(), col)
		s.face([bot, b, a], (out_n + Vector3.DOWN).normalized(), _mul_rgb(col, 0.75))
	return s.data()

static func vent_nozzle() -> Dictionary:
	var s := Surf.new()
	var outer: Array[Vector3] = []
	var inner: Array[Vector3] = []
	for i in range(12):
		var a := TAU * float(i) / 12.0
		var r := 12.0 if i % 2 == 0 else 7.5
		outer.append(Vector3(cos(a) * r, 0.6, sin(a) * r))
		inner.append(Vector3(cos(a + 0.1) * 4.6, 3.2, sin(a + 0.1) * 4.6))
	for i in range(12):
		var j := (i + 1) % 12
		var out_n := Vector3((outer[i] + outer[j]).x, 1.4, (outer[i] + outer[j]).z).normalized()
		s.face([outer[i], outer[j], inner[j], inner[i]], out_n, Color(0.30, 0.24, 0.22), [Color(0.26, 0.21, 0.20), Color(0.26, 0.21, 0.20), Color(0.55, 0.40, 0.28), Color(0.55, 0.40, 0.28)])
	s.ellipsoid(Vector3(0.0, 3.0, 0.0), Vector3(3.8, 1.6, 3.8), 10, 4, Color(1.0, 0.76, 0.42))
	return s.data()

static func pod_stalk() -> Dictionary:
	var s := Surf.new()
	var b := oct_ring(0.0, 0.2, 0.0, 2.2, 2.2, 0.5)
	var t := oct_ring(0.5, 6.5, 0.0, 1.3, 1.3, 0.4)
	s.prism(b, t, Color(0.32, 0.52, 0.46), Color(0.45, 0.68, 0.58))
	for leaf in [-1.0, 1.0]:
		s.face([Vector3(0, 2.2, 0), Vector3(leaf * 6.5, 3.0, 2.0), Vector3(leaf * 3.0, 1.2, 3.2)], Vector3(0, 1, 0.2), Color(0.30, 0.50, 0.44))
	return s.data()

static func pod_bulb() -> Dictionary:
	var s := Surf.new()
	s.ellipsoid(Vector3(0.5, 8.2, 0.0), Vector3(5.6, 5.0, 5.6), 12, 6, Color(0.78, 0.58, 1.0), Color(0.92, 0.80, 1.0))
	s.ellipsoid(Vector3(0.5, 8.4, 0.0), Vector3(2.7, 2.7, 2.7), 10, 5, Color(0.65, 1.0, 0.82))
	return s.data()

# --- Ships (+X forward) ---

static func ship_hull(ship_id: StringName) -> Dictionary:
	var s := Surf.new()
	match ship_id:
		&"morrow":
			# Wide twin-pontoon heavy ferry.
			for side in [-1.0, 1.0]:
				var b := _boat_ring(Vector3(-1.0, 4.2, side * 6.8), 13.5, 3.4, 0.0)
				var t := _boat_ring(Vector3(-0.8, 8.0, side * 6.8), 11.5, 2.6, -0.6)
				s.prism(b, t, Color(0.16, 0.28, 0.36), Color(0.30, 0.46, 0.56))
			_append(s, box_surface_at(Vector3(13.0, 2.6, 12.0), 0.8, 0.8, Color(0.34, 0.50, 0.60), Color(0.20, 0.34, 0.42), Color(0.42, 0.60, 0.70), 6.2, Vector3(-2.0, 0.0, 0.0)))
		&"flint":
			# Armored breacher wedge with reinforced cutter prow.
			var b := _boat_ring(Vector3(-0.5, 3.8, 0.0), 15.0, 8.2, 0.0, 3.5)
			var t := _boat_ring(Vector3(0.5, 8.6, 0.0), 12.5, 6.4, -1.2, 2.8)
			s.prism(b, t, Color(0.24, 0.27, 0.31), Color(0.42, 0.44, 0.47))
			_append(s, box_surface_at(Vector3(7.5, 3.2, 7.2), 0.9, 1.2, Color(0.65, 0.58, 0.48), Color(0.38, 0.35, 0.32), Color(0.72, 0.64, 0.52), 5.5, Vector3(10.5, 0.0, 0.0)))
			for side in [-1.0, 1.0]:
				s.face([Vector3(-6, 7.5, side * 5.5), Vector3(-14, 9.5, side * 9.5), Vector3(-12, 6.5, side * 6.0)], Vector3(0, 1, side * 0.4), Color(0.52, 0.48, 0.42))
		_:
			# Kestrel: sleek arrow scout with twin nacelles.
			var b := _boat_ring(Vector3(1.0, 4.2, 0.0), 15.5, 7.6, 0.0)
			var t := _boat_ring(Vector3(0.6, 7.6, 0.0), 13.5, 5.6, -1.0)
			s.prism(b, t, Color(0.13, 0.27, 0.33), Color(0.24, 0.43, 0.50))
			for side in [-1.0, 1.0]:
				var nb := oct_ring(-6.5, 4.4, side * 7.6, 6.5, 2.1, 0.8)
				var nt := oct_ring(-6.2, 6.8, side * 7.6, 5.8, 1.6, 0.6)
				s.prism(nb, nt, Color(0.15, 0.30, 0.37), Color(0.32, 0.54, 0.60))
	return s.data()

static func _boat_ring(center: Vector3, half_len: float, half_w: float, y: float, nose_w: float = 0.0) -> Array[Vector3]:
	var nw := maxf(0.4, nose_w)
	var pts: Array[Vector2] = [
		Vector2(half_len, -nw), Vector2(half_len, nw),
		Vector2(half_len * 0.25, half_w * 0.85), Vector2(-half_len * 0.45, half_w),
		Vector2(-half_len, half_w * 0.55), Vector2(-half_len, -half_w * 0.55),
		Vector2(-half_len * 0.45, -half_w), Vector2(half_len * 0.25, -half_w * 0.85),
	]
	var ring: Array[Vector3] = []
	for p in pts:
		ring.append(Vector3(center.x + p.x, center.y + y, center.z + p.y))
	return ring

static func ship_canopy(ship_id: StringName) -> Dictionary:
	var s := Surf.new()
	match ship_id:
		&"morrow":
			s.ellipsoid(Vector3(2.5, 8.6, 0.0), Vector3(5.2, 2.6, 4.2), 12, 5, Color(0.65, 0.88, 1.0), Color(0.92, 0.98, 1.0))
		&"flint":
			s.ellipsoid(Vector3(2.0, 8.8, 0.0), Vector3(4.2, 2.2, 3.2), 10, 5, Color(1.0, 0.85, 0.60), Color(1.0, 0.96, 0.82))
		_:
			s.ellipsoid(Vector3(3.8, 7.8, 0.0), Vector3(4.8, 2.4, 2.8), 12, 5, Color(0.62, 0.98, 0.92), Color(0.92, 1.0, 0.98))
	return s.data()

static func berth_pod() -> Dictionary:
	var s := Surf.new()
	s.ellipsoid(Vector3.ZERO, Vector3(1.9, 1.6, 1.9), 8, 4, Color(1.0, 1.0, 1.0))
	return s.data()

static func thruster_cone() -> Dictionary:
	# Unit length along -X from nozzle at x=0 to tip at x=-1; scaled at runtime.
	var s := Surf.new()
	var ring := circle_ring(Vector3.ZERO, 0.5, 0.5, 8)
	var tip := Vector3(-1.0, 0.0, 0.0)
	for i in range(8):
		var j := (i + 1) % 8
		var out_n := Vector3(-0.4, (ring[i] + ring[j]).y, (ring[i] + ring[j]).z).normalized()
		s.face([ring[i], ring[j], tip], out_n, Color(1, 1, 1, 0.8), [Color(1, 1, 1, 0.85), Color(1, 1, 1, 0.85), Color(1, 1, 1, 0.0)])
	return s.data()

# --- Wildlife (+X forward; fins/tail separate for articulation) ---

static func animal_body(archetype: int) -> Dictionary:
	var def := GameRules.wildlife_def(archetype)
	var s := Surf.new()
	match archetype:
		WildlifeDef.Archetype.DARTLING:
			s.ellipsoid(Vector3.ZERO, Vector3(8.5, 3.2, 3.4), 12, 5, def.body_color, def.body_color.lightened(0.25))
		WildlifeDef.Archetype.LANTERN:
			s.ellipsoid(Vector3.ZERO, Vector3(10.5, 5.8, 8.5), 14, 6, def.body_color, def.body_color.lightened(0.25))
			s.ellipsoid(Vector3(3.5, 2.5, 0.0), Vector3(6.2, 3.6, 5.2), 10, 5, def.body_color.lightened(0.18))
		_:
			s.ellipsoid(Vector3.ZERO, Vector3(8.2, 4.8, 6.2), 12, 6, def.body_color, def.body_color.lightened(0.25))
			s.ellipsoid(Vector3(3.0, 1.6, 0.0), Vector3(4.6, 3.2, 4.2), 10, 5, def.body_color.lightened(0.18))
	return s.data()

## Left/right pectoral or dorsal fin with hinge at local origin.
static func animal_fin(archetype: int, side: float) -> Dictionary:
	var def := GameRules.wildlife_def(archetype)
	var s := Surf.new()
	var col := Color(def.fin_color.r, def.fin_color.g, def.fin_color.b, 0.85)
	var reach := 9.0 if archetype == WildlifeDef.Archetype.GLOWFIN else (7.5 if archetype == WildlifeDef.Archetype.DARTLING else 13.0)
	var back := 8.5 if archetype == WildlifeDef.Archetype.LANTERN else 6.5
	var pts: Array[Vector3] = [
		Vector3(3.5, 0.0, 0.0),
		Vector3(-back * 0.4, 0.4, side * reach),
		Vector3(-back, -0.2, side * reach * 0.72),
		Vector3(-3.5, 0.0, 0.0),
	]
	var top := Vector3(0.0, 0.9, side * 0.8)
	s.face([top, pts[0], pts[1]], Vector3.UP, col)
	s.face([top, pts[1], pts[2]], Vector3.UP, _mul_rgb(col, 0.92))
	s.face([top, pts[2], pts[3]], Vector3.UP, _mul_rgb(col, 0.85))
	return s.data()

static func animal_tail(archetype: int) -> Dictionary:
	var def := GameRules.wildlife_def(archetype)
	var s := Surf.new()
	var col := Color(def.fin_color.r, def.fin_color.g, def.fin_color.b, 0.85)
	var x0 := -6.5 if archetype == WildlifeDef.Archetype.DARTLING else (-9.0 if archetype == WildlifeDef.Archetype.LANTERN else -7.0)
	var back := 8.0 if archetype == WildlifeDef.Archetype.LANTERN else 7.5
	var spread := 6.5 if archetype == WildlifeDef.Archetype.LANTERN else 5.0
	s.face([Vector3(x0 + 1.5, 0, 0), Vector3(x0 - back, 1.8, spread), Vector3(x0 - back + 2.0, 0.2, 0)], Vector3.UP, col)
	s.face([Vector3(x0 + 1.5, 0, 0), Vector3(x0 - back + 2.0, 0.2, 0), Vector3(x0 - back, 1.8, -spread)], Vector3.UP, col)
	return s.data()

static func lantern_lure() -> Dictionary:
	var s := Surf.new()
	# Curved stalk from forehead up & forward ending in glowing bulb at rest origin.
	var pts := [Vector3(4.5, 3.5, 0.0), Vector3(6.5, 7.5, 0.0), Vector3(10.0, 9.2, 0.0), Vector3(12.5, 7.6, 0.0)]
	for i in range(pts.size() - 1):
		var a: Vector3 = pts[i]
		var b: Vector3 = pts[i + 1]
		var dir := (b - a).normalized()
		var side := Vector3(0.0, 0.0, 0.65)
		s.face([a - side, b - side, b + side, a + side], dir.cross(side).normalized(), Color(1.0, 0.90, 0.68))
	s.ellipsoid(pts[3], Vector3(2.4, 2.4, 2.4), 10, 5, Color(1.0, 0.96, 0.78))
	return s.data()

static func eye_pair(archetype: int) -> Dictionary:
	var def := GameRules.wildlife_def(archetype)
	var s := Surf.new()
	var fx := 5.6 if archetype == WildlifeDef.Archetype.DARTLING else (6.8 if archetype == WildlifeDef.Archetype.LANTERN else 5.2)
	var fz := 2.2 if archetype == WildlifeDef.Archetype.DARTLING else (3.6 if archetype == WildlifeDef.Archetype.LANTERN else 2.8)
	var fy := 1.4 if archetype == WildlifeDef.Archetype.DARTLING else 2.0
	var r := 1.1 if archetype == WildlifeDef.Archetype.DARTLING else 1.35
	for side in [-1.0, 1.0]:
		s.ellipsoid(Vector3(fx, fy, side * fz), Vector3(r, r, r), 8, 4, def.eye_color)
		s.ellipsoid(Vector3(fx + 0.55, fy + 0.1, side * (fz + 0.25)), Vector3(r * 0.5, r * 0.5, r * 0.5), 6, 3, Color(0.08, 0.12, 0.18))
	return s.data()

# --- FX ---

static func beam_prism() -> Dictionary:
	# Unit beam along +X from x=0 to x=1; Y/Z scaled to thickness.
	var ring_b := circle_ring(Vector3.ZERO, 0.18, 0.5, 8)
	var ring_t := circle_ring(Vector3(1.0, 0.0, 0.0), 0.12, 0.32, 8)
	var s := Surf.new()
	for i in range(8):
		var j := (i + 1) % 8
		var out_n := Vector3(0.0, (ring_b[i] + ring_b[j]).y, (ring_b[i] + ring_b[j]).z).normalized()
		s.face([ring_b[i], ring_b[j], ring_t[j], ring_t[i]], out_n, Color(1, 1, 1, 0.9))
	return s.data()

static func chevron() -> Dictionary:
	var s := Surf.new()
	var tip := Vector3(5.5, 0.0, 0.0)
	var a := Vector3(-3.0, 0.0, 4.0)
	var b := Vector3(-1.0, 0.0, 0.0)
	var c := Vector3(-3.0, 0.0, -4.0)
	var lift := Vector3(0.0, 1.6, 0.0)
	s.face([tip, a, tip + lift * 0.4, a + lift], Vector3.UP, Color(1, 1, 1, 0.9))
	s.face([a, b, a + lift, b + lift], Vector3.UP, Color(1, 1, 1, 0.75))
	s.face([b, c, b + lift, c + lift], Vector3.UP, Color(1, 1, 1, 0.75))
	return s.data()

static func spark_shard() -> Dictionary:
	return octahedron(1.0, Color.WHITE)

static func quad_xy() -> Dictionary:
	var s := Surf.new()
	s.face([Vector3(-1, -1, 0), Vector3(1, -1, 0), Vector3(1, 1, 0), Vector3(-1, 1, 0)], Vector3.BACK, Color.WHITE)
	# Exact 0..1 UVs derived from positions (independent of fan winding flip).
	s.uvs.clear()
	for p in s.vertices:
		s.uvs.append(Vector2(p.x * 0.5 + 0.5, 1.0 - (p.y * 0.5 + 0.5)))
	return s.data()

static func quad_xz() -> Dictionary:
	var s := Surf.new()
	s.face([Vector3(-1, 0, -1), Vector3(1, 0, -1), Vector3(1, 0, 1), Vector3(-1, 0, 1)], Vector3.UP, Color.WHITE)
	s.uvs.clear()
	for p in s.vertices:
		s.uvs.append(Vector2(p.x * 0.5 + 0.5, p.z * 0.5 + 0.5))
	return s.data()

# --- Data utilities & catalog ---

static func translate_data(d: Dictionary, offset: Vector3) -> void:
	var v: PackedVector3Array = d["vertices"]
	for i in range(v.size()):
		v[i] += offset
	d["vertices"] = v

static func scale_data(d: Dictionary, factor: Vector3) -> void:
	var v: PackedVector3Array = d["vertices"]
	var n: PackedVector3Array = d["normals"]
	for i in range(v.size()):
		v[i] = Vector3(v[i].x * factor.x, v[i].y * factor.y, v[i].z * factor.z)
		if i < n.size():
			var nn := Vector3(n[i].x / maxf(0.001, factor.x), n[i].y / maxf(0.001, factor.y), n[i].z / maxf(0.001, factor.z)).normalized()
			n[i] = nn
	d["vertices"] = v
	d["normals"] = n

static func _append(dst: Surf, d: Dictionary) -> void:
	var base := dst.vertices.size()
	var v: PackedVector3Array = d["vertices"]
	var n: PackedVector3Array = d["normals"]
	var c: PackedColorArray = d["colors"]
	var uv: PackedVector2Array = d["uvs"]
	var idx: PackedInt32Array = d["indices"]
	for i in range(v.size()):
		dst.vertices.append(v[i])
		dst.normals.append(n[i] if i < n.size() else Vector3.UP)
		dst.colors.append(c[i] if i < c.size() else Color.WHITE)
		dst.uvs.append(uv[i] if i < uv.size() else Vector2.ZERO)
	for k in idx:
		dst.indices.append(base + k)

static func to_mesh(d: Dictionary) -> ArrayMesh:
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = d["vertices"]
	arrays[Mesh.ARRAY_NORMAL] = d["normals"]
	arrays[Mesh.ARRAY_COLOR] = d["colors"]
	arrays[Mesh.ARRAY_TEX_UV] = d["uvs"]
	arrays[Mesh.ARRAY_INDEX] = d["indices"]
	var mesh := ArrayMesh.new()
	if not (d["vertices"] as PackedVector3Array).is_empty():
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

## Every procedural mesh key instantiated by Cavern25View (also validated in tests).
static func build_catalog() -> Dictionary:
	var cat := {
		&"floor": floor_plate(),
		&"wall_bedrock": wall_block(CavernGrid.Mat.BEDROCK),
		&"wall_shale": wall_block(CavernGrid.Mat.SHALE),
		&"wall_sinter": wall_block(CavernGrid.Mat.SINTER),
		&"frost": frost_glaze(),
		&"cinder": cinder_crack(),
		&"crack": damage_crack(),
		&"crystal": crystal_prism(),
		&"ice_shard": ice_shard(),
		&"fungal_shelf": fungal_shelf(),
		&"dock_pad": dock_pad(),
		&"dock_pylon": dock_pylon(),
		&"pip": octahedron(2.2),
		&"spark": spark_shard(),
		&"torus_dock": torus_surface(25.0, 0.65, 40, 6),
		&"torus_unit": torus_surface(1.0, 0.035, 40, 5),
		&"ring_soft": ring_surface(0.86, 1.0, 48, Color(1, 1, 1, 0.9), Color(1, 1, 1, 0.0)),
		&"ring_arc": ring_surface(0.90, 1.0, 24, Color(1, 1, 1, 0.95), Color(1, 1, 1, 0.25), 0.0, PI * 1.6),
		&"ring_progress": ring_surface(0.88, 1.0, 32, Color(1, 1, 1, 0.95), Color(1, 1, 1, 0.95)),
		&"blob_ship": disc_fade_surface(13.0, 24, Color(0, 0, 0, 0.42), Color(0, 0, 0, 0.0)),
		&"blob_animal": disc_fade_surface(10.0, 20, Color(0, 0, 0, 0.34), Color(0, 0, 0, 0.0)),
		&"floor_glow": disc_fade_surface(1.0, 24, Color(1, 1, 1, 0.55), Color(1, 1, 1, 0.0)),
		&"gas_quad": quad_xz(),
		&"vent": vent_nozzle(),
		&"pod_stalk": pod_stalk(),
		&"pod_bulb": pod_bulb(),
		&"beam": beam_prism(),
		&"chevron": chevron(),
		&"halo": quad_xy(),
		&"abyss": quad_xz(),
		&"berth_pod": berth_pod(),
		&"thruster": thruster_cone(),
		&"lure": lantern_lure(),
	}
	for ship_id: StringName in [&"kestrel", &"morrow", &"flint"]:
		cat[StringName("hull_" + String(ship_id))] = ship_hull(ship_id)
		cat[StringName("canopy_" + String(ship_id))] = ship_canopy(ship_id)
	for arch in [WildlifeDef.Archetype.GLOWFIN, WildlifeDef.Archetype.DARTLING, WildlifeDef.Archetype.LANTERN]:
		cat[StringName("animal_body_%d" % arch)] = animal_body(arch)
		cat[StringName("animal_fin_l_%d" % arch)] = animal_fin(arch, -1.0)
		cat[StringName("animal_fin_r_%d" % arch)] = animal_fin(arch, 1.0)
		cat[StringName("animal_tail_%d" % arch)] = animal_tail(arch)
		cat[StringName("animal_eyes_%d" % arch)] = eye_pair(arch)
	return cat
