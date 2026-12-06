class_name HUD
extends Control
## Screen-space instrument panel, minimap, contextual prompts and overlays.
## Reads ExpeditionSim and VisibilityField only; minimap intel is restricted to
## explored geometry, the known dock and the ship.

const PANEL_BG := Color(0.035, 0.065, 0.10, 0.86)
const PANEL_BORDER := Color(0.20, 0.38, 0.45, 0.75)
const TEXT_MAIN := Color("#d9f2f2")
const TEXT_DIM := Color("#7fa3b0")
const MINT := Color("#83f5db")
const AMBER := Color("#ffcd77")
const CORAL := Color("#ff8577")
const PINK := Color("#eea0cd")

var sim: ExpeditionSim
var muted: bool = false
var toasts: Array[Dictionary] = []
var banner_time: float = 5.5
var _font: Font
var _map_snapshot: Dictionary = {}

static func build_minimap_snapshot(simulation: ExpeditionSim) -> Dictionary:
	var cells := PackedByteArray()
	cells.resize(simulation.grid.cell_count())
	for i in range(cells.size()):
		if simulation.visibility.explored[i] == 1:
			cells[i] = simulation.visibility.mapped_material[i]
		else:
			cells[i] = CavernGrid.UNKNOWN_MATERIAL
	return {
		"size": simulation.grid.size,
		"cells": cells,
		"dock": simulation.layout.dock,
		"ship_cell": simulation.grid.world_to_cell(simulation.ship_position),
		"ship_pos": simulation.ship_position / simulation.grid.cell_size,
		"heading": simulation.heading,
	}

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = ThemeDB.fallback_font
	set_anchors_preset(Control.PRESET_FULL_RECT)

func bind_simulation(simulation: ExpeditionSim) -> void:
	sim = simulation
	toasts.clear()
	banner_time = 5.5
	_map_snapshot = build_minimap_snapshot(sim)
	queue_redraw()

func push_toast(text: String, color: Color = TEXT_MAIN, duration: float = 3.2) -> void:
	if not toasts.is_empty() and String(toasts.back()["text"]) == text:
		toasts.back()["life"] = duration
		toasts.back()["max_life"] = duration
		return
	toasts.append({"text": text, "color": color, "life": duration, "max_life": duration})
	while toasts.size() > 3:
		toasts.pop_front()

func _process(delta: float) -> void:
	if sim == null:
		return
	banner_time = maxf(0.0, banner_time - delta)
	for i in range(toasts.size() - 1, -1, -1):
		toasts[i]["life"] = float(toasts[i]["life"]) - delta
		if float(toasts[i]["life"]) <= 0.0:
			toasts.remove_at(i)
	if sim.visibility.revision != int(_map_snapshot.get("revision", -1)):
		_map_snapshot = build_minimap_snapshot(sim)
		_map_snapshot["revision"] = sim.visibility.revision
	_map_snapshot["ship_cell"] = sim.grid.world_to_cell(sim.ship_position)
	_map_snapshot["ship_pos"] = sim.ship_position / sim.grid.cell_size
	_map_snapshot["heading"] = sim.heading
	queue_redraw()

func _draw() -> void:
	if sim == null or _font == null:
		return
	var w := size.x
	var h := size.y
	_draw_status_panel(Rect2(16, 14, 424, 98))
	_draw_mission_panel(Rect2(452, 14, 268, 98))
	_draw_minimap_panel(Rect2(w - 224, 14, 208, 184))
	_draw_dock_bearing(Rect2(w - 224, 204, 208, 30))
	_draw_controls_hint(Vector2(16, h - 14))
	_draw_toasts(w, h)
	_draw_context_prompt(w, h)
	if banner_time > 0.0 and sim.run_state == ExpeditionSim.RunState.ACTIVE and not sim.paused:
		_draw_mission_banner(w)
	if sim.paused:
		_draw_pause_overlay(w, h)
	elif sim.run_state != ExpeditionSim.RunState.ACTIVE:
		_draw_end_overlay(w, h)

func _draw_status_panel(rect: Rect2) -> void:
	var ship := sim.current_ship()
	_panel(rect, ship.accent * Color(1, 1, 1, 0.55))
	_text(rect.position + Vector2(12, 21), "DEEPREACH", 16, MINT)
	var meta := "SEED %d · GEN v%d" % [sim.seed_value, sim.layout.generator_version]
	_text(Vector2(rect.end.x - 12, rect.position.y + 20), meta, 11, TEXT_DIM, HORIZONTAL_ALIGNMENT_RIGHT, 210)
	_text(
		rect.position + Vector2(12, 38),
		"%s  ·  %d m/s  ·  %.2fx cutter  ·  %d%% filter" % [
			ship.display_name.to_upper(), roundi(ship.max_speed), ship.cutter_power, roundi(ship.gas_threshold * 100.0)
		],
		11, TEXT_MAIN
	)

	var hull_frac := clampf(sim.hull / ship.hull_max, 0.0, 1.0)
	var hull_col := MINT if hull_frac > 0.5 else (AMBER if hull_frac > 0.25 else CORAL)
	_text(rect.position + Vector2(12, 58), "HULL", 11, TEXT_DIM)
	_segmented_bar(Rect2(rect.position + Vector2(56, 48), Vector2(250, 11)), hull_frac, hull_col, 10)
	_text(Vector2(rect.end.x - 12, rect.position.y + 58), "%d%%" % ceili(sim.hull), 12, hull_col, HORIZONTAL_ALIGNMENT_RIGHT, 80)

	var gas_value := sim.current_gas()
	var exposing := gas_value > ship.gas_threshold + 0.0001
	var gas_col := AMBER if not exposing else CORAL
	_text(rect.position + Vector2(12, 79), "GAS", 11, TEXT_DIM)
	var bar_rect := Rect2(rect.position + Vector2(56, 69), Vector2(250, 11))
	_bar(bar_rect, gas_value, Color(0.86, 0.73, 0.25) if not exposing else CORAL)
	var tick_x := bar_rect.position.x + bar_rect.size.x * ship.gas_threshold
	draw_line(Vector2(tick_x, bar_rect.position.y - 2), Vector2(tick_x, bar_rect.end.y + 2), TEXT_MAIN, 1.5)
	var gas_text := "%d%% · SAFE ≤%d%%" % [roundi(gas_value * 100.0), roundi(ship.gas_threshold * 100.0)]
	if exposing:
		gas_text = "-%d/s EXPOSURE" % ceili(sim.exposure_rate)
		if int(Time.get_ticks_msec() / 250) % 2 == 0:
			gas_col = Color("#fff1cf")
	_text(Vector2(rect.end.x - 12, rect.position.y + 79), gas_text, 11, gas_col, HORIZONTAL_ALIGNMENT_RIGHT, 116)

func _draw_mission_panel(rect: Rect2) -> void:
	_panel(rect, PANEL_BORDER)
	var carried := sim.carried_count()
	var capacity := sim.cargo_capacity()
	_text(rect.position + Vector2(12, 20), "HOLD", 11, TEXT_DIM)
	_text(Vector2(rect.end.x - 12, rect.position.y + 20), "%d / %d" % [carried, capacity], 12, AMBER if carried >= capacity else TEXT_MAIN, HORIZONTAL_ALIGNMENT_RIGHT, 80)
	for i in range(capacity):
		var slot := Rect2(rect.position + Vector2(12 + i * 34, 28), Vector2(28, 14))
		var filled := i < carried
		draw_rect(slot, Color(0.55, 0.28, 0.44, 0.85) if filled else Color(0.10, 0.16, 0.22, 0.9))
		draw_rect(slot, PINK if filled else PANEL_BORDER, false, 1.0)
		if filled:
			draw_circle(slot.get_center(), 3.5, PINK)

	var delivered := sim.delivered_count()
	_text(rect.position + Vector2(12, 63), "SAFE", 11, TEXT_DIM)
	_text(Vector2(rect.end.x - 12, rect.position.y + 63), "%d / %d" % [delivered, GameRules.WILDLIFE_COUNT], 12, MINT if delivered == 4 else TEXT_MAIN, HORIZONTAL_ALIGNMENT_RIGHT, 80)
	for i in range(GameRules.WILDLIFE_COUNT):
		var center := rect.position + Vector2(23 + i * 26, 76)
		var col := PINK if i < delivered else Color(0.16, 0.24, 0.31)
		var diamond := PackedVector2Array([
			center + Vector2(6, 0), center + Vector2(0, 5), center + Vector2(-6, 0), center + Vector2(0, -5)
		])
		draw_colored_polygon(diamond, col)
	_text(Vector2(rect.end.x - 12, rect.position.y + 82), "T+ %s · %s" % [_format_time(sim.sim_time), "MUTED" if muted else "SOUND"], 10, TEXT_DIM, HORIZONTAL_ALIGNMENT_RIGHT, 130)

func _draw_minimap_panel(rect: Rect2) -> void:
	_panel(rect, PANEL_BORDER)
	_text(rect.position + Vector2(10, 17), "SECTOR CHART", 11, TEXT_DIM)
	if sim.layout.used_fallback:
		_text(Vector2(rect.end.x - 10, rect.position.y + 17), "FALLBACK", 9, AMBER, HORIZONTAL_ALIGNMENT_RIGHT, 80)
	var origin := rect.position + Vector2(8, 24)
	var scale_px := 3.0
	var grid_size: Vector2i = _map_snapshot["size"]
	var cells: PackedByteArray = _map_snapshot["cells"]
	var map_size := Vector2(grid_size) * scale_px
	draw_rect(Rect2(origin - Vector2.ONE, map_size + Vector2(2, 2)), Color(0.02, 0.04, 0.07))
	draw_rect(Rect2(origin, map_size), Color("#0b141f"))
	for y in range(grid_size.y):
		for x in range(grid_size.x):
			var known := cells[y * grid_size.x + x]
			if known == CavernGrid.UNKNOWN_MATERIAL:
				continue
			var def := sim.material_def(known)
			var col := def.minimap_color if def != null else Color("#223344")
			if sim.visibility.seen[y * grid_size.x + x] == 1:
				col = col.lightened(0.18)
			draw_rect(Rect2(origin + Vector2(x, y) * scale_px, Vector2(scale_px, scale_px)), col)
	var dock: Vector2i = _map_snapshot["dock"]
	var dock_pt := origin + (Vector2(dock) + Vector2(0.5, 0.5)) * scale_px
	var blink := 0.65 + 0.35 * sin(Time.get_ticks_msec() * 0.006)
	draw_circle(dock_pt, 3.2, MINT * Color(1, 1, 1, blink))
	var ship_pt := origin + (_map_snapshot["ship_pos"] as Vector2) * scale_px
	var heading: Vector2 = _map_snapshot["heading"]
	draw_line(ship_pt, ship_pt + heading * 6.0, Color(1, 1, 1, 0.8), 1.0)
	draw_circle(ship_pt, 2.3, Color.WHITE)

func _draw_dock_bearing(rect: Rect2) -> void:
	if sim.at_dock():
		_panel(rect, MINT * Color(1, 1, 1, 0.5))
		_text(rect.position + Vector2(10, 20), "● DOCKED AT RELAY", 11, MINT)
		return
	_panel(rect, PANEL_BORDER)
	var to_dock: Vector2 = sim.grid.center(sim.layout.dock) - sim.ship_position
	var dir := to_dock.normalized()
	var center := rect.position + Vector2(16, 15)
	var side := dir.orthogonal()
	draw_colored_polygon(PackedVector2Array([center + dir * 7.0, center - dir * 5.0 + side * 4.5, center - dir * 5.0 - side * 4.5]), MINT)
	var meters := roundi(to_dock.length() / 4.0)
	_text(rect.position + Vector2(32, 20), "RELAY DOCK · %d m" % meters, 11, TEXT_MAIN)

func _draw_controls_hint(pos: Vector2) -> void:
	var hint := "WASD / Stick Fly   ·   E / A Rescue   ·   Space / RT Cut   ·   Tab / LB Ship at dock   ·   M Sound   ·   Esc / Start Pause"
	_text(pos + Vector2(1, 1), hint, 11, Color(0, 0, 0, 0.75))
	_text(pos, hint, 11, TEXT_DIM)

func _draw_toasts(w: float, h: float) -> void:
	for i in range(toasts.size()):
		var toast := toasts[toasts.size() - 1 - i]
		var alpha := clampf(float(toast["life"]) / 0.45, 0.0, 1.0)
		var text: String = toast["text"]
		var col: Color = toast["color"]
		col.a = alpha
		var width := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x + 32.0
		var rect := Rect2(Vector2((w - width) * 0.5, h - 122.0 - float(i) * 30.0), Vector2(width, 24.0))
		draw_rect(rect, Color(0.03, 0.06, 0.09, 0.88 * alpha))
		draw_rect(Rect2(rect.position, Vector2(3, rect.size.y)), col)
		_text(rect.position + Vector2(14, 16.5), text, 13, col)

func _draw_context_prompt(w: float, h: float) -> void:
	var prompt := sim.context_prompt()
	var kind: StringName = prompt["kind"]
	if kind == &"none":
		return
	var text: String = prompt["text"]
	var col := MINT
	if kind == &"hold_full" or kind == &"return":
		col = AMBER
	elif kind == &"dock_unload":
		col = PINK
	var width := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x + 36.0
	var rect := Rect2(Vector2((w - width) * 0.5, h - 82.0), Vector2(width, 28.0))
	_panel(rect, col)
	_text(rect.position + Vector2(18, 19), text, 13, col)

func _draw_mission_banner(w: float) -> void:
	var alpha := clampf(banner_time / 0.8, 0.0, 1.0)
	var rect := Rect2(Vector2((w - 460.0) * 0.5, 122.0), Vector2(460, 64))
	draw_rect(rect, Color(0.03, 0.06, 0.10, 0.85 * alpha))
	draw_rect(rect, Color(MINT, 0.5 * alpha), false, 1.0)
	_text(rect.position + Vector2(16, 25), "EVACUATE FOUR GLOWFIN GRAZERS", 15, Color(MINT, alpha))
	_text(rect.position + Vector2(16, 47), "Board with E, ferry to Relay Dock, press E to transfer. Avoid dense amber gas.", 11, Color(TEXT_MAIN, alpha))

func _draw_pause_overlay(w: float, h: float) -> void:
	draw_rect(Rect2(0, 0, w, h), Color(0.015, 0.03, 0.05, 0.74))
	var rect := Rect2(Vector2((w - 500.0) * 0.5, (h - 330.0) * 0.5), Vector2(500, 330))
	_panel(rect, MINT)
	_text(rect.position + Vector2(24, 34), "EXPEDITION PAUSED", 20, MINT)
	_text(rect.position + Vector2(24, 56), "Gas diffusion, hull exposure and flight clock are frozen.", 12, TEXT_DIM)
	_text(rect.position + Vector2(24, 90), "DOCK LOADOUTS", 12, TEXT_DIM)
	_text(rect.position + Vector2(150, 90), "SPEED     HOLD     CUTTER     FILTER", 11, TEXT_DIM)
	for i in range(sim.ships.size()):
		var ship := sim.ships[i]
		var y := 116.0 + float(i) * 28.0
		var selected := i == sim.loadout_index
		var col := ship.accent if selected else TEXT_DIM
		if selected:
			draw_rect(Rect2(rect.position + Vector2(16, y - 16), Vector2(468, 23)), Color(0.12, 0.24, 0.28, 0.7))
		_text(rect.position + Vector2(24, y), ("▶ " if selected else "  ") + ship.display_name, 13, col)
		_text(rect.position + Vector2(150, y), "%d m/s        %d          %.2fx         %d%%" % [
			roundi(ship.max_speed), ship.hold_capacity, ship.cutter_power, roundi(ship.gas_threshold * 100.0)
		], 12, col)
	_text(rect.position + Vector2(24, 222), "Each glowfin unloaded at Relay Dock repairs up to 15 hull.", 11, TEXT_MAIN)
	_text(rect.position + Vector2(24, 258), "[Esc / Start]  Resume expedition", 13, MINT)
	_text(rect.position + Vector2(24, 286), "[R / X]  Retry seed %d        [N / Y]  New sector" % sim.seed_value, 12, TEXT_MAIN)
	_text(rect.position + Vector2(24, 310), "Switch ships at Relay Dock with an empty hold: Tab / LB", 11, TEXT_DIM)

func _draw_end_overlay(w: float, h: float) -> void:
	draw_rect(Rect2(0, 0, w, h), Color(0.015, 0.03, 0.05, 0.76))
	var won := sim.run_state == ExpeditionSim.RunState.WON
	var accent := MINT if won else CORAL
	var rect := Rect2(Vector2((w - 480.0) * 0.5, (h - 270.0) * 0.5), Vector2(480, 270))
	_panel(rect, accent)
	_text(rect.position + Vector2(26, 40), "ALL GLOWFINS SAFE" if won else "HULL DEPLETED", 24, accent)
	var subtitle := "Every grazer was evacuated from the caverns." if won else "%d of %d glowfins reached Relay Dock before hull loss." % [sim.final_delivered, GameRules.WILDLIFE_COUNT]
	_text(rect.position + Vector2(26, 66), subtitle, 13, TEXT_MAIN)

	var stats := [
		["EVACUATED", "%d / %d" % [sim.final_delivered, GameRules.WILDLIFE_COUNT]],
		["TIME", _format_time(sim.sim_time)],
		["HULL", "%d%%" % ceili(sim.hull)],
		["SEED", str(sim.seed_value)],
	]
	for i in range(stats.size()):
		var x := 26.0 + float(i) * 110.0
		_text(rect.position + Vector2(x, 104), stats[i][0], 10, TEXT_DIM)
		_text(rect.position + Vector2(x, 126), stats[i][1], 17, TEXT_MAIN)

	_key_card(Rect2(rect.position + Vector2(26, 158), Vector2(204, 58)), "R / X", "Retry same seed", MINT)
	_key_card(Rect2(rect.position + Vector2(250, 158), Vector2(204, 58)), "N / Y", "New expedition", AMBER)
	_text(rect.position + Vector2(26, 244), "Ship: %s · Generator v%d · Sim v%d" % [sim.current_ship().display_name, sim.layout.generator_version, GameRules.SIM_VERSION], 11, TEXT_DIM)

func _key_card(rect: Rect2, key: String, label: String, col: Color) -> void:
	draw_rect(rect, Color(0.08, 0.14, 0.19, 0.9))
	draw_rect(rect, col * Color(1, 1, 1, 0.65), false, 1.0)
	_text(rect.position + Vector2(14, 24), key, 16, col)
	_text(rect.position + Vector2(14, 45), label, 12, TEXT_MAIN)

func _panel(rect: Rect2, border: Color) -> void:
	draw_rect(rect, PANEL_BG)
	draw_rect(rect, border, false, 1.0)
	var c := border
	draw_line(rect.position, rect.position + Vector2(10, 0), c, 2.0)
	draw_line(rect.position, rect.position + Vector2(0, 10), c, 2.0)
	draw_line(rect.end, rect.end - Vector2(10, 0), c, 2.0)
	draw_line(rect.end, rect.end - Vector2(0, 10), c, 2.0)

func _bar(rect: Rect2, frac: float, col: Color) -> void:
	draw_rect(rect, Color(0.09, 0.14, 0.19, 0.95))
	var clamped := clampf(frac, 0.0, 1.0)
	if clamped > 0.001:
		draw_rect(Rect2(rect.position, Vector2(rect.size.x * clamped, rect.size.y)), col)
	draw_rect(rect, PANEL_BORDER, false, 1.0)

func _segmented_bar(rect: Rect2, frac: float, col: Color, segments: int) -> void:
	var gap := 2.0
	var seg_w := (rect.size.x - gap * float(segments - 1)) / float(segments)
	for i in range(segments):
		var seg := Rect2(rect.position + Vector2(float(i) * (seg_w + gap), 0.0), Vector2(seg_w, rect.size.y))
		var filled := frac * float(segments) > float(i) + 0.001
		draw_rect(seg, col if filled else Color(0.09, 0.14, 0.19, 0.95))
		if not filled:
			draw_rect(seg, PANEL_BORDER * Color(1, 1, 1, 0.5), false, 1.0)

func _text(pos: Vector2, text: String, font_size: int, col: Color, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT, _width: float = -1.0) -> void:
	var draw_pos := pos
	if align != HORIZONTAL_ALIGNMENT_LEFT:
		var text_width := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		if align == HORIZONTAL_ALIGNMENT_RIGHT:
			draw_pos.x -= text_width
		elif align == HORIZONTAL_ALIGNMENT_CENTER:
			draw_pos.x -= text_width * 0.5
	draw_string(_font, draw_pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, col)

static func _format_time(seconds: float) -> String:
	var whole := int(seconds)
	return "%02d:%02d" % [whole / 60, whole % 60]
