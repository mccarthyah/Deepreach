class_name AcceptanceSuite
extends RefCounted
## Automated coverage for ACCEPTANCE_TESTS.md (Phase 1 + dock extensions).
## Fixtures are built independently from Deepreach design rules.

static func run_all(r: TestRunner, tree: SceneTree, filter: String = "") -> void:
	var checks: Array[Array] = [
		["engine", test_engine_and_inputmap],
		["seeds", test_seed_repeatability],
		["reach", test_reachability_and_fallback],
		["flight", test_flight],
		["rescue", test_rescue_and_extraction],
		["gas", test_gas_diffusion_and_fps],
		["exposure", test_exposure_and_pause],
		["terrain", test_terrain_cutting],
		["fog", test_fog_and_lighting],
		["map", test_minimap],
		["retry", test_retry_and_fresh_seed],
		["dock", test_dock_extensions],
		["bot", test_full_expedition_autopilot],
	]
	var wanted := filter.split(",", false)
	for entry in checks:
		var tag: String = entry[0]
		if not wanted.is_empty() and not wanted.has(tag):
			continue
		var fn: Callable = entry[1]
		fn.call(r)
	if wanted.is_empty() or wanted.has("startup"):
		await test_startup_scene(r, tree)

# --- Fixtures ---------------------------------------------------------------

static func make_layout(
	grid_size: Vector2i,
	dock: Vector2i,
	wildlife_cells: Array[Vector2i],
	open_interior: bool = true,
	walls: Dictionary = {},
	vents: Array[Vector2i] = []
) -> CavernLayout:
	var grid := CavernGrid.new()
	grid.setup(grid_size, GameRules.CELL_SIZE)
	for y in range(grid_size.y):
		for x in range(grid_size.x):
			var cell := Vector2i(x, y)
			var mat := CavernGrid.Mat.FLOOR if open_interior and grid.inside_interior(cell) else CavernGrid.Mat.BEDROCK
			if not open_interior and grid.inside_interior(cell):
				mat = CavernGrid.Mat.SHALE
			grid.set_material(cell, mat)
	for key: Vector2i in walls:
		grid.set_material(key, int(walls[key]))
	var layout := CavernLayout.new()
	layout.grid = grid
	layout.dock = dock
	layout.wildlife_cells = wildlife_cells
	layout.vents = vents
	layout.seed_value = 101
	layout.engine_version = GameRules.engine_string()
	return layout

static func make_sim(layout: CavernLayout, ship_index: int = 0) -> ExpeditionSim:
	var sim := ExpeditionSim.new()
	sim.loadout_index = ship_index
	sim.load_layout(layout)
	sim.wildlife_drift_enabled = false
	return sim

static func cmd(move: Vector2 = Vector2.ZERO, interact: bool = false, cut: bool = false, loadout: bool = false) -> SimCommand:
	var c := SimCommand.new()
	c.move = move
	c.interact_pressed = interact
	c.cut_held = cut
	c.loadout_pressed = loadout
	return c

static func run_ticks(sim: ExpeditionSim, ticks: int, c: SimCommand) -> void:
	for _i in range(ticks):
		sim.step_tick(c)
		c.clear_transients()

# --- 1. Engine pin & InputMap ----------------------------------------------

static func test_engine_and_inputmap(r: TestRunner) -> void:
	r.begin("Engine pin & InputMap bindings")
	r.expect(GameRules.engine_matches_pin(), "Engine %s != pin %s" % [GameRules.engine_string(), GameRules.ENGINE_PIN])
	r.expect_eq(GameRules.load_ships().size(), 3, "ship resources")
	r.expect_eq(GameRules.load_materials().size(), 4, "material resources")
	r.expect_eq(ProjectSettings.get_setting("physics/common/physics_ticks_per_second"), 60, "physics Hz")
	for action in InputSetup.ACTIONS:
		if not r.expect(InputMap.has_action(action), "missing action %s" % action):
			continue
		var events := InputMap.action_get_events(action)
		var has_key := false
		var has_joy := false
		for event in events:
			if event is InputEventKey:
				has_key = true
			elif event is InputEventJoypadButton or event is InputEventJoypadMotion:
				has_joy = true
		r.expect(has_key, "%s missing keyboard binding" % action)
		r.expect(has_joy, "%s missing controller binding" % action)
		r.expect_near(InputMap.action_get_deadzone(action), GameRules.STICK_DEADZONE, 0.0001, "%s deadzone" % action)
	r.expect(Input.get_vector("move_left", "move_right", "move_up", "move_down", 0.2) == Vector2.ZERO, "stick drift at rest")
	r.note(GameRules.engine_string())

# --- 2. Seed repeatability ---------------------------------------------------

static func test_seed_repeatability(r: TestRunner) -> void:
	r.begin("Seed repeatability (0..99)")
	var unique := {}
	var fallbacks := 0
	var max_attempts_seen := 0
	for seed in range(100):
		var a := CavernGenerator.generate(seed)
		var b := CavernGenerator.generate(seed)
		if a.layout_digest() != b.layout_digest():
			r.expect(false, "seed %d layout digest mismatch" % seed)
			continue
		if a.grid.material != b.grid.material or a.grid.max_durability != b.grid.max_durability:
			r.expect(false, "seed %d terrain buffer mismatch" % seed)
		if a.dock != b.dock or a.vents != b.vents or a.wildlife_cells != b.wildlife_cells:
			r.expect(false, "seed %d placement mismatch" % seed)
		if a.attempts_used != b.attempts_used or a.used_fallback != b.used_fallback:
			r.expect(false, "seed %d attempt metadata mismatch" % seed)
		unique[a.layout_digest()] = seed
		if a.used_fallback:
			fallbacks += 1
		max_attempts_seen = maxi(max_attempts_seen, a.attempts_used)
	r.expect(unique.size() >= 2, "fewer than two distinct layouts")
	r.note("%d unique layouts, %d fallback, max attempts %d" % [unique.size(), fallbacks, max_attempts_seen])

# --- 3. Reachability & bounded fallback --------------------------------------

static func test_reachability_and_fallback(r: TestRunner) -> void:
	r.begin("Reachability & bounded fallback")
	for seed in range(100):
		_verify_layout(r, CavernGenerator.generate(seed), "seed %d" % seed, true)
	var bounded := CavernGenerator.generate(2026, 0)
	r.expect(bounded.used_fallback, "zero-attempt budget should use fallback")
	_verify_layout(r, bounded, "zero-budget fallback", false)
	var forced_a := CavernGenerator.generate(77, 12, true)
	var forced_b := CavernGenerator.generate(77, 12, true)
	r.expect(forced_a.used_fallback, "forced fallback flag")
	r.expect_eq(forced_a.layout_digest(), forced_b.layout_digest(), "fallback repeatability")
	_verify_layout(r, forced_a, "forced fallback", true)
	r.note("100 seeds + zero-budget + forced fallback reachable")

static func _verify_layout(r: TestRunner, layout: CavernLayout, label: String, check_spacing: bool) -> void:
	var grid := layout.grid
	if not r.expect(grid.seal_boundary(), "%s unsealed bedrock boundary" % label):
		return
	var clear := grid.flood_clear(layout.dock)
	var open := grid.flood_open(layout.dock)
	r.expect(clear[grid.index(layout.dock)] == 1, "%s dock lacks clearance" % label)
	for y in range(grid.size.y):
		for x in range(grid.size.x):
			if not grid.inside_interior(Vector2i(x, y)) and open[grid.index(Vector2i(x, y))] == 1:
				r.expect(false, "%s open flood escapes into boundary" % label)
				return
	r.expect_eq(layout.wildlife_cells.size(), GameRules.WILDLIFE_COUNT, "%s wildlife count" % label)
	for cell in layout.wildlife_cells:
		if not r.expect(clear[grid.index(cell)] == 1 and grid.has_clearance(cell), "%s wildlife %s unreachable" % [label, cell]):
			return
		if check_spacing:
			r.expect(Vector2(cell - layout.dock).length() >= CavernGenerator.MIN_WILDLIFE_DOCK_DIST - 0.01, "%s wildlife too near dock" % label)
	for vent in layout.vents:
		if not r.expect(clear[grid.index(vent)] == 1, "%s vent %s unreachable" % [label, vent]):
			return
		if check_spacing:
			r.expect(Vector2(vent - layout.dock).length() >= CavernGenerator.MIN_VENT_DOCK_DIST - 0.01, "%s vent too near dock" % label)
			for cell in layout.wildlife_cells:
				r.expect(Vector2(cell - vent).length() >= CavernGenerator.MIN_WILDLIFE_VENT_DIST - 0.01, "%s wildlife too near vent" % label)

# --- 4. Flight ---------------------------------------------------------------

static func test_flight(r: TestRunner) -> void:
	r.begin("Flight dynamics & wall collision")
	var layout := make_layout(Vector2i(24, 24), Vector2i(5, 5), [
		Vector2i(18, 5), Vector2i(18, 10), Vector2i(18, 15), Vector2i(12, 18)
	])
	var sim := make_sim(layout)
	var ship := sim.current_ship()

	run_ticks(sim, 1, cmd(Vector2.RIGHT))
	var speed_one := sim.ship_velocity.length()
	r.expect(speed_one > 0.0 and speed_one < ship.max_speed, "acceleration should ramp smoothly")
	run_ticks(sim, 59, cmd(Vector2.RIGHT))
	r.expect_near(sim.ship_velocity.length(), ship.max_speed, 0.001, "cardinal top speed")

	var coast_start := sim.ship_velocity.length()
	run_ticks(sim, 1, cmd())
	var coast_one := sim.ship_velocity.length()
	r.expect(coast_one > 0.0 and coast_one < coast_start, "release should coast briefly before stopping")
	run_ticks(sim, 60, cmd())
	r.expect_near(sim.ship_velocity.length(), 0.0, 0.0001, "passive coast comes to rest")

	sim.ship_position = sim.grid.center(Vector2i(5, 12))
	sim.ship_velocity = Vector2.ZERO
	run_ticks(sim, 90, cmd(Vector2(1, 1))) # Deliberately unnormalized diagonal input.
	r.expect(sim.ship_velocity.length() <= ship.max_speed + 0.001, "diagonal boost detected")
	r.expect_near(sim.ship_velocity.length(), ship.max_speed, 0.001, "normalized diagonal speed")
	r.expect_near(sim.heading.angle(), PI * 0.25, 0.001, "diagonal heading")

	# Every loadout driven hard into walls and corners must never penetrate.
	var directions: Array[Vector2] = [
		Vector2.RIGHT, Vector2(1, -1), Vector2.UP, Vector2(-1, -1),
		Vector2.LEFT, Vector2(-1, 1), Vector2.DOWN, Vector2(1, 1),
	]
	var penetration_free := true
	for ship_idx in range(3):
		var wall_sim := make_sim(layout, ship_idx)
		for dir in directions:
			wall_sim.ship_position = wall_sim.grid.center(Vector2i(21, 21))
			wall_sim.ship_velocity = Vector2.ZERO
			for tick in range(180):
				wall_sim.step_tick(cmd(dir))
				if wall_sim.grid.circle_overlaps_solid(wall_sim.ship_position, GameRules.SHIP_RADIUS - 0.01):
					penetration_free = false
					break
			if not wall_sim.grid.inside_interior(wall_sim.grid.world_to_cell(wall_sim.ship_position), 0):
				penetration_free = false
			if wall_sim.validate_invariants() != "":
				penetration_free = false
	r.expect(penetration_free, "ship penetrated wall or left world")
	r.note("3 loadouts x 8 wall/corner pushes clean")

# --- 5. Rescue & extraction --------------------------------------------------

static func test_rescue_and_extraction(r: TestRunner) -> void:
	r.begin("Rescue, capacity & dock-first extraction")
	var layout := make_layout(Vector2i(20, 16), Vector2i(3, 3), [
		Vector2i(7, 3), Vector2i(7, 7), Vector2i(12, 3), Vector2i(12, 7)
	])
	var sim := make_sim(layout, 0) # Kestrel: two berths.
	var events: Array[StringName] = []
	sim.event_emitted.connect(func(e: Dictionary) -> void: events.append(e["type"]))

	# Overlapping dock + grazer range must resolve the dock first.
	var dock_pos := sim.grid.center(layout.dock)
	sim.wildlife[0].home_position = dock_pos + Vector2(24.0, 0.0)
	sim.wildlife[0].reset()
	sim.ship_position = dock_pos
	sim.interact()
	r.expect_eq(sim.carried_count(), 0, "dock overlap must not board wildlife")
	sim.wildlife[0].home_position = sim.grid.center(Vector2i(7, 3))
	sim.wildlife[0].reset()

	for idx in range(2):
		sim.ship_position = sim.wildlife[idx].position
		r.expect(sim.interact(), "boarding grazer %d" % idx)
	r.expect_eq(sim.carried_count(), 2, "two aboard")
	r.expect(events.has(&"pickup"), "pickup feedback emitted")

	sim.ship_position = sim.wildlife[2].position
	r.expect(not sim.interact(), "third grazer must not board Kestrel")
	r.expect_eq(sim.wildlife[2].status, WildlifeState.Status.FIELD, "third stays in field")
	r.expect_eq(sim.carried_count(), 2, "hold remains at two")
	r.expect(events.has(&"hold_full"), "hold-full feedback emitted")

	sim.ship_position = dock_pos
	r.expect(sim.interact(), "first dock transfer")
	r.expect_eq(sim.delivered_count(), 2, "two delivered")
	r.expect_eq(sim.carried_count(), 0, "hold freed")
	r.expect(not sim.interact(), "second dock press has no cargo")
	r.expect_eq(sim.delivered_count(), 2, "no double scoring at dock")
	r.expect_eq(sim.run_state, ExpeditionSim.RunState.ACTIVE, "still active at two")

	for idx in range(2, 4):
		sim.ship_position = sim.wildlife[idx].position
		sim.interact()
	sim.ship_position = dock_pos
	sim.interact()
	r.expect_eq(sim.delivered_count(), 4, "all four delivered")
	r.expect_eq(sim.run_state, ExpeditionSim.RunState.WON, "victory state")
	r.expect_eq(sim.end_event_count, 1, "single victory event")
	r.expect_eq(sim.validate_invariants(), "", "invariants after victory")

# --- 6. Gas diffusion & fixed-tick FPS invariance ----------------------------

static func test_gas_diffusion_and_fps(r: TestRunner) -> void:
	r.begin("Gas diffusion & 30/120 FPS parity")
	var layout := make_layout(Vector2i(9, 9), Vector2i(3, 3), [
		Vector2i(6, 3), Vector2i(6, 4), Vector2i(6, 5), Vector2i(6, 6)
	])
	var grid := layout.grid
	var gas := GasField.new()
	gas.setup(grid.size, [])
	gas.vents_enabled = false
	gas.decay_enabled = false
	var center_cell := Vector2i(4, 4)
	gas.concentration[grid.index(center_cell)] = 0.8
	var before := gas.total_open_gas(grid)
	gas.step(grid)
	r.expect_near(gas.at_cell(grid, center_cell), 0.32, 1e-9, "charged cell after 1 tick")
	for offset in CavernGrid.CARDINALS:
		r.expect_near(gas.at_cell(grid, center_cell + offset), 0.12, 1e-9, "orthogonal neighbor %s" % offset)
	for diagonal in [Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1)]:
		r.expect_near(gas.at_cell(grid, center_cell + diagonal), 0.0, 1e-9, "diagonal stays zero")
	r.expect_near(gas.total_open_gas(grid), before, 1e-9, "conservation with no vents/decay")

	gas.clear()
	grid.set_material(Vector2i(5, 4), CavernGrid.Mat.SHALE)
	gas.concentration[grid.index(center_cell)] = 0.8
	before = gas.total_open_gas(grid)
	gas.step(grid)
	r.expect_near(gas.at_cell(grid, Vector2i(5, 4)), 0.0, 1e-9, "solid blocks flow")
	r.expect_near(gas.at_cell(grid, center_cell), 0.44, 1e-9, "only three open edges exchange")
	r.expect_near(gas.total_open_gas(grid), before, 1e-9, "conservation with wall")

	# Identical 12-second scripted run rendered at 30 FPS vs 120 FPS.
	var sim30 := ExpeditionSim.new()
	var sim120 := ExpeditionSim.new()
	sim30.start_new(42)
	sim120.start_new(42)
	var dirs: Array[Vector2] = [
		Vector2.RIGHT, Vector2.DOWN, Vector2(1, 1), Vector2.LEFT,
		Vector2.UP, Vector2(-1, 1), Vector2(1, -1), Vector2.ZERO,
		Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT, Vector2.UP,
	]
	for second in range(12):
		var c := cmd(dirs[second], false, second % 3 == 1)
		for _frame in range(30):
			sim30.advance_frame(1.0 / 30.0, c)
		c = cmd(dirs[second], false, second % 3 == 1)
		for _frame in range(120):
			sim120.advance_frame(1.0 / 120.0, c)
	r.expect_eq(sim30.tick_count, 720, "30 FPS sim ticks")
	r.expect_eq(sim120.tick_count, 720, "120 FPS sim ticks")
	r.expect_eq(sim30.gas.steps_run, 120, "30 FPS gas ticks")
	r.expect(sim30.ship_position.distance_to(sim120.ship_position) < 1e-6, "ship position diverged across FPS")
	r.expect_near(sim30.hull, sim120.hull, 1e-9, "hull parity across FPS")
	r.expect(sim30.gas.concentration == sim120.gas.concentration, "gas snapshot differs across FPS")
	r.expect(sim30.grid.material == sim120.grid.material, "terrain snapshot differs across FPS")
	r.expect(sim30.visibility.explored == sim120.visibility.explored, "fog snapshot differs across FPS")
	r.note("720 sim ticks / 120 gas ticks identical")

# --- 7. Exposure & pause -----------------------------------------------------

static func test_exposure_and_pause(r: TestRunner) -> void:
	r.begin("Exposure threshold, pause & single loss")
	var layout := make_layout(Vector2i(20, 16), Vector2i(3, 3), [
		Vector2i(8, 3), Vector2i(8, 7), Vector2i(12, 3), Vector2i(12, 7)
	])
	var sim := make_sim(layout)
	sim.gas.vents_enabled = false
	sim.gas.decay_enabled = false
	sim.gas.diffusion = 0.0
	var dock_idx := sim.grid.index(layout.dock)
	var defeats: Array[Dictionary] = []
	sim.event_emitted.connect(func(e: Dictionary) -> void:
		if e["type"] == &"defeat":
			defeats.append(e)
	)

	run_ticks(sim, 300, cmd())
	r.expect_near(sim.hull, 100.0, 1e-9, "safe air causes no damage")

	sim.gas.concentration[dock_idx] = 0.15 # Below Kestrel's 0.20 filter threshold.
	run_ticks(sim, 120, cmd())
	r.expect_near(sim.hull, 100.0, 1e-9, "below-threshold gas causes no damage")

	sim.gas.concentration[dock_idx] = 0.70 # 0.50 excess * 35/s = 17.5 hull/s.
	run_ticks(sim, 60, cmd())
	r.expect_near(sim.hull, 82.5, 1e-6, "above-threshold exposure damage over 1s")

	sim.set_paused(true)
	var paused_hull := sim.hull
	var paused_gas := sim.gas.concentration.duplicate()
	var paused_pos := sim.ship_position
	for _frame in range(30):
		sim.advance_frame(1.0 / 30.0, cmd(Vector2.RIGHT, false, true))
	run_ticks(sim, 60, cmd(Vector2.RIGHT, false, true))
	r.expect_near(sim.hull, paused_hull, 1e-9, "pause freezes hull")
	r.expect(sim.gas.concentration == paused_gas, "pause freezes gas")
	r.expect(sim.ship_position == paused_pos, "pause freezes ship")

	sim.set_paused(false)
	sim.gas.concentration.fill(0.0)
	sim.ship_position = sim.wildlife[0].position
	sim.interact()
	sim.ship_position = sim.grid.center(layout.dock)
	sim.interact()
	r.expect_eq(sim.delivered_count(), 1, "one delivered before loss")
	sim.gas.concentration[dock_idx] = 0.90
	sim.hull = 0.05
	run_ticks(sim, 6, cmd())
	r.expect_eq(sim.run_state, ExpeditionSim.RunState.LOST, "zero hull ends run")
	r.expect_eq(sim.end_event_count, 1, "loss emitted once")
	r.expect_eq(defeats.size(), 1, "one defeat signal")
	if defeats.size() == 1:
		r.expect_eq(int(defeats[0]["delivered"]), 1, "defeat reports delivered count")
	var gas_steps_at_end := sim.gas.steps_run
	run_ticks(sim, 120, cmd())
	r.expect_eq(sim.end_event_count, 1, "no repeated end after loss")
	r.expect_eq(sim.gas.steps_run, gas_steps_at_end, "gas stops after run ends")

# --- 8. Terrain --------------------------------------------------------------

static func test_terrain_cutting(r: TestRunner) -> void:
	r.begin("Cutter materials, gas admission & passage")
	var walls := {
		Vector2i(6, 5): CavernGrid.Mat.SHALE,
		Vector2i(10, 5): CavernGrid.Mat.SINTER,
		Vector2i(14, 5): CavernGrid.Mat.BEDROCK,
	}
	var layout := make_layout(Vector2i(20, 12), Vector2i(3, 3), [
		Vector2i(4, 8), Vector2i(8, 8), Vector2i(12, 8), Vector2i(16, 8)
	], true, walls)

	var shale_sim := make_sim(layout)
	shale_sim.ship_position = shale_sim.grid.center(Vector2i(5, 5))
	shale_sim.heading = Vector2.RIGHT
	run_ticks(shale_sim, 18, cmd(Vector2.RIGHT, false, true)) # 0.30s at power 1.0

	var sinter_sim := make_sim(layout)
	sinter_sim.ship_position = sinter_sim.grid.center(Vector2i(9, 5))
	sinter_sim.heading = Vector2.RIGHT
	run_ticks(sinter_sim, 18, cmd(Vector2.RIGHT, false, true))

	var bedrock_sim := make_sim(layout)
	bedrock_sim.ship_position = bedrock_sim.grid.center(Vector2i(13, 5))
	bedrock_sim.heading = Vector2.RIGHT
	run_ticks(bedrock_sim, 300, cmd(Vector2.RIGHT, false, true))

	r.expect_eq(shale_sim.grid.material_at(Vector2i(6, 5)), CavernGrid.Mat.FLOOR, "shale opens within 0.30s")
	r.expect_eq(sinter_sim.grid.material_at(Vector2i(10, 5)), CavernGrid.Mat.SINTER, "sinter holds at 0.30s")
	r.expect_near(sinter_sim.grid.durability_ratio(Vector2i(10, 5)), 0.4 / 0.7, 0.02, "sinter partial HP")
	r.expect_eq(bedrock_sim.grid.material_at(Vector2i(14, 5)), CavernGrid.Mat.BEDROCK, "bedrock never cuts")
	run_ticks(sinter_sim, 25, cmd(Vector2.RIGHT, false, true))
	r.expect_eq(sinter_sim.grid.material_at(Vector2i(10, 5)), CavernGrid.Mat.FLOOR, "sinter opens with more time")

	# Sealed room behind two shale cells; opening admits gas on the next gas tick.
	var tunnel := make_layout(Vector2i(18, 12), Vector2i(4, 5), [
		Vector2i(9, 4), Vector2i(9, 6), Vector2i(10, 4), Vector2i(10, 6)
	], false)
	for x in range(3, 6):
		for y in range(4, 7):
			tunnel.grid.set_material(Vector2i(x, y), CavernGrid.Mat.FLOOR)
	for x in range(8, 12):
		for y in range(4, 7):
			tunnel.grid.set_material(Vector2i(x, y), CavernGrid.Mat.FLOOR)
	var t_sim := make_sim(tunnel)
	t_sim.gas.vents_enabled = false
	t_sim.gas.decay_enabled = false
	t_sim.gas.concentration[t_sim.grid.index(Vector2i(5, 5))] = 1.0
	t_sim.ship_position = t_sim.grid.center(Vector2i(5, 5))
	run_ticks(t_sim, 12, cmd(Vector2.ZERO, false, true))
	r.expect_eq(t_sim.grid.material_at(Vector2i(6, 5)), CavernGrid.Mat.SHALE, "first wall still closed at 12 ticks")
	r.expect_near(t_sim.gas.at_cell(t_sim.grid, Vector2i(8, 5)), 0.0, 1e-9, "sealed room has no gas before cut-through")
	run_ticks(t_sim, 18, cmd(Vector2.ZERO, false, true)) # 30 ticks: both (6,5) and (7,5) opened.
	r.expect_eq(t_sim.grid.material_at(Vector2i(6, 5)), CavernGrid.Mat.FLOOR, "(6,5) opened")
	r.expect_eq(t_sim.grid.material_at(Vector2i(7, 5)), CavernGrid.Mat.FLOOR, "(7,5) opened")
	r.expect_eq(t_sim.visibility.mapped_material[t_sim.grid.index(Vector2i(7, 5))], CavernGrid.Mat.FLOOR, "visible cut updates map memory")
	run_ticks(t_sim, 12, cmd())
	r.expect(t_sim.gas.at_cell(t_sim.grid, Vector2i(8, 5)) > 0.0, "cleared passage admits gas into room")

	# Centered ship fits through the 32 px cut; an uncut row above still blocks.
	t_sim.ship_position = t_sim.grid.center(Vector2i(4, 5))
	t_sim.ship_velocity = Vector2.ZERO
	run_ticks(t_sim, 240, cmd(Vector2.RIGHT))
	r.expect(t_sim.ship_position.x > t_sim.grid.center(Vector2i(8, 5)).x, "ship flies through cleared tunnel")
	r.expect_eq(t_sim.validate_invariants(), "", "no wall penetration in tunnel")
	t_sim.ship_position = t_sim.grid.center(Vector2i(4, 4))
	t_sim.ship_velocity = Vector2.ZERO
	run_ticks(t_sim, 120, cmd(Vector2.RIGHT))
	r.expect(t_sim.ship_position.x < 6.0 * GameRules.CELL_SIZE, "uncut row still blocks ship")

# --- 9. Fog & lighting -------------------------------------------------------

static func test_fog_and_lighting(r: TestRunner) -> void:
	r.begin("Fog of war, corner occlusion & light falloff")
	var walls := {}
	for y in range(3, 11):
		walls[Vector2i(7, y)] = CavernGrid.Mat.SHALE
	var layout := make_layout(Vector2i(18, 18), Vector2i(5, 7), [
		Vector2i(12, 12), Vector2i(12, 13), Vector2i(13, 12), Vector2i(13, 13)
	], true, walls)
	var sim := make_sim(layout)
	var grid := sim.grid

	sim.ship_position = grid.center(Vector2i(5, 7))
	sim.visibility.update(grid, Vector2i(5, 7), GameRules.SIGHT_RADIUS, true)
	r.expect(sim.visibility.is_seen(grid, Vector2i(7, 7)), "wall face is visible")
	r.expect(not sim.visibility.is_seen(grid, Vector2i(9, 7)), "wall occludes cell behind it")
	r.expect(not sim.visibility.is_explored(grid, Vector2i(9, 7)), "occluded cell not explored yet")

	sim.ship_position = grid.center(Vector2i(9, 7))
	sim.visibility.update(grid, Vector2i(9, 7), GameRules.SIGHT_RADIUS, true)
	r.expect(sim.visibility.is_seen(grid, Vector2i(9, 7)), "visible around corner")
	r.expect(sim.visibility.is_explored(grid, Vector2i(9, 7)), "explored once seen")

	sim.ship_position = grid.center(Vector2i(5, 7))
	sim.visibility.update(grid, Vector2i(5, 7), GameRules.SIGHT_RADIUS, true)
	r.expect(not sim.visibility.is_seen(grid, Vector2i(9, 7)), "no longer visible after returning")
	r.expect(sim.visibility.is_explored(grid, Vector2i(9, 7)), "explored floor persists")
	r.expect(not sim.visibility.is_explored(grid, Vector2i(16, 16)), "distant floor concealed")

	r.expect(not grid.line_of_sight(Vector2i(5, 5), Vector2i(9, 9)), "wall blocks diagonal ray")
	grid.set_material(Vector2i(6, 5), CavernGrid.Mat.SHALE)
	r.expect(not grid.line_of_sight(Vector2i(5, 5), Vector2i(7, 7)), "solid flanking corner blocks peek")

	var ship_pos := Vector2(400, 400)
	var ahead := CavernView.light_sample(ship_pos + Vector2(90, 0), ship_pos, Vector2.RIGHT, Vector2(-9999, -9999))
	var behind := CavernView.light_sample(ship_pos + Vector2(-90, 0), ship_pos, Vector2.RIGHT, Vector2(-9999, -9999))
	var near := CavernView.light_sample(ship_pos + Vector2(20, 0), ship_pos, Vector2.RIGHT, Vector2(-9999, -9999))
	r.expect(near > ahead and ahead > behind, "ship lamp cone and radial falloff")

# --- 10. Minimap -------------------------------------------------------------

static func test_minimap(r: TestRunner) -> void:
	r.begin("Minimap explored memory & hidden intel")
	var walls := {}
	for y in range(3, 11):
		walls[Vector2i(7, y)] = CavernGrid.Mat.SHALE
	var layout := make_layout(Vector2i(18, 18), Vector2i(5, 5), [
		Vector2i(14, 14), Vector2i(14, 15), Vector2i(15, 14), Vector2i(15, 15)
	], true, walls)
	var sim := make_sim(layout)
	var grid := sim.grid

	# Visit east side once so (9,7) is explored, then return west of the wall.
	sim.ship_position = grid.center(Vector2i(9, 7))
	sim.visibility.update(grid, Vector2i(9, 7), GameRules.SIGHT_RADIUS, true)
	sim.ship_position = grid.center(Vector2i(5, 5))
	sim.heading = Vector2.RIGHT
	sim.visibility.update(grid, Vector2i(5, 5), GameRules.SIGHT_RADIUS, true)
	r.expect(sim.visibility.is_explored(grid, Vector2i(9, 7)), "east floor explored")
	r.expect(not sim.visibility.is_seen(grid, Vector2i(9, 7)), "east floor currently unseen")
	r.expect_eq(sim.visibility.mapped_material[grid.index(Vector2i(14, 14))], CavernGrid.UNKNOWN_MATERIAL, "unseen room unknown")

	# Remote edit out of sight must not leak onto the minimap until seen again.
	grid.set_material(Vector2i(9, 7), CavernGrid.Mat.SINTER)
	sim.visibility.update(grid, Vector2i(5, 5), GameRules.SIGHT_RADIUS, true)
	r.expect_eq(sim.visibility.mapped_material[grid.index(Vector2i(9, 7))], CavernGrid.Mat.FLOOR, "unseen edit stays stale on map")
	sim.ship_position = grid.center(Vector2i(9, 6))
	sim.visibility.update(grid, Vector2i(9, 6), GameRules.SIGHT_RADIUS, true)
	r.expect_eq(sim.visibility.mapped_material[grid.index(Vector2i(9, 7))], CavernGrid.Mat.SINTER, "revisited edit updates map")

	# Cutting a wall in view updates map memory immediately.
	sim.ship_position = grid.center(Vector2i(5, 5))
	sim.heading = Vector2.RIGHT
	run_ticks(sim, 16, cmd(Vector2.ZERO, false, true))
	r.expect_eq(sim.visibility.mapped_material[grid.index(Vector2i(7, 5))], CavernGrid.Mat.FLOOR, "in-view cut shown on minimap")

	var snapshot: Dictionary = HUD.build_minimap_snapshot(sim)
	r.expect(snapshot.has("dock") and snapshot.has("ship_cell"), "map tracks ship and dock")
	r.expect(not snapshot.has("wildlife") and not snapshot.has("gas"), "minimap exposes no wildlife or gas")
	r.expect_eq(int((snapshot["cells"] as PackedByteArray)[grid.index(Vector2i(14, 14))]), CavernGrid.UNKNOWN_MATERIAL, "unseen wildlife room hidden")

# --- 11. Retry & fresh seed --------------------------------------------------

static func test_retry_and_fresh_seed(r: TestRunner) -> void:
	r.begin("Same-seed retry & fresh expedition reset")
	var sim := ExpeditionSim.new()
	sim.start_new(3071)
	var baseline := ExpeditionSim.new()
	baseline.start_new(3071)
	var initial_explored := sim.visibility.explored_count()
	var digest := sim.initial_layout_digest
	var terrain_digest := sim.initial_terrain_digest

	# Mutate terrain, exploration, cargo, hull and gas.
	for i in range(sim.grid.cell_count()):
		if sim.visibility.explored[i] == 1 and sim.grid.material[i] == CavernGrid.Mat.SHALE:
			sim.grid.apply_cutter(sim.grid.cell_of(i), 1.0, 1.0)
			break
	sim.wildlife[0].status = WildlifeState.Status.ABOARD
	sim.hull = 40.0
	sim.gas.concentration[sim.grid.index(sim.layout.vents[0])] = 0.9
	sim.ship_position = sim.wildlife[1].position
	run_ticks(sim, 60, cmd(Vector2.DOWN))
	r.expect(sim.visibility.explored_count() > initial_explored or sim.hull < 40.0, "run state diverged before retry")

	sim.hull = 0.01
	sim.gas.diffusion = 0.0
	sim.gas.decay_enabled = false
	sim.gas.concentration[sim.grid.index(sim.grid.world_to_cell(sim.ship_position))] = 1.0
	run_ticks(sim, 6, cmd())
	r.expect_eq(sim.run_state, ExpeditionSim.RunState.LOST, "lost before retry")

	sim.retry_same_seed()
	_assert_fresh_run(r, sim, digest, terrain_digest, initial_explored, baseline, "after loss retry")

	# Win and retry as well.
	for grazer in sim.wildlife:
		sim.ship_position = grazer.position
		sim.interact()
		if sim.carried_count() >= sim.cargo_capacity():
			sim.ship_position = sim.grid.center(sim.layout.dock)
			sim.interact()
	sim.ship_position = sim.grid.center(sim.layout.dock)
	sim.interact()
	r.expect_eq(sim.run_state, ExpeditionSim.RunState.WON, "won before retry")
	sim.retry_same_seed()
	_assert_fresh_run(r, sim, digest, terrain_digest, initial_explored, baseline, "after win retry")

	sim.loadout_index = 2
	sim.start_fresh_seed()
	r.expect_eq(sim.seed_value, 3072, "fresh seed increments")
	r.expect(sim.layout.layout_digest() != digest, "fresh seed produces a distinct layout")
	r.expect_eq(sim.loadout_index, 2, "selected ship preserved across expeditions")
	r.expect_eq(sim.run_state, ExpeditionSim.RunState.ACTIVE, "fresh expedition active")

static func _assert_fresh_run(
	r: TestRunner,
	sim: ExpeditionSim,
	digest: String,
	terrain_digest: String,
	initial_explored: int,
	baseline: ExpeditionSim,
	label: String
) -> void:
	r.expect_eq(sim.layout.layout_digest(), digest, "%s layout digest" % label)
	r.expect_eq(sim.grid.terrain_digest(), terrain_digest, "%s terrain reset" % label)
	r.expect_eq(sim.carried_count(), 0, "%s cargo reset" % label)
	r.expect_eq(sim.delivered_count(), 0, "%s delivered reset" % label)
	r.expect_near(sim.hull, 100.0, 1e-9, "%s hull reset" % label)
	r.expect_near(sim.gas.total_open_gas(sim.grid), 0.0, 1e-9, "%s gas reset" % label)
	r.expect_eq(sim.run_state, ExpeditionSim.RunState.ACTIVE, "%s active state" % label)
	r.expect_eq(sim.tick_count, 0, "%s clock reset" % label)
	r.expect_eq(sim.visibility.explored_count(), initial_explored, "%s exploration reset" % label)
	r.expect(sim.visibility.explored == baseline.visibility.explored, "%s exploration matches initial" % label)
	for grazer in sim.wildlife:
		r.expect(grazer.status == WildlifeState.Status.FIELD and grazer.position == grazer.home_position, "%s wildlife reset" % label)

# --- 12. Dock extensions -----------------------------------------------------

static func test_dock_extensions(r: TestRunner) -> void:
	r.begin("Dock loadouts, Morrow 3-berth & hull repair")
	var layout := make_layout(Vector2i(22, 16), Vector2i(3, 3), [
		Vector2i(8, 3), Vector2i(8, 7), Vector2i(13, 3), Vector2i(13, 7)
	])
	var sim := make_sim(layout)
	var dock_pos := sim.grid.center(layout.dock)
	var expected_names: Array[String] = ["Morrow", "Flint", "Kestrel"]
	var expected_holds: Array[int] = [3, 2, 2]
	for i in range(3):
		r.expect(sim.cycle_loadout(), "cycle at dock with empty hold")
		r.expect_eq(sim.current_ship().display_name, expected_names[i], "ship name after cycle")
		r.expect_eq(sim.cargo_capacity(), expected_holds[i], "hold capacity after cycle")

	# Morrow can board three; switching away from dock or with cargo is denied.
	sim.cycle_loadout() # Kestrel -> Morrow.
	r.expect_eq(sim.current_ship().display_name, "Morrow", "Morrow selected")
	sim.ship_position = sim.wildlife[0].position
	r.expect(not sim.cycle_loadout(), "cannot switch away from dock")
	r.expect_eq(sim.current_ship().display_name, "Morrow", "ship unchanged away from dock")
	for idx in range(3):
		sim.ship_position = sim.wildlife[idx].position
		r.expect(sim.interact(), "Morrow boards grazer %d" % idx)
	r.expect_eq(sim.carried_count(), 3, "Morrow carries three")
	sim.ship_position = sim.wildlife[3].position
	r.expect(not sim.interact(), "fourth stays in field on Morrow")
	r.expect_eq(sim.wildlife[3].status, WildlifeState.Status.FIELD, "fourth wildlife in field")

	sim.hull = 40.0
	sim.ship_position = dock_pos
	r.expect(not sim.cycle_loadout(), "cannot switch with cargo at dock")
	r.expect(sim.interact(), "deliver three on Morrow")
	r.expect_eq(sim.delivered_count(), 3, "three delivered")
	r.expect_eq(sim.run_state, ExpeditionSim.RunState.ACTIVE, "not yet won at three")
	r.expect_near(sim.hull, 85.0, 1e-6, "40 + 3*15 = 85 hull")
	sim.interact()
	r.expect_near(sim.hull, 85.0, 1e-6, "empty dock press adds no hull")

	sim.ship_position = sim.wildlife[3].position
	sim.interact()
	sim.hull = 92.0
	sim.ship_position = dock_pos
	sim.interact()
	r.expect_eq(sim.delivered_count(), 4, "four delivered on Morrow")
	r.expect_eq(sim.run_state, ExpeditionSim.RunState.WON, "Morrow run completes at four")
	r.expect_near(sim.hull, 100.0, 1e-6, "repair capped at 100")

# --- 13. End-to-end autopilot on generated seeds -----------------------------

static func test_full_expedition_autopilot(r: TestRunner) -> void:
	r.begin("Autopilot completes generated expeditions")
	var completed: Array[String] = []
	for seed in [0, 7, 42]:
		for ship_idx in [0, 1]:
			var sim := ExpeditionSim.new()
			sim.start_new(seed)
			sim.loadout_index = ship_idx
			var won := _autopilot(sim, 60 * 200)
			r.expect(won, "seed %d ship %s did not finish (state=%d safe=%d hull=%.1f t=%.0fs gas=%.2f) after [%s]" % [
				seed, sim.current_ship().display_name, sim.run_state, sim.delivered_count(), sim.hull, sim.sim_time, sim.current_gas(), ", ".join(completed)
			])
			r.expect_eq(sim.validate_invariants(), "", "autopilot invariants seed %d" % seed)
			completed.append("%d/%s %.0fs" % [seed, sim.current_ship().display_name, sim.sim_time])
	r.note(", ".join(completed))

static func _autopilot(sim: ExpeditionSim, max_ticks: int) -> bool:
	var path: Array[Vector2i] = []
	var goal_key: String = ""
	var replan_clock := 0
	for _tick in range(max_ticks):
		if sim.run_state != ExpeditionSim.RunState.ACTIVE:
			break
		var c := cmd()
		var target_pos := sim.grid.center(sim.layout.dock)
		var want_interact := false
		if sim.carried_count() > 0 and (
			sim.carried_count() >= sim.cargo_capacity()
			or sim.field_count() == 0
			or sim.hull < 55.0
		):
			goal_key = "dock"
			want_interact = sim.at_dock()
		else:
			var grazer := sim.nearest_field_grazer()
			if grazer == null:
				break
			target_pos = grazer.home_position
			goal_key = "grazer_%d" % grazer.id
			want_interact = sim.ship_position.distance_to(grazer.position) <= GameRules.RESCUE_RANGE * 0.85
		if want_interact:
			c.interact_pressed = true
			sim.step_tick(c)
			path.clear()
			replan_clock = 0
			continue

		var here := sim.grid.world_to_cell(sim.ship_position)
		var goal_cell := sim.grid.world_to_cell(target_pos)
		replan_clock -= 1
		if goal_key != _last_bot_goal(sim) or path.is_empty() or replan_clock <= 0:
			path = _bfs_clear_path(sim.grid, here, goal_cell, sim.gas, sim.current_ship().gas_threshold)
			sim.set_meta("bot_goal", goal_key)
			replan_clock = 30
		while not path.is_empty() and sim.ship_position.distance_to(sim.grid.center(path[0])) < 8.0:
			path.pop_front()
		if not path.is_empty():
			var skip := 0
			for k in range(1, mini(path.size(), 6)):
				if _clear_straight(sim.grid, sim.ship_position, sim.grid.center(path[k])):
					skip = k
				else:
					break
			for _k in range(skip):
				path.pop_front()
		var waypoint := goal_cell if path.is_empty() else path[0]
		var delta := sim.grid.center(waypoint) - sim.ship_position
		if delta.length() > 1.0:
			var turn_slowdown := 26.0 if path.size() > 1 else 14.0
			var desired := delta / turn_slowdown
			if desired.length() > 1.0:
				desired = desired.normalized()
			c.move = desired
		sim.step_tick(c)
	return sim.run_state == ExpeditionSim.RunState.WON

static func _clear_straight(grid: CavernGrid, from: Vector2, to: Vector2) -> bool:
	var distance := from.distance_to(to)
	var steps := maxi(1, ceili(distance / 8.0))
	for i in range(1, steps + 1):
		var point := from.lerp(to, float(i) / float(steps))
		if grid.circle_overlaps_solid(point, GameRules.SHIP_RADIUS + 3.0):
			return false
	return true

static func _last_bot_goal(sim: ExpeditionSim) -> String:
	return String(sim.get_meta("bot_goal", ""))

## Gas-aware Dijkstra over ship-clear cells using a small binary heap.
static func _bfs_clear_path(
	grid: CavernGrid,
	start: Vector2i,
	goal: Vector2i,
	gas_field: GasField = null,
	gas_threshold: float = 0.2
) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	if not grid.inside(start) or not grid.inside(goal):
		return result
	var count := grid.cell_count()
	var dist := PackedInt32Array()
	dist.resize(count)
	dist.fill(1 << 28)
	var prev := PackedInt32Array()
	prev.resize(count)
	prev.fill(-1)
	var start_idx := grid.index(start)
	var goal_idx := grid.index(goal)
	dist[start_idx] = 0
	var heap_cost := PackedInt32Array([0])
	var heap_cell := PackedInt32Array([start_idx])
	while not heap_cell.is_empty():
		var current_cost := heap_cost[0]
		var current_idx := heap_cell[0]
		_heap_pop(heap_cost, heap_cell)
		if current_cost > dist[current_idx]:
			continue
		if current_idx == goal_idx:
			break
		var current := grid.cell_of(current_idx)
		for offset in CavernGrid.CARDINALS:
			var next_cell := current + offset
			if not grid.inside_interior(next_cell, 1):
				continue
			var ni := grid.index(next_cell)
			if grid.is_solid_cell(next_cell):
				continue
			if next_cell != goal and not grid.has_clearance(next_cell):
				continue
			var step_cost := 10
			if gas_field != null:
				var g := gas_field.concentration[ni]
				step_cost += int(g * 120.0)
				if g > gas_threshold + 0.05:
					step_cost += 250
			var candidate := current_cost + step_cost
			if candidate < dist[ni]:
				dist[ni] = candidate
				prev[ni] = current_idx
				_heap_push(heap_cost, heap_cell, candidate, ni)
	if prev[goal_idx] == -1:
		return result
	var cursor := goal_idx
	while cursor != start_idx:
		result.push_front(grid.cell_of(cursor))
		cursor = prev[cursor]
	return result

static func _heap_push(costs: PackedInt32Array, cells: PackedInt32Array, cost: int, cell: int) -> void:
	costs.append(cost)
	cells.append(cell)
	var i := costs.size() - 1
	while i > 0:
		var parent := (i - 1) / 2
		if costs[parent] <= costs[i]:
			break
		_swap_heap(costs, cells, parent, i)
		i = parent

static func _heap_pop(costs: PackedInt32Array, cells: PackedInt32Array) -> void:
	var last := costs.size() - 1
	_swap_heap(costs, cells, 0, last)
	costs.resize(last)
	cells.resize(last)
	var i := 0
	while true:
		var left := i * 2 + 1
		var right := left + 1
		var smallest := i
		if left < last and costs[left] < costs[smallest]:
			smallest = left
		if right < last and costs[right] < costs[smallest]:
			smallest = right
		if smallest == i:
			break
		_swap_heap(costs, cells, i, smallest)
		i = smallest

static func _swap_heap(costs: PackedInt32Array, cells: PackedInt32Array, a: int, b: int) -> void:
	var c := costs[a]
	costs[a] = costs[b]
	costs[b] = c
	var cell := cells[a]
	cells[a] = cells[b]
	cells[b] = cell

# --- 14. Startup scene smoke test --------------------------------------------

static func test_startup_scene(r: TestRunner, tree: SceneTree) -> void:
	r.begin("Startup scene boots & pauses via InputMap")
	var packed := ResourceLoader.load("res://main.tscn", "PackedScene") as PackedScene
	if not r.expect(packed != null, "main.tscn loads"):
		return
	var node := packed.instantiate()
	tree.root.add_child(node)
	for _i in range(8):
		await tree.physics_frame
	var sim: ExpeditionSim = node.get("sim")
	r.expect(sim != null, "controller exposes simulation")
	var audio: SynthAudio = node.get_node("Audio") as SynthAudio
	r.expect(audio != null and audio.stream_count() == 11, "all 11 procedural audio streams synthesized")
	if sim != null:
		r.expect(sim.tick_count >= 4, "physics ticks advance simulation (got %d)" % sim.tick_count)
		r.expect_eq(sim.validate_invariants(), "", "startup invariants")
		Input.action_press("pause_run")
		await tree.physics_frame
		await tree.physics_frame
		Input.action_release("pause_run")
		r.expect(sim.paused, "pause action pauses simulation")
		var frozen_tick := sim.tick_count
		for _i in range(4):
			await tree.physics_frame
		r.expect_eq(sim.tick_count, frozen_tick, "paused scene freezes sim ticks")
		Input.action_press("pause_run")
		await tree.physics_frame
		await tree.physics_frame
		Input.action_release("pause_run")
		r.expect(not sim.paused, "second pause action resumes")
	sim = null
	node.free()
	node = null
	packed = null
	for _i in range(4):
		await tree.process_frame
