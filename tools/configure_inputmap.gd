extends SceneTree
## Persists default InputMap bindings and fixed physics tick rate to project.godot.
## Note: ProjectSettings.save() omits keys equal to engine defaults; if editing
## manually, keep window/stretch/aspect="keep" and physics_ticks_per_second=60 explicit.
## Run with: godot --headless --path . --script res://tools/configure_inputmap.gd

func _initialize() -> void:
	InputSetup.ensure_actions(true)
	# Runtime InputMap changes do not automatically enter ProjectSettings;
	# mirror each action so the editor and exported builds load them at boot.
	for action in InputSetup.ACTIONS:
		ProjectSettings.set_setting("input/" + action, {
			"deadzone": InputMap.action_get_deadzone(action),
			"events": InputMap.action_get_events(action),
		})
	ProjectSettings.set_setting("physics/common/physics_ticks_per_second", GameRules.SIM_HZ)
	ProjectSettings.set_setting("display/window/stretch/aspect", "keep")
	ProjectSettings.set_setting("display/window/handheld/orientation", int(DisplayServer.SCREEN_SENSOR_LANDSCAPE))
	ProjectSettings.set_setting("input_devices/pointing/emulate_mouse_from_touch", false)
	ProjectSettings.set_setting("input_devices/pointing/emulate_touch_from_mouse", false)
	ProjectSettings.set_setting("application/config/version", "0.3.0")
	var err := ProjectSettings.save()
	if err != OK:
		printerr("Failed to save project.godot: %s" % error_string(err))
		quit(1)
		return
	print("Saved InputMap actions (%d) and physics tick rate (%d Hz)." % [InputSetup.ACTIONS.size(), GameRules.SIM_HZ])
	quit(0)
