class_name TouchControls
extends Control
## Mobile/touch adapter that merges a floating left thumbstick and right-thumb
## action cluster into SimCommand without touching simulation code. Also routes
## tap/click targets on Pause, Boon Draft and Results overlays using the exact
## region rects drawn by HUD.

signal overlay_action(action: StringName, index: int)
signal pinch_started()
signal pinch_changed(ratio: float)
signal pinch_ended()

const BASE_STICK_RADIUS := 56.0
const STICK_DEADZONE := 0.18
const MOUSE_POINTER_ID := -100
const MIN_MARGIN := 14.0
const MAX_MARGIN := 120.0
const MIN_PINCH_SPAN := 24.0
const MIN_PINCH_TRAVEL := 6.0

const COL_MINT := Color("#83f5db")
const COL_AMBER := Color("#ffcd77")
const COL_CORAL := Color("#ff8577")
const COL_PINK := Color("#eea0cd")
const COL_TEXT := Color("#d9f2f2")
const COL_DIM := Color("#7fa3b0")

var sim: ExpeditionSim
var mode: String = "auto" # "auto" | "on" | "off"
var ui_scale: float = 1.25
var managed_by_hub: bool = false
var overlay_locked: bool = false
var draft_cursor: int = 0
var muted: bool = false
var view_25d: bool = true
var detail_label: String = "Auto"
var camera_label: String = "Tactical"
var zoom_pct: int = 100
var active: bool = false

var _touch_seen: bool = false
var _stick_id: int = -1
var _stick_origin: Vector2 = Vector2.ZERO
var _stick_pos: Vector2 = Vector2.ZERO
var _button_owners: Dictionary = {} # StringName -> pointer id
var _overlay_presses: Dictionary = {} # pointer id -> {"action": StringName, "index": int}
var _world_touches: Dictionary = {} # non-button touch pointer id -> pos (pinch candidates)
var _pinch_active: bool = false
var _pinch_ids: Array[int] = []
var _pinch_start_span: float = 0.0
var _pinch_mid: Vector2 = Vector2.ZERO
var _pinch_engaged: bool = false
var _latched_interact: bool = false
var _latched_sonar: bool = false
var _latched_loadout: bool = false
var _font: Font

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_TOP_LEFT)
	_sync_viewport_size()
	get_viewport().size_changed.connect(_sync_viewport_size)
	_font = ThemeDB.fallback_font

func _sync_viewport_size() -> void:
	var vp := get_viewport_rect().size
	if vp.x > 0.0 and vp.y > 0.0 and size != vp:
		set_deferred(&"size", vp)

func bind_simulation(simulation: ExpeditionSim) -> void:
	sim = simulation
	cancel_all()

static func resolve_active(mode_setting: String, touch_seen: bool) -> bool:
	match mode_setting:
		"on":
			return true
		"off":
			return false
		_:
			return (
				touch_seen
				or OS.has_feature("mobile")
				or OS.has_feature("android")
				or OS.has_feature("ios")
				or OS.has_feature("web_android")
				or OS.has_feature("web_ios")
			)

## Converts OS safe-area insets (window px) into logical viewport margins.
func safe_insets(viewport_size: Vector2) -> Vector4:
	var result := Vector4(MIN_MARGIN, MIN_MARGIN, MIN_MARGIN, MIN_MARGIN)
	var win_size := DisplayServer.window_get_size()
	var safe := DisplayServer.get_display_safe_area()
	if win_size.x <= 0 or win_size.y <= 0 or safe.size.x <= 0 or safe.size.y <= 0:
		return result
	if safe.position == Vector2i.ZERO and safe.size == win_size:
		return result
	var ratio := viewport_size / Vector2(win_size)
	return Vector4(
		clampf(float(maxi(0, safe.position.x)) * ratio.x, MIN_MARGIN, MAX_MARGIN),
		clampf(float(maxi(0, safe.position.y)) * ratio.y, MIN_MARGIN, MAX_MARGIN),
		clampf(float(maxi(0, win_size.x - safe.end.x)) * ratio.x, MIN_MARGIN, MAX_MARGIN),
		clampf(float(maxi(0, win_size.y - safe.end.y)) * ratio.y, MIN_MARGIN, MAX_MARGIN)
	)

## Pure layout: every hitbox is derived from viewport size, UI scale and insets.
static func button_layout(
	viewport_size: Vector2,
	scale_factor: float,
	show_ship: bool,
	insets: Vector4 = Vector4(MIN_MARGIN, MIN_MARGIN, MIN_MARGIN, MIN_MARGIN)
) -> Dictionary:
	var w := viewport_size.x
	var h := viewport_size.y
	var s := clampf(scale_factor, 0.85, 1.6)
	var usable_w := w - insets.x - insets.z
	var usable_h := h - insets.y - insets.w
	# Shrink slightly on very short viewports so the cluster never hits top HUD.
	s = minf(s, usable_w / 430.0)
	s = minf(s, usable_h / 300.0)

	var cut_r := 38.0 * s
	var cut_c := Vector2(w - insets.z - 30.0 * s - cut_r, h - insets.w - 24.0 * s - cut_r)
	var rescue_r := 31.0 * s
	var rescue_c := cut_c + Vector2(-86.0 * s, -68.0 * s)
	var sonar_r := 25.0 * s
	var sonar_c := cut_c + Vector2(-22.0 * s, -96.0 * s)
	var ship_r := 23.0 * s
	var ship_c := rescue_c + Vector2(-62.0 * s, -10.0 * s)

	var stick_top := maxf(insets.y + 152.0, h * 0.34)
	var stick_zone := Rect2(
		insets.x,
		stick_top,
		maxf(80.0, w * 0.45 - insets.x),
		maxf(80.0, h - insets.w - stick_top)
	)
	var pause_rect := Rect2(452.0, 124.0, 96.0, 26.0)
	return {
		"scale": s,
		"stick_radius": BASE_STICK_RADIUS * s,
		"stick_zone": stick_zone,
		"stick_hint": Vector2(insets.x + 82.0 * s, h - insets.w - 74.0 * s),
		"pause": pause_rect,
		"cut": {"center": cut_c, "radius": cut_r},
		"rescue": {"center": rescue_c, "radius": rescue_r},
		"sonar": {"center": sonar_c, "radius": sonar_r},
		"ship": {"center": ship_c, "radius": ship_r, "visible": show_ship},
	}

func layout() -> Dictionary:
	var show_ship := sim != null and not sim.is_endless()
	return button_layout(get_viewport_rect().size, ui_scale, show_ship, safe_insets(get_viewport_rect().size))

func current_overlay_regions() -> Array[Dictionary]:
	if sim == null:
		return []
	var vp := get_viewport_rect().size
	if sim.paused:
		return HUD.pause_regions(vp.x, vp.y, managed_by_hub, muted, view_25d, detail_label, camera_label, zoom_pct)
	if sim.run_state == ExpeditionSim.RunState.SECTOR_CLEARED:
		return HUD.draft_regions(
			vp.x, vp.y, sim.boon_choices.size(),
			sim.config.endless_accrued_salvage, sim.config.depth + 1
		)
	if sim.run_state == ExpeditionSim.RunState.WON or sim.run_state == ExpeditionSim.RunState.LOST:
		var has_next := sim.config != null and sim.config.stage < CampaignCatalog.STAGE_COUNT
		return HUD.end_regions(
			vp.x, vp.y, managed_by_hub, sim.is_endless(),
			sim.run_state == ExpeditionSim.RunState.WON, has_next
		)
	return []

func _overlay_showing() -> bool:
	if sim == null:
		return false
	return (
		sim.paused
		or sim.run_state == ExpeditionSim.RunState.SECTOR_CLEARED
		or sim.run_state == ExpeditionSim.RunState.WON
		or sim.run_state == ExpeditionSim.RunState.LOST
	)

func cancel_all() -> void:
	_end_pinch()
	_world_touches.clear()
	_stick_id = -1
	_button_owners.clear()
	_overlay_presses.clear()
	_latched_interact = false
	_latched_sonar = false
	_latched_loadout = false

func is_pinching() -> bool:
	return _pinch_active

## Zero-jump deadband ratio for two-finger zoom; pure for headless tests.
static func pinch_ratio(start_span: float, current_span: float) -> float:
	if start_span < MIN_PINCH_SPAN:
		return 1.0
	var delta := current_span - start_span
	if absf(delta) <= MIN_PINCH_TRAVEL:
		return 1.0
	var effective := start_span + signf(delta) * (absf(delta) - MIN_PINCH_TRAVEL)
	return clampf(effective / start_span, 0.40, 2.50)

func _can_pinch() -> bool:
	return (
		view_25d
		and sim != null
		and sim.run_state == ExpeditionSim.RunState.ACTIVE
		and not sim.paused
		and not overlay_locked
	)

func _begin_pinch() -> void:
	if _pinch_active or _world_touches.size() < 2:
		return
	var ids := _world_touches.keys()
	var a := int(ids[0])
	var b := int(ids[1])
	var pa: Vector2 = _world_touches[a]
	var pb: Vector2 = _world_touches[b]
	_pinch_ids = [a, b]
	_pinch_start_span = maxf(MIN_PINCH_SPAN, pa.distance_to(pb))
	_pinch_mid = (pa + pb) * 0.5
	_pinch_engaged = false
	_pinch_active = true
	# Release floating stick cleanly so the skiff coasts without a snap on lift.
	_stick_id = -1
	pinch_started.emit()

func _end_pinch() -> void:
	if not _pinch_active:
		return
	_pinch_active = false
	_pinch_ids.clear()
	_pinch_engaged = false
	_world_touches.clear()
	_stick_id = -1
	pinch_ended.emit()

func _update_pinch() -> void:
	if not _pinch_active or _pinch_ids.size() != 2:
		return
	if not _world_touches.has(_pinch_ids[0]) or not _world_touches.has(_pinch_ids[1]):
		_end_pinch()
		return
	var pa: Vector2 = _world_touches[_pinch_ids[0]]
	var pb: Vector2 = _world_touches[_pinch_ids[1]]
	_pinch_mid = (pa + pb) * 0.5
	var span := pa.distance_to(pb)
	if absf(span - _pinch_start_span) > MIN_PINCH_TRAVEL:
		_pinch_engaged = true
	pinch_changed.emit(pinch_ratio(_pinch_start_span, span))

func stick_vector() -> Vector2:
	if _stick_id == -1:
		return Vector2.ZERO
	var radius: float = layout()["stick_radius"]
	var raw := (_stick_pos - _stick_origin) / maxf(1.0, radius)
	var mag := raw.length()
	if mag <= STICK_DEADZONE:
		return Vector2.ZERO
	return raw.normalized() * clampf((mag - STICK_DEADZONE) / (1.0 - STICK_DEADZONE), 0.0, 1.0)

func is_button_held(button: StringName) -> bool:
	return _button_owners.has(button)

func hit_test_button(pos: Vector2, lay: Dictionary = {}) -> StringName:
	var l: Dictionary = lay if not lay.is_empty() else layout()
	if (l["pause"] as Rect2).has_point(pos):
		return &"pause"
	if not active:
		return &""
	for name: StringName in [&"cut", &"rescue", &"sonar", &"ship"]:
		if name == &"ship" and not bool(l["ship"]["visible"]):
			continue
		var info: Dictionary = l[String(name)]
		if pos.distance_to(info["center"] as Vector2) <= float(info["radius"]) + 4.0:
			return name
	return &""

## Synchronous multi-touch handler (also driven directly by headless tests).
func handle_touch(pressed: bool, id: int, pos: Vector2, canceled: bool = false, is_touch: bool = true) -> bool:
	if is_touch:
		_touch_seen = true
		active = resolve_active(mode, _touch_seen)
	if _overlay_showing():
		cancel_all_gameplay()
		if pressed and not canceled:
			if overlay_locked:
				return false
			var region := _region_at(pos)
			if not region.is_empty():
				_overlay_presses[id] = {"action": region["action"], "index": region["index"]}
				return true
			return false
		var claim: Variant = _overlay_presses.get(id, null)
		_overlay_presses.erase(id)
		if claim == null or canceled or overlay_locked:
			return claim != null
		var region_up := _region_at(pos)
		if not region_up.is_empty() and region_up["action"] == (claim as Dictionary)["action"] and int(region_up["index"]) == int((claim as Dictionary)["index"]):
			overlay_action.emit(region_up["action"], int(region_up["index"]))
			return true
		return true

	if pressed and not canceled:
		var l := layout()
		var btn := hit_test_button(pos, l)
		if btn == &"pause":
			cancel_all_gameplay()
			overlay_action.emit(&"pause_toggle", 0)
			return true
		if not active:
			return false
		if _pinch_active:
			# Two world fingers own the gesture; ignore extra fingers until lift.
			return true
		if btn != &"":
			_button_owners[btn] = id
			match btn:
				&"rescue":
					_latched_interact = true
				&"sonar":
					_latched_sonar = true
				&"ship":
					_latched_loadout = true
			return true
		var in_play_area := pos.y >= 150.0 or (l["stick_zone"] as Rect2).has_point(pos)
		if is_touch and id != MOUSE_POINTER_ID and in_play_area:
			_world_touches[id] = pos
			if _can_pinch() and _world_touches.size() >= 2:
				_begin_pinch()
				return true
		if _stick_id == -1 and (l["stick_zone"] as Rect2).has_point(pos):
			_stick_id = id
			var radius: float = l["stick_radius"]
			var vp := get_viewport_rect().size
			var insets := safe_insets(vp)
			_stick_origin = pos.clamp(
				Vector2(insets.x + radius * 0.4, (l["stick_zone"] as Rect2).position.y + radius * 0.25),
				Vector2(vp.x - insets.z - radius * 0.4, vp.y - insets.w - radius * 0.4)
			)
			_stick_pos = pos
			return true
		return false

	if _pinch_active:
		if _pinch_ids.has(id) or _world_touches.has(id) or canceled:
			_end_pinch()
			return true
	var consumed := _world_touches.erase(id)
	if id == _stick_id:
		_stick_id = -1
		consumed = true
	for btn: StringName in _button_owners.keys():
		if int(_button_owners[btn]) == id:
			_button_owners.erase(btn)
			consumed = true
	return consumed

func handle_drag(id: int, pos: Vector2, is_touch: bool = true) -> bool:
	if is_touch:
		_touch_seen = true
		active = resolve_active(mode, _touch_seen)
	if _overlay_showing():
		return _overlay_presses.has(id)
	if _pinch_active:
		if _pinch_ids.has(id):
			_world_touches[id] = pos
			_update_pinch()
			return true
		return _world_touches.has(id)
	var consumed := false
	if _world_touches.has(id):
		_world_touches[id] = pos
	if id == _stick_id:
		_stick_pos = pos
		consumed = true
	var l := layout()
	for btn: StringName in _button_owners.keys():
		if int(_button_owners[btn]) != id:
			continue
		var info: Dictionary = l[String(btn)]
		if pos.distance_to(info["center"] as Vector2) > float(info["radius"]) + 6.0:
			_button_owners.erase(btn)
		consumed = true
	return consumed

func cancel_all_gameplay() -> void:
	_end_pinch()
	_world_touches.clear()
	_stick_id = -1
	_button_owners.clear()

func _region_at(pos: Vector2) -> Dictionary:
	for region in current_overlay_regions():
		if (region["rect"] as Rect2).has_point(pos):
			return region
	return {}

## Merges touch stick + latched actions into the device-independent command.
func merge_command(cmd: SimCommand) -> SimCommand:
	var touch_move := stick_vector()
	if touch_move.length_squared() > cmd.move.length_squared():
		cmd.move = touch_move
	cmd.interact_pressed = cmd.interact_pressed or _latched_interact
	cmd.sonar_pressed = cmd.sonar_pressed or _latched_sonar
	cmd.loadout_pressed = cmd.loadout_pressed or _latched_loadout
	cmd.cut_held = cmd.cut_held or _button_owners.has(&"cut")
	_latched_interact = false
	_latched_sonar = false
	_latched_loadout = false
	return cmd

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		cancel_all()

func _input(event: InputEvent) -> void:
	if sim == null:
		return
	if event is InputEventScreenTouch:
		var local_touch := make_input_local(event) as InputEventScreenTouch
		if handle_touch(local_touch.pressed, local_touch.index, local_touch.position, local_touch.canceled, true):
			get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		var local_drag := make_input_local(event) as InputEventScreenDrag
		if handle_drag(local_drag.index, local_drag.position, true):
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		var mb := make_input_local(event) as InputEventMouseButton
		# Emulated mouse from touch is disabled project-wide; still guard device id.
		if mb.device == InputEvent.DEVICE_ID_EMULATION:
			return
		var allow_mouse_gameplay := mode == "on"
		var was_overlay := _overlay_showing()
		var on_pause := (layout()["pause"] as Rect2).has_point(mb.position)
		if was_overlay or on_pause or allow_mouse_gameplay:
			if handle_touch(mb.pressed, MOUSE_POINTER_ID, mb.position, false, false):
				get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion:
		if _stick_id == MOUSE_POINTER_ID or _button_owners.values().has(MOUSE_POINTER_ID) or _overlay_presses.has(MOUSE_POINTER_ID):
			var mm := make_input_local(event) as InputEventMouseMotion
			if handle_drag(MOUSE_POINTER_ID, mm.position, false):
				get_viewport().set_input_as_handled()

func _process(_delta: float) -> void:
	var next_active := resolve_active(mode, _touch_seen)
	if next_active != active:
		active = next_active
		if not active:
			cancel_all_gameplay()
	if _overlay_showing():
		cancel_all_gameplay()
	queue_redraw()

func _draw() -> void:
	if sim == null or _font == null:
		return
	if _overlay_showing():
		return
	var l := layout()
	_draw_pause_pill(l["pause"] as Rect2)
	if not active:
		return
	var s: float = l["scale"]
	var radius: float = l["stick_radius"]
	if _stick_id != -1:
		draw_circle(_stick_origin, radius, Color(0.10, 0.24, 0.28, 0.32))
		draw_arc(_stick_origin, radius, 0.0, TAU, 48, Color(COL_MINT, 0.55), 2.0, true)
		var offset := _stick_pos - _stick_origin
		if offset.length() > radius:
			offset = offset.normalized() * radius
		var knob := _stick_origin + offset
		draw_line(_stick_origin, knob, Color(COL_MINT, 0.35), 3.0, true)
		draw_circle(knob, 23.0 * s, Color(0.16, 0.42, 0.44, 0.85))
		draw_arc(knob, 23.0 * s, 0.0, TAU, 32, COL_MINT, 2.0, true)
	else:
		var hint: Vector2 = l["stick_hint"]
		draw_arc(hint, 40.0 * s, 0.0, TAU, 40, Color(COL_DIM, 0.22), 1.5, true)
		draw_circle(hint, 16.0 * s, Color(COL_DIM, 0.16))
		_label(hint + Vector2(0, 56.0 * s), "TOUCH & DRAG TO FLY", 10, Color(COL_DIM, 0.55), HORIZONTAL_ALIGNMENT_CENTER)

	_draw_cut_button(l["cut"], s)
	_draw_rescue_button(l["rescue"], s)
	_draw_sonar_button(l["sonar"], s)
	if bool(l["ship"]["visible"]):
		_draw_ship_button(l["ship"], s)
	if _pinch_active and _pinch_ids.size() == 2:
		var pa: Vector2 = _world_touches.get(_pinch_ids[0], _pinch_mid)
		var pb: Vector2 = _world_touches.get(_pinch_ids[1], _pinch_mid)
		var col := Color(COL_MINT, 0.85 if _pinch_engaged else 0.45)
		draw_dashed_line(pa, pb, Color(COL_MINT, 0.35), 1.5, 6.0, true)
		for pt in [pa, pb]:
			draw_arc(pt, 20.0, 0.0, TAU, 32, col, 2.0, true)
			draw_circle(pt, 4.0, col)
		if _pinch_engaged:
			var pill := Rect2(_pinch_mid + Vector2(-58, -40), Vector2(116, 24))
			draw_rect(pill, Color(0.03, 0.07, 0.10, 0.88))
			draw_rect(pill, col, false, 1.0)
			_label(pill.position + Vector2(58, 16), "ZOOM %d%%" % zoom_pct, 11, COL_MINT, HORIZONTAL_ALIGNMENT_CENTER)

func _draw_pause_pill(rect: Rect2) -> void:
	draw_rect(rect, Color(0.035, 0.065, 0.10, 0.82))
	draw_rect(rect, Color(COL_DIM, 0.55), false, 1.0)
	_label(rect.position + Vector2(16, 17.5), "❚❚", 11, COL_TEXT)
	_label(rect.position + Vector2(38, 17.5), "PAUSE", 11, COL_TEXT)

func _button_base(center: Vector2, radius: float, accent: Color, filled: bool) -> void:
	var bg_alpha := 0.62 if filled else 0.42
	draw_circle(center, radius, Color(0.04, 0.09, 0.13, bg_alpha))
	if filled:
		draw_circle(center, radius - 3.0, Color(accent, 0.22))
	draw_arc(center, radius, 0.0, TAU, 40, Color(accent, 0.95 if filled else 0.70), 2.2, true)

func _draw_cut_button(info: Dictionary, s: float) -> void:
	var c: Vector2 = info["center"]
	var r: float = info["radius"]
	var held := _button_owners.has(&"cut") or sim.cutter_active
	_button_base(c, r, COL_AMBER, held)
	var beam_end := c + Vector2(15.0 * s, 0.0)
	draw_line(c + Vector2(-12.0 * s, 0), beam_end, Color(COL_AMBER, 0.4), 5.0 * s, true)
	draw_line(c + Vector2(-12.0 * s, 0), beam_end, COL_AMBER, 1.8, true)
	_label(c + Vector2(0, 22.0 * s), "CUT", roundi(12 * s), COL_AMBER, HORIZONTAL_ALIGNMENT_CENTER)

func _draw_rescue_button(info: Dictionary, s: float) -> void:
	var c: Vector2 = info["center"]
	var r: float = info["radius"]
	var prompt := sim.context_prompt()
	var kind: StringName = prompt["kind"]
	var title := "RESCUE"
	var sub := "IN RANGE"
	var col := COL_DIM
	var ready := false
	match kind:
		&"dock_unload":
			title = "UNLOAD"
			sub = "DOCK"
			col = COL_PINK
			ready = true
		&"rescue":
			title = "BOARD"
			var g := sim.nearest_field_grazer(GameRules.RESCUE_RANGE)
			sub = "%d BERTH%s" % [g.berth_cost() if g != null else 1, "S" if g != null and g.berth_cost() > 1 else ""]
			col = COL_MINT
			ready = true
		&"hold_full":
			var g_full := sim.nearest_field_grazer(GameRules.RESCUE_RANGE)
			title = "2 BERTHS" if g_full != null and g_full.berth_cost() > sim.free_berths() else "FULL"
			sub = "UNLOAD 1ST"
			col = COL_AMBER
		&"dock":
			title = "DOCK"
			sub = "ONLINE"
			col = COL_MINT
	_button_base(c, r, col, ready)
	_label(c + Vector2(0, 2.0 * s), title, roundi(12 * s), COL_TEXT if ready else col, HORIZONTAL_ALIGNMENT_CENTER)
	_label(c + Vector2(0, 16.0 * s), sub, roundi(9 * s), col, HORIZONTAL_ALIGNMENT_CENTER)

func _draw_sonar_button(info: Dictionary, s: float) -> void:
	var c: Vector2 = info["center"]
	var r: float = info["radius"]
	var total_cd := maxf(0.01, GameRules.SONAR_COOLDOWN * sim.stats.sonar_cooldown_mult)
	var ready := sim.sonar_cooldown_left <= 0.0
	var col := COL_MINT if sim.sonar_active_left > 0.0 or ready else COL_DIM
	_button_base(c, r, col, sim.sonar_active_left > 0.0)
	if not ready:
		var frac := clampf(sim.sonar_cooldown_left / total_cd, 0.0, 1.0)
		draw_arc(c, r - 4.0, -PI * 0.5, -PI * 0.5 + TAU * (1.0 - frac), 32, Color(COL_AMBER, 0.85), 2.5, true)
		_label(c + Vector2(0, 4.0 * s), "%.0f" % ceili(sim.sonar_cooldown_left), roundi(13 * s), COL_AMBER, HORIZONTAL_ALIGNMENT_CENTER)
	else:
		for ring in [7.0, 12.0]:
			draw_arc(c + Vector2(-3.0 * s, -2.0 * s), ring * s, -0.7, 0.7, 10, col, 1.5, true)
	_label(c + Vector2(0, 17.0 * s), "SONAR", roundi(9 * s), col, HORIZONTAL_ALIGNMENT_CENTER)

func _draw_ship_button(info: Dictionary, s: float) -> void:
	var c: Vector2 = info["center"]
	var r: float = info["radius"]
	var can_swap := sim.at_dock() and sim.carried_count() == 0
	var col := sim.stats.accent if can_swap else COL_DIM
	_button_base(c, r, col, can_swap)
	_label(c + Vector2(0, 2.0 * s), "SHIP", roundi(11 * s), COL_TEXT if can_swap else col, HORIZONTAL_ALIGNMENT_CENTER)
	_label(c + Vector2(0, 14.0 * s), sim.stats.display_name.left(5).to_upper(), roundi(8 * s), col, HORIZONTAL_ALIGNMENT_CENTER)

func _label(pos: Vector2, text: String, font_size: int, col: Color, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT) -> void:
	var p := pos
	if align == HORIZONTAL_ALIGNMENT_CENTER:
		p.x -= _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x * 0.5
	elif align == HORIZONTAL_ALIGNMENT_RIGHT:
		p.x -= _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	draw_string(_font, p, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, col)
