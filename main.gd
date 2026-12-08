class_name DeepreachGame
extends Node
## Root game shell: owns persistent ProfileSave, shared SynthAudio for menus,
## Command Hub MenuScreen and at most one active ExpeditionController.

const EXPEDITION_SCENE := preload("res://presentation/expedition_scene.tscn")

## Headless tests inject an isolated user:// path before adding to the tree.
@export var save_path_override: String = ""

var profile: ProfileSave
var menu: MenuScreen
var menu_audio: SynthAudio
var expedition: ExpeditionController
var active_config: RunConfig

var _launching: bool = false
var _intro_overlay: MenuIntroOverlay

class MenuIntroOverlay extends Control:
	var title: String = "FIRST DESCENT BRIEFING"
	var dismissed: bool = false
	var _font: Font

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		set_anchors_preset(Control.PRESET_TOP_LEFT)
		_sync_size()
		get_viewport().size_changed.connect(_sync_size)
		_font = ThemeDB.fallback_font

	func _sync_size() -> void:
		var vp := get_viewport_rect().size
		if vp.x > 0.0 and vp.y > 0.0 and size != vp:
			set_deferred(&"size", vp)

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
			dismissed = true
			accept_event()
		elif event is InputEventScreenTouch and not (event as InputEventScreenTouch).pressed:
			dismissed = true
			accept_event()

	func _draw() -> void:
		var dims := size if size.x > 0.0 and size.y > 0.0 else get_viewport_rect().size
		draw_rect(Rect2(Vector2.ZERO, dims), Color(0.01, 0.025, 0.04, 0.72))
		var rect := Rect2(Vector2((dims.x - 560.0) * 0.5, (dims.y - 230.0) * 0.5), Vector2(560, 230))
		draw_rect(rect, Color(0.04, 0.09, 0.13, 0.97))
		draw_rect(rect, Color("#83f5db"), false, 1.5)
		_s(rect.position + Vector2(24, 34), title, 19, Color("#83f5db"))
		var lines: Array[String] = [
			"Pilot your skiff into the sub-ice caverns, locate stranded wildlife,",
			"and ferry them back to Relay Dock before gas erodes your hull.",
			"",
			"• Kestrel carries 2 animals per trip. Unload at the dock for +15 hull each.",
			"• Clear missions to earn salvage, stars, ships, modules and Sanctuary life.",
			"• Press Q in caves to ping wildlife bearings without revealing the map.",
		]
		for i in range(lines.size()):
			_s(rect.position + Vector2(24, 66 + float(i) * 21.0), lines[i], 12, Color("#d9f2f2") if i != 2 else Color("#7fa3b0"))
		_s(rect.position + Vector2(24, 208), "[Enter / E / A / Click / Tap]  Enter Command Hub", 12, Color("#ffcd77"))

	func _s(pos: Vector2, text: String, font_size: int, col: Color) -> void:
		draw_string(_font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, col)

func _ready() -> void:
	InputSetup.ensure_actions()
	if not GameRules.engine_matches_pin():
		push_warning("Deepreach baseline is pinned to %s; running on %s" % [GameRules.ENGINE_PIN, GameRules.engine_string()])
	profile = ProfileSave.new(save_path_override if not save_path_override.is_empty() else ProfileSave.DEFAULT_PATH)
	profile.load_from_disk()

	var menu_layer := CanvasLayer.new()
	menu_layer.name = "MenuLayer"
	add_child(menu_layer)

	menu_audio = SynthAudio.new()
	menu_audio.name = "MenuAudio"
	add_child(menu_audio)

	menu = MenuScreen.new()
	menu.name = "MenuScreen"
	menu_layer.add_child(menu)
	menu.setup(profile, menu_audio)
	menu.launch_campaign.connect(start_campaign_stage)
	menu.launch_endless.connect(start_new_endless)
	menu.profile_changed.connect(_sync_settings)
	_sync_settings()

	if not bool(profile.settings().get("seen_intro", false)):
		_intro_overlay = MenuIntroOverlay.new()
		menu_layer.add_child(_intro_overlay)

func _process(_delta: float) -> void:
	if _intro_overlay != null:
		if _intro_overlay.dismissed or Input.is_action_just_pressed("ui_accept") or Input.is_action_just_pressed("rescue"):
			profile.update_setting("seen_intro", true)
			_intro_overlay.queue_free()
			_intro_overlay = null
			menu.set_notice("Welcome aboard, Pilot. Start with Stage 1 or check the Field Guide.", 5.0)

func _sync_settings() -> void:
	var settings := profile.settings()
	var vol := float(settings["volume"])
	var muted := bool(settings["muted"])
	if menu_audio != null:
		menu_audio.set_master_volume(vol)
		menu_audio.set_muted(muted)
	if expedition != null:
		expedition.apply_audio_settings(vol, muted)
		expedition.screen_shake = bool(settings["screen_shake"])
		expedition.apply_touch_settings(String(settings["touch_mode"]), float(settings["touch_scale"]))
		expedition.apply_view_settings(String(settings.get("view_mode", "2.5d")), String(settings.get("detail_3d", "auto")))
		expedition.apply_camera_settings(
			String(settings.get("camera_25d", "tactical")),
			float(settings.get("zoom_25d", 1.0))
		)

func allowed_ship_ids() -> Array[StringName]:
	var ids: Array[StringName] = []
	for entry: String in profile.data["unlocked_ships"]:
		ids.append(StringName(entry))
	return ids

func start_campaign_stage(stage: int) -> void:
	if _launching or not profile.is_stage_unlocked(stage):
		return
	var mission := CampaignCatalog.mission_for_stage(stage)
	var cfg := mission.to_run_config(
		profile.selected_ship(), profile.selected_equipment(), profile.data["upgrades"]
	)
	cfg.allowed_ships = allowed_ship_ids()
	cfg.run_serial = profile.next_run_serial()
	_open_expedition(cfg)

func start_new_endless() -> void:
	if _launching:
		return
	var serial := profile.next_run_serial()
	var run_seed := 10000 + serial * 137
	var cfg := CampaignCatalog.build_endless_config(run_seed, 1, profile.selected_ship())
	cfg.allowed_ships = [profile.selected_ship()]
	cfg.run_serial = serial
	_open_expedition(cfg)

func _open_expedition(cfg: RunConfig) -> void:
	_launching = true
	active_config = cfg
	if _intro_overlay != null:
		_intro_overlay.queue_free()
		_intro_overlay = null
	menu.visible = false
	if expedition != null:
		expedition.queue_free()
		expedition = null

	expedition = EXPEDITION_SCENE.instantiate() as ExpeditionController
	expedition.defer_standalone = true
	add_child(expedition)
	expedition.run_finished.connect(_on_expedition_finished)
	expedition.exit_to_hub_requested.connect(return_to_hub)
	expedition.retry_mission_requested.connect(_on_retry_mission)
	expedition.next_mission_requested.connect(_on_next_mission)
	expedition.new_endless_requested.connect(_on_new_endless)
	expedition.mute_toggled.connect(func(is_muted: bool) -> void: profile.update_setting("muted", is_muted))
	expedition.view_settings_changed.connect(_on_expedition_view_settings_changed)
	expedition.camera_settings_changed.connect(_on_expedition_camera_settings_changed)
	expedition.screen_shake = bool(profile.settings()["screen_shake"])
	expedition.view_mode = Cavern25Planner.sanitize_view_mode(String(profile.settings().get("view_mode", "2.5d")))
	expedition.detail_3d = Cavern25Planner.sanitize_detail_mode(String(profile.settings().get("detail_3d", "auto")))
	expedition.camera_25d = Cavern25Math.sanitize_camera_preset(String(profile.settings().get("camera_25d", "tactical")))
	expedition.zoom_25d = Cavern25Math.sanitize_zoom(float(profile.settings().get("zoom_25d", 1.0)))
	expedition.launch(cfg, true)
	_sync_settings()
	_launching = false

func _on_expedition_view_settings_changed(mode_setting: String, detail_setting: String) -> void:
	(profile.data["settings"] as Dictionary)["view_mode"] = Cavern25Planner.sanitize_view_mode(mode_setting)
	(profile.data["settings"] as Dictionary)["detail_3d"] = Cavern25Planner.sanitize_detail_mode(detail_setting)
	profile.save_to_disk()

func _on_expedition_camera_settings_changed(preset: String, zoom_value: float) -> void:
	(profile.data["settings"] as Dictionary)["camera_25d"] = Cavern25Math.sanitize_camera_preset(preset)
	(profile.data["settings"] as Dictionary)["zoom_25d"] = Cavern25Math.sanitize_zoom(zoom_value)
	profile.save_to_disk()

func _on_expedition_finished() -> void:
	if expedition == null or expedition.sim == null:
		return
	var sim := expedition.sim
	var cfg := sim.config
	if cfg == null:
		return
	var summary: Dictionary
	if cfg.mode == &"endless":
		summary = profile.record_endless_result(cfg, sim, sim.run_state == ExpeditionSim.RunState.WON)
	elif cfg.mode == &"campaign":
		summary = profile.record_campaign_result(cfg, sim)
	else:
		summary = {
			"mode": cfg.mode, "won": sim.run_state == ExpeditionSim.RunState.WON,
			"delivered": sim.final_delivered, "salvage_gained": 0,
		}
	expedition.set_settlement(summary)
	menu.refresh()

func _on_retry_mission() -> void:
	if active_config == null:
		return
	start_campaign_stage(active_config.stage)

func _on_next_mission(stage: int) -> void:
	start_campaign_stage(stage)

func _on_new_endless() -> void:
	start_new_endless()

func return_to_hub(target_screen: int = MenuScreen.Screen.HUB) -> void:
	if expedition != null:
		expedition.commit_camera_settings()
		expedition.queue_free()
		expedition = null
	active_config = null
	menu.visible = true
	menu.refresh()
	menu.show_screen(target_screen)
