extends Node2D

const SIZE := Vector2i(48, 32)
const CELL := 28
const LOADOUTS := [
	{"name": "Kestrel", "hold": 2, "speed": 265.0, "cutter": 1.0, "filter": 0.20},
	{"name": "Morrow", "hold": 3, "speed": 190.0, "cutter": 0.80, "filter": 0.20},
	{"name": "Flint", "hold": 2, "speed": 215.0, "cutter": 1.65, "filter": 0.31},
]
const DOCK := Vector2i(5, 5)

var terrain := PackedByteArray()
var durability := PackedFloat32Array()
var gas := PackedFloat32Array()
var explored := PackedByteArray()
var seen := PackedByteArray()
var wildlife: Array[Vector2i] = []
var vents: Array[Vector2i] = []
var walls: Dictionary = {}
var seed_value := 3071
var loadout_index := 0
var carried := 0
var delivered := 0
var hull := 100.0
var gas_clock := 0.0
var cutter_clock := 0.0
var heading := Vector2.RIGHT
var paused := false
var status := ""

@onready var ship: CharacterBody2D = $Ship
@onready var hud: Label = $Interface/HUD

func _ready() -> void:
	for action in ["left", "right", "up", "down", "rescue", "cut", "pause_run", "retry", "new_run", "loadout"]:
		InputMap.add_action(action)
	bind_key("left", KEY_A)
	bind_key("left", KEY_LEFT)
	bind_key("right", KEY_D)
	bind_key("right", KEY_RIGHT)
	bind_key("up", KEY_W)
	bind_key("up", KEY_UP)
	bind_key("down", KEY_S)
	bind_key("down", KEY_DOWN)
	bind_key("rescue", KEY_E)
	bind_key("cut", KEY_SPACE)
	bind_key("pause_run", KEY_ESCAPE)
	bind_key("retry", KEY_R)
	bind_key("new_run", KEY_N)
	bind_key("loadout", KEY_TAB)
	bind_axis("left", JOY_AXIS_LEFT_X, -1)
	bind_axis("right", JOY_AXIS_LEFT_X, 1)
	bind_axis("up", JOY_AXIS_LEFT_Y, -1)
	bind_axis("down", JOY_AXIS_LEFT_Y, 1)
	bind_axis("cut", JOY_AXIS_TRIGGER_RIGHT, 1)
	bind_button("rescue", JOY_BUTTON_A)
	bind_button("pause_run", JOY_BUTTON_START)
	bind_button("retry", JOY_BUTTON_X)
	bind_button("new_run", JOY_BUTTON_Y)
	bind_button("loadout", JOY_BUTTON_LEFT_SHOULDER)
	start_run()

func bind_key(action: String, key: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = key
	InputMap.action_add_event(action, event)

func bind_axis(action: String, axis: JoyAxis, direction: float) -> void:
	var event := InputEventJoypadMotion.new()
	event.axis = axis
	event.axis_value = direction
	InputMap.action_add_event(action, event)

func bind_button(action: String, button: JoyButton) -> void:
	var event := InputEventJoypadButton.new()
	event.button_index = button
	InputMap.action_add_event(action, event)

func index(cell: Vector2i) -> int:
	return cell.y * SIZE.x + cell.x

func inside(cell: Vector2i) -> bool:
	return Rect2i(Vector2i.ZERO, SIZE).has_point(cell)

func center(cell: Vector2i) -> Vector2:
	return (Vector2(cell) + Vector2(0.5, 0.5)) * CELL

func open_patch(cell: Vector2i, radius: int) -> void:
	for y in range(-radius, radius + 1):
		for x in range(-radius, radius + 1):
			var point := cell + Vector2i(x, y)
			if Rect2i(Vector2i.ONE, SIZE - Vector2i(2, 2)).has_point(point):
				terrain[index(point)] = 0

func start_run() -> void:
	for wall: StaticBody2D in walls.values():
		remove_child(wall)
		wall.queue_free()
	walls.clear()
	wildlife.clear()
	vents.clear()
	var count := SIZE.x * SIZE.y
	terrain.resize(count)
	durability.resize(count)
	gas.resize(count)
	explored.resize(count)
	seen.resize(count)
	gas.fill(0.0)
	explored.fill(0)
	seen.fill(0)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	for y in range(SIZE.y):
		for x in range(SIZE.x):
			var cell := Vector2i(x, y)
			var i := index(cell)
			terrain[i] = 3 if x == 0 or y == 0 or x == SIZE.x - 1 or y == SIZE.y - 1 else rng.randi_range(1, 2)
			durability[i] = 0.25 if terrain[i] == 1 else 0.70
	var rooms: Array[Vector2i] = [DOCK]
	for row in range(3):
		for column in range(4):
			if row == 0 and column == 0:
				continue
			var room := Vector2i(6 + column * 11 + rng.randi_range(-2, 2), 5 + row * 10 + rng.randi_range(-2, 2))
			var previous := rooms.back() as Vector2i
			connect_rooms(previous, room)
			if row > 0 and column > 0 and rng.randf() < 0.6:
				connect_rooms(rooms[rooms.size() - 4], room)
			rooms.append(room)
	for room in rooms:
		open_patch(room, rng.randi_range(2, 3))
	for slot in [2, 5, 9, 11]:
		wildlife.append(rooms[slot])
	vents.assign([rooms[3], rooms[7], rooms[10]])
	for y in range(SIZE.y):
		for x in range(SIZE.x):
			var cell := Vector2i(x, y)
			if terrain[index(cell)] != 0:
				add_wall(cell)
	ship.position = center(DOCK)
	ship.velocity = Vector2.ZERO
	heading = Vector2.RIGHT
	carried = 0
	delivered = 0
	hull = 100.0
	gas_clock = 0.0
	cutter_clock = 0.0
	paused = false
	status = ""
	update_visibility()

func connect_rooms(from: Vector2i, to: Vector2i) -> void:
	var cursor := from
	while cursor.x != to.x:
		open_patch(cursor, 1)
		cursor.x += signi(to.x - cursor.x)
	while cursor.y != to.y:
		open_patch(cursor, 1)
		cursor.y += signi(to.y - cursor.y)

func add_wall(cell: Vector2i) -> void:
	var wall := StaticBody2D.new()
	var shape := CollisionShape2D.new()
	var rectangle := RectangleShape2D.new()
	rectangle.size = Vector2(CELL, CELL)
	shape.shape = rectangle
	wall.add_child(shape)
	wall.position = center(cell)
	add_child(wall)
	walls[cell] = wall

func _physics_process(delta: float) -> void:
	if Input.is_action_just_pressed("retry") or Input.is_action_just_pressed("new_run"):
		if Input.is_action_just_pressed("new_run"):
			seed_value += 1
		start_run()
	if Input.is_action_just_pressed("pause_run"):
		paused = not paused
	if not paused and hull > 0.0 and delivered < 4:
		if Input.is_action_just_pressed("loadout"):
			cycle_loadout()
		var direction := Input.get_vector("left", "right", "up", "down")
		if direction.length_squared() > 0.01:
			heading = direction.normalized()
		ship.velocity = ship.velocity.move_toward(direction * float(LOADOUTS[loadout_index]["speed"]), 1050.0 * delta)
		ship.move_and_slide()
		if Input.is_action_just_pressed("rescue"):
			interact()
		if Input.is_action_pressed("cut"):
			cutter_clock = 0.12
			cut_wall(delta)
		cutter_clock = maxf(0.0, cutter_clock - delta)
		gas_clock += delta
		while gas_clock >= 0.1:
			gas_clock -= 0.1
			step_gas()
			var concentration := gas[index(world_cell(ship.position))]
			hull = maxf(0.0, hull - maxf(0.0, concentration - float(LOADOUTS[loadout_index]["filter"])) * 3.5)
		update_visibility()
	update_hud()
	queue_redraw()

func world_cell(point: Vector2) -> Vector2i:
	return Vector2i(floori(point.x / CELL), floori(point.y / CELL))

func at_dock() -> bool:
	return ship.position.distance_to(center(DOCK)) < 45.0

func cargo_capacity() -> int:
	return int(LOADOUTS[loadout_index]["hold"])

func cycle_loadout() -> void:
	if not at_dock() or carried > 0:
		status = "Unload at Relay Dock to change ships"
		return
	loadout_index = (loadout_index + 1) % LOADOUTS.size()
	status = "%s ready" % LOADOUTS[loadout_index]["name"]

func interact() -> void:
	if at_dock():
		if carried > 0:
			hull = minf(100.0, hull + 15.0 * carried)
			status = "Cargo delivered. Dock service complete."
		else:
			status = "Dock ready. Tab / LB changes ship."
		delivered += carried
		carried = 0
		return
	for i in range(wildlife.size()):
		if ship.position.distance_to(center(wildlife[i])) <= 34.0:
			if carried < cargo_capacity():
				wildlife.remove_at(i)
				carried += 1
				status = "Glowfin aboard"
			else:
				status = "Hold full. Return to Relay Dock."
			return
	status = "Move closer to wildlife or Relay Dock"

func cut_wall(delta: float) -> void:
	for distance in range(8, 57, 4):
		var cell := world_cell(ship.position + heading * distance)
		if not inside(cell):
			return
		var i := index(cell)
		if terrain[i] == 0:
			continue
		if terrain[i] != 3:
			durability[i] -= delta * float(LOADOUTS[loadout_index]["cutter"])
			if durability[i] <= 0.0:
				terrain[i] = 0
				var wall: StaticBody2D = walls[cell]
				wall.queue_free()
				walls.erase(cell)
		return

func step_gas() -> void:
	var next := gas.duplicate()
	for y in range(1, SIZE.y - 1):
		for x in range(1, SIZE.x - 1):
			var cell := Vector2i(x, y)
			var i := index(cell)
			if terrain[i] != 0:
				continue
			for offset: Vector2i in [Vector2i.RIGHT, Vector2i.DOWN]:
				var j := index(cell + offset)
				if terrain[j] == 0:
					var transfer := 0.15 * (gas[i] - gas[j])
					next[i] -= transfer
					next[j] += transfer
	for i in range(next.size()):
		next[i] = clampf(next[i] * 0.997, 0.0, 1.0)
	for vent in vents:
		var i := index(vent)
		next[i] = minf(1.0, next[i] + 0.22)
	gas = next

func update_visibility() -> void:
	seen.fill(0)
	var origin := world_cell(ship.position)
	for y in range(-7, 8):
		for x in range(-7, 8):
			var offset := Vector2i(x, y)
			var target := origin + offset
			if not inside(target) or offset.length() > 7.5:
				continue
			if sight_clear(origin, target):
				seen[index(target)] = 1
				explored[index(target)] = 1

func sight_clear(origin: Vector2i, target: Vector2i) -> bool:
	var distance := origin.distance_to(target)
	var samples := ceili(distance * 3.0)
	for step in range(1, samples):
		var point := Vector2i(Vector2(origin).lerp(Vector2(target), float(step) / samples).round())
		if point != target and terrain[index(point)] != 0:
			return false
	return true

func update_hud() -> void:
	var message := status
	if paused:
		message = "Paused"
	if hull <= 0.0:
		message = "Hull lost. Press R / X to retry."
	elif delivered == 4:
		message = "Expedition complete. All glowfins safe."
	hud.text = "DEEPREACH   •   %s     |     SEED %d\nHULL %d%%      GAS %d%%      HOLD %d / %d      SAFE %d / 4\n%s\nWASD / Stick   •   E / A Rescue   •   Space / RT Cut\nEsc / Start Pause   •   R / X Retry   •   N / Y New seed   •   Tab / LB Ship at dock" % [LOADOUTS[loadout_index]["name"], seed_value, ceili(hull), roundi(gas[index(world_cell(ship.position))] * 100.0), carried, cargo_capacity(), delivered, message]
	$Interface/Map.queue_redraw()

func _draw() -> void:
	for y in range(SIZE.y):
		for x in range(SIZE.x):
			var cell := Vector2i(x, y)
			var i := index(cell)
			if explored[i] == 0:
				continue
			var rect := Rect2(Vector2(cell) * CELL, Vector2(CELL, CELL))
			var floor_palette := Color("#24404b")
			var color := [floor_palette, Color("#554b63"), Color("#675778"), Color("#293040")][terrain[i]] as Color
			var light := clampf(1.2 - ship.position.distance_to(center(cell)) / 225.0, 0.27, 1.0)
			color *= light if seen[i] else 0.27
			color.a = 1.0
			draw_rect(rect, color)
			if seen[i] and gas[i] > 0.02:
				draw_rect(rect, Color(0.81, 0.70, 0.23, gas[i] * 0.78))
	if seen[index(DOCK)]:
		draw_circle(center(DOCK), 22, Color("#2d6470"))
		draw_arc(center(DOCK), 22, 0, TAU, 32, Color("#83f5db"), 2, true)
	for vent in vents:
		if seen[index(vent)]:
			draw_circle(center(vent), 8, Color("#f6be68"))
	for animal in wildlife:
		if seen[index(animal)]:
			var point := center(animal)
			draw_circle(point, 9, Color("#eea0cd"))
			draw_circle(point + Vector2(5, -5), 3, Color("#fff2d8"))
			draw_arc(point, 13, 0.3, 2.8, 18, Color("#f8c4e2"), 2, true)
	var side := heading.orthogonal()
	var position_now := ship.position
	draw_colored_polygon(PackedVector2Array([position_now + heading * 16, position_now - heading * 10 + side * 9, position_now - heading * 6, position_now - heading * 10 - side * 9]), Color("#a9fff0"))
	if cutter_clock > 0.0:
		draw_line(position_now + heading * 16, position_now + heading * 53, Color("#ffcd77"), 2, true)

func _on_map_draw() -> void:
	var map: Control = $Interface/Map
	map.draw_rect(Rect2(-5, -5, SIZE.x * 3 + 10, SIZE.y * 3 + 10), Color("#121c2a"))
	for y in range(SIZE.y):
		for x in range(SIZE.x):
			var cell := Vector2i(x, y)
			var i := index(cell)
			if explored[i]:
				var color := Color("#3f6876") if terrain[i] == 0 else Color("#4b435a")
				map.draw_rect(Rect2(Vector2(cell) * 3, Vector2(3, 3)), color)
	map.draw_circle(Vector2(DOCK) * 3 + Vector2.ONE * 1.5, 3, Color("#71dabb"))
	map.draw_circle(ship.position / CELL * 3, 2.5, Color.WHITE)
