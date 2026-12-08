class_name MenuScreen
extends Control
## Command Hub front-end: Campaign select, Endless launch, Hangar upgrades,
## Sanctuary lagoon browser, Field Guide and Settings. Supports keyboard,
## controller (edge + analog repeat) and mouse hotspots.

signal launch_campaign(stage: int)
signal launch_endless()
signal profile_changed()

enum Screen {
	HUB = 0,
	CAMPAIGN = 1,
	HANGAR = 2,
	SANCTUARY = 3,
	HELP = 4,
	SETTINGS = 5,
}

const TAB_NAMES: Array[String] = ["Command", "Campaign", "Hangar", "Sanctuary", "Guide", "Settings"]
const FILTER_IDS: Array[StringName] = [&"all", &"lethra", &"emberveil", &"mycel"]
const FILTER_LABELS: Array[String] = ["All Biomes", "Lethra", "Emberveil", "Mycel"]

const PANEL_BG := Color(0.035, 0.065, 0.10, 0.90)
const PANEL_BORDER := Color(0.20, 0.38, 0.45, 0.75)
const TEXT_MAIN := Color("#d9f2f2")
const TEXT_DIM := Color("#7fa3b0")
const MINT := Color("#83f5db")
const AMBER := Color("#ffcd77")
const CORAL := Color("#ff8577")

var profile: ProfileSave
var audio: SynthAudio
var screen: int = Screen.HUB

var cursor: int = 0
var campaign_cursor: int = 0
var hangar_row: int = 0
var hangar_ship_idx: int = 0
var hangar_eq_idx: int = 0
var sanctuary_focus: int = 0
var sanctuary_filter_idx: int = 0
var settings_cursor: int = 0
var confirm_reset: bool = false
var notice: String = ""
var notice_time: float = 0.0

var _font: Font
var _time: float = 0.0
var _input_lock: float = 0.0
var _hold_dir := Vector2i.ZERO
var _hold_time: float = 0.0
var _hotspots: Array[Dictionary] = []
var _touch_claim: Dictionary = {} # {"id": int, "rect": Rect2, "start": Vector2, "click": Callable}
var _hub_lagoon: SanctuaryView
var _sanctuary_lagoon: SanctuaryView
var _missions: Array[MissionDef] = []
var _ships: Array[ShipLoadout] = []
var _equipment: Array[EquipmentDef] = []

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	# Top-level under CanvasLayer (no Control parent): size explicitly from viewport.
	set_anchors_preset(Control.PRESET_TOP_LEFT)
	_sync_viewport_size()
	get_viewport().size_changed.connect(_sync_viewport_size)
	_font = ThemeDB.fallback_font
	_missions = CampaignCatalog.missions()
	_ships = GameRules.load_ships()
	_equipment = GameRules.load_equipment()

	_hub_lagoon = SanctuaryView.new()
	_hub_lagoon.compact = true
	_hub_lagoon.position = Vector2(426, 314)
	_hub_lagoon.size = Vector2(508, 172)
	add_child(_hub_lagoon)

	_sanctuary_lagoon = SanctuaryView.new()
	_sanctuary_lagoon.position = Vector2(24, 122)
	_sanctuary_lagoon.size = Vector2(912, 292)
	add_child(_sanctuary_lagoon)
	_sync_views()

func _sync_viewport_size() -> void:
	var vp := get_viewport_rect().size
	if vp.x > 0.0 and vp.y > 0.0 and size != vp:
		set_deferred(&"size", vp)

func setup(save: ProfileSave, sfx: SynthAudio) -> void:
	profile = save
	audio = sfx
	refresh()

func refresh() -> void:
	if profile == null or _hub_lagoon == null:
		return
	_ships = GameRules.load_ships()
	_equipment = GameRules.load_equipment()
	hangar_ship_idx = maxi(0, _ships.find(GameRules.ship_by_id(profile.selected_ship())))
	hangar_eq_idx = maxi(0, _equipment.find(GameRules.equipment_by_id(profile.selected_equipment())))
	campaign_cursor = clampi(campaign_cursor, 0, CampaignCatalog.STAGE_COUNT - 1)
	_hub_lagoon.set_entries(profile.sanctuary_entries())
	_refresh_sanctuary_filter()
	queue_redraw()

func show_screen(next_screen: int, keep_cursor: bool = false) -> void:
	screen = clampi(next_screen, Screen.HUB, Screen.SETTINGS)
	if not keep_cursor:
		cursor = 0
		settings_cursor = 0
	if screen == Screen.CAMPAIGN and not keep_cursor and profile != null:
		campaign_cursor = _next_campaign_stage() - 1
	confirm_reset = false
	_touch_claim.clear()
	_input_lock = 0.12
	_sync_views()
	refresh()

func set_notice(text: String, duration: float = 3.5) -> void:
	notice = text
	notice_time = duration

func _sync_views() -> void:
	if _hub_lagoon == null:
		return
	_hub_lagoon.visible = screen == Screen.HUB
	_sanctuary_lagoon.visible = screen == Screen.SANCTUARY

func _next_campaign_stage() -> int:
	return mini(CampaignCatalog.STAGE_COUNT, profile.completed_stages() + 1)

func _process(delta: float) -> void:
	if profile == null or not visible:
		return
	var step_dt := maxf(delta, GameRules.SIM_DT)
	_time += step_dt
	_input_lock = maxf(0.0, _input_lock - step_dt)
	notice_time = maxf(0.0, notice_time - step_dt)
	if _input_lock <= 0.0:
		_process_global_input()
		var dir := _poll_dir(step_dt)
		match screen:
			Screen.HUB:
				_process_hub(dir)
			Screen.CAMPAIGN:
				_process_campaign(dir)
			Screen.HANGAR:
				_process_hangar(dir)
			Screen.SANCTUARY:
				_process_sanctuary(dir)
			Screen.HELP:
				if _confirm_pressed():
					show_screen(Screen.HUB)
			Screen.SETTINGS:
				_process_settings(dir)
	queue_redraw()

func _unhandled_input(event: InputEvent) -> void:
	if not visible or _input_lock > 0.0:
		return
	if event is InputEventKey:
		var k := event as InputEventKey
		if k.pressed and not k.echo:
			var idx := int(k.physical_keycode) - int(KEY_1)
			if idx >= 0 and idx < TAB_NAMES.size():
				show_screen(idx)
				_play(&"ui")
				get_viewport().set_input_as_handled()

func _gui_input(event: InputEvent) -> void:
	if _input_lock > 0.0:
		return
	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed and not st.canceled:
			var spot := hotspot_at(st.position)
			if not spot.is_empty():
				_touch_claim = {"id": st.index, "rect": spot["rect"], "start": st.position, "click": spot["click"]}
				if (spot["hover"] as Callable).is_valid():
					(spot["hover"] as Callable).call()
				accept_event()
		elif not _touch_claim.is_empty() and int(_touch_claim["id"]) == st.index:
			var claim := _touch_claim.duplicate()
			_touch_claim.clear()
			accept_event()
			if not st.canceled and (claim["rect"] as Rect2).has_point(st.position):
				# Re-resolve by rect so callbacks stay fresh after redraws.
				var current := hotspot_at(st.position)
				if not current.is_empty() and current["rect"] == claim["rect"]:
					if screen == Screen.SANCTUARY and _sanctuary_lagoon.get_rect().has_point(st.position):
						sanctuary_focus = 1
						if _sanctuary_lagoon.select_nearest(st.position - _sanctuary_lagoon.position) >= 0:
							_play(&"ui", -4.0)
					else:
						(current["click"] as Callable).call()
	elif event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		if not _touch_claim.is_empty() and int(_touch_claim["id"]) == sd.index:
			if sd.position.distance_to(_touch_claim["start"] as Vector2) > 24.0 or not (_touch_claim["rect"] as Rect2).has_point(sd.position):
				_touch_claim.clear()
				accept_event()
	elif event is InputEventMouseMotion:
		for spot in _hotspots:
			if (spot["rect"] as Rect2).has_point(event.position) and (spot["hover"] as Callable).is_valid():
				(spot["hover"] as Callable).call()
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.device == InputEvent.DEVICE_ID_EMULATION:
			return
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			var spot := hotspot_at(mb.position)
			if not spot.is_empty():
				if screen == Screen.SANCTUARY and _sanctuary_lagoon.get_rect().has_point(mb.position):
					sanctuary_focus = 1
					if _sanctuary_lagoon.select_nearest(mb.position - _sanctuary_lagoon.position) >= 0:
						_play(&"ui", -4.0)
				else:
					(spot["click"] as Callable).call()
				accept_event()

func hotspot_at(pos: Vector2) -> Dictionary:
	for i in range(_hotspots.size() - 1, -1, -1):
		var spot := _hotspots[i]
		if (spot["rect"] as Rect2).has_point(pos):
			return spot
	return {}

func _process_global_input() -> void:
	if Input.is_action_just_pressed("menu_next_tab"):
		show_screen((screen + 1) % TAB_NAMES.size(), true)
		_play(&"ui")
	elif Input.is_action_just_pressed("menu_prev_tab"):
		show_screen((screen - 1 + TAB_NAMES.size()) % TAB_NAMES.size(), true)
		_play(&"ui")
	elif Input.is_action_just_pressed("ui_cancel") and screen != Screen.HUB:
		show_screen(Screen.HUB)
		_play(&"ui", -4.0)

func _poll_dir(delta: float) -> Vector2i:
	var step := Vector2i.ZERO
	if Input.is_action_just_pressed("ui_left"):
		step.x = -1
	elif Input.is_action_just_pressed("ui_right"):
		step.x = 1
	elif Input.is_action_just_pressed("ui_up"):
		step.y = -1
	elif Input.is_action_just_pressed("ui_down"):
		step.y = 1
	var held := Vector2i(
		int(Input.is_action_pressed("ui_right")) - int(Input.is_action_pressed("ui_left")),
		int(Input.is_action_pressed("ui_down")) - int(Input.is_action_pressed("ui_up"))
	)
	if step != Vector2i.ZERO:
		_hold_dir = step
		_hold_time = 0.38
		return step
	if held != Vector2i.ZERO and held == _hold_dir:
		_hold_time -= delta
		if _hold_time <= 0.0:
			_hold_time = 0.12
			return held
	else:
		_hold_dir = Vector2i.ZERO
	return Vector2i.ZERO

func _confirm_pressed() -> bool:
	return Input.is_action_just_pressed("ui_accept") or Input.is_action_just_pressed("rescue")

func _move_cursor(value: int, delta: int, count: int) -> int:
	if delta == 0 or count <= 0:
		return value
	_play(&"ui", -5.0)
	return posmod(value + delta, count)

# --- Screen logic -----------------------------------------------------------

func _process_hub(dir: Vector2i) -> void:
	if dir.y != 0:
		cursor = _move_cursor(cursor, dir.y, 7)
	if _confirm_pressed():
		_activate_hub(cursor)

func _activate_hub(index: int) -> void:
	_play(&"loadout", -4.0)
	match index:
		0:
			_continue_campaign()
		1:
			show_screen(Screen.CAMPAIGN)
		2:
			launch_endless.emit()
		3:
			show_screen(Screen.HANGAR)
		4:
			show_screen(Screen.SANCTUARY)
		5:
			show_screen(Screen.HELP)
		6:
			show_screen(Screen.SETTINGS)

func _continue_campaign() -> void:
	if profile.completed_stages() >= CampaignCatalog.STAGE_COUNT:
		show_screen(Screen.CAMPAIGN)
		return
	launch_campaign.emit(_next_campaign_stage())

func _process_campaign(dir: Vector2i) -> void:
	var next := campaign_cursor
	if dir.x != 0:
		next = posmod(next + dir.x, CampaignCatalog.STAGE_COUNT)
	elif dir.y != 0:
		next = clampi(next + dir.y * 2, 0, CampaignCatalog.STAGE_COUNT - 1)
	if next != campaign_cursor:
		campaign_cursor = next
		_play(&"ui", -5.0)
	if _confirm_pressed():
		_try_launch_stage(campaign_cursor + 1)

func _try_launch_stage(stage: int) -> void:
	if not profile.is_stage_unlocked(stage):
		_play(&"denied")
		set_notice("Complete Stage %d to unlock this mission." % (stage - 1))
		return
	_play(&"loadout")
	launch_campaign.emit(stage)

func _process_hangar(dir: Vector2i) -> void:
	if dir.y != 0:
		hangar_row = clampi(hangar_row + dir.y, 0, 5)
		_play(&"ui", -5.0)
	if dir.x != 0:
		if hangar_row == 0:
			hangar_ship_idx = _move_cursor(hangar_ship_idx, dir.x, _ships.size())
		elif hangar_row == 1:
			hangar_eq_idx = _move_cursor(hangar_eq_idx, dir.x, _equipment.size())
	if _confirm_pressed():
		_activate_hangar_row(hangar_row)

func _activate_hangar_row(row: int) -> void:
	if row == 0:
		var ship := _ships[hangar_ship_idx]
		if profile.select_ship(ship.id):
			_play(&"loadout")
			set_notice("%s fitted for campaign expeditions." % ship.display_name)
			profile_changed.emit()
		else:
			_play(&"denied")
			set_notice("%s unlocks after Campaign Stage %s." % [ship.display_name, "2" if ship.id == &"morrow" else "4"])
	elif row == 1:
		var eq := _equipment[hangar_eq_idx]
		if profile.select_equipment(eq.id):
			_play(&"loadout")
			set_notice("%s fitted." % eq.display_name)
			profile_changed.emit()
		else:
			_play(&"denied")
			set_notice("%s unlocks after Campaign Stage %d." % [eq.display_name, eq.unlock_after_stage])
	else:
		var track_id: StringName = UpgradeCatalog.TRACKS[row - 2]["id"]
		var track_name := String(UpgradeCatalog.TRACKS[row - 2]["name"])
		if profile.upgrade_cost(track_id) < 0:
			_play(&"denied")
			set_notice("%s is already at maximum level." % track_name)
		elif profile.purchase_upgrade(track_id):
			_play(&"boon")
			set_notice("%s upgraded to level %d." % [track_name, profile.upgrade_level(track_id)])
			profile_changed.emit()
		else:
			_play(&"denied")
			set_notice("Need %d salvage for the next %s level." % [profile.upgrade_cost(track_id), track_name])
	refresh()

func _process_sanctuary(dir: Vector2i) -> void:
	if dir.y != 0:
		sanctuary_focus = 1 - sanctuary_focus
		_play(&"ui", -5.0)
	if dir.x != 0:
		if sanctuary_focus == 0:
			sanctuary_filter_idx = _move_cursor(sanctuary_filter_idx, dir.x, FILTER_IDS.size())
			_refresh_sanctuary_filter()
		elif _sanctuary_lagoon.entries.size() > 0:
			_sanctuary_lagoon.selected_index = _move_cursor(
				_sanctuary_lagoon.selected_index, dir.x, _sanctuary_lagoon.entries.size()
			)

func _refresh_sanctuary_filter() -> void:
	if profile == null or _sanctuary_lagoon == null:
		return
	_sanctuary_lagoon.selected_index = 0
	_sanctuary_lagoon.set_entries(profile.sanctuary_entries(FILTER_IDS[sanctuary_filter_idx]))

const TOUCH_MODES: Array[String] = ["auto", "on", "off"]
const TOUCH_SCALES: Array[float] = [1.0, 1.25, 1.5]
const VIEW_MODES: Array[String] = ["2.5d", "classic"]
const SETTING_ROW_COUNT := 8
const SETTING_ROW_RESET := 7

## Shared layout for Settings rows (drawn, hit-tested and exercised by tests).
static func settings_row_rect(index: int) -> Rect2:
	return Rect2(44.0, 126.0 + float(index) * 40.0, 872.0, 36.0)

func _cycle_touch_scale(current: float, delta: int) -> float:
	var idx := 1
	for i in range(TOUCH_SCALES.size()):
		if is_equal_approx(TOUCH_SCALES[i], current):
			idx = i
			break
	return TOUCH_SCALES[posmod(idx + delta, TOUCH_SCALES.size())]

func _process_settings(dir: Vector2i) -> void:
	if dir.y != 0:
		settings_cursor = clampi(settings_cursor + dir.y, 0, SETTING_ROW_COUNT - 1)
		confirm_reset = false
		_play(&"ui", -5.0)
	var s := profile.settings()
	if settings_cursor == 0 and dir.x != 0:
		var vol := clampf(snappedf(float(s["volume"]) + float(dir.x) * 0.1, 0.1), 0.0, 1.0)
		profile.update_setting("volume", vol)
		profile_changed.emit()
		_play(&"ui")
	elif (settings_cursor == 1 or settings_cursor == 2) and (dir.x != 0 or _confirm_pressed()):
		if settings_cursor == 1:
			profile.update_setting("muted", not bool(s["muted"]))
		else:
			profile.update_setting("screen_shake", not bool(s["screen_shake"]))
		profile_changed.emit()
		_play(&"ui")
	elif settings_cursor == 3 and (dir.x != 0 or _confirm_pressed()):
		var vstep := dir.x if dir.x != 0 else 1
		var vidx := maxi(0, VIEW_MODES.find(String(s.get("view_mode", "2.5d"))))
		profile.update_setting("view_mode", VIEW_MODES[posmod(vidx + vstep, VIEW_MODES.size())])
		profile_changed.emit()
		_play(&"ui")
	elif settings_cursor == 4 and (dir.x != 0 or _confirm_pressed()):
		var dstep := dir.x if dir.x != 0 else 1
		profile.update_setting("detail_3d", Cavern25Planner.cycle_detail_mode(String(s.get("detail_3d", "auto")), dstep))
		profile_changed.emit()
		_play(&"ui")
	elif settings_cursor == 5 and (dir.x != 0 or _confirm_pressed()):
		var step := dir.x if dir.x != 0 else 1
		var idx := maxi(0, TOUCH_MODES.find(String(s["touch_mode"])))
		profile.update_setting("touch_mode", TOUCH_MODES[posmod(idx + step, TOUCH_MODES.size())])
		profile_changed.emit()
		_play(&"ui")
	elif settings_cursor == 6 and (dir.x != 0 or _confirm_pressed()):
		var step_scale := dir.x if dir.x != 0 else 1
		profile.update_setting("touch_scale", _cycle_touch_scale(float(s["touch_scale"]), step_scale))
		profile_changed.emit()
		_play(&"ui")
	elif settings_cursor == SETTING_ROW_RESET and _confirm_pressed():
		_confirm_reset_step()

func _countdown_reset() -> void:
	var token := Time.get_ticks_msec()
	set_meta("reset_token", token)
	await get_tree().create_timer(4.0).timeout
	if int(get_meta("reset_token", -1)) == token:
		confirm_reset = false

func _play(cue: StringName, db: float = 0.0) -> void:
	if audio != null:
		audio.play(cue, db)

# --- Drawing ----------------------------------------------------------------

func _draw() -> void:
	if profile == null or _font == null:
		return
	_hotspots.clear()
	var dims := size if size.x > 0.0 and size.y > 0.0 else get_viewport_rect().size
	var w := dims.x
	var h := dims.y
	# Deep command backdrop with drifting motes.
	for band in range(6):
		draw_rect(Rect2(0, h * float(band) / 6.0, w, h / 6.0 + 1.0), Color("#091a26").lerp(Color("#040a12"), float(band) / 5.0))
	for i in range(28):
		var px := fposmod(float(i) * 137.31 + sin(_time * 0.2 + i) * 12.0, w)
		var py := fposmod(float(i) * 83.17 - _time * (3.0 + float(i % 4)), h)
		draw_circle(Vector2(px, py), 1.0 + float(i % 2) * 0.6, Color(0.45, 0.85, 0.85, 0.08 + float(i % 3) * 0.03))

	_draw_top_bar(w)
	match screen:
		Screen.HUB:
			_draw_hub()
		Screen.CAMPAIGN:
			_draw_campaign()
		Screen.HANGAR:
			_draw_hangar()
		Screen.SANCTUARY:
			_draw_sanctuary()
		Screen.HELP:
			_draw_help()
		Screen.SETTINGS:
			_draw_settings()
	_draw_bottom_bar(w, h)

func _draw_top_bar(w: float) -> void:
	draw_rect(Rect2(0, 0, w, 64), Color(0.025, 0.05, 0.085, 0.95))
	draw_line(Vector2(0, 64), Vector2(w, 64), PANEL_BORDER, 1.0)
	_t(Vector2(24, 30), "DEEPREACH", 20, MINT)
	_t(Vector2(25, 49), "LETHRA COMMAND", 9, TEXT_DIM)

	var tab_x := 196.0
	for i in range(TAB_NAMES.size()):
		var rect := Rect2(tab_x + float(i) * 86.0, 12.0, 82.0, 40.0)
		var active := i == screen
		if active:
			draw_rect(rect, Color(0.10, 0.23, 0.27, 0.9))
			draw_line(Vector2(rect.position.x, rect.end.y), rect.end, MINT, 2.0)
		var col := MINT if active else TEXT_DIM
		_t(rect.position + Vector2(8, 16), str(i + 1), 9, AMBER if active else TEXT_DIM)
		_t(rect.position + Vector2(8, 32), TAB_NAMES[i], 12, col)
		var idx := i
		_hotspots.append({"rect": rect, "click": func() -> void: show_screen(idx); _play(&"ui"), "hover": Callable()})

	_t(Vector2(w - 176, 26), "◆ %d" % profile.salvage(), 15, AMBER, HORIZONTAL_ALIGNMENT_RIGHT)
	_t(Vector2(w - 24, 26), "★ %d/%d" % [profile.total_stars(), CampaignCatalog.STAGE_COUNT * 3], 13, MINT, HORIZONTAL_ALIGNMENT_RIGHT)
	_t(Vector2(w - 24, 47), "Q / Tab or LB / RB tabs", 10, TEXT_DIM, HORIZONTAL_ALIGNMENT_RIGHT)

func _draw_hub() -> void:
	var items: Array[Array] = [
		["Continue Campaign", _continue_label()],
		["Mission Select", "%d/6 cleared · %d/18 stars" % [profile.completed_stages(), profile.total_stars()]],
		["Endless Descent", "Best depth %d · best score %d" % [int(profile.data["endless"]["best_depth"]), int(profile.data["endless"]["best_score"])]],
		["Hangar & Upgrades", "%s · %s" % [GameRules.ship_by_id(profile.selected_ship()).display_name, GameRules.equipment_by_id(profile.selected_equipment()).display_name]],
		["Sanctuary Lagoon", "%d wildlife sheltered" % int(profile.data["lifetime_rescued"])],
		["Field Guide", "Controls, wildlife & biome hazards"],
		["Settings", "Audio, screen shake & save reset"],
	]
	_panel(Rect2(24, 84, 384, 404), PANEL_BORDER)
	for i in range(items.size()):
		var rect := Rect2(32, 92 + float(i) * 56.0, 368, 50)
		var selected := i == cursor
		if selected:
			draw_rect(rect, Color(0.10, 0.23, 0.27, 0.85))
			draw_rect(Rect2(rect.position, Vector2(3, rect.size.y)), MINT)
		_t(rect.position + Vector2(14, 21), ("▶ " if selected else "  ") + String(items[i][0]), 14, MINT if selected else TEXT_MAIN)
		_t(rect.position + Vector2(24, 39), String(items[i][1]).left(44), 10, TEXT_DIM)
		var idx := i
		_hotspots.append({
			"rect": rect,
			"click": func() -> void: cursor = idx; _activate_hub(idx),
			"hover": func() -> void:
				if cursor != idx:
					cursor = idx
					_play(&"ui", -8.0),
		})

	# Next mission briefing card.
	var stage := _next_campaign_stage()
	var mission := CampaignCatalog.mission_for_stage(stage)
	var biome := GameRules.biome_by_id(mission.biome_id)
	var card := Rect2(424, 84, 512, 192)
	_panel(card, biome.accent * Color(1, 1, 1, 0.65))
	var all_done := profile.completed_stages() >= CampaignCatalog.STAGE_COUNT
	_t(card.position + Vector2(16, 22), "CAMPAIGN COMPLETE · REPLAY ANY STAGE" if all_done else "NEXT DEPLOYMENT · STAGE %d" % stage, 10, AMBER)
	_pill(Rect2(card.end.x - 146, card.position.y + 10, 130, 18), biome.display_name.to_upper(), biome.accent)
	_t(card.position + Vector2(16, 48), mission.title, 20, TEXT_MAIN)
	var lines := _wrap(mission.briefing, 11, 476.0)
	for l in range(mini(3, lines.size())):
		_t(card.position + Vector2(16, 72 + float(l) * 16.0), lines[l], 11, TEXT_DIM)
	_t(card.position + Vector2(16, 132), mission.objective_text(), 12, TEXT_MAIN)
	_t(card.position + Vector2(16, 153), "Par %s · %d vents · Reward %d◆" % [HUD._format_time(mission.par_time), mission.vent_count, mission.salvage_reward], 11, AMBER)
	var launch_rect := Rect2(card.end.x - 162, card.end.y - 36, 146, 26)
	draw_rect(launch_rect, Color(0.12, 0.30, 0.30, 0.95))
	draw_rect(launch_rect, MINT, false, 1.0)
	_t(launch_rect.position + Vector2(12, 18), "LAUNCH  [Enter]", 11, MINT)
	_hotspots.append({"rect": launch_rect, "click": func() -> void: _try_launch_stage(stage), "hover": Callable()})

	_panel(Rect2(424, 288, 512, 200), PANEL_BORDER)
	_t(Vector2(440, 308), "SANCTUARY LAGOON · %d SHELTERED" % int(profile.data["lifetime_rescued"]), 10, MINT)

func _continue_label() -> String:
	if profile.completed_stages() >= CampaignCatalog.STAGE_COUNT:
		return "All 6 stages cleared · improve your stars"
	var m := CampaignCatalog.mission_for_stage(_next_campaign_stage())
	return "Stage %d · %s" % [m.stage, m.title]

func _draw_campaign() -> void:
	for i in range(_missions.size()):
		var m := _missions[i]
		var col := i % 2
		var row := i / 2
		var rect := Rect2(24 + col * 468, 84 + row * 100, 444, 92)
		var unlocked := profile.is_stage_unlocked(m.stage)
		var selected := i == campaign_cursor
		var biome := GameRules.biome_by_id(m.biome_id)
		var rec := profile.stage_record(m.stage)
		var border := MINT if selected else (PANEL_BORDER if unlocked else Color(0.14, 0.18, 0.24, 0.8))
		draw_rect(rect, Color(0.04, 0.08, 0.12, 0.92) if unlocked else Color(0.025, 0.04, 0.065, 0.92))
		draw_rect(rect, border, false, 2.0 if selected else 1.0)

		_t(rect.position + Vector2(12, 18), "STAGE %d" % m.stage, 10, AMBER if unlocked else TEXT_DIM)
		_pill(Rect2(rect.end.x - 126, rect.position.y + 7, 114, 16), biome.id.to_upper(), biome.accent if unlocked else TEXT_DIM)
		_t(rect.position + Vector2(12, 39), m.title if unlocked else "Encrypted Mission", 15, TEXT_MAIN if unlocked else TEXT_DIM)
		if unlocked:
			_t(rect.position + Vector2(12, 56), "%d wildlife · %d vents · par %s" % [m.total_wildlife(), m.vent_count, HUD._format_time(m.par_time)], 10, TEXT_DIM)
			var stars := int(rec.get("stars", 0))
			var star_text := ""
			for s in range(3):
				star_text += "★" if s < stars else "☆"
			_t(rect.position + Vector2(12, 77), star_text, 14, AMBER)
			var best := float(rec.get("best_time", -1.0))
			var best_text := "Best %s" % HUD._format_time(best) if best >= 0.0 else "Unflown"
			_t(rect.position + Vector2(76, 76), best_text, 10, TEXT_DIM)
			var reward_text := "+%d◆ first clear" % m.salvage_reward if int(rec.get("completions", 0)) == 0 else "+%d◆ replay" % int(roundi(m.salvage_reward * 0.4))
			_t(Vector2(rect.end.x - 12, rect.position.y + 76), reward_text, 10, AMBER, HORIZONTAL_ALIGNMENT_RIGHT)
		else:
			_t(rect.position + Vector2(12, 58), "LOCKED · Complete Stage %d to decrypt" % (m.stage - 1), 11, CORAL)

		var idx := i
		var stg := m.stage
		_hotspots.append({
			"rect": rect,
			"click": func() -> void: campaign_cursor = idx; _try_launch_stage(stg),
			"hover": func() -> void:
				if campaign_cursor != idx:
					campaign_cursor = idx
					_play(&"ui", -8.0),
		})

	var sel := _missions[campaign_cursor]
	var detail := Rect2(24, 390, 912, 98)
	_panel(detail, GameRules.biome_by_id(sel.biome_id).accent * Color(1, 1, 1, 0.55))
	_t(detail.position + Vector2(14, 20), "%s · %s" % [sel.objective_text(), GameRules.biome_by_id(sel.biome_id).hazard_summary], 11, AMBER)
	var lines := _wrap(sel.briefing, 11, 650.0)
	for l in range(mini(2, lines.size())):
		_t(detail.position + Vector2(14, 41 + float(l) * 16.0), lines[l], 11, TEXT_MAIN)
	var unlocks: Array[String] = []
	if sel.unlock_ship != &"":
		unlocks.append(GameRules.ship_by_id(sel.unlock_ship).display_name)
	if sel.unlock_equipment != &"":
		unlocks.append(GameRules.equipment_by_id(sel.unlock_equipment).display_name)
	if not unlocks.is_empty():
		_t(detail.position + Vector2(14, 80), "Unlock on clear: %s" % " + ".join(unlocks), 10, MINT)
	_t(Vector2(detail.end.x - 14, detail.end.y - 14), "[Enter / E / A] Launch", 12, MINT if profile.is_stage_unlocked(sel.stage) else TEXT_DIM, HORIZONTAL_ALIGNMENT_RIGHT)

func _draw_hangar() -> void:
	# Ship row.
	var ship_panel := Rect2(24, 84, 552, 108)
	_panel(ship_panel, MINT if hangar_row == 0 else PANEL_BORDER)
	_t(ship_panel.position + Vector2(12, 17), "1 · SHIP CHASSIS  (◀ ▶ preview · Enter fit)", 10, TEXT_DIM)
	for i in range(_ships.size()):
		var ship := _ships[i]
		var rect := Rect2(32 + i * 180, 106, 174, 78)
		var unlocked := profile.is_ship_unlocked(ship.id)
		var fitted := profile.selected_ship() == ship.id
		var focused := hangar_row == 0 and hangar_ship_idx == i
		draw_rect(rect, Color(0.07, 0.14, 0.19, 0.95) if focused else Color(0.04, 0.08, 0.12, 0.95))
		draw_rect(rect, ship.accent if focused or fitted else PANEL_BORDER, false, 2.0 if focused else 1.0)
		_t(rect.position + Vector2(10, 20), ship.display_name, 14, ship.accent if unlocked else TEXT_DIM)
		_t(rect.position + Vector2(10, 38), "%d berths · %d px/s" % [ship.hold_capacity, roundi(ship.max_speed)], 10, TEXT_DIM)
		var badge := "FITTED" if fitted else ("[Enter] Fit" if unlocked else ("Clear Stage %d" % (2 if ship.id == &"morrow" else 4)))
		_t(rect.position + Vector2(10, 60), badge, 10, MINT if fitted else (TEXT_MAIN if unlocked else CORAL))
		var idx := i
		_hotspots.append({
			"rect": rect,
			"click": func() -> void: hangar_row = 0; hangar_ship_idx = idx; _activate_hangar_row(0),
			"hover": func() -> void: hangar_ship_idx = idx,
		})

	# Module row.
	var eq := _equipment[hangar_eq_idx]
	var eq_panel := Rect2(24, 200, 552, 74)
	_panel(eq_panel, MINT if hangar_row == 1 else PANEL_BORDER)
	_t(eq_panel.position + Vector2(12, 18), "2 · EQUIPMENT MODULE  (◀ ▶ browse)", 10, TEXT_DIM)
	var eq_unlocked := profile.is_equipment_unlocked(eq.id)
	_t(eq_panel.position + Vector2(12, 41), "◀  %s  ▶" % eq.display_name, 15, TEXT_MAIN if eq_unlocked else TEXT_DIM)
	_t(eq_panel.position + Vector2(12, 61), eq.summary, 11, AMBER if eq_unlocked else CORAL)
	var eq_status := "FITTED" if profile.selected_equipment() == eq.id else ("[Enter] Fit" if eq_unlocked else "Clear Stage %d" % eq.unlock_after_stage)
	_t(Vector2(eq_panel.end.x - 12, eq_panel.position.y + 41), eq_status, 11, MINT if profile.selected_equipment() == eq.id else TEXT_DIM, HORIZONTAL_ALIGNMENT_RIGHT)
	_hotspots.append({
		"rect": Rect2(eq_panel.position + Vector2(180, 22), Vector2(220, 30)),
		"click": func() -> void:
			hangar_row = 1
			hangar_eq_idx = (hangar_eq_idx + 1) % _equipment.size()
			_play(&"ui"),
		"hover": Callable(),
	})
	_hotspots.append({
		"rect": Rect2(eq_panel.end.x - 120, eq_panel.position.y + 22, 110, 32),
		"click": func() -> void: hangar_row = 1; _activate_hangar_row(1),
		"hover": Callable(),
	})

	# Upgrade rows.
	for r in range(UpgradeCatalog.TRACKS.size()):
		var track := UpgradeCatalog.TRACKS[r]
		var row_idx := r + 2
		var id: StringName = track["id"]
		var level := profile.upgrade_level(id)
		var cost := profile.upgrade_cost(id)
		var rect := Rect2(24, 282 + r * 52, 552, 46)
		_panel(rect, MINT if hangar_row == row_idx else PANEL_BORDER)
		_t(rect.position + Vector2(12, 19), String(track["name"]), 13, TEXT_MAIN)
		for pip in range(UpgradeCatalog.MAX_LEVEL):
			var pc := rect.position + Vector2(140 + pip * 16, 15)
			draw_circle(pc, 4.5, MINT if pip < level else Color(0.15, 0.23, 0.30))
		_t(rect.position + Vector2(12, 37), "%s · %s" % [String(track["per_level"]), String(track["summary"])], 10, TEXT_DIM)
		var cost_text := "MAX" if cost < 0 else "%d◆ [Enter]" % cost
		var cost_col := MINT if cost < 0 else (AMBER if profile.salvage() >= cost else CORAL)
		_t(Vector2(rect.end.x - 12, rect.position.y + 27), cost_text, 12, cost_col, HORIZONTAL_ALIGNMENT_RIGHT)
		var target_row := row_idx
		_hotspots.append({
			"rect": rect,
			"click": func() -> void: hangar_row = target_row; _activate_hangar_row(target_row),
			"hover": func() -> void: hangar_row = target_row,
		})

	# Effective stat preview for highlighted ship + module + current upgrades.
	var preview_ship := _ships[hangar_ship_idx]
	var preview_eq := _equipment[hangar_eq_idx]
	var st := ShipStats.compute(preview_ship, preview_eq, profile.data["upgrades"])
	var panel := Rect2(592, 84, 344, 404)
	_panel(panel, preview_ship.accent * Color(1, 1, 1, 0.6))
	_t(panel.position + Vector2(16, 24), "EFFECTIVE CAMPAIGN LOADOUT", 11, AMBER)
	_t(panel.position + Vector2(16, 50), st.display_name, 20, st.accent)
	_t(panel.position + Vector2(16, 70), st.equipment_name, 12, TEXT_MAIN)

	var stat_rows: Array[Array] = [
		["Top speed", float(st.max_speed), 330.0, "%d px/s" % roundi(st.max_speed)],
		["Acceleration", float(st.acceleration), 1300.0, "%d" % roundi(st.acceleration)],
		["Cutter power", float(st.cutter_power), 2.6, "%.2fx" % st.cutter_power],
		["Gas filter", float(st.gas_threshold), 0.65, "%d%% safe" % roundi(st.gas_threshold * 100.0)],
		["Max hull", float(st.hull_max), 150.0, "%d" % roundi(st.hull_max)],
		["Dock repair", float(st.dock_repair_per_grazer), 30.0, "+%d / animal" % roundi(st.dock_repair_per_grazer)],
	]
	for i in range(stat_rows.size()):
		var y := 104.0 + float(i) * 34.0
		_t(panel.position + Vector2(16, y), String(stat_rows[i][0]), 11, TEXT_DIM)
		_t(Vector2(panel.end.x - 16, panel.position.y + y), String(stat_rows[i][3]), 11, TEXT_MAIN, HORIZONTAL_ALIGNMENT_RIGHT)
		var bar := Rect2(panel.position + Vector2(16, y + 5), Vector2(312, 5))
		draw_rect(bar, Color(0.10, 0.16, 0.22))
		draw_rect(Rect2(bar.position, Vector2(bar.size.x * clampf(float(stat_rows[i][1]) / float(stat_rows[i][2]), 0.0, 1.0), bar.size.y)), st.accent)

	_t(panel.position + Vector2(16, 318), "Hold: %d berth slots" % st.hold_capacity, 12, TEXT_MAIN)
	for b in range(st.hold_capacity):
		draw_rect(Rect2(panel.position + Vector2(16 + b * 28, 326), Vector2(22, 10)), MINT)
	if st.safe_regen > 0.0:
		_t(panel.position + Vector2(16, 358), "+%.1f hull/s regen in clean air" % st.safe_regen, 11, MINT)
	var note_lines := _wrap("Endless Descent uses base chassis stats plus run-only boons; modules and permanent upgrades apply to Campaign only.", 10, 312.0)
	for l in range(note_lines.size()):
		_t(panel.position + Vector2(16, 378 + float(l) * 13.0), note_lines[l], 10, TEXT_DIM)

func _draw_sanctuary() -> void:
	for i in range(FILTER_IDS.size()):
		var biome_filter := FILTER_IDS[i]
		var count := int(profile.data["lifetime_rescued"]) if biome_filter == &"all" else profile.biome_rescue_count(String(biome_filter))
		var rect := Rect2(24 + i * 160, 82, 150, 30)
		var active := i == sanctuary_filter_idx
		var col := MINT if biome_filter == &"all" else GameRules.biome_by_id(biome_filter).accent
		draw_rect(rect, Color(0.08, 0.18, 0.22, 0.95) if active else PANEL_BG)
		draw_rect(rect, col if active and sanctuary_focus == 0 else (PANEL_BORDER if not active else col * Color(1, 1, 1, 0.45)), false, 2.0 if active and sanctuary_focus == 0 else 1.0)
		_t(rect.position + Vector2(12, 20), "%s (%d)" % [FILTER_LABELS[i], count], 12, col if active else TEXT_DIM)
		var idx := i
		_hotspots.append({
			"rect": rect,
			"click": func() -> void:
				sanctuary_focus = 0
				sanctuary_filter_idx = idx
				_refresh_sanctuary_filter()
				_play(&"ui"),
			"hover": Callable(),
		})
	_t(Vector2(936, 102), "↑↓ filter/residents · ◀▶ or tap a swimmer", 10, TEXT_DIM, HORIZONTAL_ALIGNMENT_RIGHT)
	var lagoon_rect := Rect2(24, 122, 912, 292)
	draw_rect(lagoon_rect, MINT if sanctuary_focus == 1 else PANEL_BORDER, false, 1.5 if sanctuary_focus == 1 else 1.0)
	_hotspots.append({
		"rect": lagoon_rect,
		"click": func() -> void:
			sanctuary_focus = 1
			_play(&"ui", -4.0),
		"hover": Callable(),
	})

	var detail := Rect2(24, 424, 912, 64)
	_panel(detail, PANEL_BORDER)
	var list := _sanctuary_lagoon.entries
	if list.is_empty():
		_t(detail.position + Vector2(16, 28), "No rescued wildlife in this biome yet.", 13, TEXT_DIM)
		_t(detail.position + Vector2(16, 48), "Animals transferred at Relay Dock — even on failed runs — make their home here.", 11, TEXT_DIM)
	else:
		var idx := clampi(_sanctuary_lagoon.selected_index, 0, list.size() - 1)
		var entry: Dictionary = list[idx]
		var def := GameRules.wildlife_def(int(entry["archetype"]))
		var biome := GameRules.biome_by_id(StringName(String(entry["biome"])))
		_t(detail.position + Vector2(16, 27), "%s  ·  #%02d" % [String(entry["name"]), int(entry.get("serial", 1))], 16, NameForge.apply_tint(def.body_color, float(entry.get("tint", 0.0))))
		_t(detail.position + Vector2(16, 48), "%s · %s · rescued on %s" % [def.display_name, biome.display_name, String(entry.get("source", "Expedition"))], 11, TEXT_MAIN)
		_t(Vector2(detail.end.x - 16, detail.position.y + 27), "Resident %d / %d  (◀ ▶)" % [idx + 1, list.size()], 11, MINT, HORIZONTAL_ALIGNMENT_RIGHT)
	_t(Vector2(detail.end.x - 16, detail.position.y + 48), "%d glowfins · %d dartlings · %d lanterns" % [
		profile.archetype_rescue_count(0), profile.archetype_rescue_count(1), profile.archetype_rescue_count(2)
	], 10, TEXT_DIM, HORIZONTAL_ALIGNMENT_RIGHT)

func _draw_help() -> void:
	var left := Rect2(24, 84, 440, 404)
	_panel(left, PANEL_BORDER)
	_t(left.position + Vector2(16, 26), "FLIGHT MANUAL", 16, MINT)
	var controls: Array[Array] = [
		["WASD / Left stick", "Thrust & aim cutter (coasts on release)"],
		["E / South button", "Board wildlife · unload at Relay Dock"],
		["Space / RT or RB", "Hold forward cutter · disarms spore pods"],
		["Q / Right stick", "Sonar pulse: bearings to wildlife & dock"],
		["Tab / LB", "Cycle unlocked ships at dock (empty hold)"],
		["Esc / Start", "Pause · resume · restart · abandon"],
		["M / Back", "Mute or unmute audio"],
		["V (in cave)", "Toggle 2.5D Depth / Classic 2D · Pause: FX & camera"],
		["Wheel / + − / 0 / C", "2.5D zoom 85–180% · 0 resets · C Tactical ↔ Chase"],
		["Touch (landscape)", "Left drag flies · right actions · two-finger pinch zooms"],
		["Paused ↑↓←→ + E / A", "Select Resume, Restart, View, FX, Cam or Zoom"],
	]
	for i in range(controls.size()):
		var y := 50.0 + float(i) * 21.0
		_t(left.position + Vector2(16, y), controls[i][0], 11, AMBER)
		_t(left.position + Vector2(16, y + 12), controls[i][1], 10, TEXT_MAIN)
	var tips := _wrap("Loop: rescue wildlife within range, manage berth weight, and unload at Relay Dock for +15 hull each. Stars reward finishing at ≥50% hull and under par time. Animals delivered before a hull loss still reach the Sanctuary.", 10, 408.0)
	for l in range(tips.size()):
		_t(left.position + Vector2(16, 292 + float(l) * 13.0), tips[l], 10, TEXT_DIM)

	var right := Rect2(480, 84, 456, 404)
	_panel(right, PANEL_BORDER)
	_t(right.position + Vector2(16, 26), "WILDLIFE & BIOME HAZARDS", 16, MINT)
	var legend: Array[Array] = [
		[Color("#eea0cd"), "Glowfin grazer · 1 berth", "Calm drifter. Approach and press E to board."],
		[Color("#9fd8ff"), "Dartling · 1 berth", "Flees ships faster than 105 px/s or cutter fire. Ease in slowly."],
		[Color("#ffd28a"), "Lantern grazer · 2 berths", "Heavy adult. Keep two free berths before boarding."],
		[Color("#a8ecff"), "Frost slick (Lethra)", "Low traction: 55% thrust and 18% drag while crossing."],
		[Color("#ff7a3c"), "Thermal surge & cinder (Emberveil)", "Vents erupt every 14s. Solid rock blocks surge heat; fissures burn 6/s."],
		[Color("#c794ff"), "Spore pod (Mycel)", "Ruptures into lingering gas on touch. Hold cutter 0.12s to disarm (+5◆)."],
	]
	for i in range(legend.size()):
		var y := 60.0 + float(i) * 54.0
		var col: Color = legend[i][0]
		draw_colored_polygon(PackedVector2Array([
			right.position + Vector2(24, y - 7), right.position + Vector2(31, y),
			right.position + Vector2(24, y + 7), right.position + Vector2(17, y),
		]), col)
		_t(right.position + Vector2(42, y), String(legend[i][1]), 12, col)
		var lines := _wrap(String(legend[i][2]), 10, 396.0)
		for l in range(lines.size()):
			_t(right.position + Vector2(42, y + 15 + float(l) * 13.0), lines[l], 10, TEXT_MAIN)

func _draw_settings() -> void:
	var s := profile.settings()
	_panel(Rect2(24, 84, 912, 404), PANEL_BORDER)
	_t(Vector2(44, 114), "SETTINGS & SAVE DATA", 16, MINT)
	_t(Vector2(916, 114), "Saved automatically to local profile (schema %d)" % GameRules.SAVE_SCHEMA, 10, TEXT_DIM, HORIZONTAL_ALIGNMENT_RIGHT)

	var raw_touch_scale := float(s["touch_scale"])
	var scale_label := "1.25×" if is_equal_approx(raw_touch_scale, 1.25) else ("1.5×" if raw_touch_scale > 1.25 else "1.0×")
	var view_mode := String(s.get("view_mode", "2.5d"))
	var detail_mode := String(s.get("detail_3d", "auto"))
	var detail_label := detail_mode.to_upper()
	if detail_mode == "auto":
		detail_label = "AUTO · %s" % Cavern25Planner.resolve_detail("auto").to_upper()
	var rows: Array[Array] = [
		["Master Volume", "%d%%" % roundi(float(s["volume"]) * 100.0), "◀ ▶ adjust by 10%"],
		["Mute Audio", "MUTED" if bool(s["muted"]) else "ON", "Tap / Enter / ◀ ▶ toggle"],
		["Screen Shake", "ON" if bool(s["screen_shake"]) else "OFF", "Tap / Enter / ◀ ▶ toggle"],
		["View Mode", "2.5D DEPTH" if view_mode == "2.5d" else "CLASSIC 2D", "V switches · 2.5D: wheel / pinch zoom, C Chase · identical sim & fog"],
		["3D Detail", detail_label, "Auto: Lite on mobile web, Full on desktop · props, caustics & particle cap"],
		["Touch Controls", String(s["touch_mode"]).to_upper(), "Auto shows on mobile or first touch · On forces · Off hides"],
		["Touch UI Scale", scale_label, "Sizes thumbstick & action buttons (1.0× / 1.25× / 1.5×)"],
		["Reset All Progress", "ERASE SAVE" if not confirm_reset else "CONFIRM ERASE?", "Clears campaign, salvage, upgrades & sanctuary"],
	]
	for i in range(rows.size()):
		var rect := settings_row_rect(i)
		var selected := i == settings_cursor
		var is_reset := i == SETTING_ROW_RESET
		draw_rect(rect, Color(0.08, 0.16, 0.21, 0.9) if selected else Color(0.04, 0.08, 0.12, 0.9))
		draw_rect(rect, (CORAL if is_reset and confirm_reset else MINT) if selected else PANEL_BORDER, false, 1.5 if selected else 1.0)
		_t(rect.position + Vector2(14, 15), String(rows[i][0]), 12, CORAL if is_reset else TEXT_MAIN)
		_t(rect.position + Vector2(14, 30), String(rows[i][2]), 9, TEXT_DIM)
		_t(Vector2(rect.end.x - 14, rect.position.y + 23), String(rows[i][1]), 13, CORAL if is_reset else AMBER, HORIZONTAL_ALIGNMENT_RIGHT)
		if i == 0:
			var bar := Rect2(rect.position + Vector2(560, 31), Vector2(296, 3))
			draw_rect(bar, Color(0.12, 0.20, 0.26))
			draw_rect(Rect2(bar.position, Vector2(bar.size.x * float(s["volume"]), bar.size.y)), MINT)
		var idx := i
		_hotspots.append({
			"rect": rect,
			"click": func() -> void: _tap_setting_row(idx),
			"hover": func() -> void: settings_cursor = idx,
		})

	_t(Vector2(44, 458), "Profile: %d lifetime rescues · %d campaign stages cleared · %d endless runs" % [
		int(profile.data["lifetime_rescued"]), profile.completed_stages(), int(profile.data["endless"]["runs"])
	], 10, TEXT_DIM)
	_t(Vector2(44, 475), "Engine %s · Generator v%d · Sim v%d" % [GameRules.engine_string(), GameRules.GENERATOR_VERSION, GameRules.SIM_VERSION], 10, TEXT_DIM)

func _tap_setting_row(idx: int) -> void:
	settings_cursor = idx
	confirm_reset = false
	if idx == 0:
		var next_v := fposmod(float(profile.settings()["volume"]) + 0.1, 1.1)
		profile.update_setting("volume", clampf(snappedf(next_v, 0.1), 0.0, 1.0))
		profile_changed.emit()
		_play(&"ui")
	elif idx == SETTING_ROW_RESET:
		_confirm_reset_step()
	else:
		_process_settings(Vector2i(1, 0))

func _confirm_reset_step() -> void:
	if not confirm_reset:
		confirm_reset = true
		_play(&"warning")
		set_notice("Tap or press Confirm again within 4 seconds to erase ALL progress.")
		_countdown_reset()
	else:
		profile.reset_all()
		confirm_reset = false
		_play(&"defeat", -6.0)
		set_notice("Profile reset to factory defaults.")
		profile_changed.emit()
		refresh()

func _draw_bottom_bar(w: float, h: float) -> void:
	draw_line(Vector2(24, h - 36), Vector2(w - 24, h - 36), PANEL_BORDER, 1.0)
	var hint := "Tap to select & confirm   ·   ↑↓ / WASD / Stick Navigate   ·   Enter / A Confirm   ·   Esc / B Back"
	_t(Vector2(24, h - 14), hint, 10, TEXT_DIM)
	if notice_time > 0.0:
		var col := Color(AMBER, clampf(notice_time / 0.4, 0.0, 1.0))
		_t(Vector2(w - 24, h - 14), notice.left(58), 10, col, HORIZONTAL_ALIGNMENT_RIGHT)

# --- Primitives -------------------------------------------------------------

func _panel(rect: Rect2, border: Color) -> void:
	draw_rect(rect, PANEL_BG)
	draw_rect(rect, border, false, 1.0)
	draw_line(rect.position, rect.position + Vector2(10, 0), border, 2.0)
	draw_line(rect.end, rect.end - Vector2(10, 0), border, 2.0)

func _pill(rect: Rect2, text: String, col: Color) -> void:
	draw_rect(rect, Color(col, 0.14))
	draw_rect(rect, Color(col, 0.55), false, 1.0)
	_t(rect.position + Vector2(rect.size.x * 0.5, rect.size.y - 4.0), text.left(16), 9, col, HORIZONTAL_ALIGNMENT_CENTER)

func _t(pos: Vector2, text: String, font_size: int, col: Color, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT) -> void:
	var p := pos
	if align == HORIZONTAL_ALIGNMENT_RIGHT:
		p.x -= _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	elif align == HORIZONTAL_ALIGNMENT_CENTER:
		p.x -= _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x * 0.5
	draw_string(_font, p, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, col)

func _wrap(text: String, font_size: int, max_width: float) -> Array[String]:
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
