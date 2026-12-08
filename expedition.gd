class_name ExpeditionController
extends Node2D
## Scene controller for one expedition (or multi-depth Endless run).
## Managed by DeepreachGame when launched from the Command Hub; also runnable
## standalone with F6 on presentation/expedition_scene.tscn without touching saves.

signal run_finished()
signal exit_to_hub_requested()
signal retry_mission_requested()
signal next_mission_requested(stage: int)
signal new_endless_requested()
signal mute_toggled(is_muted: bool)
signal view_settings_changed(view_mode: String, detail_3d: String)
signal camera_settings_changed(camera_preset: String, zoom: float)

const CAMERA_SAVE_DEBOUNCE := 0.55

@export var standalone_seed: int = GameRules.DEFAULT_SEED

var sim: ExpeditionSim
var managed_by_hub: bool = false
var defer_standalone: bool = false
var master_volume: float = 0.8
var screen_shake: bool = true
var muted: bool = false
var touch_mode: String = "auto"
var touch_scale: float = 1.25
var view_mode: String = "2.5d"
var detail_3d: String = "auto"
var camera_25d: String = "tactical"
var zoom_25d: float = Cavern25Math.ZOOM_DEFAULT
var camera_commit_count: int = 0

var _camera_save_left: float = -1.0
var _last_committed_preset: String = "tactical"
var _last_committed_zoom: float = Cavern25Math.ZOOM_DEFAULT
var _pinch_base_zoom: float = Cavern25Math.ZOOM_DEFAULT
var _wheel_accum: float = 0.0
var _overlay_lock: float = 0.0
var _finish_notified: bool = false
var _shake_strength: float = 0.0
var _visual_rng := RandomNumberGenerator.new()

@onready var ship_body: CharacterBody2D = $Ship
@onready var camera: Camera2D = $Camera
@onready var world_view: CavernView = $WorldView
@onready var world_25: Cavern25View = $World25
@onready var hud: HUD = $Interface/HUD
@onready var touch_controls: TouchControls = $Interface/TouchControls
@onready var audio: SynthAudio = $Audio

func _ready() -> void:
	_visual_rng.randomize()
	InputSetup.ensure_actions()
	touch_controls.overlay_action.connect(_on_touch_overlay_action)
	touch_controls.pinch_started.connect(_on_pinch_started)
	touch_controls.pinch_changed.connect(_on_pinch_changed)
	touch_controls.pinch_ended.connect(_on_pinch_ended)
	_apply_active_view()
	if not GameRules.engine_matches_pin():
		push_warning("Deepreach baseline is pinned to %s; running on %s" % [GameRules.ENGINE_PIN, GameRules.engine_string()])
	if sim == null and not defer_standalone:
		# Standalone F6 launch: quick mode, Stage 1 terrain, all ships available.
		var cfg := CampaignCatalog.mission_for_stage(1).to_run_config(&"kestrel", &"standard", {})
		cfg.mode = &"quick"
		cfg.seed_value = standalone_seed
		cfg.allowed_ships = [&"kestrel", &"morrow", &"flint"]
		launch(cfg, false)

func launch(cfg: RunConfig, from_hub: bool = true) -> void:
	commit_camera_settings()
	managed_by_hub = from_hub
	if sim == null:
		sim = ExpeditionSim.new()
		sim.event_emitted.connect(_on_sim_event)
	sim.configure_run(cfg)
	_finish_notified = false
	_overlay_lock = 0.25
	hud.managed_by_hub = from_hub
	hud.muted = muted
	hud.pause_cursor = 0
	touch_controls.managed_by_hub = from_hub
	touch_controls.mode = touch_mode
	touch_controls.ui_scale = touch_scale
	touch_controls.muted = muted
	hud.view_25d = is_25d()
	hud.detail_label = detail_display_label()
	touch_controls.view_25d = is_25d()
	touch_controls.detail_label = detail_display_label()
	camera_25d = Cavern25Math.sanitize_camera_preset(camera_25d)
	zoom_25d = Cavern25Math.sanitize_zoom(zoom_25d)
	_last_committed_preset = camera_25d
	_last_committed_zoom = zoom_25d
	world_25.set_camera_framing(camera_25d, zoom_25d, true)
	_sync_camera_labels()
	audio.set_master_volume(master_volume)
	audio.set_muted(muted)
	_sync_after_layout_change(true)
	hud.push_toast("%s · %s" % [sim.biome.display_name, cfg.mission_title], HUD.MINT, 3.4)

func set_settlement(summary: Dictionary) -> void:
	hud.settlement = summary
	_overlay_lock = maxf(_overlay_lock, 0.45)
	if int(summary.get("new_stars", 0)) > 0 or (bool(summary.get("won", false)) and not bool(summary.get("mode", &"") == &"endless")):
		audio.play(&"star", -2.0)

func apply_audio_settings(volume: float, is_muted: bool, notify_hub: bool = false) -> void:
	master_volume = clampf(volume, 0.0, 1.0)
	muted = is_muted
	audio.set_master_volume(master_volume)
	audio.set_muted(muted)
	hud.muted = muted
	if touch_controls != null:
		touch_controls.muted = muted
	if notify_hub:
		mute_toggled.emit(muted)

func apply_touch_settings(mode_setting: String, scale_value: float) -> void:
	touch_mode = mode_setting if mode_setting in ["auto", "on", "off"] else "auto"
	touch_scale = snappedf(clampf(scale_value, 1.0, 1.5), 0.25)
	if touch_controls != null:
		touch_controls.mode = touch_mode
		touch_controls.ui_scale = touch_scale
		touch_controls.cancel_all()

func is_25d() -> bool:
	return view_mode == "2.5d"

func resolved_detail() -> String:
	return world_25.resolved_detail if world_25 != null else Cavern25Planner.resolve_detail(detail_3d)

func detail_display_label() -> String:
	if detail_3d == "auto":
		return "Auto·%s" % ("Full" if resolved_detail() == "full" else "Lite")
	return detail_3d.capitalize()

func apply_view_settings(mode_setting: String, detail_setting: String, notify_hub: bool = false) -> void:
	var next_view := Cavern25Planner.sanitize_view_mode(mode_setting)
	var next_detail := Cavern25Planner.sanitize_detail_mode(detail_setting)
	var changed := next_view != view_mode or next_detail != detail_3d
	view_mode = next_view
	detail_3d = next_detail
	if is_node_ready():
		_apply_active_view()
	if changed and notify_hub:
		view_settings_changed.emit(view_mode, detail_3d)

func toggle_view_mode() -> void:
	var next := "classic" if is_25d() else "2.5d"
	apply_view_settings(next, detail_3d, true)
	hud.push_toast("Renderer: Classic 2D (V)" if next == "classic" else "Renderer: 2.5D Depth · %s FX (V)" % detail_display_label(), HUD.MINT, 2.0)
	audio.play(&"ui", -5.0)

func cycle_detail_3d(step: int = 1) -> void:
	apply_view_settings(view_mode, Cavern25Planner.cycle_detail_mode(detail_3d, step), true)
	hud.push_toast("3D detail: %s" % detail_display_label(), HUD.TEXT_DIM, 1.8)
	audio.play(&"ui", -5.0)

# --- 2.5D north-up zoom & Chase framing ---------------------------------------

func camera_display_label() -> String:
	return Cavern25Math.camera_preset_label(camera_25d)

func camera_input_allowed() -> bool:
	return sim != null and is_25d() and sim.run_state == ExpeditionSim.RunState.ACTIVE

func apply_camera_settings(preset: String, zoom_value: float, snap: bool = false, notify_hub: bool = false) -> void:
	var next_preset := Cavern25Math.sanitize_camera_preset(preset)
	var next_zoom := Cavern25Math.sanitize_zoom(zoom_value)
	var changed := next_preset != camera_25d or not is_equal_approx(next_zoom, zoom_25d)
	camera_25d = next_preset
	zoom_25d = next_zoom
	if is_node_ready():
		world_25.set_camera_framing(camera_25d, zoom_25d, snap)
		_sync_camera_labels()
		if changed:
			hud.notify_camera_changed()
	if changed and notify_hub:
		commit_camera_settings()

func adjust_zoom(steps: int) -> void:
	if not camera_input_allowed() or steps == 0:
		return
	var next_zoom := Cavern25Math.step_zoom(zoom_25d, steps)
	if is_equal_approx(next_zoom, zoom_25d):
		hud.notify_camera_changed()
		return
	apply_camera_settings(camera_25d, next_zoom)
	_camera_save_left = CAMERA_SAVE_DEBOUNCE

func set_zoom_live(zoom_value: float) -> void:
	if not camera_input_allowed():
		return
	var next_zoom := Cavern25Math.sanitize_zoom(zoom_value)
	if is_equal_approx(next_zoom, zoom_25d):
		return
	apply_camera_settings(camera_25d, next_zoom)
	_camera_save_left = CAMERA_SAVE_DEBOUNCE

func reset_zoom() -> void:
	if not camera_input_allowed():
		return
	apply_camera_settings(camera_25d, Cavern25Math.ZOOM_DEFAULT, false, true)
	audio.play(&"ui", -6.0)

func toggle_camera_preset() -> void:
	if not camera_input_allowed():
		return
	var next := Cavern25Math.toggle_camera_preset(camera_25d)
	apply_camera_settings(next, zoom_25d, false, true)
	hud.push_toast(
		"Chase cam · north-up · C for Tactical" if next == "chase" else "Tactical cam · north-up · C for Chase",
		HUD.MINT if next == "chase" else HUD.TEXT_DIM, 2.0
	)
	audio.play(&"ui", -5.0)

## Flushes any debounced framing change once (deduped against last commit).
func commit_camera_settings() -> void:
	_camera_save_left = -1.0
	if camera_25d == _last_committed_preset and is_equal_approx(zoom_25d, _last_committed_zoom):
		return
	_last_committed_preset = camera_25d
	_last_committed_zoom = zoom_25d
	camera_commit_count += 1
	camera_settings_changed.emit(camera_25d, zoom_25d)

func _sync_camera_labels() -> void:
	if hud != null:
		hud.camera_label = camera_display_label()
		hud.zoom_pct = Cavern25Math.zoom_percent(zoom_25d)
		hud.queue_redraw()
	if touch_controls != null:
		touch_controls.camera_label = camera_display_label()
		touch_controls.zoom_pct = Cavern25Math.zoom_percent(zoom_25d)

func _on_pinch_started() -> void:
	_pinch_base_zoom = zoom_25d

func _on_pinch_changed(ratio: float) -> void:
	if camera_input_allowed():
		set_zoom_live(_pinch_base_zoom * ratio)

func _on_pinch_ended() -> void:
	_pinch_base_zoom = zoom_25d

func _set_paused(paused: bool) -> void:
	if sim == null or sim.run_state != ExpeditionSim.RunState.ACTIVE or paused == sim.paused:
		return
	touch_controls.cancel_all()
	if paused:
		hud.pause_cursor = 0
	else:
		commit_camera_settings()
	sim.set_paused(paused)
	audio.play(&"ui", -6.0)

func _pause_regions_now() -> Array[Dictionary]:
	var vp := get_viewport_rect().size
	if vp.x <= 0.0 or vp.y <= 0.0:
		vp = Vector2(960, 540)
	return HUD.pause_regions(
		vp.x, vp.y, managed_by_hub, muted, is_25d(),
		detail_display_label(), camera_display_label(), Cavern25Math.zoom_percent(zoom_25d)
	)

func _move_pause_focus(dir: Vector2) -> void:
	hud.pause_cursor = HUD.move_pause_focus(_pause_regions_now(), hud.pause_cursor, dir)
	hud.queue_redraw()
	audio.play(&"ui", -8.0)

func _activate_pause_focus() -> void:
	var regions := _pause_regions_now()
	if regions.is_empty():
		_set_paused(false)
		return
	var region := regions[clampi(hud.pause_cursor, 0, regions.size() - 1)]
	if not bool(region.get("enabled", true)):
		hud.notify_camera_changed()
		return
	hud.pause_cursor = 0 if region["action"] == &"resume" else hud.pause_cursor
	_on_touch_overlay_action(region["action"], int(region["index"]))

func _apply_active_view() -> void:
	var use_25 := is_25d()
	if world_25 != null:
		world_25.set_detail_mode(detail_3d)
	world_view.visible = not use_25
	world_view.set_process(not use_25)
	world_25.visible = use_25
	world_25.set_process(use_25)
	if sim != null:
		if use_25:
			world_25.set_camera_framing(camera_25d, zoom_25d, true)
			if world_25.sim != sim:
				world_25.bind_simulation(sim)
			world_25.reset_camera()
			if world_25.camera_3d != null:
				world_25.camera_3d.make_current()
		else:
			if touch_controls != null and touch_controls.is_pinching():
				touch_controls.cancel_all_gameplay()
			world_view.bind_simulation(sim)
			world_25.set_shake(Vector2.ZERO)
	camera.enabled = not use_25
	if not use_25:
		camera.make_current()
	hud.view_25d = use_25
	hud.detail_label = detail_display_label()
	touch_controls.view_25d = use_25
	touch_controls.detail_label = detail_display_label()
	_sync_camera_labels()
	hud.queue_redraw()
	touch_controls.queue_redraw()

func _sync_after_layout_change(reset_transients: bool) -> void:
	if reset_transients:
		world_view.clear_transients()
		world_25.clear_transients()
	world_view.bind_simulation(sim)
	if is_25d():
		world_25.bind_simulation(sim)
	else:
		world_25.sim = null
	hud.bind_simulation(sim, reset_transients)
	touch_controls.bind_simulation(sim)
	ship_body.position = sim.ship_position
	ship_body.velocity = Vector2.ZERO
	camera.position = sim.ship_position
	camera.offset = Vector2.ZERO
	camera.reset_smoothing()
	_apply_active_view()
	audio.set_cutter_active(false)

func _vfx_ring(pos: Vector2, col: Color, radius: float) -> void:
	world_view.ring_at(pos, col, radius)
	world_25.ring_at(pos, col, radius)

func _vfx_burst(pos: Vector2, col: Color, count: int, speed: float) -> void:
	world_view.burst_at(pos, col, count, speed)
	world_25.burst_at(pos, col, count, speed)

func _physics_process(delta: float) -> void:
	if sim == null:
		return
	if Input.is_action_just_pressed("mute_audio"):
		apply_audio_settings(master_volume, not muted, true)
		hud.push_toast("Audio muted" if muted else "Audio enabled", HUD.TEXT_DIM, 1.6)

	match sim.run_state:
		ExpeditionSim.RunState.SECTOR_CLEARED:
			_process_boon_draft_input()
			audio.set_cutter_active(false)
			return
		ExpeditionSim.RunState.WON, ExpeditionSim.RunState.LOST:
			_process_settlement_input()
			audio.set_cutter_active(false)
			return

	if Input.is_action_just_pressed("retry"):
		_request_retry()
		return
	if Input.is_action_just_pressed("pause_run"):
		_set_paused(not sim.paused)

	if sim.paused:
		if Input.is_action_just_pressed("ui_up"):
			_move_pause_focus(Vector2.UP)
		elif Input.is_action_just_pressed("ui_down"):
			_move_pause_focus(Vector2.DOWN)
		elif Input.is_action_just_pressed("ui_left"):
			_move_pause_focus(Vector2.LEFT)
		elif Input.is_action_just_pressed("ui_right"):
			_move_pause_focus(Vector2.RIGHT)
		if Input.is_action_just_pressed("rescue"):
			_activate_pause_focus()
		elif Input.is_action_just_pressed("new_run"):
			commit_camera_settings()
			if managed_by_hub:
				exit_to_hub_requested.emit()
			else:
				_start_standalone(sim.seed_value + 1)
		audio.set_cutter_active(false)
		return

	var command := touch_controls.merge_command(InputSetup.read_command())
	sim.advance_frame(delta, command)
	ship_body.position = sim.ship_position
	ship_body.velocity = sim.ship_velocity
	audio.set_cutter_active(sim.cutter_active and sim.run_state == ExpeditionSim.RunState.ACTIVE)

func _process(delta: float) -> void:
	if sim == null:
		return
	if _camera_save_left > 0.0:
		_camera_save_left -= maxf(delta, 0.0)
		if _camera_save_left <= 0.0:
			commit_camera_settings()
	_overlay_lock = maxf(0.0, _overlay_lock - maxf(delta, GameRules.SIM_DT))
	hud.overlay_locked = _overlay_lock > 0.0
	hud.touch_hint = touch_controls.active
	touch_controls.overlay_locked = _overlay_lock > 0.0
	touch_controls.draft_cursor = hud.draft_cursor
	touch_controls.muted = muted
	_shake_strength = move_toward(_shake_strength, 0.0, delta * 16.0)
	var shake := Vector2.ZERO
	if screen_shake and _shake_strength > 0.05:
		shake = Vector2(
			_visual_rng.randf_range(-1.0, 1.0), _visual_rng.randf_range(-1.0, 1.0)
		) * _shake_strength
	if is_25d():
		world_25.set_shake(shake)
		camera.offset = Vector2.ZERO
	else:
		var lookahead := sim.heading * 26.0 + sim.ship_velocity * 0.16
		camera.position = sim.ship_position + lookahead
		camera.offset = shake

func _unhandled_input(event: InputEvent) -> void:
	if sim == null:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and not sim.paused and camera_input_allowed() and _overlay_lock <= 0.0:
			if mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				var dir := 1.0 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else -1.0
				# Discrete notches report factor 1.0 (or 0 in synthetic events); smooth
				# trackpads accumulate fractional deltas without multi-step jumps.
				var mag := clampf(mb.factor, 0.05, 1.0) if mb.factor > 0.0001 else 1.0
				if signf(_wheel_accum) != 0.0 and signf(_wheel_accum) != dir:
					_wheel_accum = 0.0
				_wheel_accum += dir * mag
				var steps := int(_wheel_accum)
				if steps != 0:
					_wheel_accum -= float(steps)
					adjust_zoom(steps)
				get_viewport().set_input_as_handled()
				return
	if event is InputEventKey:
		var vk := event as InputEventKey
		var phys := vk.physical_keycode if vk.physical_keycode != KEY_NONE else vk.keycode
		if vk.pressed and not vk.echo and phys == KEY_V and sim.run_state == ExpeditionSim.RunState.ACTIVE:
			toggle_view_mode()
			get_viewport().set_input_as_handled()
			return
		if vk.pressed and _overlay_lock <= 0.0 and camera_input_allowed() and not (vk.ctrl_pressed or vk.meta_pressed or vk.alt_pressed):
			if vk.keycode == KEY_PLUS:
				phys = KEY_EQUAL
			match phys:
				KEY_EQUAL, KEY_KP_ADD:
					adjust_zoom(1)
					if not vk.echo:
						audio.play(&"ui", -9.0)
					get_viewport().set_input_as_handled()
					return
				KEY_MINUS, KEY_KP_SUBTRACT:
					adjust_zoom(-1)
					if not vk.echo:
						audio.play(&"ui", -9.0)
					get_viewport().set_input_as_handled()
					return
				KEY_C:
					if not vk.echo:
						toggle_camera_preset()
						get_viewport().set_input_as_handled()
						return
				KEY_0, KEY_KP_0:
					if not vk.echo:
						reset_zoom()
						get_viewport().set_input_as_handled()
						return
	if _overlay_lock > 0.0:
		return
	if sim.run_state == ExpeditionSim.RunState.SECTOR_CLEARED and event is InputEventKey:
		var key_event := event as InputEventKey
		if key_event.pressed and not key_event.echo:
			match key_event.physical_keycode:
				KEY_1:
					_confirm_descend(0)
				KEY_2:
					_confirm_descend(1)
				KEY_3:
					_confirm_descend(2)
				KEY_ENTER, KEY_KP_ENTER:
					_confirm_descend(hud.draft_cursor)
	elif (sim.run_state == ExpeditionSim.RunState.WON or sim.run_state == ExpeditionSim.RunState.LOST) and event is InputEventKey:
		var key_event := event as InputEventKey
		if key_event.pressed and not key_event.echo and (key_event.physical_keycode == KEY_ENTER or key_event.physical_keycode == KEY_KP_ENTER):
			_primary_settlement_action()

func _process_boon_draft_input() -> void:
	if _overlay_lock > 0.0:
		return
	var count := maxi(1, sim.boon_choices.size())
	if Input.is_action_just_pressed("ui_right"):
		hud.draft_cursor = (hud.draft_cursor + 1) % count
		audio.play(&"ui", -4.0)
	elif Input.is_action_just_pressed("ui_left"):
		hud.draft_cursor = (hud.draft_cursor - 1 + count) % count
		audio.play(&"ui", -4.0)
	if Input.is_action_just_pressed("rescue"):
		_confirm_descend(hud.draft_cursor)
	elif Input.is_action_just_pressed("loadout"):
		if sim.extract_endless():
			audio.play(&"deliver")

func _confirm_descend(index: int) -> void:
	if sim.choose_boon_and_descend(index):
		_sync_after_layout_change(false)
		_overlay_lock = 0.35

func _process_settlement_input() -> void:
	if _overlay_lock > 0.0:
		return
	if Input.is_action_just_pressed("retry"):
		_request_retry()
	elif managed_by_hub and (Input.is_action_just_pressed("new_run") or Input.is_action_just_pressed("pause_run")):
		commit_camera_settings()
		exit_to_hub_requested.emit()
	elif not managed_by_hub and Input.is_action_just_pressed("new_run"):
		_start_standalone(sim.seed_value + 1)
	elif Input.is_action_just_pressed("rescue"):
		_primary_settlement_action()

func _primary_settlement_action() -> void:
	commit_camera_settings()
	if not managed_by_hub:
		_start_standalone(sim.seed_value)
		return
	if sim.is_endless():
		new_endless_requested.emit()
	elif sim.run_state == ExpeditionSim.RunState.WON and sim.config != null and sim.config.stage < CampaignCatalog.STAGE_COUNT:
		next_mission_requested.emit(sim.config.stage + 1)
	else:
		retry_mission_requested.emit()

## Unified handler for touch taps and mouse clicks on gameplay/overlay buttons.
func _on_touch_overlay_action(action: StringName, index: int) -> void:
	if sim == null:
		return
	if action == &"pause_toggle":
		if sim.run_state == ExpeditionSim.RunState.ACTIVE:
			_set_paused(not sim.paused)
		return
	if _overlay_lock > 0.0:
		return
	match action:
		&"resume":
			_set_paused(false)
		&"retry":
			_request_retry()
		&"abandon", &"hub":
			commit_camera_settings()
			if managed_by_hub:
				exit_to_hub_requested.emit()
			else:
				_start_standalone(sim.seed_value + 1)
		&"primary":
			_primary_settlement_action()
		&"toggle_mute":
			apply_audio_settings(master_volume, not muted, true)
		&"toggle_view":
			toggle_view_mode()
		&"cycle_detail":
			cycle_detail_3d(1)
		&"cycle_camera":
			toggle_camera_preset()
		&"zoom_out":
			if camera_input_allowed():
				adjust_zoom(-1)
				audio.play(&"ui", -8.0)
		&"zoom_in":
			if camera_input_allowed():
				adjust_zoom(1)
				audio.play(&"ui", -8.0)
		&"boon_card":
			if hud.draft_cursor == index:
				_confirm_descend(index)
			else:
				hud.draft_cursor = index
				audio.play(&"ui", -4.0)
		&"descend":
			_confirm_descend(hud.draft_cursor)
		&"extract":
			if sim.extract_endless():
				audio.play(&"deliver")

func _request_retry() -> void:
	commit_camera_settings()
	if managed_by_hub:
		if sim.is_endless():
			new_endless_requested.emit()
		else:
			retry_mission_requested.emit()
	else:
		_start_standalone(sim.seed_value)

func _start_standalone(seed_value: int) -> void:
	commit_camera_settings()
	var cfg := CampaignCatalog.mission_for_stage(1).to_run_config(sim.stats.ship_id, &"standard", {})
	cfg.mode = &"quick"
	cfg.seed_value = seed_value
	cfg.allowed_ships = [&"kestrel", &"morrow", &"flint"]
	launch(cfg, false)

func _add_shake(amount: float) -> void:
	_shake_strength = maxf(_shake_strength, amount)

func _notify_finished() -> void:
	if _finish_notified:
		return
	_finish_notified = true
	_overlay_lock = maxf(_overlay_lock, 0.55)
	if run_finished.get_connections().is_empty():
		# Standalone F6: show local stats without writing to the player profile.
		set_settlement({
			"mode": sim.config.mode if sim.config != null else &"quick",
			"won": sim.run_state == ExpeditionSim.RunState.WON,
			"delivered": sim.final_delivered,
			"rescued_added": 0,
			"salvage_gained": 0,
			"stars": CampaignCatalog.calculate_stars(
				sim.run_state == ExpeditionSim.RunState.WON, sim.hull, sim.stats.hull_max,
				sim.sim_time, sim.config.par_time if sim.config != null else 75.0
			),
		})
	else:
		run_finished.emit()

func _on_sim_event(event: Dictionary) -> void:
	var type: StringName = event["type"]
	var message: String = event["message"]
	match type:
		&"pickup":
			audio.play(&"pickup")
			var full := bool(event.get("now_full", false))
			hud.push_toast(message, HUD.AMBER if full else HUD.PINK, 3.2 if full else 2.5)
			_vfx_ring(sim.ship_position, HUD.PINK, 38.0)
			_vfx_burst(sim.ship_position, HUD.PINK, 10, 60.0)
		&"hold_full", &"loadout_denied":
			audio.play(&"hold_full")
			hud.push_toast(message, HUD.AMBER)
		&"deliver":
			audio.play(&"deliver")
			hud.push_toast(message, HUD.MINT, 3.4)
			var dock_pos := sim.grid.center(sim.layout.dock)
			_vfx_ring(dock_pos, HUD.MINT, 70.0)
			_vfx_burst(dock_pos, HUD.MINT, 18, 85.0)
		&"wall_cut":
			audio.play(&"wall_cut", -4.0)
			var cell: Vector2i = event["cell"]
			world_25.refresh_cell(cell)
			_vfx_burst(sim.grid.center(cell), HUD.AMBER, 14, 110.0)
			_add_shake(1.2)
		&"loadout_changed":
			audio.play(&"loadout")
			hud.push_toast(message, sim.stats.accent)
		&"gas_warning":
			audio.play(&"warning", -4.0)
			hud.push_toast(message, HUD.CORAL, 2.8)
		&"sonar":
			audio.play(&"sonar", -2.0)
		&"surge_warning":
			audio.play(&"surge", -2.0)
			hud.push_toast(message, HUD.AMBER, 2.6)
		&"pod_ruptured":
			audio.play(&"pod_pop")
			var pos: Vector2 = event["position"]
			_vfx_burst(pos, CavernView.POD_COLOR, 22, 115.0)
			_vfx_ring(pos, CavernView.POD_COLOR, 68.0)
			_add_shake(5.0)
			hud.push_toast(message, HUD.CORAL, 3.0)
		&"pod_disarmed":
			audio.play(&"pod_safe")
			_vfx_burst(event["position"], CavernView.POD_CORE, 12, 55.0)
			hud.push_toast(message, HUD.MINT, 2.4)
		&"sector_cleared":
			audio.play(&"victory", -3.0)
			hud.draft_cursor = 0
			_overlay_lock = 0.55
		&"depth_started":
			audio.play(&"boon")
			hud.push_toast(message, HUD.MINT, 3.2)
		&"victory":
			audio.play(&"victory")
			_vfx_ring(sim.ship_position, HUD.MINT, 120.0)
			_vfx_burst(sim.ship_position, HUD.MINT, 32, 140.0)
			_notify_finished.call_deferred()
		&"defeat":
			audio.play(&"defeat")
			_vfx_burst(sim.ship_position, HUD.CORAL, 36, 150.0)
			_add_shake(8.0)
			_notify_finished.call_deferred()
		&"dock_ready", &"no_target":
			audio.play(&"denied", -8.0)
			hud.push_toast(message, HUD.TEXT_DIM, 2.0)
		&"cutter_blocked":
			hud.push_toast(message, HUD.TEXT_DIM, 1.8)
