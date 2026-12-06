class_name ExpeditionSim
extends RefCounted
## Rendering-independent Deepreach expedition simulation.
## Driven at a fixed 60 Hz tick either directly (step_tick) or from any render
## frame rate via advance_frame. Emits presentation-neutral event dictionaries.

signal event_emitted(event: Dictionary)

enum RunState {
	ACTIVE = 0,
	WON = 1,
	LOST = 2,
	SECTOR_CLEARED = 3,
}

var config: RunConfig
var seed_value: int = GameRules.DEFAULT_SEED
var layout: CavernLayout
var biome: BiomeDef
var grid: CavernGrid
var gas: GasField
var visibility: VisibilityField
var wildlife: Array[WildlifeState] = []
var ships: Array[ShipLoadout] = []
var materials: Array[MaterialDef] = []

var loadout_index: int = 0
var equipment: EquipmentDef
var upgrade_levels: Dictionary = {}
var boon_levels: Dictionary = {}
var stats: ShipStats

var ship_position: Vector2 = Vector2.ZERO
var ship_velocity: Vector2 = Vector2.ZERO
var heading: Vector2 = Vector2.RIGHT
var hull: float = 100.0
var exposure_rate: float = 0.0
var hazard_damage_rate: float = 0.0
var run_state: RunState = RunState.ACTIVE
var paused: bool = false
var required_deliveries: int = GameRules.WILDLIFE_COUNT

var tick_count: int = 0
var sim_time: float = 0.0
var end_event_count: int = 0
var final_delivered: int = 0
var initial_layout_digest: String = ""
var initial_terrain_digest: String = ""
var wildlife_drift_enabled: bool = true
var outcome_committed: bool = false
var committed_summary: Dictionary = {}

# Hazards & sonar state.
var on_frost_slick: bool = false
var on_cinder_fissure: bool = false
var pods: Array[Dictionary] = []
var pods_disarmed: int = 0
var surge_telegraph: bool = false
var surge_erupting: bool = false
var surge_in_cover: bool = false
var sonar_cooldown_left: float = 0.0
var sonar_active_left: float = 0.0
var sonar_wave_age: float = 99.0

# Endless boon draft state.
var boon_choices: Array[Dictionary] = []

var cutter_active: bool = false
var cutter_target: Vector2i = Vector2i(-1, -1)
var cutter_pod_index: int = -1
var cutter_hit_position: Vector2 = Vector2.ZERO
var last_thrust: float = 0.0

var _frost_set: Dictionary = {}
var _cinder_set: Dictionary = {}
var _accumulator: float = 0.0
var _sight_dirty: bool = true
var _last_warning_second: int = -100
var _surge_cycle_warned: int = -1

func _init() -> void:
	ships = GameRules.load_ships()
	materials = GameRules.load_materials()
	equipment = GameRules.equipment_by_id(&"standard")

# --- Run setup --------------------------------------------------------------

func configure_run(run_config: RunConfig) -> void:
	config = run_config
	var base := GameRules.ship_by_id(run_config.ship_id)
	loadout_index = maxi(0, ships.find(base))
	var eq_id: StringName = run_config.equipment_id if run_config.mode != &"endless" else &"standard"
	equipment = GameRules.equipment_by_id(eq_id)
	upgrade_levels = run_config.upgrade_levels.duplicate() if run_config.mode != &"endless" else {}
	boon_levels = run_config.boon_levels.duplicate()
	load_layout(CavernGenerator.generate_request(run_config.to_cavern_request()))
	gas.vent_rate = GameRules.VENT_INJECTION * layout.vent_rate_mult * maxf(0.0, run_config.vent_rate_mult)
	if run_config.starting_hull >= 0.0:
		hull = clampf(run_config.starting_hull, 1.0, stats.hull_max)

func start_new(seed: int, max_attempts: int = CavernGenerator.DEFAULT_MAX_ATTEMPTS) -> void:
	config = null
	seed_value = seed
	equipment = GameRules.equipment_by_id(&"standard")
	upgrade_levels = {}
	boon_levels = {}
	load_layout(CavernGenerator.generate(seed, max_attempts))

func retry_same_seed() -> void:
	if config != null:
		var retry_cfg := config.clone()
		retry_cfg.starting_hull = -1.0
		if retry_cfg.mode == &"endless":
			retry_cfg = CampaignCatalog.build_endless_config(retry_cfg.endless_run_seed, 1, retry_cfg.ship_id)
			retry_cfg.run_serial = config.run_serial
		configure_run(retry_cfg)
		return
	start_new(seed_value)

func start_fresh_seed() -> void:
	if config != null and config.mode == &"endless":
		var fresh := CampaignCatalog.build_endless_config(config.endless_run_seed + 1, 1, config.ship_id)
		fresh.run_serial = config.run_serial + 1
		configure_run(fresh)
		return
	config = null
	start_new(seed_value + 1)

func load_layout(new_layout: CavernLayout) -> void:
	layout = new_layout
	biome = GameRules.biome_by_id(new_layout.biome_id)
	seed_value = new_layout.seed_value
	initial_layout_digest = new_layout.layout_digest()
	initial_terrain_digest = new_layout.grid.terrain_digest()
	grid = new_layout.grid.clone()
	_rebuild_stats()

	gas = GasField.new()
	gas.setup(grid.size, new_layout.vents)
	gas.decay = new_layout.gas_decay
	gas.vent_rate = GameRules.VENT_INJECTION * new_layout.vent_rate_mult

	visibility = VisibilityField.new()
	visibility.setup(grid.size)
	wildlife.clear()
	for i in range(new_layout.wildlife_cells.size()):
		var cell := new_layout.wildlife_cells[i]
		var grazer := WildlifeState.new()
		var phase := fposmod(float(seed_value * 31 + i * 97), 628.0) / 100.0
		var arch := new_layout.wildlife_archetypes[i] if i < new_layout.wildlife_archetypes.size() else 0
		grazer.setup(i, cell, grid.center(cell), phase, arch)
		wildlife.append(grazer)
	required_deliveries = wildlife.size()

	_frost_set.clear()
	for cell in new_layout.frost_slicks:
		_frost_set[cell] = true
	_cinder_set.clear()
	for cell in new_layout.cinder_fissures:
		_cinder_set[cell] = true
	pods.clear()
	for cell in new_layout.spore_pods:
		pods.append({"cell": cell, "intact": true, "progress": 0.0})
	pods_disarmed = 0

	ship_position = grid.center(new_layout.dock)
	ship_velocity = Vector2.ZERO
	heading = Vector2.RIGHT
	hull = stats.hull_max
	exposure_rate = 0.0
	hazard_damage_rate = 0.0
	run_state = RunState.ACTIVE
	paused = false
	tick_count = 0
	sim_time = 0.0
	end_event_count = 0
	final_delivered = 0
	on_frost_slick = false
	on_cinder_fissure = false
	surge_telegraph = false
	surge_erupting = false
	surge_in_cover = false
	sonar_cooldown_left = 0.0
	sonar_active_left = 0.0
	sonar_wave_age = 99.0
	boon_choices.clear()
	outcome_committed = false
	committed_summary = {}
	cutter_active = false
	cutter_target = Vector2i(-1, -1)
	cutter_pod_index = -1
	last_thrust = 0.0
	_accumulator = 0.0
	_last_warning_second = -100
	_surge_cycle_warned = -1
	_sight_dirty = true
	_refresh_visibility(true)

func _rebuild_stats() -> void:
	stats = ShipStats.compute(current_ship(), equipment, upgrade_levels, boon_levels)

## Selects a chassis before or during an empty-hold dock stop and recomputes stats.
func set_loadout_index(index: int) -> void:
	loadout_index = clampi(index, 0, ships.size() - 1)
	_rebuild_stats()
	if stats != null:
		hull = minf(hull, stats.hull_max)

# --- Queries ----------------------------------------------------------------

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
	return stats.hold_capacity

func count_status(status: WildlifeState.Status) -> int:
	var total := 0
	for grazer in wildlife:
		if grazer.status == status:
			total += 1
	return total

## Number of individual animals aboard (drives dock repair per animal).
func carried_count() -> int:
	return count_status(WildlifeState.Status.ABOARD)

## Berth slots occupied aboard (lantern grazers occupy 2).
func carried_units() -> int:
	var total := 0
	for grazer in wildlife:
		if grazer.status == WildlifeState.Status.ABOARD:
			total += grazer.berth_cost()
	return total

func free_berths() -> int:
	return maxi(0, cargo_capacity() - carried_units())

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

func can_board(grazer: WildlifeState) -> bool:
	return grazer != null and grazer.status == WildlifeState.Status.FIELD and grazer.berth_cost() <= free_berths()

func at_dock() -> bool:
	return ship_position.distance_to(grid.center(layout.dock)) <= GameRules.DOCK_RANGE

func current_gas() -> float:
	return gas.sample_world(grid, ship_position)

func is_endless() -> bool:
	return config != null and config.mode == &"endless"

func hull_fraction() -> float:
	return clampf(hull / maxf(1.0, stats.hull_max), 0.0, 1.0)

func surge_progress() -> float:
	if not layout.thermal_surges:
		return 0.0
	var period := maxi(1, biome.surge_period_ticks)
	return float(tick_count % period) / float(period)

func set_paused(value: bool) -> void:
	if run_state == RunState.WON or run_state == RunState.LOST or run_state == RunState.SECTOR_CLEARED:
		return
	paused = value
	_accumulator = 0.0
	if paused:
		cutter_active = false

# --- Clock & tick -----------------------------------------------------------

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

	sonar_cooldown_left = maxf(0.0, sonar_cooldown_left - GameRules.SIM_DT)
	sonar_active_left = maxf(0.0, sonar_active_left - GameRules.SIM_DT)
	sonar_wave_age += GameRules.SIM_DT
	if command.sonar_pressed:
		trigger_sonar()
	_update_surge_phase()

	var move := command.sanitized_move()
	last_thrust = move.length()
	if last_thrust > 0.05:
		heading = move.normalized()

	on_frost_slick = _frost_set.has(grid.world_to_cell(ship_position))
	var accel_scale := GameRules.FROST_ACCEL_MULT if on_frost_slick else 1.0
	var drag := stats.coast_drag * (GameRules.FROST_DRAG_MULT if on_frost_slick else 1.0)
	if last_thrust > 0.0001:
		var target_velocity := move * stats.max_speed
		var accel := stats.acceleration * accel_scale
		if ship_velocity.dot(move) < 0.0:
			accel *= 1.5
		ship_velocity = ship_velocity.move_toward(target_velocity, accel * GameRules.SIM_DT)
	else:
		ship_velocity = ship_velocity.move_toward(Vector2.ZERO, drag * GameRules.SIM_DT)
	if ship_velocity.length_squared() > stats.max_speed * stats.max_speed:
		ship_velocity = ship_velocity.normalized() * stats.max_speed

	var previous_cell := grid.world_to_cell(ship_position)
	var motion := grid.move_circle(ship_position, ship_velocity, GameRules.SIM_DT, GameRules.SHIP_RADIUS)
	ship_position = motion["position"]
	ship_velocity = motion["velocity"]
	if grid.world_to_cell(ship_position) != previous_cell:
		_sight_dirty = true

	cutter_active = false
	cutter_target = Vector2i(-1, -1)
	cutter_pod_index = -1
	if command.cut_held:
		_apply_cutter(GameRules.SIM_DT)

	if command.loadout_pressed:
		cycle_loadout()
	if command.interact_pressed:
		interact()
	if run_state != RunState.ACTIVE:
		return

	_check_pod_contact()
	_check_contact_hazards(GameRules.SIM_DT)
	if run_state != RunState.ACTIVE:
		return

	for grazer in wildlife:
		grazer.tick(
			grid, sim_time, GameRules.SIM_DT, wildlife_drift_enabled,
			ship_position, ship_velocity.length(), cutter_active
		)
	_refresh_visibility(false)

	tick_count += 1
	sim_time += GameRules.SIM_DT
	if tick_count % GameRules.GAS_TICKS_PER_STEP == 0:
		var vent_mult := GameRules.SURGE_INJECT_MULT if surge_erupting else 1.0
		gas.step(grid, vent_mult)
		_apply_exposure()

# --- Sonar ------------------------------------------------------------------

func trigger_sonar() -> bool:
	if run_state != RunState.ACTIVE or paused or sonar_cooldown_left > 0.0:
		return false
	sonar_cooldown_left = GameRules.SONAR_COOLDOWN * stats.sonar_cooldown_mult
	sonar_active_left = GameRules.SONAR_DURATION
	sonar_wave_age = 0.0
	_emit(&"sonar", "Sonar pulse · bearings marked", {})
	return true

## Bearing-only intel while sonar is active; never mutates fog/minimap memory.
func sonar_pings() -> Array[Dictionary]:
	var pings: Array[Dictionary] = []
	if sonar_active_left <= 0.0:
		return pings
	var max_dist := GameRules.SONAR_RANGE_CELLS * grid.cell_size
	for grazer in wildlife:
		if grazer.status != WildlifeState.Status.FIELD:
			continue
		var offset: Vector2 = grazer.position - ship_position
		if offset.length() <= max_dist:
			pings.append({
				"kind": &"wildlife",
				"dir": offset.normalized() if offset.length() > 0.01 else Vector2.RIGHT,
				"distance": offset.length(),
				"archetype": grazer.archetype,
				"seen": visibility.is_seen(grid, grid.world_to_cell(grazer.position)),
			})
	var dock_offset := grid.center(layout.dock) - ship_position
	if dock_offset.length() > GameRules.DOCK_RANGE:
		pings.append({
			"kind": &"dock",
			"dir": dock_offset.normalized(),
			"distance": dock_offset.length(),
			"archetype": -1,
			"seen": true,
		})
	return pings

# --- Hazards ----------------------------------------------------------------

func _update_surge_phase() -> void:
	surge_telegraph = false
	surge_erupting = false
	if not layout.thermal_surges:
		return
	var period := maxi(1, biome.surge_period_ticks)
	var erupt_start := period - GameRules.SURGE_ERUPT_TICKS
	var warn_start := erupt_start - GameRules.SURGE_TELEGRAPH_TICKS
	var phase := tick_count % period
	var cycle := tick_count / period
	surge_telegraph = phase >= warn_start and phase < erupt_start
	surge_erupting = phase >= erupt_start
	if surge_telegraph and cycle != _surge_cycle_warned:
		_surge_cycle_warned = cycle
		_emit(&"surge_warning", "Thermal surge imminent · take cover behind rock", {"cycle": cycle})

func _check_contact_hazards(dt: float) -> void:
	hazard_damage_rate = 0.0
	surge_in_cover = false
	var ship_cell := grid.world_to_cell(ship_position)
	on_cinder_fissure = _cinder_set.has(ship_cell)
	if on_cinder_fissure:
		hazard_damage_rate += GameRules.CINDER_DPS
	if surge_erupting:
		for vent in layout.vents:
			if ship_position.distance_to(grid.center(vent)) > GameRules.SURGE_RADIUS:
				continue
			if grid.line_of_sight(ship_cell, vent):
				hazard_damage_rate += GameRules.SURGE_DPS
				surge_in_cover = false
				break
			surge_in_cover = true
	if hazard_damage_rate > 0.0:
		hull = maxf(0.0, hull - hazard_damage_rate * dt)
		if hull <= 0.0:
			_finish_run(RunState.LOST)

func _check_pod_contact() -> void:
	for i in range(pods.size()):
		var pod := pods[i]
		if not bool(pod["intact"]):
			continue
		var pod_pos := grid.center(pod["cell"] as Vector2i)
		if ship_position.distance_to(pod_pos) <= GameRules.POD_TRIGGER_RADIUS:
			pod["intact"] = false
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					var cell: Vector2i = (pod["cell"] as Vector2i) + Vector2i(dx, dy)
					if grid.inside(cell) and not grid.is_solid_cell(cell):
						var amount := GameRules.POD_BLOOM if dx == 0 and dy == 0 else GameRules.POD_BLOOM * 0.55
						var idx := grid.index(cell)
						gas.concentration[idx] = minf(1.0, gas.concentration[idx] + amount)
			_emit(&"pod_ruptured", "Spore pod ruptured · gas bloom!", {"cell": pod["cell"], "position": pod_pos})
			return

func _cutter_pod_candidate(max_beam_dist: float) -> int:
	var best := -1
	var best_along := max_beam_dist
	for i in range(pods.size()):
		var pod := pods[i]
		if not bool(pod["intact"]):
			continue
		var offset := grid.center(pod["cell"] as Vector2i) - ship_position
		var along := offset.dot(heading)
		if along < GameRules.SHIP_RADIUS or along > best_along:
			continue
		var perp := absf(offset.cross(heading))
		if perp <= 18.0 and grid.line_of_sight(grid.world_to_cell(ship_position), pod["cell"] as Vector2i):
			best = i
			best_along = along
	return best

func _apply_cutter(dt: float) -> void:
	cutter_active = true
	var wall_target := grid.raycast_solid(
		ship_position, heading,
		GameRules.SHIP_RADIUS + 1.0,
		GameRules.SHIP_RADIUS + GameRules.CUTTER_RANGE
	)
	var wall_dist := INF
	if wall_target.x >= 0:
		wall_dist = ship_position.distance_to(_beam_impact(grid.cell_rect(wall_target)))
	var pod_idx := _cutter_pod_candidate(minf(GameRules.SHIP_RADIUS + GameRules.CUTTER_RANGE, wall_dist))
	if pod_idx >= 0:
		cutter_pod_index = pod_idx
		var pod := pods[pod_idx]
		cutter_hit_position = grid.center(pod["cell"] as Vector2i)
		pod["progress"] = float(pod["progress"]) + dt
		if float(pod["progress"]) >= GameRules.POD_DISARM_TIME - 1e-6:
			pod["intact"] = false
			pods_disarmed += 1
			_emit(
				&"pod_disarmed",
				"Spore pod neutralized · +%d salvage" % GameRules.POD_BONUS_SALVAGE,
				{"cell": pod["cell"], "position": cutter_hit_position}
			)
		return

	cutter_target = wall_target
	if wall_target.x < 0:
		return
	cutter_hit_position = _beam_impact(grid.cell_rect(wall_target))
	var mat_before := grid.material_at(wall_target)
	if not grid.is_cuttable(wall_target):
		if tick_count % 45 == 0:
			_emit(&"cutter_blocked", "Sealed bedrock resists the cutter", {"cell": wall_target})
		return
	if grid.apply_cutter(wall_target, stats.cutter_power, dt):
		_sight_dirty = true
		_refresh_visibility(true)
		_emit(
			&"wall_cut",
			"%s cleared" % material_name(mat_before),
			{"cell": wall_target, "material": mat_before}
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

func _apply_exposure() -> void:
	var concentration := current_gas()
	var excess := maxf(0.0, concentration - stats.gas_threshold)
	exposure_rate = excess * GameRules.EXPOSURE_DAMAGE_PER_SECOND
	if exposure_rate > 0.0:
		hull = maxf(0.0, hull - exposure_rate * GameRules.GAS_DT)
		var second := int(floor(sim_time))
		if second % 4 == 0 and second != _last_warning_second and hull > 0.0:
			_last_warning_second = second
			_emit(
				&"gas_warning",
				"Gas above filter · hull -%d/s" % ceili(exposure_rate),
				{"concentration": concentration}
			)
	elif stats.safe_regen > 0.0 and hazard_damage_rate <= 0.0 and hull > 0.0:
		hull = minf(stats.hull_max, hull + stats.safe_regen * GameRules.GAS_DT)
	if hull <= 0.0:
		_finish_run(RunState.LOST)

# --- Interaction & loadouts -------------------------------------------------

func cycle_loadout() -> bool:
	if is_endless():
		_emit(&"loadout_denied", "Ship is locked for this Endless run")
		return false
	if not at_dock() or carried_count() > 0:
		_emit(&"loadout_denied", "Dock with an empty hold to change ships")
		return false
	var allowed: Array[StringName] = []
	if config != null and not (config.allowed_ships as Array).is_empty():
		for id: StringName in config.allowed_ships:
			allowed.append(id)
	if allowed.size() >= 2:
		var current_id := current_ship().id
		var pos := maxi(0, allowed.find(current_id))
		var next_id := allowed[(pos + 1) % allowed.size()]
		loadout_index = maxi(0, ships.find(GameRules.ship_by_id(next_id)))
	else:
		loadout_index = (loadout_index + 1) % ships.size()
	_rebuild_stats()
	hull = minf(hull, stats.hull_max)
	_emit(
		&"loadout_changed",
		"%s ready · %d berths · %d%% gas filter" % [
			current_ship().display_name, cargo_capacity(), roundi(stats.gas_threshold * 100.0)
		],
		{"loadout_index": loadout_index}
	)
	return true

## Resolves the dock first when ranges overlap, then the nearest field animal.
func interact() -> bool:
	if at_dock():
		var aboard := carried_count()
		if aboard > 0:
			var before := hull
			hull = minf(stats.hull_max, hull + stats.dock_repair_per_grazer * float(aboard))
			for grazer in wildlife:
				if grazer.status == WildlifeState.Status.ABOARD:
					grazer.status = WildlifeState.Status.DELIVERED
			var total := delivered_count()
			var repaired := hull - before
			var message := "%d animal%s transferred · %d/%d safe" % [
				aboard, "" if aboard == 1 else "s", total, required_deliveries
			]
			if repaired > 0.05:
				message += " · hull +%d" % roundi(repaired)
			_emit(
				&"deliver",
				message,
				{"count": aboard, "delivered": total, "repaired": repaired}
			)
			if total >= required_deliveries:
				_complete_objective()
			return true
		var dock_msg := "Relay Dock online"
		if not is_endless():
			dock_msg += " · Tab / LB cycles ship"
		_emit(&"dock_ready", dock_msg)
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
		_emit(&"no_target", "No wildlife or dock in rescue range")
		return false
	if not can_board(best):
		var need := best.berth_cost()
		var text := "Hold full (%d/%d) · return to Relay Dock" % [carried_units(), cargo_capacity()]
		if free_berths() > 0 and need > free_berths():
			text = "%s needs %d free berths · unload first" % [best.display_name(), need]
		_emit(&"hold_full", text, {"wildlife_id": best.id})
		return false
	best.status = WildlifeState.Status.ABOARD
	var units := carried_units()
	var now_full := free_berths() < 1
	var text := "%s #%d aboard · berths %d/%d" % [best.display_name(), best.id + 1, units, cargo_capacity()]
	if now_full:
		text += " · hold full, return to dock"
	elif free_berths() == 1:
		text += " · 1 berth free"
	_emit(
		&"pickup",
		text,
		{"wildlife_id": best.id, "carried": carried_count(), "units": units, "now_full": now_full}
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

func context_prompt() -> Dictionary:
	if run_state != RunState.ACTIVE or paused:
		return {"kind": &"none", "text": ""}
	if at_dock():
		var aboard := carried_count()
		if aboard > 0:
			return {
				"kind": &"dock_unload",
				"text": "[E / A] Transfer %d animal%s · +%d hull" % [
					aboard, "" if aboard == 1 else "s",
					roundi(minf(stats.dock_repair_per_grazer * aboard, stats.hull_max - hull)),
				],
			}
		if is_endless():
			return {"kind": &"dock", "text": "RELAY DOCK · Secure %d more to open descent" % (required_deliveries - delivered_count())}
		return {
			"kind": &"dock",
			"text": "RELAY DOCK · [Tab / LB] Switch ship (now: %s)" % current_ship().display_name,
		}
	var grazer := nearest_field_grazer(GameRules.RESCUE_RANGE)
	if grazer != null:
		if not can_board(grazer):
			if free_berths() > 0 and grazer.berth_cost() > free_berths():
				return {"kind": &"hold_full", "text": "%s needs %d free berths · unload first" % [grazer.display_name(), grazer.berth_cost()]}
			return {"kind": &"hold_full", "text": "HOLD FULL (%d/%d) · Return to Relay Dock" % [carried_units(), cargo_capacity()]}
		var approach := ""
		if grazer.definition().skittish and ship_velocity.length() > GameRules.DARTLING_SAFE_SPEED:
			approach = " · SLOW DOWN"
		return {"kind": &"rescue", "text": "[E / A] Bring %s #%d aboard%s" % [grazer.display_name(), grazer.id + 1, approach]}
	if free_berths() < 1:
		return {"kind": &"return", "text": "Hold full · follow dock beacon to unload"}
	return {"kind": &"none", "text": ""}

# --- Completion & Endless transitions ---------------------------------------

func _complete_objective() -> void:
	if not is_endless():
		_finish_run(RunState.WON)
		return
	var delivered_now := delivered_count()
	config.endless_cleared_depths += 1
	config.endless_total_delivered += delivered_now
	config.endless_accrued_salvage += (
		18 * config.depth * delivered_now
		+ config.salvage_reward
		+ pods_disarmed * GameRules.POD_BONUS_SALVAGE
	)
	config.endless_manifest.append_array(config.delivered_manifest(wildlife))
	boon_choices = UpgradeCatalog.roll_boons(config.endless_run_seed, config.depth, config.boon_levels)
	run_state = RunState.SECTOR_CLEARED
	final_delivered = delivered_now
	cutter_active = false
	exposure_rate = 0.0
	hazard_damage_rate = 0.0
	ship_velocity = Vector2.ZERO
	_emit(&"sector_cleared", "Depth %d secured · draft a boon or extract" % config.depth, {
		"depth": config.depth,
		"cleared_depths": config.endless_cleared_depths,
		"accrued_salvage": config.endless_accrued_salvage,
		"choices": boon_choices.duplicate(true),
	})

func choose_boon_and_descend(choice_index: int) -> bool:
	if run_state != RunState.SECTOR_CLEARED or not is_endless():
		return false
	if choice_index < 0 or choice_index >= boon_choices.size():
		return false
	var chosen: Dictionary = boon_choices[choice_index]
	var boon_id: StringName = chosen["id"]
	var next_boons := UpgradeCatalog.add_boon(config.boon_levels, boon_id)
	var next_cfg := CampaignCatalog.build_endless_config(
		config.endless_run_seed, config.depth + 1, config.ship_id, next_boons, config
	)
	var next_stats := ShipStats.compute(
		GameRules.ship_by_id(config.ship_id), GameRules.equipment_by_id(&"standard"), {}, next_boons
	)
	var carried_hull := hull + (20.0 if boon_id == &"plating" else 0.0)
	next_cfg.starting_hull = minf(next_stats.hull_max, carried_hull + next_stats.hull_max * 0.20)
	var chosen_name := String(chosen["name"])
	configure_run(next_cfg)
	_emit(&"depth_started", "Descended to depth %d · %s installed" % [config.depth, chosen_name], {
		"depth": config.depth, "boon": boon_id,
	})
	return true

func extract_endless() -> bool:
	if run_state != RunState.SECTOR_CLEARED or not is_endless():
		return false
	_finish_run(RunState.WON)
	return true

func _refresh_visibility(force: bool) -> void:
	var origin := grid.world_to_cell(ship_position)
	if visibility.update(grid, origin, GameRules.SIGHT_RADIUS, force or _sight_dirty):
		_sight_dirty = false

func _finish_run(outcome: RunState) -> void:
	if run_state == RunState.WON or run_state == RunState.LOST:
		return
	run_state = outcome
	final_delivered = delivered_count()
	end_event_count += 1
	cutter_active = false
	exposure_rate = 0.0
	hazard_damage_rate = 0.0
	ship_velocity = Vector2.ZERO
	var payload := {
		"delivered": config.endless_total_delivered if is_endless() else final_delivered,
		"required": required_deliveries,
		"seed": seed_value,
		"time": sim_time,
		"hull": hull,
		"hull_max": stats.hull_max,
		"depth": config.depth if config != null else 1,
		"pods_disarmed": pods_disarmed,
	}
	if outcome == RunState.WON:
		_emit(&"victory", "All wildlife safe · objective complete" if not is_endless() else "Extraction complete · salvage banked", payload)
	else:
		_emit(
			&"defeat",
			"Hull depleted · %d/%d wildlife reached safety" % [final_delivered, required_deliveries],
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
	if carried_units() > cargo_capacity():
		return "Berth weight exceeds hold capacity"
	if delivered > required_deliveries:
		return "Delivered count exceeds target"
	if run_state == RunState.WON and not is_endless() and delivered != required_deliveries:
		return "Won run without all wildlife delivered"
	if run_state == RunState.WON and is_endless() and delivered != required_deliveries:
		return "Endless extraction before sector target met"
	if run_state == RunState.LOST and hull > 0.0:
		return "Lost run with hull remaining"
	if hull < 0.0 or hull > stats.hull_max + 0.0001:
		return "Hull out of bounds"
	if grid.circle_overlaps_solid(ship_position, GameRules.SHIP_RADIUS - 0.01):
		return "Ship penetrates solid terrain"
	return ""
