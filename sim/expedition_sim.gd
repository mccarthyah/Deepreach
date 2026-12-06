class_name ExpeditionSim
extends RefCounted
## Rendering-independent Phase 1 expedition simulation.
## Driven at a fixed 60 Hz tick either directly (step_tick) or from any render
## frame rate via advance_frame. Emits presentation-neutral event dictionaries.

signal event_emitted(event: Dictionary)

enum RunState {
	ACTIVE = 0,
	WON = 1,
	LOST = 2,
}

var seed_value: int = GameRules.DEFAULT_SEED
var layout: CavernLayout
var grid: CavernGrid
var gas: GasField
var visibility: VisibilityField
var wildlife: Array[WildlifeState] = []
var ships: Array[ShipLoadout] = []
var materials: Array[MaterialDef] = []

var loadout_index: int = 0
var ship_position: Vector2 = Vector2.ZERO
var ship_velocity: Vector2 = Vector2.ZERO
var heading: Vector2 = Vector2.RIGHT
var hull: float = 100.0
var exposure_rate: float = 0.0
var run_state: RunState = RunState.ACTIVE
var paused: bool = false

var tick_count: int = 0
var sim_time: float = 0.0
var end_event_count: int = 0
var final_delivered: int = 0
var initial_layout_digest: String = ""
var initial_terrain_digest: String = ""
var wildlife_drift_enabled: bool = true

var cutter_active: bool = false
var cutter_target: Vector2i = Vector2i(-1, -1)
var cutter_hit_position: Vector2 = Vector2.ZERO
var last_thrust: float = 0.0

var _accumulator: float = 0.0
var _sight_dirty: bool = true
var _last_warning_second: int = -100

func _init() -> void:
	ships = GameRules.load_ships()
	materials = GameRules.load_materials()

func start_new(seed: int, max_attempts: int = CavernGenerator.DEFAULT_MAX_ATTEMPTS) -> void:
	seed_value = seed
	load_layout(CavernGenerator.generate(seed, max_attempts))

func retry_same_seed() -> void:
	start_new(seed_value)

func start_fresh_seed() -> void:
	start_new(seed_value + 1)

func load_layout(new_layout: CavernLayout) -> void:
	layout = new_layout
	seed_value = new_layout.seed_value
	initial_layout_digest = new_layout.layout_digest()
	initial_terrain_digest = new_layout.grid.terrain_digest()
	# The simulation edits its own clone; layout.grid remains pristine.
	grid = new_layout.grid.clone()
	gas = GasField.new()
	gas.setup(grid.size, new_layout.vents)
	visibility = VisibilityField.new()
	visibility.setup(grid.size)
	wildlife.clear()
	for i in range(new_layout.wildlife_cells.size()):
		var cell := new_layout.wildlife_cells[i]
		var grazer := WildlifeState.new()
		var phase := fposmod(float(seed_value * 31 + i * 97), 628.0) / 100.0
		grazer.setup(i, cell, grid.center(cell), phase)
		wildlife.append(grazer)

	ship_position = grid.center(new_layout.dock)
	ship_velocity = Vector2.ZERO
	heading = Vector2.RIGHT
	hull = current_ship().hull_max
	exposure_rate = 0.0
	run_state = RunState.ACTIVE
	paused = false
	tick_count = 0
	sim_time = 0.0
	end_event_count = 0
	final_delivered = 0
	cutter_active = false
	cutter_target = Vector2i(-1, -1)
	last_thrust = 0.0
	_accumulator = 0.0
	_last_warning_second = -100
	_sight_dirty = true
	_refresh_visibility(true)

func current_ship() -> ShipLoadout:
	return ships[loadout_index]

func material_def(mat: int) -> MaterialDef:
	if mat >= 0 and mat < materials.size():
		return materials[mat]
	return null

func material_name(mat: int) -> String:
	var def := material_def(mat)
	return def.display_name if def != null else "Rock"

func cargo_capacity() -> int:
	return current_ship().hold_capacity

func count_status(status: WildlifeState.Status) -> int:
	var total := 0
	for grazer in wildlife:
		if grazer.status == status:
			total += 1
	return total

func carried_count() -> int:
	return count_status(WildlifeState.Status.ABOARD)

func delivered_count() -> int:
	return count_status(WildlifeState.Status.DELIVERED)

func field_count() -> int:
	return count_status(WildlifeState.Status.FIELD)

func aboard_ids() -> Array[int]:
	var ids: Array[int] = []
	for grazer in wildlife:
		if grazer.status == WildlifeState.Status.ABOARD:
			ids.append(grazer.id)
	return ids

func at_dock() -> bool:
	return ship_position.distance_to(grid.center(layout.dock)) <= GameRules.DOCK_RANGE

func current_gas() -> float:
	return gas.sample_world(grid, ship_position)

func set_paused(value: bool) -> void:
	if run_state != RunState.ACTIVE:
		return
	paused = value
	_accumulator = 0.0
	if paused:
		cutter_active = false

## Accumulates render-frame delta into exact 60 Hz simulation ticks.
func advance_frame(frame_delta: float, command: SimCommand) -> int:
	if paused or run_state != RunState.ACTIVE:
		command.clear_transients()
		return 0
	_accumulator += clampf(frame_delta, 0.0, 0.25)
	var steps := 0
	while _accumulator >= GameRules.SIM_DT - 1e-7:
		_accumulator = maxf(0.0, _accumulator - GameRules.SIM_DT)
		step_tick(command)
		command.clear_transients()
		steps += 1
		if paused or run_state != RunState.ACTIVE:
			_accumulator = 0.0
			break
	return steps

func step_tick(command: SimCommand) -> void:
	if paused or run_state != RunState.ACTIVE:
		return
	var ship := current_ship()
	var move := command.sanitized_move()
	last_thrust = move.length()
	if last_thrust > 0.05:
		heading = move.normalized()

	if last_thrust > 0.0001:
		var target_velocity := move * ship.max_speed
		var accel := ship.acceleration
		if ship_velocity.dot(move) < 0.0:
			accel *= 1.5 # Active counter-thrust brakes harder than passive coast.
		ship_velocity = ship_velocity.move_toward(target_velocity, accel * GameRules.SIM_DT)
	else:
		ship_velocity = ship_velocity.move_toward(Vector2.ZERO, ship.coast_drag * GameRules.SIM_DT)
	if ship_velocity.length_squared() > ship.max_speed * ship.max_speed:
		ship_velocity = ship_velocity.normalized() * ship.max_speed

	var previous_cell := grid.world_to_cell(ship_position)
	var motion := grid.move_circle(ship_position, ship_velocity, GameRules.SIM_DT, GameRules.SHIP_RADIUS)
	ship_position = motion["position"]
	ship_velocity = motion["velocity"]
	if grid.world_to_cell(ship_position) != previous_cell:
		_sight_dirty = true

	cutter_active = false
	cutter_target = Vector2i(-1, -1)
	if command.cut_held:
		_apply_cutter(ship, GameRules.SIM_DT)

	if command.loadout_pressed:
		cycle_loadout()
	if command.interact_pressed:
		interact()
	if run_state != RunState.ACTIVE:
		return

	for grazer in wildlife:
		grazer.update_position(grid, sim_time, wildlife_drift_enabled)
	_refresh_visibility(false)

	tick_count += 1
	sim_time += GameRules.SIM_DT
	if tick_count % GameRules.GAS_TICKS_PER_STEP == 0:
		gas.step(grid)
		_apply_exposure(ship)

func _apply_cutter(ship: ShipLoadout, dt: float) -> void:
	cutter_active = true
	var target := grid.raycast_solid(
		ship_position,
		heading,
		GameRules.SHIP_RADIUS + 1.0,
		GameRules.SHIP_RADIUS + GameRules.CUTTER_RANGE
	)
	cutter_target = target
	if target.x < 0:
		return
	cutter_hit_position = _beam_impact(grid.cell_rect(target))
	var mat_before := grid.material_at(target)
	if not grid.is_cuttable(target):
		if tick_count % 45 == 0:
			_emit(&"cutter_blocked", "Sealed bedrock resists the cutter", {"cell": target})
		return
	if grid.apply_cutter(target, ship.cutter_power, dt):
		_sight_dirty = true
		# Visibility, minimap memory and collision all reflect the opening
		# before the next gas tick runs.
		_refresh_visibility(true)
		_emit(
			&"wall_cut",
			"%s cleared" % material_name(mat_before),
			{"cell": target, "material": mat_before}
		)

func _beam_impact(rect: Rect2) -> Vector2:
	var from := ship_position
	var to := from + heading * (GameRules.CUTTER_RANGE + GameRules.SHIP_RADIUS + 8.0)
	var corners: Array[Vector2] = [
		rect.position,
		Vector2(rect.end.x, rect.position.y),
		rect.end,
		Vector2(rect.position.x, rect.end.y),
	]
	var best := grid.center(cutter_target)
	var best_dist := INF
	for i in range(4):
		var hit: Variant = Geometry2D.segment_intersects_segment(from, to, corners[i], corners[(i + 1) % 4])
		if hit is Vector2:
			var dist := from.distance_squared_to(hit)
			if dist < best_dist:
				best_dist = dist
				best = hit
	return best

func _apply_exposure(ship: ShipLoadout) -> void:
	var concentration := current_gas()
	var excess := maxf(0.0, concentration - ship.gas_threshold)
	exposure_rate = excess * GameRules.EXPOSURE_DAMAGE_PER_SECOND
	if exposure_rate <= 0.0:
		return
	hull = maxf(0.0, hull - exposure_rate * GameRules.GAS_DT)
	var second := int(floor(sim_time))
	if second % 4 == 0 and second != _last_warning_second and hull > 0.0:
		_last_warning_second = second
		_emit(
			&"gas_warning",
			"Gas above filter · hull -%d/s" % ceili(exposure_rate),
			{"concentration": concentration}
		)
	if hull <= 0.0:
		_finish_run(RunState.LOST)

func cycle_loadout() -> bool:
	if not at_dock() or carried_count() > 0:
		_emit(&"loadout_denied", "Dock with an empty hold to change ships")
		return false
	loadout_index = (loadout_index + 1) % ships.size()
	_emit(
		&"loadout_changed",
		"%s ready · %d berths · %d%% gas filter" % [
			current_ship().display_name,
			cargo_capacity(),
			roundi(current_ship().gas_threshold * 100.0),
		],
		{"loadout_index": loadout_index}
	)
	return true

## Resolves the dock first when ranges overlap, then the nearest field grazer.
func interact() -> bool:
	if at_dock():
		var aboard := carried_count()
		if aboard > 0:
			var before := hull
			hull = minf(current_ship().hull_max, hull + GameRules.DOCK_REPAIR_PER_GRAZER * float(aboard))
			for grazer in wildlife:
				if grazer.status == WildlifeState.Status.ABOARD:
					grazer.status = WildlifeState.Status.DELIVERED
			var total := delivered_count()
			var repaired := hull - before
			var message := "%d glowfin%s transferred · %d/%d safe" % [
				aboard, "" if aboard == 1 else "s", total, GameRules.WILDLIFE_COUNT
			]
			if repaired > 0.05:
				message += " · hull +%d" % roundi(repaired)
			_emit(
				&"deliver",
				message,
				{"count": aboard, "delivered": total, "repaired": repaired}
			)
			if total >= GameRules.WILDLIFE_COUNT:
				_finish_run(RunState.WON)
			return true
		_emit(&"dock_ready", "Relay Dock online · Tab / LB cycles ship")
		return false

	var best: WildlifeState = null
	var best_dist := GameRules.RESCUE_RANGE
	for grazer in wildlife:
		if grazer.status != WildlifeState.Status.FIELD:
			continue
		var dist := ship_position.distance_to(grazer.position)
		if dist <= best_dist + 0.0001:
			if best == null or dist < best_dist - 0.0001 or grazer.id < best.id:
				best = grazer
				best_dist = dist
	if best == null:
		_emit(&"no_target", "No glowfin or dock in rescue range")
		return false
	if carried_count() >= cargo_capacity():
		_emit(
			&"hold_full",
			"Hold full (%d/%d) · return to Relay Dock" % [carried_count(), cargo_capacity()],
			{"wildlife_id": best.id}
		)
		return false
	best.status = WildlifeState.Status.ABOARD
	var carried := carried_count()
	var now_full := carried >= cargo_capacity()
	var text := "Glowfin #%d aboard · berth %d/%d" % [best.id + 1, carried, cargo_capacity()]
	if now_full:
		text += " · hold full, return to dock"
	_emit(
		&"pickup",
		text,
		{"wildlife_id": best.id, "carried": carried, "now_full": now_full}
	)
	return true

func nearest_field_grazer(max_distance: float = INF) -> WildlifeState:
	var best: WildlifeState = null
	var best_dist := max_distance
	for grazer in wildlife:
		if grazer.status != WildlifeState.Status.FIELD:
			continue
		var dist := ship_position.distance_to(grazer.position)
		if dist <= best_dist:
			best = grazer
			best_dist = dist
	return best

## Describes the action E / A would take right now, using the same priority.
func context_prompt() -> Dictionary:
	if run_state != RunState.ACTIVE or paused:
		return {"kind": &"none", "text": ""}
	if at_dock():
		var aboard := carried_count()
		if aboard > 0:
			return {
				"kind": &"dock_unload",
				"text": "[E / A] Transfer %d glowfin%s · +%d hull" % [
					aboard, "" if aboard == 1 else "s", roundi(GameRules.DOCK_REPAIR_PER_GRAZER * aboard)
				],
			}
		return {
			"kind": &"dock",
			"text": "RELAY DOCK · [Tab / LB] Switch ship (now: %s)" % current_ship().display_name,
		}
	var grazer := nearest_field_grazer(GameRules.RESCUE_RANGE)
	if grazer != null:
		if carried_count() >= cargo_capacity():
			return {"kind": &"hold_full", "text": "HOLD FULL (%d/%d) · Return to Relay Dock" % [carried_count(), cargo_capacity()]}
		return {"kind": &"rescue", "text": "[E / A] Bring glowfin #%d aboard" % (grazer.id + 1)}
	if carried_count() >= cargo_capacity():
		return {"kind": &"return", "text": "Hold full · follow dock beacon to unload"}
	return {"kind": &"none", "text": ""}

func _refresh_visibility(force: bool) -> void:
	var origin := grid.world_to_cell(ship_position)
	if visibility.update(grid, origin, GameRules.SIGHT_RADIUS, force or _sight_dirty):
		_sight_dirty = false

func _finish_run(outcome: RunState) -> void:
	if run_state != RunState.ACTIVE:
		return
	run_state = outcome
	final_delivered = delivered_count()
	end_event_count += 1
	cutter_active = false
	exposure_rate = 0.0
	ship_velocity = Vector2.ZERO
	var payload := {
		"delivered": final_delivered,
		"seed": seed_value,
		"time": sim_time,
		"hull": hull,
	}
	if outcome == RunState.WON:
		_emit(&"victory", "All glowfins safe · expedition complete", payload)
	else:
		_emit(
			&"defeat",
			"Hull depleted · %d/%d glowfins reached safety" % [final_delivered, GameRules.WILDLIFE_COUNT],
			payload
		)

func _emit(type: StringName, message: String, extra: Dictionary = {}) -> void:
	var event := {"type": type, "message": message, "tick": tick_count}
	event.merge(extra)
	event_emitted.emit(event)

## Returns an empty string when all simulation invariants hold.
func validate_invariants() -> String:
	var seen_ids := {}
	for i in range(wildlife.size()):
		var grazer := wildlife[i]
		if grazer.id != i or seen_ids.has(grazer.id):
			return "Wildlife IDs are not stable and unique"
		seen_ids[grazer.id] = true
	var aboard := carried_count()
	var delivered := delivered_count()
	var field := field_count()
	if aboard + delivered + field != wildlife.size():
		return "Wildlife states are not mutually exclusive"
	if aboard > cargo_capacity():
		return "Aboard count exceeds hold capacity"
	if delivered > GameRules.WILDLIFE_COUNT:
		return "Delivered count exceeds target"
	if run_state == RunState.WON and delivered != GameRules.WILDLIFE_COUNT:
		return "Won run without all wildlife delivered"
	if run_state == RunState.LOST and hull > 0.0:
		return "Lost run with hull remaining"
	if hull < 0.0 or hull > current_ship().hull_max + 0.0001:
		return "Hull out of bounds"
	if grid.circle_overlaps_solid(ship_position, GameRules.SHIP_RADIUS - 0.01):
		return "Ship penetrates solid terrain"
	return ""
