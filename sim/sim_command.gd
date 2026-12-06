class_name SimCommand
extends RefCounted
## Device-independent input snapshot consumed by ExpeditionSim.
## Keyboard, controller and future touch controls all produce this struct.

var move: Vector2 = Vector2.ZERO
var interact_pressed: bool = false
var cut_held: bool = false
var loadout_pressed: bool = false
var sonar_pressed: bool = false

func sanitized_move() -> Vector2:
	if move.length_squared() > 1.0:
		return move.normalized()
	return move

func clear_transients() -> void:
	interact_pressed = false
	loadout_pressed = false
	sonar_pressed = false
