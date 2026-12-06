class_name InputSetup
extends RefCounted
## Single source of truth for gameplay and menu actions across keyboard,
## controller and future touch input. Existing editor bindings are preserved
## unless reset_existing is requested by the maintenance tool.

const ACTIONS: Array[String] = [
	"move_left", "move_right", "move_up", "move_down",
	"rescue", "cut", "sonar", "pause_run", "retry", "new_run", "loadout", "mute_audio",
	"menu_prev_tab", "menu_next_tab",
]
const MENU_DIRECTIONS: Array[StringName] = [&"ui_left", &"ui_right", &"ui_up", &"ui_down"]

static func ensure_actions(reset_existing: bool = false) -> void:
	for action in ACTIONS:
		if not InputMap.has_action(action):
			InputMap.add_action(action, GameRules.STICK_DEADZONE)
		else:
			InputMap.action_set_deadzone(action, GameRules.STICK_DEADZONE)
		if reset_existing:
			InputMap.action_erase_events(action)

	_bind_key(&"move_left", KEY_A)
	_bind_key(&"move_left", KEY_LEFT)
	_bind_key(&"move_right", KEY_D)
	_bind_key(&"move_right", KEY_RIGHT)
	_bind_key(&"move_up", KEY_W)
	_bind_key(&"move_up", KEY_UP)
	_bind_key(&"move_down", KEY_S)
	_bind_key(&"move_down", KEY_DOWN)
	_bind_key(&"rescue", KEY_E)
	_bind_key(&"cut", KEY_SPACE)
	_bind_key(&"sonar", KEY_Q)
	_bind_key(&"pause_run", KEY_ESCAPE)
	_bind_key(&"retry", KEY_R)
	_bind_key(&"new_run", KEY_N)
	_bind_key(&"loadout", KEY_TAB)
	_bind_key(&"mute_audio", KEY_M)
	_bind_key(&"menu_prev_tab", KEY_Q)
	_bind_key(&"menu_next_tab", KEY_TAB)

	_bind_axis(&"move_left", JOY_AXIS_LEFT_X, -1.0)
	_bind_axis(&"move_right", JOY_AXIS_LEFT_X, 1.0)
	_bind_axis(&"move_up", JOY_AXIS_LEFT_Y, -1.0)
	_bind_axis(&"move_down", JOY_AXIS_LEFT_Y, 1.0)
	_bind_axis(&"cut", JOY_AXIS_TRIGGER_RIGHT, 1.0)

	_bind_button(&"move_left", JOY_BUTTON_DPAD_LEFT)
	_bind_button(&"move_right", JOY_BUTTON_DPAD_RIGHT)
	_bind_button(&"move_up", JOY_BUTTON_DPAD_UP)
	_bind_button(&"move_down", JOY_BUTTON_DPAD_DOWN)
	_bind_button(&"rescue", JOY_BUTTON_A)
	_bind_button(&"cut", JOY_BUTTON_RIGHT_SHOULDER)
	_bind_button(&"sonar", JOY_BUTTON_RIGHT_STICK)
	_bind_button(&"pause_run", JOY_BUTTON_START)
	_bind_button(&"retry", JOY_BUTTON_X)
	_bind_button(&"new_run", JOY_BUTTON_Y)
	_bind_button(&"loadout", JOY_BUTTON_LEFT_SHOULDER)
	_bind_button(&"mute_audio", JOY_BUTTON_BACK)
	_bind_button(&"menu_prev_tab", JOY_BUTTON_LEFT_SHOULDER)
	_bind_button(&"menu_next_tab", JOY_BUTTON_RIGHT_SHOULDER)

	_ensure_menu_navigation(reset_existing)

static func _ensure_menu_navigation(reset_existing: bool) -> void:
	for dir in MENU_DIRECTIONS:
		if not InputMap.has_action(dir):
			InputMap.add_action(dir, 0.5)
		elif reset_existing:
			# Preserve built-in ui_* defaults while dropping only stale analog axes.
			for event in InputMap.action_get_events(dir):
				if event is InputEventJoypadMotion:
					InputMap.action_erase_event(dir, event)
		InputMap.action_set_deadzone(dir, 0.5)
	_bind_axis(&"ui_left", JOY_AXIS_LEFT_X, -1.0)
	_bind_axis(&"ui_right", JOY_AXIS_LEFT_X, 1.0)
	_bind_axis(&"ui_up", JOY_AXIS_LEFT_Y, -1.0)
	_bind_axis(&"ui_down", JOY_AXIS_LEFT_Y, 1.0)
	_bind_key(&"ui_left", KEY_A)
	_bind_key(&"ui_right", KEY_D)
	_bind_key(&"ui_up", KEY_W)
	_bind_key(&"ui_down", KEY_S)

static func read_command() -> SimCommand:
	var command := SimCommand.new()
	command.move = Input.get_vector(
		"move_left", "move_right", "move_up", "move_down", GameRules.STICK_DEADZONE
	)
	command.interact_pressed = Input.is_action_just_pressed("rescue")
	command.cut_held = Input.is_action_pressed("cut")
	command.loadout_pressed = Input.is_action_just_pressed("loadout")
	command.sonar_pressed = Input.is_action_just_pressed("sonar")
	return command

static func _has_event(action: StringName, predicate: Callable) -> bool:
	for event in InputMap.action_get_events(action):
		if predicate.call(event):
			return true
	return false

static func _bind_key(action: StringName, key: Key) -> void:
	var found := _has_event(action, func(e: InputEvent) -> bool:
		return e is InputEventKey and (e as InputEventKey).physical_keycode == key
	)
	if found:
		return
	var event := InputEventKey.new()
	event.device = -1
	event.physical_keycode = key
	InputMap.action_add_event(action, event)

static func _bind_axis(action: StringName, axis: JoyAxis, value: float) -> void:
	var found := _has_event(action, func(e: InputEvent) -> bool:
		return (
			e is InputEventJoypadMotion
			and (e as InputEventJoypadMotion).axis == axis
			and is_equal_approx((e as InputEventJoypadMotion).axis_value, value)
		)
	)
	if found:
		return
	var event := InputEventJoypadMotion.new()
	event.device = -1
	event.axis = axis
	event.axis_value = value
	InputMap.action_add_event(action, event)

static func _bind_button(action: StringName, button: JoyButton) -> void:
	var found := _has_event(action, func(e: InputEvent) -> bool:
		return e is InputEventJoypadButton and (e as InputEventJoypadButton).button_index == button
	)
	if found:
		return
	var event := InputEventJoypadButton.new()
	event.device = -1
	event.button_index = button
	InputMap.action_add_event(action, event)
