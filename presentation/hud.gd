class_name HUD
extends Control
## Screen-space instrument panel, minimap, contextual prompts, boon draft and
## settlement overlays. Minimap intel is restricted to explored geometry,
## the known dock and the ship.

const PANEL_BG := Color(0.035, 0.065, 0.10, 0.88)
const PANEL_BORDER := Color(0.20, 0.38, 0.45, 0.75)
const TEXT_MAIN := Color("#d9f2f2")
const TEXT_DIM := Color("#7fa3b0")
const MINT := Color("#83f5db")
const AMBER := Color("#ffcd77")
const CORAL := Color("#ff8577")
const PINK := Color("#eea0cd")
const PAUSE_CARD_SIZE := Vector2(500.0, 392.0)

var sim: ExpeditionSim
var muted: bool = false
var managed_by_hub: bool = false
var view_25d: bool = true
var detail_label: String = "Auto"
var camera_label: String = "Tactical"
var zoom_pct: int = 100
var pause_cursor: int = 0
var camera_flash: float = 0.0
var settlement: Dictionary = {}
var draft_cursor: int = 0
var overlay_locked: bool = false
var touch_hint: bool = false
var toasts: Array[Dictionary] = []
var banner_time: float = 5.5
var banner_title: String = ""
var banner_body: String = ""
var _font: Font
var _map_snapshot: Dictionary = {}

## Single source of truth for overlay button rects (drawn + touch/mouse hit-tested).
## Optional trailing args keep legacy callers valid; action order [0..5] is stable:
## 0 Resume, 1 Restart, 2 Abandon, 3 Mute, 4 View (V), 5 Detail (FX), and [6..8]
## add 2.5D Camera preset (C), Zoom − and Zoom +.
static func pause_regions(
	w: float,
	h: float,
	managed_by_hub: bool,
	is_muted: bool,
	view_25d: bool = true,
	detail_label: String = "Auto",
	camera_label: String = "Tactical",
	zoom_pct: int = 100
) -> Array[Dictionary]:
	var origin := Vector2((w - PAUSE_CARD_SIZE.x) * 0.5, (h - PAUSE_CARD_SIZE.y) * 0.5)
	var cam_col := MINT if view_25d and camera_label == "Chase" else (TEXT_MAIN if view_25d else TEXT_DIM)
	return [
		{"rect": Rect2(origin + Vector2(24, 296), Vector2(216, 38)), "action": &"resume", "index": 0, "key": "Esc / E", "label": "Resume", "color": MINT, "enabled": true},
		{"rect": Rect2(origin + Vector2(256, 296), Vector2(220, 38)), "action": &"retry", "index": 0, "key": "R / X", "label": "Restart", "color": TEXT_MAIN, "enabled": true},
		{"rect": Rect2(origin + Vector2(24, 342), Vector2(300, 36)), "action": &"abandon", "index": 0, "key": "N / Y", "label": "Abandon to Command Hub" if managed_by_hub else "New sector", "color": CORAL if managed_by_hub else TEXT_MAIN, "enabled": true},
		{"rect": Rect2(origin + Vector2(340, 342), Vector2(136, 36)), "action": &"toggle_mute", "index": 0, "key": "M", "label": "MUTED" if is_muted else "Sound ON", "color": AMBER if is_muted else TEXT_DIM, "enabled": true},
		{"rect": Rect2(origin + Vector2(24, 198), Vector2(216, 36)), "action": &"toggle_view", "index": 0, "key": "V", "label": "2.5D Depth" if view_25d else "Classic 2D", "color": MINT if view_25d else AMBER, "enabled": true},
		{"rect": Rect2(origin + Vector2(256, 198), Vector2(220, 36)), "action": &"cycle_detail", "index": 0, "key": "FX", "label": "3D FX: %s" % detail_label if view_25d else "FX: %s (2D)" % detail_label, "color": TEXT_MAIN if view_25d else TEXT_DIM, "enabled": true},
		{"rect": Rect2(origin + Vector2(24, 252), Vector2(216, 36)), "action": &"cycle_camera", "index": 0, "key": "C", "label": ("Cam: %s" % camera_label) if view_25d else "Cam: 2.5D only", "color": cam_col, "enabled": view_25d},
		{"rect": Rect2(origin + Vector2(256, 252), Vector2(106, 36)), "action": &"zoom_out", "index": 0, "key": "−", "label": ("Zoom %d%%" % zoom_pct) if view_25d else "2.5D only", "color": TEXT_MAIN if view_25d else TEXT_DIM, "enabled": view_25d},
		{"rect": Rect2(origin + Vector2(370, 252), Vector2(106, 36)), "action": &"zoom_in", "index": 0, "key": "+", "label": ("In · %d%%" % zoom_pct) if view_25d else "2.5D only", "color": TEXT_MAIN if view_25d else TEXT_DIM, "enabled": view_25d},
	]

## Directional focus across pause_regions (keyboard arrows / D-pad / left stick).
## Prefers nearest rect along dir with strong cross-axis alignment; wraps at edges.
static func move_pause_focus(regions: Array[Dictionary], current: int, dir: Vector2) -> int:
	if regions.is_empty():
		return 0
	var cur := clampi(current, 0, regions.size() - 1)
	var unit := dir.normalized()
	if unit.length_squared() < 0.5:
		return cur
	var from: Vector2 = (regions[cur]["rect"] as Rect2).get_center()
	var best := -1
	var best_cost := INF
	var any_enabled := false
	for r in regions:
		if bool(r.get("enabled", true)):
			any_enabled = true
	for i in range(regions.size()):
		if i == cur:
			continue
		if any_enabled and not bool(regions[i].get("enabled", true)):
			continue
		var d: Vector2 = (regions[i]["rect"] as Rect2).get_center() - from
		var along := d.dot(unit)
		if along <= 4.0:
			continue
		var perp := absf(d.x * unit.y - d.y * unit.x)
		var cost := along + perp * 2.5
		if cost < best_cost:
			best_cost = cost
			best = i
	if best != -1:
		return best
	# Wrap to the opposite edge, keeping the closest cross-axis alignment.
	var wrap := cur
	var wrap_cost := INF
	for i in range(regions.size()):
		if i == cur:
			continue
		if any_enabled and not bool(regions[i].get("enabled", true)):
			continue
		var d: Vector2 = (regions[i]["rect"] as Rect2).get_center() - from
		var behind := -d.dot(unit)
		if behind <= 4.0:
			continue
		var perp := absf(d.x * unit.y - d.y * unit.x)
		var cost := perp * 3.0 - behind * 0.5
		if cost < wrap_cost:
			wrap_cost = cost
			wrap = i
	return wrap

static func draft_regions(w: float, h: float, choice_count: int, accrued_salvage: int, next_depth: int) -> Array[Dictionary]:
	var origin := Vector2((w - 680.0) * 0.5, (h - 310.0) * 0.5)
	var regions: Array[Dictionary] = []
	for i in range(choice_count):
		regions.append({
			"rect": Rect2(origin + Vector2(24 + float(i) * 214.0, 76), Vector2(204, 150)),
			"action": &"boon_card", "index": i, "key": str(i + 1), "label": "", "color": MINT,
		})
	regions.append({
		"rect": Rect2(origin + Vector2(24, 242), Vector2(244, 48)),
		"action": &"extract", "index": 0, "key": "Tab / LB", "label": "Extract · bank %d◆" % accrued_salvage, "color": AMBER,
	})
	regions.append({
		"rect": Rect2(origin + Vector2(284, 242), Vector2(372, 48)),
		"action": &"descend", "index": 0, "key": "E / A", "label": "Install boon & Descend to Depth %d" % next_depth, "color": MINT,
	})
	return regions

static func end_regions(w: float, h: float, managed_by_hub: bool, is_endless: bool, won: bool, has_next_stage: bool) -> Array[Dictionary]:
	var origin := Vector2((w - 560.0) * 0.5, (h - 348.0) * 0.5)
	var y := 272.0
	if not managed_by_hub:
		return [
			{"rect": Rect2(origin + Vector2(26, y), Vector2(246, 54)), "action": &"retry", "index": 0, "key": "R / X", "label": "Retry same seed", "color": MINT},
			{"rect": Rect2(origin + Vector2(288, y), Vector2(246, 54)), "action": &"abandon", "index": 0, "key": "N / Y", "label": "New seed", "color": AMBER},
		]
	if is_endless:
		return [
			{"rect": Rect2(origin + Vector2(26, y), Vector2(246, 54)), "action": &"retry", "index": 0, "key": "R / E / A", "label": "New Endless run", "color": MINT},
			{"rect": Rect2(origin + Vector2(288, y), Vector2(246, 54)), "action": &"hub", "index": 0, "key": "N / Esc", "label": "Command Hub", "color": AMBER},
		]
	if won and has_next_stage:
		return [
			{"rect": Rect2(origin + Vector2(26, y), Vector2(160, 54)), "action": &"primary", "index": 0, "key": "E / A", "label": "Next mission", "color": MINT},
			{"rect": Rect2(origin + Vector2(198, y), Vector2(160, 54)), "action": &"retry", "index": 0, "key": "R / X", "label": "Replay", "color": TEXT_MAIN},
			{"rect": Rect2(origin + Vector2(370, y), Vector2(164, 54)), "action": &"hub", "index": 0, "key": "N / Esc", "label": "Command Hub", "color": AMBER},
		]
	return [
		{"rect": Rect2(origin + Vector2(26, y), Vector2(246, 54)), "action": &"retry", "index": 0, "key": "R / E / A", "label": "Replay mission", "color": MINT},
		{"rect": Rect2(origin + Vector2(288, y), Vector2(246, 54)), "action": &"hub", "index": 0, "key": "N / Esc", "label": "Command Hub", "color": AMBER},
	]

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
	set_anchors_preset(Control.PRESET_TOP_LEFT)
	_sync_viewport_size()
	get_viewport().size_changed.connect(_sync_viewport_size)

func _sync_viewport_size() -> void:
	var vp := get_viewport_rect().size
	if vp.x > 0.0 and vp.y > 0.0 and size != vp:
		set_deferred(&"size", vp)

func bind_simulation(simulation: ExpeditionSim, reset_transients: bool = true) -> void:
	sim = simulation
	settlement = {}
	draft_cursor = 0
	overlay_locked = false
	if reset_transients:
		toasts.clear()
	banner_time = 5.8 if reset_transients else 2.8
	if sim.config != null:
		banner_title = sim.config.mission_title.to_upper()
		if sim.is_endless():
			banner_body = "Depth %d · Rescue %d wildlife · dock to draft a boon or extract" % [sim.config.depth, sim.required_deliveries]
		else:
			banner_body = "%s · Rescue %d wildlife · par %s" % [sim.biome.display_name, sim.required_deliveries, _format_time(sim.config.par_time)]
	else:
		banner_title = "EVACUATE THE GLOWFIN GRAZERS"
		banner_body = "Board with E, ferry to Relay Dock, press E to transfer. Q emits sonar."
	_map_snapshot = build_minimap_snapshot(sim)
	_map_snapshot["revision"] = sim.visibility.revision
	queue_redraw()

func push_toast(text: String, color: Color = TEXT_MAIN, duration: float = 3.2) -> void:
	if not toasts.is_empty() and String(toasts.back()["text"]) == text:
		toasts.back()["life"] = duration
		toasts.back()["max_life"] = duration
		return
	toasts.append({"text": text, "color": color, "life": duration, "max_life": duration})
	while toasts.size() > 3:
		toasts.pop_front()

func notify_camera_changed() -> void:
	camera_flash = 1.4

func _process(delta: float) -> void:
	if sim == null:
		return
	banner_time = maxf(0.0, banner_time - delta)
	camera_flash = maxf(0.0, camera_flash - delta)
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
	var dims := size if size.x > 0.0 and size.y > 0.0 else get_viewport_rect().size
	var w := dims.x
	var h := dims.y
	_draw_status_panel(Rect2(16, 14, 424, 104))
	if sim.layout.thermal_surges:
		_draw_surge_strip(Rect2(16, 123, 424, 14))
	_draw_mission_panel(Rect2(452, 14, 268, 104))
	_draw_minimap_panel(Rect2(w - 224, 14, 208, 184))
	_draw_dock_bearing(Rect2(w - 224, 204, 208, 30))
	_draw_camera_status(Rect2(w - 224, 238, 208, 20))
	if not touch_hint:
		_draw_controls_hint(Vector2(16, h - 14))
	_draw_toasts(w, h)
	_draw_context_prompt(w, h)
	if banner_time > 0.0 and sim.run_state == ExpeditionSim.RunState.ACTIVE and not sim.paused:
		_draw_mission_banner(w)
	if sim.paused:
		_draw_pause_overlay(w, h)
	elif sim.run_state == ExpeditionSim.RunState.SECTOR_CLEARED:
		_draw_boon_draft(w, h)
	elif sim.run_state == ExpeditionSim.RunState.WON or sim.run_state == ExpeditionSim.RunState.LOST:
		_draw_end_overlay(w, h)

func _draw_status_panel(rect: Rect2) -> void:
	var st := sim.stats
	_panel(rect, st.accent * Color(1, 1, 1, 0.55))
	var header := "DEEPREACH"
	if sim.config != null:
		if sim.is_endless():
			header = "ENDLESS · DEPTH %d" % sim.config.depth
		else:
			header = "STAGE %d · %s" % [sim.config.stage, sim.config.mission_title.to_upper()]
	_text(rect.position + Vector2(12, 20), header.left(34), 14, MINT)
	var meta := "SEED %d" % sim.seed_value
	_text(Vector2(rect.end.x - 12, rect.position.y + 20), meta, 10, TEXT_DIM, HORIZONTAL_ALIGNMENT_RIGHT)
	var fit := "" if st.equipment_id == &"standard" else " + %s" % st.equipment_name.to_upper()
	_text(
		rect.position + Vector2(12, 37),
		"%s%s · %d m/s · %.2fx cut · %d%% filter" % [
			st.display_name.to_upper(), fit, roundi(st.max_speed), st.cutter_power, roundi(st.gas_threshold * 100.0)
		],
		10, TEXT_MAIN
	)

	var hull_frac := sim.hull_fraction()
	var hull_col := MINT if hull_frac > 0.5 else (AMBER if hull_frac > 0.25 else CORAL)
	_text(rect.position + Vector2(12, 58), "HULL", 11, TEXT_DIM)
	_segmented_bar(Rect2(rect.position + Vector2(56, 48), Vector2(250, 11)), hull_frac, hull_col, 10)
	_text(Vector2(rect.end.x - 12, rect.position.y + 58), "%d/%d" % [ceili(sim.hull), roundi(st.hull_max)], 11, hull_col, HORIZONTAL_ALIGNMENT_RIGHT)

	var gas_value := sim.current_gas()
	var exposing := gas_value > st.gas_threshold + 0.0001
	var gas_col := CORAL if exposing else AMBER
	_text(rect.position + Vector2(12, 79), "GAS", 11, TEXT_DIM)
	var bar_rect := Rect2(rect.position + Vector2(56, 69), Vector2(250, 11))
	_bar(bar_rect, gas_value, CORAL if exposing else sim.biome.gas_color)
	var tick_x := bar_rect.position.x + bar_rect.size.x * st.gas_threshold
	draw_line(Vector2(tick_x, bar_rect.position.y - 2), Vector2(tick_x, bar_rect.end.y + 2), TEXT_MAIN, 1.5)
	var gas_text := "%d%% · SAFE ≤%d%%" % [roundi(gas_value * 100.0), roundi(st.gas_threshold * 100.0)]
	if exposing:
		gas_text = "-%d/s GAS" % ceili(sim.exposure_rate)
	_text(Vector2(rect.end.x - 12, rect.position.y + 79), gas_text, 10, gas_col, HORIZONTAL_ALIGNMENT_RIGHT)

	var status := "%s · %d vents" % [sim.biome.display_name, sim.layout.vents.size()]
	var status_col := TEXT_DIM
	if sim.on_cinder_fissure:
		status = "CINDER FISSURE · -%d/s HULL" % roundi(GameRules.CINDER_DPS)
		status_col = CORAL
	elif sim.hazard_damage_rate > 0.0:
		status = "THERMAL SURGE HIT · -%d/s HULL" % ceili(sim.hazard_damage_rate)
		status_col = CORAL
	elif sim.surge_in_cover:
		status = "IN COVER · rock blocking surge heat"
		status_col = MINT
	elif sim.on_frost_slick:
		status = "FROST SLICK · low traction"
		status_col = Color("#a8ecff")
	elif st.safe_regen > 0.0 and sim.hull < st.hull_max - 0.1 and not exposing:
		status = "NANO REPAIR · +%.1f hull/s" % st.safe_regen
		status_col = MINT
	_text(rect.position + Vector2(12, 97), status, 10, status_col)

func _draw_surge_strip(rect: Rect2) -> void:
	draw_rect(rect, Color(0.06, 0.05, 0.08, 0.9))
	var progress := sim.surge_progress()
	var col := MINT
	var label := "Next thermal surge"
	if sim.surge_telegraph:
		col = AMBER
		var period := float(maxi(1, sim.biome.surge_period_ticks))
		var remain := ((1.0 - float(GameRules.SURGE_ERUPT_TICKS) / period) - progress) * period / 60.0
		label = "SURGE IN %.1fs · FIND ROCK COVER" % maxf(0.0, remain)
	elif sim.surge_erupting:
		col = CORAL
		label = "THERMAL SURGE ERUPTING"
	draw_rect(Rect2(rect.position, Vector2(rect.size.x * progress, rect.size.y)), Color(col, 0.35))
	draw_rect(rect, col * Color(1, 1, 1, 0.7), false, 1.0)
	_text(rect.position + Vector2(8, 11), label, 9, col)

func _draw_mission_panel(rect: Rect2) -> void:
	_panel(rect, PANEL_BORDER)
	var units := sim.carried_units()
	var capacity := sim.cargo_capacity()
	_text(rect.position + Vector2(12, 20), "BERTHS", 11, TEXT_DIM)
	_text(Vector2(rect.end.x - 12, rect.position.y + 20), "%d / %d" % [units, capacity], 12, AMBER if units >= capacity else TEXT_MAIN, HORIZONTAL_ALIGNMENT_RIGHT)
	var slot_w := minf(28.0, 216.0 / float(maxi(1, capacity)))
	for i in range(capacity):
		var slot := Rect2(rect.position + Vector2(12 + float(i) * (slot_w + 4.0), 27), Vector2(slot_w, 13))
		var filled := i < units
		draw_rect(slot, Color(0.55, 0.28, 0.44, 0.85) if filled else Color(0.10, 0.16, 0.22, 0.9))
		draw_rect(slot, PINK if filled else PANEL_BORDER, false, 1.0)

	var delivered := sim.delivered_count()
	var target := sim.required_deliveries
	_text(rect.position + Vector2(12, 61), "SAFE", 11, TEXT_DIM)
	_text(Vector2(rect.end.x - 12, rect.position.y + 61), "%d / %d" % [delivered, target], 12, MINT if delivered == target else TEXT_MAIN, HORIZONTAL_ALIGNMENT_RIGHT)
	var pip_step := minf(24.0, 130.0 / float(maxi(1, target)))
	for i in range(target):
		var center := rect.position + Vector2(18 + float(i) * pip_step, 73)
		var col := PINK if i < delivered else Color(0.16, 0.24, 0.31)
		if i < sim.wildlife.size() and sim.wildlife[i].status == WildlifeState.Status.DELIVERED:
			col = sim.wildlife[i].definition().body_color
		draw_colored_polygon(PackedVector2Array([
			center + Vector2(5, 0), center + Vector2(0, 4.5), center + Vector2(-5, 0), center + Vector2(0, -4.5)
		]), col)

	_text(rect.position + Vector2(12, 96), "T+ %s" % _format_time(sim.sim_time), 10, TEXT_DIM)
	var sonar_text := "Q SONAR READY"
	var sonar_col := MINT
	if sim.sonar_active_left > 0.0:
		sonar_text = "SONAR ACTIVE"
	elif sim.sonar_cooldown_left > 0.0:
		sonar_text = "SONAR %.1fs" % sim.sonar_cooldown_left
		sonar_col = TEXT_DIM
	_text(Vector2(rect.end.x - 12, rect.position.y + 96), sonar_text, 10, sonar_col, HORIZONTAL_ALIGNMENT_RIGHT)

func _draw_minimap_panel(rect: Rect2) -> void:
	_panel(rect, PANEL_BORDER)
	_text(rect.position + Vector2(10, 17), "SECTOR CHART", 11, TEXT_DIM)
	if sim.layout.used_fallback:
		_text(Vector2(rect.end.x - 10, rect.position.y + 17), "FALLBACK", 9, AMBER, HORIZONTAL_ALIGNMENT_RIGHT)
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
			var col := (def.minimap_color * sim.biome.wall_tint) if known != CavernGrid.Mat.FLOOR and def != null else Color(def.minimap_color)
			col.a = 1.0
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
	_text(rect.position + Vector2(32, 20), "RELAY DOCK · %d m" % roundi(to_dock.length() / 4.0), 11, TEXT_MAIN)

func _draw_camera_status(rect: Rect2) -> void:
	if not view_25d:
		return
	var non_default := camera_label != "Tactical" or zoom_pct != 100
	if not non_default and camera_flash <= 0.0:
		return
	var alpha := 1.0 if non_default else clampf(camera_flash / 0.4, 0.0, 1.0)
	var accent := MINT if camera_label == "Chase" else AMBER
	if not non_default:
		accent = TEXT_DIM
	var border := (accent if camera_flash > 0.0 else PANEL_BORDER) * Color(1, 1, 1, 0.85 * alpha)
	draw_rect(rect, Color(0.035, 0.065, 0.10, 0.82 * alpha))
	draw_rect(rect, border, false, 1.0)
	var reset_hint := "Pinch · C cam" if touch_hint else "Wheel/+− · 0 reset · C"
	var left_text := "%s · %d%%" % [camera_label.to_upper(), zoom_pct]
	_text(rect.position + Vector2(8, 14), left_text, 10, accent * Color(1, 1, 1, alpha))
	_text(Vector2(rect.end.x - 8, rect.position.y + 14), reset_hint, 9, TEXT_DIM * Color(1, 1, 1, alpha), HORIZONTAL_ALIGNMENT_RIGHT)

func _draw_controls_hint(pos: Vector2) -> void:
	var hint := "WASD Fly · E Rescue · Space Cut · Q Sonar"
	if not sim.is_endless():
		hint += " · Tab Ship"
	hint += " · Esc Pause"
	_text(pos + Vector2(1, 1), hint, 11, Color(0, 0, 0, 0.75))
	_text(pos, hint, 11, TEXT_DIM)
	if view_25d:
		var cam_hint := "2.5D: Wheel / + − Zoom · 0 Reset · C Chase · V 2D"
		_text(pos + Vector2(1, -17), cam_hint, 10, Color(0, 0, 0, 0.75))
		_text(pos + Vector2(0, -18), cam_hint, 10, Color(TEXT_DIM, 0.85))

func _draw_toasts(w: float, h: float) -> void:
	for i in range(toasts.size()):
		var toast := toasts[toasts.size() - 1 - i]
		var alpha := clampf(float(toast["life"]) / 0.45, 0.0, 1.0)
		var text: String = toast["text"]
		var col: Color = toast["color"]
		col.a = alpha
		var width := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x + 32.0
		var center_x := w * (0.53 if touch_hint else 0.5)
		var rect := Rect2(Vector2(center_x - width * 0.5, h - 122.0 - float(i) * 30.0), Vector2(width, 24.0))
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
	var rect := Rect2(Vector2((w - 500.0) * 0.5, 144.0), Vector2(500, 62))
	draw_rect(rect, Color(0.03, 0.06, 0.10, 0.85 * alpha))
	draw_rect(rect, Color(MINT, 0.5 * alpha), false, 1.0)
	_text(rect.position + Vector2(16, 24), banner_title.left(44), 14, Color(MINT, alpha))
	_text(rect.position + Vector2(16, 45), banner_body.left(74), 11, Color(TEXT_MAIN, alpha))

func _draw_pause_overlay(w: float, h: float) -> void:
	draw_rect(Rect2(0, 0, w, h), Color(0.015, 0.03, 0.05, 0.76))
	var rect := Rect2(Vector2((w - PAUSE_CARD_SIZE.x) * 0.5, (h - PAUSE_CARD_SIZE.y) * 0.5), PAUSE_CARD_SIZE)
	_panel(rect, MINT)
	_text(rect.position + Vector2(24, 34), "EXPEDITION PAUSED", 20, MINT)
	_text(Vector2(rect.end.x - 24, rect.position.y + 33), "2.5D · %s FX" % detail_label if view_25d else "CLASSIC 2D", 11, MINT if view_25d else AMBER, HORIZONTAL_ALIGNMENT_RIGHT)
	var st := sim.stats
	_text(rect.position + Vector2(24, 56), "%s · %s · %s" % [st.display_name, st.equipment_name, sim.biome.display_name], 12, TEXT_DIM)

	var rows := [
		["Top speed", "%d px/s" % roundi(st.max_speed), "Hold", "%d berths (%d used)" % [st.hold_capacity, sim.carried_units()]],
		["Cutter", "%.2fx" % st.cutter_power, "Gas filter", "%d%%" % roundi(st.gas_threshold * 100.0)],
		["Max hull", "%d" % roundi(st.hull_max), "Dock repair", "+%d / animal" % roundi(st.dock_repair_per_grazer)],
	]
	for i in range(rows.size()):
		var y := 84.0 + float(i) * 24.0
		_text(rect.position + Vector2(24, y), rows[i][0], 11, TEXT_DIM)
		_text(rect.position + Vector2(110, y), rows[i][1], 12, TEXT_MAIN)
		_text(rect.position + Vector2(260, y), rows[i][2], 11, TEXT_DIM)
		_text(rect.position + Vector2(345, y), rows[i][3], 12, TEXT_MAIN)

	if sim.layout.thermal_surges or sim.biome.spore_pod_count > 0 or sim.biome.frost_slick_count > 0:
		_text(rect.position + Vector2(24, 166), ("Hazards: %s" % sim.biome.hazard_summary).left(64), 10, AMBER)
	_text(rect.position + Vector2(24, 186), "Renderer (same simulation, fog & controls — V switches live)", 10, TEXT_DIM)
	_text(rect.position + Vector2(24, 246), "2.5D Camera: north-up zoom + close Chase · adaptive wall cutaway", 10, TEXT_DIM)
	_text(Vector2(rect.end.x - 24, rect.position.y + 290), "↑↓←→ select · E / A activate", 9, TEXT_DIM, HORIZONTAL_ALIGNMENT_RIGHT)
	var regions := pause_regions(w, h, managed_by_hub, muted, view_25d, detail_label, camera_label, zoom_pct)
	for idx in range(regions.size()):
		var region := regions[idx]
		var r_rect: Rect2 = region["rect"]
		var col: Color = region["color"]
		var enabled := bool(region.get("enabled", true))
		var focused := idx == pause_cursor
		draw_rect(r_rect, Color(0.10, 0.19, 0.24, 0.97) if focused and enabled else Color(0.08, 0.15, 0.20, 0.95))
		draw_rect(r_rect, col * Color(1, 1, 1, 0.75), false, 1.2)
		if focused:
			draw_rect(r_rect.grow(2.0), MINT if enabled else TEXT_DIM, false, 1.6)
		_text(r_rect.position + Vector2(9, 22), String(region["key"]), 10, col)
		_text(Vector2(r_rect.end.x - 9, r_rect.position.y + 22), String(region["label"]), 11 if r_rect.size.x < 150.0 else 12, TEXT_MAIN if enabled else TEXT_DIM, HORIZONTAL_ALIGNMENT_RIGHT)

func _draw_boon_draft(w: float, h: float) -> void:
	draw_rect(Rect2(0, 0, w, h), Color(0.015, 0.03, 0.05, 0.78))
	var rect := Rect2(Vector2((w - 680.0) * 0.5, (h - 310.0) * 0.5), Vector2(680, 310))
	_panel(rect, MINT)
	_text(rect.position + Vector2(24, 34), "DEPTH %d SECURED" % sim.config.depth, 22, MINT)
	_text(Vector2(rect.end.x - 24, rect.position.y + 32), "ACCRUED SALVAGE: %d" % sim.config.endless_accrued_salvage, 13, AMBER, HORIZONTAL_ALIGNMENT_RIGHT)
	_text(rect.position + Vector2(24, 56), "Choose one run boon to descend (+20% hull service), or extract now to bank everything.", 12, TEXT_MAIN)

	for i in range(sim.boon_choices.size()):
		var boon := sim.boon_choices[i]
		var selected := i == draft_cursor
		var card := Rect2(rect.position + Vector2(24 + float(i) * 214.0, 76), Vector2(204, 150))
		var col := MINT if selected else PANEL_BORDER
		draw_rect(card, Color(0.07, 0.15, 0.19, 0.95) if selected else Color(0.04, 0.08, 0.12, 0.95))
		draw_rect(card, col, false, 2.0 if selected else 1.0)
		_text(card.position + Vector2(14, 24), "[%d]" % (i + 1), 14, AMBER if selected else TEXT_DIM)
		_text(card.position + Vector2(14, 52), String(boon["name"]), 15, TEXT_MAIN if selected else TEXT_DIM)
		var stacks := int(sim.config.boon_levels.get(boon["id"], 0))
		if stacks > 0:
			_text(card.position + Vector2(14, 72), "Installed: x%d" % stacks, 10, MINT)
		var lines := _wrap_text(String(boon["desc"]), 12, card.size.x - 28.0)
		for l in range(lines.size()):
			_text(card.position + Vector2(14, 102 + float(l) * 18.0), lines[l], 12, AMBER if selected else TEXT_MAIN)

	var regions := draft_regions(w, h, sim.boon_choices.size(), sim.config.endless_accrued_salvage, sim.config.depth + 1)
	for region in regions:
		if region["action"] == &"boon_card":
			if int(region["index"]) == draft_cursor:
				_text((region["rect"] as Rect2).position + Vector2(52, 24), "TAP AGAIN TO INSTALL" if touch_hint else "SELECTED", 9, MINT)
			continue
		var r_rect: Rect2 = region["rect"]
		var col: Color = region["color"]
		draw_rect(r_rect, Color(0.08, 0.16, 0.20, 0.96))
		draw_rect(r_rect, col, false, 1.5)
		_text(r_rect.position + Vector2(12, 19), String(region["key"]), 10, col)
		_text(r_rect.position + Vector2(12, 37), String(region["label"]), 13, TEXT_MAIN)

func _draw_end_overlay(w: float, h: float) -> void:
	draw_rect(Rect2(0, 0, w, h), Color(0.015, 0.03, 0.05, 0.78))
	var won := sim.run_state == ExpeditionSim.RunState.WON
	var accent := MINT if won else CORAL
	var rect := Rect2(Vector2((w - 560.0) * 0.5, (h - 348.0) * 0.5), Vector2(560, 348))
	_panel(rect, accent)

	var is_endless := sim.is_endless()
	var title := "MISSION COMPLETE"
	if is_endless:
		title = "EXTRACTION COMPLETE" if won else "SIGNAL LOST IN THE DEEP"
	elif not won:
		title = "HULL DEPLETED"
	_text(rect.position + Vector2(26, 38), title, 23, accent)
	var subtitle := sim.config.mission_title if sim.config != null else "Seed %d" % sim.seed_value
	_text(rect.position + Vector2(26, 60), subtitle, 13, TEXT_MAIN)

	if not is_endless and sim.config != null and sim.config.mode == &"campaign" and not settlement.is_empty():
		var stars := int(settlement.get("stars", 0))
		for i in range(3):
			var star_col := AMBER if i < stars else Color(0.20, 0.28, 0.34)
			_draw_star(rect.position + Vector2(42 + float(i) * 34.0, 90), 12.0, star_col)
		var hull_ok := sim.hull_fraction() >= 0.5
		var par_ok := sim.sim_time <= sim.config.par_time + 1e-6
		_text(rect.position + Vector2(156, 86), "%s Complete   %s Hull ≥50%%   %s Under par %s" % [
			"✓" if won else "·", "✓" if won and hull_ok else "·", "✓" if won and par_ok else "·", _format_time(sim.config.par_time)
		], 12, TEXT_MAIN)
		_text(rect.position + Vector2(156, 103), "Time %s · Hull %d%%" % [_format_time(sim.sim_time), roundi(sim.hull_fraction() * 100.0)], 11, TEXT_DIM)
		y_line_set(rect.position + Vector2(26, 118))

	var y_stats := 128.0 if not is_endless else 84.0
	var delivered_total := int(settlement.get("delivered", sim.final_delivered)) if not settlement.is_empty() else sim.final_delivered
	var stats_items: Array[Array] = []
	if is_endless:
		stats_items = [
			["DEPTHS CLEARED", str(int(settlement.get("cleared_depths", 0)))],
			["RESCUED", str(int(settlement.get("rescued_added", delivered_total)))],
			["SCORE", str(int(settlement.get("score", 0)))],
			["SALVAGE", "+%d" % int(settlement.get("salvage_gained", 0))],
		]
	else:
		stats_items = [
			["SAFE AT DOCK", "%d / %d" % [delivered_total, sim.required_deliveries]],
			["TIME", _format_time(sim.sim_time)],
			["SALVAGE", "+%d" % int(settlement.get("salvage_gained", 0))],
			["PODS DISARMED", str(sim.pods_disarmed)],
		]
	for i in range(stats_items.size()):
		var x := 26.0 + float(i) * 130.0
		_text(rect.position + Vector2(x, y_stats + 14.0), stats_items[i][0], 10, TEXT_DIM)
		_text(rect.position + Vector2(x, y_stats + 35.0), stats_items[i][1], 17, AMBER if i == 3 or (is_endless and i == 2) else TEXT_MAIN)

	var y_note := y_stats + 60.0
	if not settlement.is_empty():
		var notes: Array[String] = []
		if int(settlement.get("rescued_added", 0)) > 0:
			notes.append("%d resident%s joined the Sanctuary" % [int(settlement["rescued_added"]), "" if int(settlement["rescued_added"]) == 1 else "s"])
		if String(settlement.get("unlocked_ship", &"")) != "":
			notes.append("NEW SHIP UNLOCKED: %s" % GameRules.ship_by_id(StringName(String(settlement["unlocked_ship"]))).display_name.to_upper())
		if String(settlement.get("unlocked_equipment", &"")) != "":
			notes.append("NEW MODULE UNLOCKED: %s" % GameRules.equipment_by_id(StringName(String(settlement["unlocked_equipment"]))).display_name.to_upper())
		if bool(settlement.get("first_clear", false)) and won:
			notes.append("First-clear bonus secured")
		if is_endless and (bool(settlement.get("new_best_depth", false)) or bool(settlement.get("new_best_score", false))):
			notes.append("NEW ENDLESS RECORD")
		if notes.is_empty():
			notes.append("Replay missions to earn missing stars and upgrade salvage.")
		for n in range(mini(3, notes.size())):
			var is_unlock := notes[n].begins_with("NEW ")
			_text(rect.position + Vector2(26, y_note + float(n) * 18.0), "• " + notes[n], 11, AMBER if is_unlock else TEXT_MAIN)
	else:
		_text(rect.position + Vector2(26, y_note), "Settling expedition log…", 11, TEXT_DIM)

	var has_next := sim.config != null and sim.config.stage < CampaignCatalog.STAGE_COUNT
	for region in end_regions(w, h, managed_by_hub, is_endless, won, has_next):
		_key_card(region["rect"], String(region["key"]), String(region["label"]), region["color"])

	if overlay_locked:
		_text(Vector2(rect.end.x - 26, rect.position.y + 20), "…", 12, TEXT_DIM, HORIZONTAL_ALIGNMENT_RIGHT)

func y_line_set(pos: Vector2) -> void:
	draw_line(pos, pos + Vector2(508, 0), PANEL_BORDER, 1.0)

func _draw_star(center: Vector2, radius: float, col: Color) -> void:
	var pts := PackedVector2Array()
	for i in range(10):
		var r := radius if i % 2 == 0 else radius * 0.45
		pts.append(center + Vector2.from_angle(-PI * 0.5 + float(i) * PI / 5.0) * r)
	draw_colored_polygon(pts, col)

func _key_card(rect: Rect2, key: String, label: String, col: Color) -> void:
	draw_rect(rect, Color(0.08, 0.14, 0.19, 0.92))
	draw_rect(rect, col * Color(1, 1, 1, 0.65), false, 1.0)
	_text(rect.position + Vector2(12, 22), key, 14, col)
	_text(rect.position + Vector2(12, 42), label, 12, TEXT_MAIN)

func _wrap_text(text: String, font_size: int, max_width: float) -> Array[String]:
	var lines: Array[String] = []
	var current := ""
	for word in text.split(" ", false):
		var candidate := word if current.is_empty() else current + " " + word
		if _font.get_string_size(candidate, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > max_width and not current.is_empty():
			lines.append(current)
			current = word
		else:
			current = candidate
	if not current.is_empty():
		lines.append(current)
	return lines

func _panel(rect: Rect2, border: Color) -> void:
	draw_rect(rect, PANEL_BG)
	draw_rect(rect, border, false, 1.0)
	draw_line(rect.position, rect.position + Vector2(10, 0), border, 2.0)
	draw_line(rect.position, rect.position + Vector2(0, 10), border, 2.0)
	draw_line(rect.end, rect.end - Vector2(10, 0), border, 2.0)
	draw_line(rect.end, rect.end - Vector2(0, 10), border, 2.0)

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
	if align == HORIZONTAL_ALIGNMENT_RIGHT:
		draw_pos.x -= _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	elif align == HORIZONTAL_ALIGNMENT_CENTER:
		draw_pos.x -= _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x * 0.5
	draw_string(_font, draw_pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, col)

static func _format_time(seconds: float) -> String:
	var whole := maxi(0, int(seconds))
	return "%02d:%02d" % [whole / 60, whole % 60]
