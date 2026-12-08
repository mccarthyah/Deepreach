class_name SanctuaryView
extends Control
## Animated bioluminescent lagoon for rescued Sanctuary residents.
## All motion is a deterministic function of resident UID and wall-clock time.

var entries: Array = []
var selected_index: int = 0
var compact: bool = false
var time: float = 0.0

var _glow: GradientTexture2D
var _font: Font

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true
	_font = ThemeDB.fallback_font
	var gradient := Gradient.new()
	gradient.set_color(0, Color(1, 1, 1, 0.7))
	gradient.set_color(1, Color(1, 1, 1, 0.0))
	_glow = GradientTexture2D.new()
	_glow.gradient = gradient
	_glow.fill = GradientTexture2D.FILL_RADIAL
	_glow.fill_from = Vector2(0.5, 0.5)
	_glow.fill_to = Vector2(1.0, 0.5)
	_glow.width = 64
	_glow.height = 64

func set_entries(list: Array) -> void:
	entries = list.duplicate()
	selected_index = clampi(selected_index, 0, maxi(0, entries.size() - 1))
	queue_redraw()

func _process(delta: float) -> void:
	if not visible:
		return
	time += delta
	queue_redraw()

func _draw() -> void:
	var w := size.x
	var h := size.y
	if w <= 4.0 or h <= 4.0:
		return
	# Layered water column.
	for band in range(8):
		var t := float(band) / 7.0
		var col := Color("#0c2635").lerp(Color("#040f1a"), t)
		draw_rect(Rect2(0, h * float(band) / 8.0, w, h / 8.0 + 1.0), col)

	# Soft surface light shafts.
	for shaft in range(4):
		var base_x := w * (0.12 + float(shaft) * 0.24) + sin(time * 0.25 + float(shaft)) * 18.0
		draw_colored_polygon(PackedVector2Array([
			Vector2(base_x, 0), Vector2(base_x + 34.0, 0),
			Vector2(base_x + 110.0, h), Vector2(base_x + 30.0, h),
		]), Color(0.35, 0.85, 0.85, 0.035 if compact else 0.05))

	# Lagoon floor and swaying kelp silhouettes.
	var ridge := PackedVector2Array([Vector2(0, h)])
	for i in range(13):
		var x := w * float(i) / 12.0
		ridge.append(Vector2(x, h - 14.0 - sin(float(i) * 1.3) * 6.0 - float(i % 3) * 4.0))
	ridge.append(Vector2(w, h))
	draw_colored_polygon(ridge, Color("#07141f"))
	draw_polyline(ridge.slice(1, ridge.size() - 1), Color(0.30, 0.62, 0.66, 0.22), 1.2, true)
	# Drifting interference caustics give the water column moving depth cues.
	for c in range(5 if not compact else 3):
		var cy := h * (0.72 + float(c) * 0.045)
		var cpts := PackedVector2Array()
		for k in range(15):
			var cx := w * float(k) / 14.0
			cpts.append(Vector2(cx, cy + sin(cx * 0.025 + time * 0.7 + float(c) * 1.7) * 3.2))
		draw_polyline(cpts, Color(0.45, 0.90, 0.86, 0.05), 1.4, true)
	if not compact:
		for k in range(9):
			var root := Vector2(w * (0.06 + float(k) * 0.11), h - 12.0)
			var height := 26.0 + float(k % 4) * 12.0
			var pts := PackedVector2Array()
			for seg in range(6):
				var frac := float(seg) / 5.0
				pts.append(root + Vector2(sin(time * 1.1 + float(k) + frac * 2.0) * 6.0 * frac, -height * frac))
			var kelp_col := Color(0.20, 0.52, 0.48, 0.55) if k % 2 == 0 else Color(0.42, 0.32, 0.62, 0.5)
			draw_polyline(pts, kelp_col, 2.2, true)

	# Rising bubbles.
	for b in range(12 if not compact else 6):
		var phase := fposmod(time * (0.06 + float(b % 3) * 0.02) + float(b) * 0.137, 1.0)
		var bx := fposmod(float(b) * 0.3819, 1.0) * w + sin(phase * 6.0 + b) * 5.0
		draw_arc(Vector2(bx, h - phase * h), 1.5 + float(b % 2), 0.0, TAU, 10, Color(0.6, 0.9, 1.0, (1.0 - phase) * 0.3), 1.0)

	if entries.is_empty():
		if _font != null:
			var msg := "Lagoon quiet — deliver wildlife to populate the Sanctuary"
			var fs := 11 if compact else 14
			var tw := _font.get_string_size(msg, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			draw_string(_font, Vector2((w - tw) * 0.5, h * 0.52), msg, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.55, 0.74, 0.80, 0.85))
		return

	var max_drawn := 24 if compact else 36
	var drawn := mini(entries.size(), max_drawn)
	var selected_uid := ""
	if selected_index >= 0 and selected_index < entries.size():
		selected_uid = String((entries[selected_index] as Dictionary).get("uid", ""))

	# Back-to-front depth order: deeper (smaller depth band) swimmers sit higher,
	# smaller and more hazed; nearer residents overlap them with contact shadows.
	var order: Array[int] = []
	for slot in range(drawn):
		order.append(slot)
	order.sort_custom(func(a: int, b: int) -> bool:
		var ea := a if entries.size() <= max_drawn else int(float(a) * float(entries.size()) / float(drawn))
		var eb := b if entries.size() <= max_drawn else int(float(b) * float(entries.size()) / float(drawn))
		return float(swimmer_pose(ea, a)["depth"]) < float(swimmer_pose(eb, b)["depth"])
	)
	for i in order:
		var entry_idx := i if entries.size() <= max_drawn else int(float(i) * float(entries.size()) / float(drawn))
		var entry: Dictionary = entries[entry_idx]
		var uid := String(entry.get("uid", str(entry_idx)))
		var pose := swimmer_pose(entry_idx, i)
		var dir_sign: float = pose["dir"]
		var depth_band: float = pose["depth"]
		var scale_f: float = pose["scale"]
		var pos: Vector2 = pose["pos"]
		var def := GameRules.wildlife_def(int(entry.get("archetype", 0)))
		var raw_body := NameForge.apply_tint(def.body_color, float(entry.get("tint", 0.0)))
		var haze := clampf((0.78 - depth_band) * 0.55, 0.0, 0.32)
		var body := raw_body.lerp(Color("#0d2b3c"), haze)
		var fin := Color(body.lightened(0.2), 0.72 - haze * 0.6)
		var is_selected := uid == selected_uid and not compact
		var lift := 14.0 + depth_band * 16.0
		var shadow_pos := pos + Vector2(5.0 * dir_sign, lift)
		if shadow_pos.y < h - 6.0:
			draw_set_transform(shadow_pos, 0.0, Vector2(scale_f * 1.15, scale_f * 0.34))
			draw_circle(Vector2.ZERO, def.body_radius * 1.15, Color(0.0, 0.02, 0.05, 0.22 + depth_band * 0.14))
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		_draw_swimmer(pos, dir_sign, scale_f, int(entry.get("archetype", 0)), body, fin, def.eye_color.lerp(Color("#0d2b3c"), haze * 0.5), float(i))
		# Upper-left key-light rim & soft underbody occlusion for rounded volume.
		var body_r := (10.5 if int(entry.get("archetype", 0)) == WildlifeDef.Archetype.LANTERN else (8.0 if int(entry.get("archetype", 0)) == WildlifeDef.Archetype.GLOWFIN else 5.0)) * scale_f
		draw_arc(pos + Vector2(0.0, 0.6 * scale_f), body_r * 0.92, PI * 0.12, PI * 0.88, 12, Color(0.0, 0.05, 0.08, 0.18), 2.0 * scale_f, true)
		draw_arc(pos - Vector2(0.0, 0.4 * scale_f), body_r * 0.94, PI * 1.12, PI * 1.82, 12, Color(body.lightened(0.45), 0.42), 1.3 * scale_f, true)
		if is_selected:
			var ring_col := Color(0.65, 1.0, 0.90, 0.65 + 0.25 * sin(time * 5.0))
			draw_arc(pos, 22.0, 0.0, TAU, 28, ring_col, 1.5, true)
			if _font != null:
				var label := String(entry.get("name", "Glowfin"))
				var tw := _font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
				var lx := clampf(pos.x - tw * 0.5, 6.0, w - tw - 6.0)
				var ly := clampf(pos.y - 26.0, 14.0, h - 8.0)
				draw_string(_font, Vector2(lx, ly), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color("#d9fff5"))

func swimmer_pose(entry_idx: int, draw_slot: int) -> Dictionary:
	var w := size.x
	var h := size.y
	var entry: Dictionary = entries[entry_idx]
	var uid := String(entry.get("uid", str(entry_idx)))
	var hash := NameForge.fnv1a(uid)
	var dir_sign := 1.0 if ((hash >> 3) & 1) == 0 else -1.0
	var speed := 16.0 + float(hash % 15)
	var span := w + 70.0
	var raw_x := float((hash >> 6) % 1000) / 1000.0 * span + time * speed * dir_sign
	var x := fposmod(raw_x, span) - 35.0
	var depth_band := 0.20 + 0.60 * float((hash >> 18) % 1000) / 1000.0
	var y := h * depth_band + sin(time * (0.8 + float((hash >> 28) % 5) * 0.14) + float(draw_slot)) * (6.0 if compact else 11.0)
	var scale_f := (0.62 if compact else 0.85) + depth_band * 0.35
	return {"pos": Vector2(x, y), "dir": dir_sign, "depth": depth_band, "scale": scale_f}

## Returns the entry index nearest to a local tap/click within max_dist, or -1.
func select_nearest(local_pos: Vector2, max_dist: float = 30.0) -> int:
	if compact or entries.is_empty():
		return -1
	var max_drawn := mini(entries.size(), 36)
	var best := -1
	var best_dist := max_dist
	for i in range(max_drawn):
		var entry_idx := i if entries.size() <= max_drawn else int(float(i) * float(entries.size()) / float(max_drawn))
		var pos: Vector2 = swimmer_pose(entry_idx, i)["pos"]
		var d := pos.distance_to(local_pos)
		if d <= best_dist:
			best_dist = d
			best = entry_idx
	if best >= 0:
		selected_index = best
	return best

func _draw_swimmer(pos: Vector2, dir_sign: float, scale_f: float, archetype: int, body: Color, fin: Color, eye: Color, seed_phase: float) -> void:
	draw_texture_rect(_glow, Rect2(pos - Vector2(26, 26) * scale_f, Vector2(52, 52) * scale_f), false, Color(body, 0.16))
	var angle := 0.0 if dir_sign > 0.0 else PI
	var flap := sin(time * (7.5 if archetype == 1 else 4.2) + seed_phase) * 2.0
	draw_set_transform(pos, angle, Vector2(scale_f, scale_f))
	match archetype:
		WildlifeDef.Archetype.DARTLING:
			draw_colored_polygon(PackedVector2Array([Vector2(-6, 0), Vector2(-13, -4), Vector2(-11, 0), Vector2(-13, 4)]), fin)
			draw_colored_polygon(PackedVector2Array([Vector2(8, 0), Vector2(0, -4.5), Vector2(-7, -2), Vector2(-7, 2), Vector2(0, 4.5)]), body)
			draw_circle(Vector2(4.5, -1.0), 1.4, eye)
		WildlifeDef.Archetype.LANTERN:
			draw_colored_polygon(PackedVector2Array([Vector2(-9, 0), Vector2(-16, -6), Vector2(-14, 0), Vector2(-16, 6)]), fin)
			draw_colored_polygon(PackedVector2Array([Vector2(-2, -5), Vector2(-9, -12 - flap), Vector2(5, -6)]), fin)
			draw_colored_polygon(PackedVector2Array([Vector2(-2, 5), Vector2(-9, 12 + flap), Vector2(5, 6)]), fin)
			draw_circle(Vector2.ZERO, 10.5, body)
			draw_circle(Vector2(11.0, -5.0), 2.2, Color("#fff3c4"))
			draw_circle(Vector2(5.0, -2.0), 2.0, eye)
		_:
			draw_colored_polygon(PackedVector2Array([Vector2(-7, 0), Vector2(-14, -5), Vector2(-12, 0), Vector2(-14, 5)]), fin)
			draw_colored_polygon(PackedVector2Array([Vector2(-2, -3), Vector2(-8, -10 - flap), Vector2(5, -4)]), fin)
			draw_colored_polygon(PackedVector2Array([Vector2(-2, 3), Vector2(-8, 10 + flap), Vector2(5, 4)]), fin)
			draw_circle(Vector2.ZERO, 8.0, body)
			draw_circle(Vector2(2.0, 0.0), 4.5, body.lightened(0.22))
			draw_circle(Vector2(4.5, -1.8), 1.9, eye)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
