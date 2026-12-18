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
		["stats", test_ship_stats],
		["campaign", test_campaign_generation],
		["wildlife", test_wildlife_archetypes],
		["hazards", test_biome_hazards],
		["sonar", test_sonar],
		["endless", test_endless_loop],
		["save", test_profile_save],
		["bot", test_full_expedition_autopilot],
		["campaign_bot", test_campaign_autopilot],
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
	if wanted.is_empty() or wanted.has("hub"):
		await test_hub_flow(r, tree)
	if wanted.is_empty() or wanted.has("touch"):
		await test_touch_controls(r, tree)
	if wanted.is_empty() or wanted.has("view25"):
		await test_view25_presentation(r, tree)
	if wanted.is_empty() or wanted.has("zoom25"):
		await test_zoom25_camera(r, tree)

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
	r.begin("Engine pin, InputMap & canonical HTML5 export profile")
	r.expect(GameRules.engine_matches_pin(), "Engine %s != pin %s" % [GameRules.engine_string(), GameRules.ENGINE_PIN])
	r.expect_eq(GameRules.load_ships().size(), 3, "ship resources")
	r.expect_eq(GameRules.load_materials().size(), 4, "material resources")
	r.expect_eq(ProjectSettings.get_setting("physics/common/physics_ticks_per_second"), 60, "physics Hz")
	var presets := ConfigFile.new()
	if r.expect_eq(presets.load("res://export_presets.cfg"), OK, "export_presets.cfg parses"):
		var ids: Array[String] = []
		for sec in presets.get_sections():
			if sec.begins_with("preset.") and sec.trim_prefix("preset.").is_valid_int():
				ids.append(sec)
		r.expect_eq(ids, ["preset.0"] as Array[String], "single export preset only (no parallel web profiles)")
		r.expect_eq(String(presets.get_value("preset.0", "name", "")), "HTML5", "preset named HTML5 in Project -> Export")
		r.expect_eq(String(presets.get_value("preset.0", "platform", "")), "Web", "HTML5 uses Godot 4 Web/HTML5 platform")
		r.expect(bool(presets.get_value("preset.0", "runnable", false)), "HTML5 preset runnable in editor")
		r.expect(not bool(presets.get_value("preset.0.options", "variant/thread_support", true)), "HTML5 single-threaded (Pages-compatible)")
		r.expect(not bool(presets.get_value("preset.0.options", "variant/extensions_support", true)), "HTML5 GDExtension support off")
		r.expect(not bool(presets.get_value("preset.0.options", "progressive_web_app/enabled", true)), "PWA service worker off (no stale-pack cache drift)")
		var excluded := String(presets.get_value("preset.0", "exclude_filter", ""))
		r.expect(excluded.contains("tests/*") and excluded.contains("tools/*"), "tests & tools excluded from HTML5 pack")
	var workflow_text := FileAccess.get_file_as_string("res://.github/workflows/deploy-pages.yml")
	var preview_script := FileAccess.get_file_as_string("res://tools/build_web_preview.sh")
	r.expect(workflow_text.contains("--export-release \"HTML5\""), "Pages CI exports canonical HTML5 preset")
	r.expect(preview_script.contains("--export-pack \"HTML5\""), "preview script packs canonical HTML5 preset")
	# Web bookmark favicon set (mushroom icon) shipped beside index.html.
	var shell_text := FileAccess.get_file_as_string("res://tools/web_shell.html")
	r.expect(shell_text.contains("rel=\"icon\"") and shell_text.contains("favicon-32.png"), "preview shell links favicon PNGs")
	var preset_full := FileAccess.get_file_as_string("res://export_presets.cfg")
	r.expect(preset_full.contains("rel=\\\"icon\\\"") and preset_full.contains("favicon-32.png") and preset_full.contains("apple-touch-icon.png"), "Pages head_include links favicon + apple-touch-icon")
	r.expect(workflow_text.contains("tools/web_icons") and workflow_text.contains("_site/favicon-32.png"), "Pages CI copies favicon assets into _site")
	r.expect(preview_script.contains("tools/web_icons"), "preview script copies favicon assets into OUT_DIR")
	var icon_sizes := {
		"favicon-16.png": Vector2i(16, 16),
		"favicon-32.png": Vector2i(32, 32),
		"favicon-48.png": Vector2i(48, 48),
		"apple-touch-icon.png": Vector2i(180, 180),
		"icon-512.png": Vector2i(512, 512),
	}
	for icon_name: String in icon_sizes:
		var want: Vector2i = icon_sizes[icon_name]
		r.expect_eq(_png_size("res://tools/web_icons/" + icon_name), want, "%s is %dx%d PNG" % [icon_name, want.x, want.y])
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

static func _png_size(path: String) -> Vector2i:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return Vector2i.ZERO
	var head := f.get_buffer(24)
	if head.size() < 24:
		return Vector2i.ZERO
	# PNG signature \x89PNG + CR LF SUB LF, then IHDR width/height big-endian at 16..23.
	if head[0] != 0x89 or head[1] != 0x50 or head[2] != 0x4E or head[3] != 0x47:
		return Vector2i.ZERO
	if head[12] != 0x49 or head[13] != 0x48 or head[14] != 0x44 or head[15] != 0x52:
		return Vector2i.ZERO
	var w := (head[16] << 24) | (head[17] << 16) | (head[18] << 8) | head[19]
	var h := (head[20] << 24) | (head[21] << 16) | (head[22] << 8) | head[23]
	return Vector2i(w, h)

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
			sim.set_loadout_index(ship_idx)
			sim.hull = sim.stats.hull_max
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
		var target_grazer: WildlifeState = null
		for grazer in sim.wildlife:
			if not sim.can_board(grazer):
				continue
			if target_grazer == null or sim.ship_position.distance_to(grazer.position) < sim.ship_position.distance_to(target_grazer.position):
				target_grazer = grazer
		if sim.carried_count() > 0 and (
			target_grazer == null
			or sim.field_count() == 0
			or sim.hull < sim.stats.hull_max * 0.55
		):
			goal_key = "dock"
			want_interact = sim.at_dock()
		else:
			if target_grazer == null:
				break
			target_pos = target_grazer.position if target_grazer.definition().skittish else target_grazer.home_position
			goal_key = "grazer_%d" % target_grazer.id
			want_interact = sim.ship_position.distance_to(target_grazer.position) <= GameRules.RESCUE_RANGE * 0.85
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
			path = _bfs_clear_path(sim.grid, here, goal_cell, sim.gas, sim.stats.gas_threshold, sim)
			sim.set_meta("bot_goal", goal_key)
			replan_clock = 15 if target_grazer != null and target_grazer.definition().skittish else 30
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
			if target_grazer != null and target_grazer.definition().skittish:
				var dist_to_dartling := sim.ship_position.distance_to(target_grazer.position)
				if dist_to_dartling < 220.0:
					if sim.ship_velocity.length() > 88.0:
						desired = -sim.ship_velocity.normalized() * 0.6
					else:
						desired = desired.limit_length(0.32)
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
	gas_threshold: float = 0.2,
	hazard_sim: ExpeditionSim = null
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
			if hazard_sim != null:
				if hazard_sim.layout.cinder_fissures.has(next_cell):
					step_cost += 180
				for pod in hazard_sim.pods:
					if bool(pod["intact"]) and (pod["cell"] as Vector2i) == next_cell:
						step_cost += 120
						break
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

# --- 15. ShipStats & resource immutability -----------------------------------

static func test_ship_stats(r: TestRunner) -> void:
	r.begin("Effective ShipStats & resource immutability")
	var kestrel := GameRules.ship_by_id(&"kestrel")
	var base := ShipStats.compute(kestrel)
	r.expect_near(base.max_speed, 265.0, 0.001, "base speed")
	r.expect_near(base.gas_threshold, 0.20, 0.0001, "base threshold")

	var aegis := ShipStats.compute(kestrel, GameRules.equipment_by_id(&"aegis"))
	r.expect_near(aegis.gas_threshold, 0.28, 0.0001, "aegis threshold +8%")
	r.expect_near(aegis.max_speed, 265.0 * 0.92, 0.01, "aegis speed -8%")

	var comp := ShipStats.compute(kestrel, GameRules.equipment_by_id(&"compressor"))
	r.expect_eq(comp.hold_capacity, 3, "compressor +1 berth")
	r.expect_near(comp.acceleration, 980.0 * 0.88, 0.01, "compressor accel -12%")

	var over := ShipStats.compute(kestrel, GameRules.equipment_by_id(&"overdrive"))
	r.expect_near(over.hull_max, 90.0, 0.01, "overdrive -10 hull")
	r.expect_near(over.max_speed, 265.0 * 1.14, 0.01, "overdrive +14% speed")

	var nano := ShipStats.compute(kestrel, GameRules.equipment_by_id(&"nanoforge"))
	r.expect_near(nano.dock_repair_per_grazer, 25.0, 0.01, "nanoforge +10 repair")
	r.expect_near(nano.safe_regen, 0.8, 0.0001, "nanoforge clean-air regen")

	var max_up: Dictionary = {"thrusters": 3, "cutter": 3, "scrubber": 3, "plating": 3}
	var upgraded := ShipStats.compute(kestrel, null, max_up)
	r.expect_near(upgraded.max_speed, 265.0 * 1.15, 0.01, "thrusters lvl3")
	r.expect_near(upgraded.cutter_power, 1.36, 0.001, "cutter lvl3")
	r.expect_near(upgraded.gas_threshold, 0.29, 0.0001, "scrubber lvl3")
	r.expect_near(upgraded.hull_max, 130.0, 0.01, "plating lvl3")

	var stacked := ShipStats.compute(
		kestrel, GameRules.equipment_by_id(&"compressor"), max_up,
		{"hold": 9, "scrubber": 20, "sonar": 20, "plating": 2}
	)
	r.expect(stacked.hold_capacity <= 6, "hold capacity capped at 6")
	r.expect(stacked.gas_threshold <= 0.75 + 1e-6, "threshold capped at 75%")
	r.expect(stacked.sonar_cooldown_mult >= 0.25 - 1e-6, "sonar cooldown floor 0.25x")
	r.expect_near(stacked.hull_max, 170.0, 0.01, "upgrades + boons stack additively")

	# Shared cached resources must never be mutated by computed stats.
	r.expect_eq(kestrel.hold_capacity, 2, "kestrel .tres hold unchanged")
	r.expect_near(kestrel.max_speed, 265.0, 0.001, "kestrel .tres speed unchanged")
	r.expect_near(kestrel.gas_threshold, 0.20, 0.0001, "kestrel .tres threshold unchanged")

# --- 16. Campaign missions & hazard placement --------------------------------

static func test_campaign_generation(r: TestRunner) -> void:
	r.begin("Campaign stages, biome hazards & star rules")
	var missions := CampaignCatalog.missions()
	r.expect_eq(missions.size(), 6, "six authored campaign stages")
	var digests := {}
	for m in missions:
		var req := m.to_run_config(&"kestrel", &"standard", {}).to_cavern_request()
		var a := CavernGenerator.generate_request(req)
		var b := CavernGenerator.generate_request(req)
		r.expect_eq(a.layout_digest(), b.layout_digest(), "stage %d repeatable with hazards" % m.stage)
		digests[a.layout_digest()] = true
		r.expect_eq(a.biome_id, m.biome_id, "stage %d biome" % m.stage)
		r.expect_eq(a.wildlife_cells.size(), m.total_wildlife(), "stage %d wildlife count" % m.stage)
		r.expect_eq(a.vents.size(), m.vent_count, "stage %d vent count" % m.stage)
		var reachable := a.grid.flood_clear(a.dock)
		var all_reachable := true
		for group in [a.vents, a.wildlife_cells, a.frost_slicks, a.cinder_fissures, a.spore_pods]:
			for cell: Vector2i in group:
				if not a.grid.inside(cell) or reachable[a.grid.index(cell)] == 0:
					all_reachable = false
		r.expect(all_reachable, "stage %d all spawns/vents/hazards reachable" % m.stage)
		var spacing_ok := true
		for cell in a.frost_slicks + a.spore_pods:
			if Vector2(cell - a.dock).length() < 6.0:
				spacing_ok = false
		for cell in a.cinder_fissures:
			if Vector2(cell - a.dock).length() < 8.0:
				spacing_ok = false
		r.expect(spacing_ok, "stage %d hazard dock spacing" % m.stage)
		r.expect(not a.used_fallback, "stage %d generated without fallback" % m.stage)

	r.expect_eq(digests.size(), 6, "all six campaign layouts distinct")
	r.expect(missions[0].to_run_config(&"kestrel", &"standard", {}).to_cavern_request().resolved_biome().frost_slick_count > 0, "lethra defines frost")
	var s3 := CavernGenerator.generate_request(missions[2].to_run_config(&"kestrel", &"standard", {}).to_cavern_request())
	r.expect(s3.thermal_surges and not s3.cinder_fissures.is_empty(), "stage 3 has surges and cinder")
	var s5 := CavernGenerator.generate_request(missions[4].to_run_config(&"kestrel", &"standard", {}).to_cavern_request())
	r.expect(not s5.spore_pods.is_empty() and s5.gas_decay > 0.998, "stage 5 has pods and slower decay")
	var s6 := CavernGenerator.generate_request(missions[5].to_run_config(&"kestrel", &"standard", {}).to_cavern_request())
	r.expect(s6.thermal_surges and not s6.spore_pods.is_empty(), "stage 6 combines surges and pods")

	var fb_req := missions[3].to_run_config(&"kestrel", &"standard", {}).to_cavern_request()
	fb_req.force_fallback = true
	var fb := CavernGenerator.generate_request(fb_req)
	r.expect(fb.used_fallback and fb.wildlife_cells.size() == missions[3].total_wildlife(), "hazard fallback places all wildlife")

	r.expect_eq(CampaignCatalog.calculate_stars(true, 100.0, 100.0, 50.0, 75.0), 3, "3 stars")
	r.expect_eq(CampaignCatalog.calculate_stars(true, 40.0, 100.0, 50.0, 75.0), 2, "hull <50% loses star")
	r.expect_eq(CampaignCatalog.calculate_stars(true, 90.0, 100.0, 80.0, 75.0), 2, "over par loses star")
	r.expect_eq(CampaignCatalog.calculate_stars(false, 0.0, 100.0, 50.0, 75.0), 0, "loss earns 0 stars")
	r.note("6 stages verified across Lethra, Emberveil, Mycel")

# --- 17. Wildlife archetypes & berth weight ----------------------------------

static func test_wildlife_archetypes(r: TestRunner) -> void:
	r.begin("Dartling flee, lantern 2-berth weight & repair")
	var layout := make_layout(Vector2i(22, 14), Vector2i(2, 7), [Vector2i(8, 7), Vector2i(15, 7)])
	layout.wildlife_archetypes = [WildlifeDef.Archetype.DARTLING, WildlifeDef.Archetype.LANTERN]
	var sim := make_sim(layout, 0)
	sim.wildlife_drift_enabled = true
	var dartling := sim.wildlife[0]
	var lantern := sim.wildlife[1]
	r.expect_eq(dartling.berth_cost(), 1, "dartling costs 1 berth")
	r.expect_eq(lantern.berth_cost(), 2, "lantern costs 2 berths")

	# Slow approach from rest (1 tick ≈ 16 px/s) does not startle the dartling.
	sim.ship_position = sim.grid.center(Vector2i(7, 7))
	sim.step_tick(cmd(Vector2.RIGHT))
	r.expect_near(dartling.flee_cooldown, 0.0, 0.0001, "slow approach does not startle dartling")

	# High-speed approach startles it; it flees away from the ship within tether.
	sim.ship_velocity = Vector2(200.0, 0.0)
	sim.step_tick(cmd(Vector2.RIGHT))
	r.expect(dartling.flee_cooldown > 0.0, "fast approach startles dartling")
	var home := dartling.home_position
	# Hold the ship in place so it does not overtake and reverse the flee vector.
	sim.ship_velocity = Vector2.ZERO
	for _i in range(18):
		sim.ship_position = home + Vector2(-32.0, 0.0)
		sim.ship_velocity = Vector2.ZERO
		sim.step_tick(cmd())
	r.expect(dartling.position.x > home.x + 5.0, "dartling flees away from ship")
	r.expect(dartling.position.distance_to(home) <= GameRules.DARTLING_TETHER_CELLS * 32.0 + 1.0, "dartling respects tether")

	# Cutter fire nearby also startles dartlings even at rest.
	dartling.flee_cooldown = 0.0
	sim.ship_position = dartling.position + Vector2(-70.0, 0.0)
	sim.ship_velocity = Vector2.ZERO
	sim.heading = Vector2.RIGHT
	sim.step_tick(cmd(Vector2.ZERO, false, true))
	r.expect(dartling.flee_cooldown > 0.0, "nearby cutter fire startles dartling")

	# Occupy 1 berth on Kestrel: lantern needs 2 free berths and cannot board.
	dartling.position = sim.ship_position
	sim.ship_velocity = Vector2.ZERO
	r.expect(sim.interact(), "board dartling into 1 berth")
	sim.ship_position = lantern.home_position
	r.expect(not sim.can_board(lantern), "lantern blocked with only 1 free berth")
	r.expect(not sim.interact(), "interact denied for lantern without 2 berths")
	r.expect_eq(lantern.status, WildlifeState.Status.FIELD, "lantern stays in field")
	r.expect(String(sim.context_prompt()["text"]).contains("2 free berths"), "HUD prompt explains 2-berth need")

	# Unload dartling, damage hull to 40, board lantern alone -> +15 (per animal).
	sim.ship_position = sim.grid.center(sim.layout.dock)
	r.expect(sim.interact(), "unload dartling")
	sim.hull = 40.0
	sim.ship_position = lantern.home_position
	r.expect(sim.interact(), "board lantern with 2 free berths")
	r.expect_eq(sim.carried_count(), 1, "one animal aboard")
	r.expect_eq(sim.carried_units(), 2, "two berths occupied")
	r.expect_eq(sim.free_berths(), 0, "zero free berths")
	sim.ship_position = sim.grid.center(sim.layout.dock)
	r.expect(sim.interact(), "deliver lantern")
	r.expect_near(sim.hull, 55.0, 0.001, "repair +15 per animal, not per berth unit")
	r.expect_eq(sim.run_state, ExpeditionSim.RunState.WON, "both animals delivered wins")
	r.expect_eq(sim.validate_invariants(), "", "wildlife invariants")

# --- 18. Biome hazards: frost, cinder, surges & spore pods -------------------

static func test_biome_hazards(r: TestRunner) -> void:
	r.begin("Frost, cinder fissures, LOS-shielded surges & spore pods")
	var dock_cell := Vector2i(2, 6)
	var base_layout := make_layout(Vector2i(16, 12), dock_cell, [Vector2i(12, 6)])

	var clear_sim := make_sim(base_layout)
	clear_sim.gas.vents_enabled = false
	run_ticks(clear_sim, 6, cmd(Vector2.RIGHT))
	var clear_accel_dist := clear_sim.ship_position.x - clear_sim.grid.center(dock_cell).x

	var frost_layout := make_layout(Vector2i(16, 12), dock_cell, [Vector2i(12, 6)])
	frost_layout.frost_slicks = [dock_cell]
	var frost_sim := make_sim(frost_layout)
	frost_sim.gas.vents_enabled = false
	run_ticks(frost_sim, 6, cmd(Vector2.RIGHT))
	var frost_accel_dist := frost_sim.ship_position.x - frost_sim.grid.center(dock_cell).x
	r.expect(frost_sim.on_frost_slick, "ship detects frost slick")
	r.expect(frost_accel_dist < clear_accel_dist * 0.75, "frost reduces acceleration")

	clear_sim = make_sim(base_layout)
	clear_sim.gas.vents_enabled = false
	clear_sim.ship_velocity = Vector2(100, 0)
	frost_sim = make_sim(frost_layout)
	frost_sim.gas.vents_enabled = false
	frost_sim.ship_velocity = Vector2(100, 0)
	run_ticks(clear_sim, 10, cmd())
	run_ticks(frost_sim, 10, cmd())
	r.expect(frost_sim.ship_velocity.x > clear_sim.ship_velocity.x + 40.0, "frost cuts coast drag (slides farther)")

	var cinder_layout := make_layout(Vector2i(16, 12), dock_cell, [Vector2i(12, 6)])
	cinder_layout.cinder_fissures = [dock_cell]
	var cinder_sim := make_sim(cinder_layout)
	cinder_sim.gas.vents_enabled = false
	run_ticks(cinder_sim, 60, cmd())
	r.expect_near(100.0 - cinder_sim.hull, GameRules.CINDER_DPS, 0.05, "cinder fissure burns 6 hull/s")

	# Surge vent injection: 3x during eruption window with diffusion/decay isolated.
	var vent_cell := Vector2i(6, 6)
	var surge_layout := make_layout(
		Vector2i(16, 12), Vector2i(12, 9), [Vector2i(12, 2)],
		true, {}, [vent_cell]
	)
	surge_layout.biome_id = &"emberveil"
	surge_layout.thermal_surges = true
	var surge_sim := make_sim(surge_layout)
	surge_sim.gas.diffusion = 0.0
	surge_sim.gas.decay_enabled = false
	surge_sim.gas.concentration.fill(0.0)
	surge_sim.tick_count = 660
	run_ticks(surge_sim, 6, cmd()) # One 10 Hz gas step.
	var calm_delta := surge_sim.gas.concentration[surge_sim.grid.index(vent_cell)]
	surge_sim.gas.concentration.fill(0.0)
	surge_sim.tick_count = 840 - GameRules.SURGE_ERUPT_TICKS - 5
	surge_sim.step_tick(cmd())
	r.expect(surge_sim.surge_telegraph, "telegraph precedes eruption")
	surge_sim.tick_count = 840 - GameRules.SURGE_ERUPT_TICKS
	run_ticks(surge_sim, 6, cmd()) # One gas step inside eruption window.
	var surge_delta := surge_sim.gas.concentration[surge_sim.grid.index(vent_cell)]
	r.expect_near(surge_delta / maxf(0.0001, calm_delta), GameRules.SURGE_INJECT_MULT, 0.001, "eruption injects 3x vent rate")

	# Surge heat blocked by solid rock.
	var open_sim := make_sim(surge_layout)
	open_sim.gas.vents_enabled = false
	open_sim.ship_position = open_sim.grid.center(Vector2i(8, 6))
	open_sim.tick_count = 840 - GameRules.SURGE_ERUPT_TICKS
	run_ticks(open_sim, 60, cmd())
	r.expect_near(100.0 - open_sim.hull, GameRules.SURGE_DPS, 0.05, "open-line surge deals 10 hull/s")

	var covered_layout := make_layout(
		Vector2i(16, 12), Vector2i(12, 9), [Vector2i(12, 2)],
		true, {Vector2i(7, 6): CavernGrid.Mat.BEDROCK}, [vent_cell]
	)
	covered_layout.biome_id = &"emberveil"
	covered_layout.thermal_surges = true
	var covered_sim := make_sim(covered_layout)
	covered_sim.gas.vents_enabled = false
	covered_sim.ship_position = covered_sim.grid.center(Vector2i(8, 6))
	covered_sim.tick_count = 840 - GameRules.SURGE_ERUPT_TICKS
	run_ticks(covered_sim, 60, cmd())
	r.expect_near(covered_sim.hull, 100.0, 0.001, "rock wall blocks surge heat")
	r.expect(covered_sim.surge_in_cover, "cover state reported to HUD")

	# Spore pod rupture vs ranged cutter disarm.
	var pod_cell := Vector2i(5, 6)
	var pod_layout := make_layout(Vector2i(16, 12), Vector2i(2, 6), [Vector2i(12, 6)])
	pod_layout.biome_id = &"mycel"
	pod_layout.spore_pods = [pod_cell]
	var pop_sim := make_sim(pod_layout)
	pop_sim.gas.vents_enabled = false
	pop_sim.gas.decay_enabled = false
	pop_sim.gas.diffusion = 0.0
	pop_sim.ship_position = pop_sim.grid.center(pod_cell)
	pop_sim.step_tick(cmd())
	r.expect(not bool(pop_sim.pods[0]["intact"]), "contact ruptures pod")
	r.expect_near(pop_sim.gas.concentration[pop_sim.grid.index(pod_cell)], GameRules.POD_BLOOM, 0.001, "rupture blooms gas at pod")
	r.expect(pop_sim.gas.concentration[pop_sim.grid.index(pod_cell + Vector2i.LEFT)] > 0.3, "rupture blooms adjacent gas")
	r.expect_eq(pop_sim.pods_disarmed, 0, "ruptured pod is not a disarm")

	var disarm_sim := make_sim(pod_layout)
	disarm_sim.gas.vents_enabled = false
	disarm_sim.gas.decay_enabled = false
	disarm_sim.gas.diffusion = 0.0
	disarm_sim.ship_position = disarm_sim.grid.center(Vector2i(3, 6))
	disarm_sim.heading = Vector2.RIGHT
	run_ticks(disarm_sim, 8, cmd(Vector2.ZERO, false, true))
	r.expect_eq(disarm_sim.pods_disarmed, 1, "0.12s cutter beam disarms pod")
	r.expect_near(disarm_sim.gas.concentration[disarm_sim.grid.index(pod_cell)], 0.0, 0.0001, "disarmed pod emits no gas")
	disarm_sim.ship_position = disarm_sim.grid.center(pod_cell)
	disarm_sim.step_tick(cmd())
	r.expect_near(disarm_sim.gas.concentration[disarm_sim.grid.index(pod_cell)], 0.0, 0.0001, "disarmed pod safe on contact")

# --- 19. Sonar intel without fog leakage --------------------------------------

static func test_sonar(r: TestRunner) -> void:
	r.begin("Sonar bearings, cooldown & zero fog leakage")
	var layout := make_layout(
		Vector2i(32, 20), Vector2i(2, 8), [Vector2i(20, 8), Vector2i(28, 8)],
		true, {Vector2i(12, 8): CavernGrid.Mat.BEDROCK}
	)
	var sim := make_sim(layout)
	sim.ship_position = sim.grid.center(Vector2i(5, 8))
	sim._refresh_visibility(true)
	var explored_before := sim.visibility.explored.duplicate()
	var mapped_before := HUD.build_minimap_snapshot(sim)["cells"] as PackedByteArray

	r.expect(sim.sonar_pings().is_empty(), "no sonar pings before pulse")
	r.expect(sim.trigger_sonar(), "first sonar pulse fires")
	r.expect(not sim.trigger_sonar(), "cooldown blocks immediate second pulse")
	var pings := sim.sonar_pings()
	var saw_near := false
	var saw_far := false
	var saw_dock := false
	for ping in pings:
		if ping["kind"] == &"dock":
			saw_dock = true
		elif is_equal_approx(float(ping["distance"]), 15.0 * 32.0):
			saw_near = true
			r.expect(not bool(ping["seen"]), "unseen wildlife pinged by bearing only")
		elif float(ping["distance"]) > GameRules.SONAR_RANGE_CELLS * 32.0:
			saw_far = true
	r.expect(saw_near, "wildlife within 22 cells pinged")
	r.expect(not saw_far, "wildlife beyond 22 cells not pinged")
	r.expect(saw_dock, "dock bearing included away from dock")
	r.expect_eq(sim.visibility.explored, explored_before, "sonar does not reveal explored cells")
	r.expect_eq(HUD.build_minimap_snapshot(sim)["cells"], mapped_before, "sonar leaves minimap snapshot unchanged")

	run_ticks(sim, int(GameRules.SONAR_DURATION * 60.0) + 2, cmd())
	r.expect(sim.sonar_pings().is_empty(), "pings expire after 4s")
	run_ticks(sim, int(GameRules.SONAR_COOLDOWN * 60.0), cmd())
	r.expect(sim.trigger_sonar(), "sonar ready after 6s cooldown")

# --- 20. Endless progression, boon draft & depth determinism ------------------

static func test_endless_loop(r: TestRunner) -> void:
	r.begin("Endless separate progression, boons & depth determinism")
	var run_seed := 4242
	var cfg1 := CampaignCatalog.build_endless_config(run_seed, 1, &"kestrel")
	cfg1.upgrade_levels = {"plating": 3, "thrusters": 3}
	cfg1.equipment_id = &"compressor"
	cfg1.run_serial = 9
	var sim := ExpeditionSim.new()
	sim.configure_run(cfg1)
	r.expect_eq(sim.stats.equipment_id, &"standard", "endless ignores Hangar equipment")
	r.expect_near(sim.stats.hull_max, 100.0, 0.001, "endless ignores permanent plating")
	r.expect_eq(sim.stats.hold_capacity, 2, "endless starts at base hold")
	r.expect_eq(sim.validate_invariants(), "", "endless depth 1 invariants")

	_clear_sector_by_teleport(sim)
	r.expect_eq(sim.run_state, ExpeditionSim.RunState.SECTOR_CLEARED, "delivering target opens boon draft")
	r.expect_eq(sim.config.endless_cleared_depths, 1, "cleared depth counted")
	r.expect_eq(sim.config.endless_total_delivered, 4, "depth 1 delivered counted")
	r.expect_eq(sim.config.endless_manifest.size(), 4, "manifest records delivered animals")
	r.expect_eq(sim.config.endless_accrued_salvage, 18 * 4 + 40, "depth 1 salvage formula")
	r.expect_eq(sim.boon_choices.size(), 3, "three boons offered")
	var ids := {}
	for boon in sim.boon_choices:
		ids[boon["id"]] = true
	r.expect_eq(ids.size(), 3, "boon choices distinct")
	var frozen_tick := sim.tick_count
	var frozen_gas := sim.gas.concentration.duplicate()
	sim.step_tick(cmd(Vector2.RIGHT, true, true))
	r.expect_eq(sim.tick_count, frozen_tick, "SECTOR_CLEARED freezes clock")
	r.expect_eq(sim.gas.concentration, frozen_gas, "SECTOR_CLEARED freezes gas")

	# Descend through depths 2 and 3 picking deterministic first choices; then
	# verify depth 4 layout equals jumping directly to depth 4 with same seed.
	var chosen_boons: Dictionary = {}
	for target_depth in [2, 3, 4]:
		var pick: StringName = sim.boon_choices[0]["id"]
		chosen_boons = UpgradeCatalog.add_boon(chosen_boons, pick)
		if target_depth == 2:
			sim.hull = 40.0
		var hull_before := sim.hull
		r.expect(sim.choose_boon_and_descend(0), "descend to depth %d" % target_depth)
		r.expect_eq(sim.config.depth, target_depth, "reached depth %d" % target_depth)
		r.expect_eq(sim.run_state, ExpeditionSim.RunState.ACTIVE, "descend reactivates sim")
		if target_depth == 2:
			r.expect(sim.hull >= hull_before + 19.9, "descent grants at least 20% hull service")
		if target_depth < 4:
			_clear_sector_by_teleport(sim)

	var direct_cfg := CampaignCatalog.build_endless_config(run_seed, 4, &"kestrel", chosen_boons)
	var direct_sim := ExpeditionSim.new()
	direct_sim.configure_run(direct_cfg)
	r.expect_eq(sim.initial_layout_digest, direct_sim.initial_layout_digest, "descended depth 4 == direct depth 4")
	r.expect_near(sim.stats.max_speed, direct_sim.stats.max_speed, 0.001, "accumulated boons match direct build")
	r.expect(sim.config.wildlife_archetypes.size() >= direct_cfg.wildlife_archetypes.size(), "wildlife scales with depth")

	_clear_sector_by_teleport(sim)
	var expected_bank := sim.config.endless_accrued_salvage
	r.expect(sim.extract_endless(), "extract from boon draft")
	r.expect_eq(sim.run_state, ExpeditionSim.RunState.WON, "extraction wins run")
	r.expect_eq(sim.end_event_count, 1, "single end event on extraction")
	r.expect_eq(sim.config.endless_cleared_depths, 4, "four depths cleared")
	r.expect(expected_bank > 0, "salvage accrued for banking")

	var d1 := CampaignCatalog.build_endless_config(run_seed, 1, &"kestrel")
	var d6 := CampaignCatalog.build_endless_config(run_seed, 6, &"kestrel")
	r.expect(d6.vent_count > d1.vent_count and d6.vent_rate_mult > d1.vent_rate_mult, "hazard pressure escalates with depth")

static func _clear_sector_by_teleport(sim: ExpeditionSim) -> void:
	var safety := 0
	while sim.run_state == ExpeditionSim.RunState.ACTIVE and safety < 30:
		safety += 1
		for grazer in sim.wildlife:
			if sim.can_board(grazer):
				sim.ship_position = grazer.position
				sim.ship_velocity = Vector2.ZERO
				sim.interact()
				break
		var any_boardable := false
		for grazer in sim.wildlife:
			if sim.can_board(grazer):
				any_boardable = true
				break
		if not any_boardable:
			var had_cargo := sim.carried_count() > 0
			sim.ship_position = sim.grid.center(sim.layout.dock)
			sim.ship_velocity = Vector2.ZERO
			sim.interact()
			if not had_cargo and sim.run_state == ExpeditionSim.RunState.ACTIVE:
				break

# --- 21. Persistent ProfileSave & idempotent rewards -------------------------

static func test_profile_save(r: TestRunner) -> void:
	r.begin("ProfileSave atomic I/O, clamping, unlocks & idempotency")
	var path := "user://_test_profile_%d.json" % Time.get_ticks_usec()
	var save := ProfileSave.new(path)
	save.delete_files()
	save.load_from_disk()
	r.expect_eq(save.salvage(), 0, "fresh profile starts at 0 salvage")
	r.expect(save.is_stage_unlocked(1) and not save.is_stage_unlocked(2), "only stage 1 unlocked initially")
	r.expect(not save.purchase_upgrade(&"thrusters"), "cannot buy upgrade without salvage")
	save.add_salvage(500)
	r.expect(save.purchase_upgrade(&"thrusters"), "buy thrusters level 1")
	r.expect_eq(save.salvage(), 440, "thrusters level 1 costs 60")
	r.expect_eq(save.upgrade_level(&"thrusters"), 1, "thrusters level stored")

	var reloaded := ProfileSave.new(path)
	reloaded.load_from_disk()
	r.expect_eq(reloaded.salvage(), 440, "salvage persists across reload")
	r.expect_eq(reloaded.upgrade_level(&"thrusters"), 1, "upgrades persist across reload")

	# Corruption quarantine.
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string("{broken json::")
	f.close()
	reloaded.load_from_disk()
	r.expect(reloaded.last_load_recovered, "corrupt JSON flagged as recovered")
	r.expect_eq(reloaded.salvage(), 0, "corrupt JSON resets to sanitized defaults")
	r.expect(FileAccess.file_exists(path + ".corrupted"), "corrupt file quarantined")

	# Out-of-range sanitization.
	reloaded.data = {
		"salvage": -50,
		"campaign_completed": 2,
		"selected_ship": "flint",
		"selected_equipment": "nanoforge",
		"upgrades": {"plating": 99, "cutter": -3},
		"settings": {"volume": 9.0},
	}
	reloaded.save_to_disk()
	var clamped := ProfileSave.new(path)
	clamped.load_from_disk()
	r.expect_eq(clamped.salvage(), 0, "negative salvage clamped to 0")
	r.expect_eq(clamped.selected_ship(), &"kestrel", "locked ship selection reverted")
	r.expect_eq(clamped.selected_equipment(), &"standard", "locked module selection reverted")
	r.expect_eq(clamped.upgrade_level(&"plating"), 3, "upgrade level clamped to 3")
	r.expect_eq(clamped.upgrade_level(&"cutter"), 0, "negative upgrade clamped to 0")
	r.expect_near(float(clamped.settings()["volume"]), 1.0, 0.0001, "volume clamped to 1.0")
	r.expect(clamped.is_ship_unlocked(&"morrow") and not clamped.is_ship_unlocked(&"flint"), "stage 2 progress unlocks Morrow only")

	# Idempotent campaign settlement on a fresh profile.
	var camp := ProfileSave.new(path)
	camp.reset_all()
	var m1 := CampaignCatalog.mission_for_stage(1)
	var cfg1 := m1.to_run_config(&"kestrel", &"standard", {})
	cfg1.run_serial = camp.next_run_serial()
	var sim1 := ExpeditionSim.new()
	sim1.configure_run(cfg1)
	_clear_sector_by_teleport(sim1)
	var summary1 := camp.record_campaign_result(cfg1, sim1)
	var after_first := camp.salvage()
	var summary_dup := camp.record_campaign_result(cfg1, sim1)
	r.expect_eq(camp.salvage(), after_first, "double-settling campaign run grants no extra salvage")
	r.expect_eq(summary1, summary_dup, "duplicate settlement returns cached summary")
	r.expect_eq(int(summary1["stars"]), 3, "full hull under par earns 3 stars")
	r.expect(camp.is_stage_unlocked(2) and camp.completed_stages() == 1, "stage 2 unlocked after stage 1 clear")
	r.expect_eq(int(camp.data["lifetime_rescued"]), 4, "four sanctuary residents recorded")
	r.expect(after_first >= 80, "first clear pays base salvage + star bonuses")

	var cfg_replay := m1.to_run_config(&"kestrel", &"standard", {})
	cfg_replay.run_serial = camp.next_run_serial()
	var sim_replay := ExpeditionSim.new()
	sim_replay.configure_run(cfg_replay)
	_clear_sector_by_teleport(sim_replay)
	var summary_replay := camp.record_campaign_result(cfg_replay, sim_replay)
	r.expect_eq(int(summary_replay["salvage_gained"]), int(roundi(80.0 * 0.4)), "replay pays 40% base with no new stars")
	r.expect_eq(int(camp.data["lifetime_rescued"]), 8, "new run serial yields distinct residents")

	# Unlock chain across stages 2..6.
	for stage in range(2, 7):
		var m := CampaignCatalog.mission_for_stage(stage)
		var cfg := m.to_run_config(&"kestrel", &"standard", {})
		cfg.run_serial = camp.next_run_serial()
		var s := ExpeditionSim.new()
		s.configure_run(cfg)
		_clear_sector_by_teleport(s)
		camp.record_campaign_result(cfg, s)
	r.expect_eq(camp.completed_stages(), 6, "campaign completed through stage 6")
	r.expect(camp.is_ship_unlocked(&"morrow") and camp.is_ship_unlocked(&"flint"), "all three ships unlocked")
	r.expect(camp.is_equipment_unlocked(&"nanoforge") and camp.is_equipment_unlocked(&"compressor"), "all modules unlocked")

	# Partial delivery on loss still shelters wildlife; abandon never settles.
	var fail_cfg := m1.to_run_config(&"kestrel", &"standard", {})
	fail_cfg.run_serial = camp.next_run_serial()
	var fail_sim := ExpeditionSim.new()
	fail_sim.configure_run(fail_cfg)
	fail_sim.ship_position = fail_sim.wildlife[0].position
	fail_sim.interact()
	fail_sim.ship_position = fail_sim.grid.center(fail_sim.layout.dock)
	fail_sim.interact()
	fail_sim.hull = 0.0
	fail_sim._finish_run(ExpeditionSim.RunState.LOST)
	var rescued_before_fail := int(camp.data["lifetime_rescued"])
	var fail_summary := camp.record_campaign_result(fail_cfg, fail_sim)
	r.expect_eq(int(fail_summary["stars"]), 0, "loss earns 0 stars")
	r.expect_eq(int(camp.data["lifetime_rescued"]), rescued_before_fail + 1, "delivered animal on failed run joins Sanctuary")

	# Sanctuary resident ring capped at 60 while aggregate totals stay exact.
	var bulk: Array[Dictionary] = []
	for i in range(70):
		bulk.append({"uid": "bulk_%d" % i, "archetype": i % 3, "biome": "lethra", "source": "Depth 1"})
	camp.add_rescued_animals(bulk)
	camp.add_rescued_animals(bulk) # Duplicate UIDs must be ignored.
	r.expect_eq((camp.data["sanctuary"] as Array).size(), ProfileSave.MAX_RESIDENTS, "resident display list capped at 60")
	var biome_sum := camp.biome_rescue_count("lethra") + camp.biome_rescue_count("emberveil") + camp.biome_rescue_count("mycel")
	r.expect_eq(biome_sum, int(camp.data["lifetime_rescued"]), "aggregate counts unbounded and deduplicated")

	# Endless banking: 100% on extract, 25% on loss, idempotent records.
	var e_cfg := CampaignCatalog.build_endless_config(777, 1, &"kestrel")
	e_cfg.run_serial = camp.next_run_serial()
	var e_sim := ExpeditionSim.new()
	e_sim.configure_run(e_cfg)
	_clear_sector_by_teleport(e_sim)
	e_sim.choose_boon_and_descend(0)
	e_sim.hull = 0.0
	e_sim._finish_run(ExpeditionSim.RunState.LOST)
	var before_endless := camp.salvage()
	var e_sum := camp.record_endless_result(e_sim.config, e_sim, false)
	r.expect_eq(int(e_sum["salvage_gained"]), e_sim.config.endless_accrued_salvage / 4, "endless loss banks 25%")
	r.expect_eq(camp.salvage() - before_endless, int(e_sum["salvage_gained"]), "endless loss salvage credited once")
	camp.record_endless_result(e_sim.config, e_sim, false)
	r.expect_eq(camp.salvage() - before_endless, int(e_sum["salvage_gained"]), "endless double-settle idempotent")

	camp.delete_files()
	reloaded.delete_files()
	clamped.delete_files()
	r.note("atomic save, quarantine, unlocks & idempotent rewards verified")

# --- 22. Campaign autopilot on new wildlife & hazards ------------------------

static func test_campaign_autopilot(r: TestRunner) -> void:
	r.begin("Autopilot clears campaign stages with new archetypes & hazards")
	var completed: Array[String] = []
	# Stage 2 (dartling + 2-berth lantern on Morrow), Stage 3 (surges + cinder).
	for stage_ship in [[2, &"morrow"], [3, &"kestrel"]]:
		var stage := int(stage_ship[0])
		var ship_id: StringName = stage_ship[1]
		var m := CampaignCatalog.mission_for_stage(stage)
		var cfg := m.to_run_config(ship_id, &"standard", {})
		var sim := ExpeditionSim.new()
		sim.configure_run(cfg)
		var won := _autopilot(sim, 60 * 320)
		r.expect(won, "campaign stage %d (%s) not cleared (state=%d safe=%d/%d hull=%.1f t=%.0fs) after [%s]" % [
			stage, ship_id, sim.run_state, sim.delivered_count(), sim.required_deliveries,
			sim.hull, sim.sim_time, ", ".join(completed)
		])
		r.expect_eq(sim.validate_invariants(), "", "stage %d invariants" % stage)
		completed.append("S%d/%s %.0fs" % [stage, sim.stats.display_name, sim.sim_time])
	r.note(", ".join(completed))

# --- 23. Standalone expedition scene smoke test ------------------------------

static func test_startup_scene(r: TestRunner, tree: SceneTree) -> void:
	r.begin("Standalone expedition scene boots & pauses via InputMap")
	var packed := ResourceLoader.load("res://presentation/expedition_scene.tscn", "PackedScene") as PackedScene
	if not r.expect(packed != null, "expedition_scene.tscn loads"):
		return
	var node := packed.instantiate() as ExpeditionController
	tree.root.add_child(node)
	for _i in range(8):
		await tree.physics_frame
	var sim: ExpeditionSim = node.sim
	r.expect(sim != null, "controller exposes simulation")
	var audio: SynthAudio = node.get_node("Audio") as SynthAudio
	r.expect(audio != null and audio.stream_count() == 17, "all 17 procedural audio streams synthesized")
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

# --- 24. Command Hub end-to-end flow -----------------------------------------

static func test_hub_flow(r: TestRunner, tree: SceneTree) -> void:
	r.begin("Command Hub screens, launch, abandon & settlement handoff")
	var path := "user://_test_hub_%d.json" % Time.get_ticks_usec()
	var packed := ResourceLoader.load("res://main.tscn", "PackedScene") as PackedScene
	if not r.expect(packed != null, "main.tscn loads"):
		return
	var game := packed.instantiate() as DeepreachGame
	game.save_path_override = path
	# Pre-seed seen_intro so first-run briefing overlay does not consume input.
	var pre := ProfileSave.new(path)
	pre.delete_files()
	pre.load_from_disk()
	pre.update_setting("seen_intro", true)

	tree.root.add_child(game)
	for _i in range(4):
		await tree.process_frame
	r.expect(game.menu.visible, "hub visible on boot")
	r.expect_eq(game.menu_audio.stream_count(), 17, "menu audio synthesized")
	for screen_id in [MenuScreen.Screen.HANGAR, MenuScreen.Screen.SANCTUARY, MenuScreen.Screen.HELP, MenuScreen.Screen.SETTINGS, MenuScreen.Screen.CAMPAIGN]:
		game.menu.show_screen(screen_id)
		await tree.process_frame
		r.expect_eq(game.menu.screen, screen_id, "menu screen %d opens" % screen_id)
	game.menu.show_screen(MenuScreen.Screen.HUB)

	game.start_campaign_stage(2)
	r.expect(game.expedition == null, "locked stage 2 cannot launch")
	game.start_campaign_stage(1)
	for _i in range(6):
		await tree.physics_frame
	r.expect(
		game.expedition != null and not game.menu.visible,
		"stage 1 launches and hides hub (exp=%s menu_vis=%s launching=%s)" % [game.expedition != null, game.menu.visible, game._launching]
	)
	if game.expedition != null:
		var sim := game.expedition.sim
		r.expect(game.expedition.managed_by_hub, "expedition marked hub-managed")
		r.expect_eq(sim.config.allowed_ships, [&"kestrel"] as Array[StringName], "dock cycling restricted to unlocked ships")
		r.expect(sim.tick_count >= 3, "hub-launched sim ticks via physics")
		# Abandon from pause grants no rewards.
		Input.action_press("pause_run")
		await tree.physics_frame
		await tree.physics_frame
		Input.action_release("pause_run")
		r.expect(sim.paused, "pause in hub expedition")
		Input.action_press("new_run")
		await tree.physics_frame
		await tree.physics_frame
		Input.action_release("new_run")
		for _i in range(3):
			await tree.process_frame
		r.expect(game.expedition == null and game.menu.visible, "abandon returns to Command Hub")
		r.expect_eq(game.profile.salvage(), 0, "abandoned run grants no salvage")

	# Complete Stage 1 via teleported rescues through the live scene tree.
	game.start_campaign_stage(1)
	for _i in range(4):
		await tree.physics_frame
	if r.expect(game.expedition != null, "stage 1 relaunched"):
		var sim := game.expedition.sim
		_clear_sector_by_teleport(sim)
		for _i in range(4):
			await tree.process_frame
		r.expect(not game.expedition.hud.settlement.is_empty(), "settlement summary delivered to HUD")
		r.expect_eq(game.profile.completed_stages(), 1, "campaign progress persisted")
		r.expect(game.profile.salvage() >= 80, "salvage credited to profile")
		r.expect_eq(int(game.profile.data["lifetime_rescued"]), 4, "sanctuary updated after settlement")
		# Let overlay lock expire, then press Rescue/Confirm to advance to Stage 2.
		for _i in range(30):
			await tree.process_frame
		Input.action_press("rescue")
		await tree.physics_frame
		await tree.physics_frame
		Input.action_release("rescue")
		for _i in range(3):
			await tree.process_frame
		r.expect(
			game.expedition != null and game.expedition.sim.config != null and game.expedition.sim.config.stage == 2,
			"confirm on victory launches Stage 2"
		)

	game.free()
	game = null
	packed = null
	for _i in range(5):
		await tree.process_frame
	var cleanup := ProfileSave.new(path)
	cleanup.delete_files()

# --- 25. Mobile & touch controls ---------------------------------------------

static func _send_touch(tree: SceneTree, pressed: bool, index: int, pos: Vector2, canceled: bool = false) -> void:
	var ev := InputEventScreenTouch.new()
	ev.pressed = pressed
	ev.index = index
	ev.position = pos
	ev.canceled = canceled
	Input.parse_input_event(ev)
	Input.flush_buffered_events()

static func _send_drag(tree: SceneTree, index: int, pos: Vector2) -> void:
	var ev := InputEventScreenDrag.new()
	ev.index = index
	ev.position = pos
	ev.relative = Vector2.ZERO
	Input.parse_input_event(ev)
	Input.flush_buffered_events()

static func _tap_touch(tree: SceneTree, index: int, pos: Vector2) -> void:
	_send_touch(tree, true, index, pos)
	_send_touch(tree, false, index, pos)

static func test_touch_controls(r: TestRunner, tree: SceneTree) -> void:
	r.begin("Touch controls: multi-touch, overlays, menus & touch-only rescue")
	# Headless --script windows default to 100x100; match logical viewport so
	# Input.parse_input_event window->viewport stretch is 1:1.
	var prev_win_size := tree.root.size
	tree.root.size = Vector2i(960, 540)
	await tree.process_frame
	r.expect(TouchControls.resolve_active("on", false), "forced On activates without touch")
	r.expect(not TouchControls.resolve_active("off", true), "Off stays inactive even after touch")
	r.expect(TouchControls.resolve_active("auto", true), "Auto activates on first real touch")
	r.expect(not ProjectSettings.get_setting("input_devices/pointing/emulate_mouse_from_touch", true), "touch-to-mouse emulation disabled")
	r.expect(not ProjectSettings.get_setting("input_devices/pointing/emulate_touch_from_mouse", true), "mouse-to-touch emulation disabled")
	r.expect_eq(int(ProjectSettings.get_setting("display/window/handheld/orientation", -1)), int(DisplayServer.SCREEN_SENSOR_LANDSCAPE), "handheld orientation is sensor-landscape")
	var preset_text := FileAccess.get_file_as_string("res://export_presets.cfg")
	r.expect(preset_text.contains("viewport-fit=cover") and preset_text.contains("overscroll-behavior:none") and preset_text.contains("orientation:portrait"), "Pages export head_include carries safe-area + rotate rules")
	var preview_text := FileAccess.get_file_as_string("res://tools/web_shell.html")
	r.expect(preview_text.contains("viewport-fit=cover") and preview_text.contains("overscroll-behavior: none") and preview_text.contains("orientation: portrait"), "preview web shell carries safe-area + rotate rules")

	# Layout non-overlap across UI scales and notched safe areas.
	var vp := Vector2(960, 540)
	for scale_f in [1.0, 1.25, 1.5]:
		for insets in [Vector4(14, 14, 14, 14), Vector4(48, 14, 48, 24)]:
			var lay := TouchControls.button_layout(vp, scale_f, true, insets)
			var names: Array[StringName] = [&"cut", &"rescue", &"sonar", &"ship"]
			var bounds_ok := true
			for a in range(names.size()):
				var ia: Dictionary = lay[String(names[a])]
				var ca: Vector2 = ia["center"]
				var ra: float = ia["radius"]
				if ca.x - ra < insets.x or ca.x + ra > vp.x - insets.z or ca.y + ra > vp.y - insets.w or ca.y - ra < 236.0:
					bounds_ok = false
				if (lay["stick_zone"] as Rect2).grow(ra).has_point(ca):
					bounds_ok = false
				for b in range(a + 1, names.size()):
					var ib: Dictionary = lay[String(names[b])]
					if ca.distance_to(ib["center"] as Vector2) <= ra + float(ib["radius"]):
						bounds_ok = false
			r.expect(bounds_ok, "scale %.2f insets %s buttons clear each other, HUD & stick zone" % [scale_f, insets])
	var pause_r: Rect2 = TouchControls.button_layout(vp, 1.5, true)["pause"]
	r.expect(not pause_r.intersects(Rect2(16, 123, 424, 14)) and not pause_r.intersects(Rect2(736, 14, 208, 220)), "pause pill clear of surge strip and minimap")

	# Profile sanitization of new touch settings.
	var save_path := "user://_test_touch_%d.json" % Time.get_ticks_usec()
	var save := ProfileSave.new(save_path)
	save.delete_files()
	save.data = {"settings": {"touch_mode": "sideways", "touch_scale": 9.0, "seen_intro": true}}
	save.save_to_disk()
	save.load_from_disk()
	r.expect_eq(String(save.settings()["touch_mode"]), "auto", "invalid touch_mode sanitized to auto")
	r.expect_near(float(save.settings()["touch_scale"]), 1.5, 0.0001, "touch_scale clamped to 1.5")

	# Live expedition scene: real InputEventScreenTouch / Drag pipeline.
	var packed := ResourceLoader.load("res://presentation/expedition_scene.tscn", "PackedScene") as PackedScene
	var node := packed.instantiate() as ExpeditionController
	node.defer_standalone = true
	tree.root.add_child(node)
	var cfg := CampaignCatalog.mission_for_stage(1).to_run_config(&"kestrel", &"standard", {})
	cfg.mode = &"quick"
	cfg.allowed_ships = [&"kestrel", &"morrow", &"flint"]
	node.launch(cfg, false)
	node.apply_touch_settings("auto", 1.25)
	for _i in range(3):
		await tree.process_frame
	var tc := node.touch_controls
	var sim := node.sim
	r.expect(not tc.active, "auto starts hidden on headless desktop before touch")

	# Touch on top-left status panel activates Auto mode but must NOT steer.
	_tap_touch(tree, 9, Vector2(100, 60))
	await tree.process_frame
	r.expect(tc.active, "first real touch activates Auto mode")
	r.expect(tc.stick_vector() == Vector2.ZERO, "touch on HUD panel does not engage stick")

	var lay := tc.layout()
	var origin := Vector2(140, 400)
	var radius: float = lay["stick_radius"]
	_send_touch(tree, true, 0, origin)
	_send_drag(tree, 0, origin + Vector2(5.0, 0.0))
	r.expect(tc.stick_vector() == Vector2.ZERO, "stick deadzone filters micro-jitter")
	_send_drag(tree, 0, origin + Vector2(200.0, -200.0))
	var diag := tc.stick_vector()
	r.expect_near(diag.length(), 1.0, 0.0001, "diagonal touch clamped to unit length")
	r.expect_near(diag.normalized().dot(Vector2(1, -1).normalized()), 1.0, 0.001, "diagonal direction preserved")

	# Hold CUT with second finger while steering with first.
	var cut_c: Vector2 = lay["cut"]["center"]
	_send_touch(tree, true, 1, cut_c)
	_send_drag(tree, 0, origin + Vector2(radius, 0.0))
	for _i in range(4):
		await tree.physics_frame
	r.expect(sim.cutter_active, "second finger holds CUT while first steers")
	r.expect(sim.ship_velocity.x > 30.0, "ship accelerates from virtual stick during CUT")

	# Sliding CUT finger off button releases cutter without dropping steering.
	_send_drag(tree, 1, cut_c + Vector2(160.0, 0.0))
	await tree.physics_frame
	r.expect(not sim.cutter_active, "sliding off CUT stops cutter immediately")
	r.expect(tc.stick_vector().x > 0.9, "steering finger unaffected by CUT slide-off")
	_send_touch(tree, false, 0, origin + Vector2(radius, 0.0))
	_send_touch(tree, false, 1, cut_c)
	await tree.physics_frame
	r.expect(tc.stick_vector() == Vector2.ZERO, "releasing steering finger zeroes thrust")

	# Focus loss (browser tab switch / notification shade) drops stick + CUT.
	_send_touch(tree, true, 10, origin)
	_send_drag(tree, 10, origin + Vector2(radius, 0.0))
	_send_touch(tree, true, 11, cut_c)
	tc.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	r.expect(tc.stick_vector() == Vector2.ZERO and not tc.is_button_held(&"cut"), "focus-out cancels all held touch inputs")

	# Contextual edge buttons: SHIP at dock, SONAR, RESCUE latch once.
	_tap_touch(tree, 2, (tc.layout()["ship"] as Dictionary)["center"])
	await tree.physics_frame
	r.expect_eq(sim.stats.ship_id, &"morrow", "SHIP button cycles loadout at dock")
	_tap_touch(tree, 2, (tc.layout()["sonar"] as Dictionary)["center"])
	await tree.physics_frame
	r.expect(sim.sonar_cooldown_left > 0.0, "SONAR button triggers sonar pulse")
	var one := tc.merge_command(SimCommand.new())
	var two := tc.merge_command(SimCommand.new())
	r.expect(not one.interact_pressed and not two.interact_pressed, "latched flags consumed cleanly")
	tc.handle_touch(true, 3, (tc.layout()["rescue"] as Dictionary)["center"])
	var latched_a := tc.merge_command(SimCommand.new())
	var latched_b := tc.merge_command(SimCommand.new())
	tc.handle_touch(false, 3, (tc.layout()["rescue"] as Dictionary)["center"])
	r.expect(latched_a.interact_pressed and not latched_b.interact_pressed, "BOARD tap emits interact exactly once")

	# Pause pill + fresh-press overlay safety (drag from Resume to Restart must not fire).
	_tap_touch(tree, 4, (tc.layout()["pause"] as Rect2).get_center())
	await tree.process_frame
	r.expect(sim.paused, "PAUSE pill pauses simulation")
	# Post-transition overlay lock ignores the finger that triggered pause until lift.
	if node.hud.overlay_locked:
		var locked_resume: Rect2 = HUD.pause_regions(960, 540, false, false)[0]["rect"]
		_tap_touch(tree, 12, locked_resume.get_center())
		await tree.process_frame
		r.expect(sim.paused, "overlay transition lock blocks accidental instant resume")
	await tree.create_timer(0.6).timeout
	await tree.process_frame
	var pregions := HUD.pause_regions(960, 540, false, false)
	var resume_r: Rect2 = pregions[0]["rect"]
	var restart_r: Rect2 = pregions[1]["rect"]
	_send_touch(tree, true, 5, resume_r.get_center())
	_send_drag(tree, 5, restart_r.get_center())
	_send_touch(tree, false, 5, restart_r.get_center())
	await tree.process_frame
	r.expect(sim.paused, "press on Resume + release on Restart cancels overlay tap")
	_tap_touch(tree, 6, resume_r.get_center())
	await tree.process_frame
	r.expect(not sim.paused, "fresh tap on Resume resumes simulation")

	# Endless boon draft via touch: tap card 1 selects, second tap descends; then Extract.
	var ecfg := CampaignCatalog.build_endless_config(5150, 1, &"kestrel")
	node.launch(ecfg, false)
	node.apply_touch_settings("on", 1.25)
	_clear_sector_by_teleport(node.sim)
	for _i in range(36):
		await tree.process_frame
	r.expect_eq(node.sim.run_state, ExpeditionSim.RunState.SECTOR_CLEARED, "endless sector cleared opens draft")
	var dregions := HUD.draft_regions(960, 540, node.sim.boon_choices.size(), node.sim.config.endless_accrued_salvage, 2)
	var card1: Rect2 = dregions[1]["rect"]
	_tap_touch(tree, 7, card1.get_center())
	await tree.process_frame
	r.expect_eq(node.hud.draft_cursor, 1, "first tap on boon card 2 selects it")
	r.expect_eq(node.sim.run_state, ExpeditionSim.RunState.SECTOR_CLEARED, "first tap does not descend yet")
	_tap_touch(tree, 7, card1.get_center())
	await tree.process_frame
	r.expect_eq(node.sim.config.depth, 2, "second tap on selected boon descends to depth 2")
	r.expect_eq(node.sim.run_state, ExpeditionSim.RunState.ACTIVE, "descend resumes active play")

	_clear_sector_by_teleport(node.sim)
	for _i in range(36):
		await tree.process_frame
	var extract_r: Rect2 = HUD.draft_regions(960, 540, node.sim.boon_choices.size(), node.sim.config.endless_accrued_salvage, 3)[3]["rect"]
	_tap_touch(tree, 8, extract_r.get_center())
	await tree.process_frame
	r.expect_eq(node.sim.run_state, ExpeditionSim.RunState.WON, "Extract button banks salvage and wins run")

	# Full touch-only expedition driven exclusively through TouchControls.
	node.launch(cfg, false)
	node.apply_touch_settings("on", 1.25)
	node.sim.configure_run(_quick_seed_config(42))
	node._sync_after_layout_change(true)
	var touch_won := _touch_autopilot(node, 60 * 220)
	r.expect(touch_won, "touch-only autopilot completes full expedition (safe=%d hull=%.1f t=%.0fs)" % [
		node.sim.delivered_count(), node.sim.hull, node.sim.sim_time
	])
	r.expect_eq(node.sim.validate_invariants(), "", "touch-only expedition invariants")
	r.note("touch-only seed 42 cleared in %.0fs" % node.sim.sim_time)

	node.free()
	node = null
	for _i in range(4):
		await tree.process_frame

	# Command Hub menu touch taps + swipe-cancel protection.
	var hub_packed := ResourceLoader.load("res://main.tscn", "PackedScene") as PackedScene
	var game := hub_packed.instantiate() as DeepreachGame
	game.save_path_override = save_path
	tree.root.add_child(game)
	for _i in range(4):
		await tree.process_frame
	var campaign_tab: Rect2 = game.menu._hotspots[1]["rect"]
	_tap_touch(tree, 0, campaign_tab.get_center())
	await tree.process_frame
	r.expect_eq(game.menu.screen, MenuScreen.Screen.CAMPAIGN, "touch tap opens Campaign tab")
	# show_screen() applies a 0.12 s debounce lock; headless frames are uncapped.
	await tree.create_timer(0.16).timeout
	await tree.process_frame
	await tree.process_frame
	var stage1_rect: Rect2 = game.menu.hotspot_at(Vector2(200, 130))["rect"]
	_send_touch(tree, true, 1, stage1_rect.get_center())
	_send_drag(tree, 1, stage1_rect.get_center() + Vector2(90.0, 60.0))
	_send_touch(tree, false, 1, stage1_rect.get_center() + Vector2(90.0, 60.0))
	await tree.process_frame
	r.expect(game.expedition == null, "swipe off mission card does not launch")
	_tap_touch(tree, 2, stage1_rect.get_center())
	for _i in range(4):
		await tree.physics_frame
	r.expect(game.expedition != null and not game.menu.visible, "clean touch tap on Stage 1 launches expedition")

	# Return to hub via touch pause -> Abandon, then check Settings & Sanctuary taps.
	for _i in range(4):
		await tree.process_frame
	_tap_touch(tree, 3, (game.expedition.touch_controls.layout()["pause"] as Rect2).get_center())
	await tree.process_frame
	r.expect(game.expedition.sim.paused, "hub expedition pauses via touch pill")
	await tree.create_timer(0.6).timeout
	await tree.process_frame
	var abandon_r: Rect2 = HUD.pause_regions(960, 540, true, false)[2]["rect"]
	_tap_touch(tree, 4, abandon_r.get_center())
	for _i in range(4):
		await tree.process_frame
	r.expect(game.expedition == null and game.menu.visible, "touch Abandon returns to Command Hub")

	await tree.create_timer(0.16).timeout
	await tree.process_frame
	var settings_tab: Rect2 = game.menu._hotspots[5]["rect"]
	_tap_touch(tree, 5, settings_tab.get_center())
	await tree.process_frame
	r.expect_eq(game.menu.screen, MenuScreen.Screen.SETTINGS, "touch opens Settings tab")
	await tree.create_timer(0.16).timeout
	await tree.process_frame
	await tree.process_frame
	var touch_row_spot := game.menu.hotspot_at(MenuScreen.settings_row_rect(5).get_center())
	r.expect(not touch_row_spot.is_empty(), "Settings touch-control row has hotspot")
	if not touch_row_spot.is_empty():
		_tap_touch(tree, 6, (touch_row_spot["rect"] as Rect2).get_center())
		await tree.process_frame
		r.expect_eq(String(game.profile.settings()["touch_mode"]), "on", "tapping touch-control row cycles Auto -> On")
		var scale_row_spot := game.menu.hotspot_at(MenuScreen.settings_row_rect(6).get_center())
		_tap_touch(tree, 7, (scale_row_spot["rect"] as Rect2).get_center())
		await tree.process_frame
		r.expect_near(float(game.profile.settings()["touch_scale"]), 1.0, 0.0001, "tapping touch-scale row wraps 1.5 -> 1.0")

	# Sanctuary lagoon tap-to-select swimmer.
	var lagoon := SanctuaryView.new()
	lagoon.size = Vector2(912, 292)
	lagoon.compact = false
	lagoon.set_entries([{
		"uid": "g1", "name": "Testfin", "title": "", "archetype": 0,
		"biome": "lethra", "rescues": 1, "first_rescued_tick": 1, "last_biome": "lethra",
	}])
	lagoon.time = 2.0
	var swimmer_pos: Vector2 = lagoon.swimmer_pose(0, 0)["pos"]
	r.expect_eq(lagoon.select_nearest(swimmer_pos + Vector2(8, -4)), 0, "tapping near lagoon swimmer selects resident")
	r.expect_eq(lagoon.select_nearest(swimmer_pos + Vector2(90, 90)), -1, "tapping empty water does not select")
	lagoon.free()

	game.free()
	game = null
	for _i in range(4):
		await tree.process_frame
	save.delete_files()
	tree.root.size = prev_win_size

static func _quick_seed_config(seed_value: int) -> RunConfig:
	var c := CampaignCatalog.mission_for_stage(1).to_run_config(&"kestrel", &"standard", {})
	c.mode = &"quick"
	c.seed_value = seed_value
	c.hazard_density = 0.0
	c.allowed_ships = [&"kestrel", &"morrow", &"flint"]
	return c

## Drives ExpeditionSim using ONLY TouchControls -> merge_command (no direct cmd).
static func _touch_autopilot(node: ExpeditionController, max_ticks: int) -> bool:
	var tc := node.touch_controls
	tc.mode = "on"
	tc.active = true
	var sim := node.sim
	var lay := tc.layout()
	var origin: Vector2 = lay["stick_hint"]
	var radius: float = lay["stick_radius"]
	var rescue_c: Vector2 = lay["rescue"]["center"]
	var path: Array[Vector2i] = []
	var goal_key := ""
	var replan := 0
	var steering := false

	for _tick in range(max_ticks):
		if sim.run_state != ExpeditionSim.RunState.ACTIVE:
			break
		var target_pos := sim.grid.center(sim.layout.dock)
		var want_interact := false
		var target: WildlifeState = null
		for g in sim.wildlife:
			if sim.can_board(g) and (target == null or sim.ship_position.distance_to(g.position) < sim.ship_position.distance_to(target.position)):
				target = g
		if sim.carried_count() > 0 and (target == null or sim.field_count() == 0 or sim.hull < sim.stats.hull_max * 0.55):
			goal_key = "dock"
			want_interact = sim.at_dock()
		else:
			if target == null:
				break
			target_pos = target.position if target.definition().skittish else target.home_position
			goal_key = "grazer_%d" % target.id
			want_interact = sim.ship_position.distance_to(target.position) <= GameRules.RESCUE_RANGE * 0.85

		if want_interact:
			if steering:
				tc.handle_touch(false, 0, origin, false, true)
				steering = false
			tc.handle_touch(true, 1, rescue_c, false, true)
			tc.handle_touch(false, 1, rescue_c, false, true)
			sim.step_tick(tc.merge_command(SimCommand.new()))
			path.clear()
			replan = 0
			continue

		var here := sim.grid.world_to_cell(sim.ship_position)
		var goal_cell := sim.grid.world_to_cell(target_pos)
		replan -= 1
		if goal_key != String(sim.get_meta("touch_goal", "")) or path.is_empty() or replan <= 0:
			path = _bfs_clear_path(sim.grid, here, goal_cell, sim.gas, sim.stats.gas_threshold, sim)
			sim.set_meta("touch_goal", goal_key)
			replan = 30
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
		var desired := Vector2.ZERO
		if delta.length() > 1.0:
			desired = (delta / (26.0 if path.size() > 1 else 14.0)).limit_length(1.0)
		if not steering:
			tc.handle_touch(true, 0, origin, false, true)
			steering = true
		var phys := Vector2.ZERO
		if desired.length() > 0.001:
			var mag := TouchControls.STICK_DEADZONE + desired.length() * (1.0 - TouchControls.STICK_DEADZONE)
			phys = desired.normalized() * mag * radius
		tc.handle_drag(0, origin + phys, true)
		sim.step_tick(tc.merge_command(SimCommand.new()))
	if steering:
		tc.handle_touch(false, 0, origin, false, true)
	return sim.run_state == ExpeditionSim.RunState.WON


# --- 25. 2.5D world presentation (math, meshes, planner & live switching) ----

static func test_view25_presentation(r: TestRunner, tree: SceneTree) -> void:
	r.begin("2.5D meshes, fog-isolated planner & live view switching")

	# 1) Pure 2D <-> 3D mapping, camera rig, speed FOV, banking & cutaway math.
	var p2 := Vector2(384.5, -122.25)
	r.expect_near(Cavern25Math.to_2d(Cavern25Math.to_3d(p2, 7.5)).distance_to(p2), 0.0, 0.0001, "to_3d/to_2d round trip")
	r.expect_near(Cavern25Math.to_3d(p2, 7.5).y, 7.5, 0.0001, "elevation maps to +Y")
	var yaw_ok := true
	for deg in [0.0, 37.0, 90.0, 145.0, -90.0, -170.0]:
		var a := deg_to_rad(deg)
		var d2 := Vector2.from_angle(a)
		var fwd := Basis(Vector3.UP, Cavern25Math.yaw_for_angle(a)) * Vector3.RIGHT
		if fwd.distance_to(Cavern25Math.dir_to_3d(d2)) > 0.0005:
			yaw_ok = false
	r.expect(yaw_ok, "skiff yaw keeps +X hull nose aligned with 2D heading")

	var ship_p := Vector2(640, 500)
	var head := Vector2(0.8, -0.6)
	var vel := Vector2(120, -40)
	var focus := Cavern25Math.focus_point(ship_p, head, vel)
	r.expect_near(focus.distance_to(ship_p + head * 26.0 + vel * 0.16 + Vector2(0, -34)), 0.0, 0.001, "focus lookahead + north-up framing bias")
	var cam_xf := Cavern25Math.camera_transform(focus)
	var target3 := Cavern25Math.to_3d(focus, Cavern25Math.TARGET_Y)
	var cam_fwd := -cam_xf.basis.z
	r.expect(cam_xf.origin.is_finite() and cam_fwd.is_finite(), "camera transform finite")
	r.expect(cam_xf.origin.y > target3.y + 200.0 and cam_xf.origin.z > target3.z + 150.0, "camera sits above & south of focus")
	r.expect_near(cam_fwd.dot((target3 - cam_xf.origin).normalized()), 1.0, 0.001, "camera looks at focus target")
	r.expect_near(Cavern25Math.fov_for_speed(Vector2.ZERO, 265.0), Cavern25Math.BASE_FOV, 0.0001, "rest FOV")
	r.expect_near(Cavern25Math.fov_for_speed(Vector2(999, 0), 265.0), Cavern25Math.BASE_FOV + 2.5, 0.0001, "full-speed FOV bonus capped at +2.5")
	var bank_r := Cavern25Math.bank_pitch(Vector2(0, 200), Vector2.RIGHT, 265.0)
	var bank_l := Cavern25Math.bank_pitch(Vector2(0, -200), Vector2.RIGHT, 265.0)
	r.expect(bank_r.x * bank_l.x < 0.0 and absf(bank_r.x) <= deg_to_rad(12.0), "bank rolls opposite ways & stays bounded")
	r.expect(Cavern25Math.height_for_material(CavernGrid.Mat.BEDROCK) > Cavern25Math.height_for_material(CavernGrid.Mat.SINTER), "bedrock taller than sinter")
	r.expect(Cavern25Math.height_for_material(CavernGrid.Mat.SINTER) > Cavern25Math.height_for_material(CavernGrid.Mat.SHALE), "sinter taller than shale")
	r.expect_near(Cavern25Math.height_for_material(CavernGrid.Mat.FLOOR), 0.0, 0.0001, "floor has no wall cap")
	r.expect_near(Cavern25Math.cutaway_factor(ship_p + Vector2(0, 56), ship_p), 1.0, 0.001, "foreground wall directly south fully cut away")
	r.expect_near(Cavern25Math.cutaway_factor(ship_p + Vector2(0, -40), ship_p), 0.0, 0.001, "wall north of skiff never cut away")
	r.expect_near(Cavern25Math.cutaway_factor(ship_p + Vector2(160, 56), ship_p), 0.0, 0.001, "lateral wall outside window never cut away")
	r.expect(Cavern25Math.cutaway_height(ship_p + Vector2(0, 56), 26.0, ship_p) <= 6.01, "foreground wall lowers to low curb")
	r.expect_near(Cavern25Math.cutaway_height(ship_p + Vector2(0, -40), 26.0, ship_p), 26.0, 0.001, "background wall keeps full height")

	var la := CavernView.light_sample(Vector2(430, 400), Vector2(400, 400), Vector2.RIGHT, Vector2(100, 100))
	var lb := Cavern25Math.light_sample(Vector2(430, 400), Vector2(400, 400), Vector2.RIGHT, Vector2(100, 100))
	r.expect_near(la, lb, 0.00001, "Classic 2D and 2.5D share exact light_sample law")

	# 2) MeshForge catalog: finiteness, unit normals, index bounds, Godot winding & UVs.
	var box := BoxMesh.new()
	var box_arrays := box.get_mesh_arrays()
	var bv: PackedVector3Array = box_arrays[Mesh.ARRAY_VERTEX]
	var bn: PackedVector3Array = box_arrays[Mesh.ARRAY_NORMAL]
	var bi: PackedInt32Array = box_arrays[Mesh.ARRAY_INDEX]
	var box_sign := (bv[bi[1]] - bv[bi[0]]).cross(bv[bi[2]] - bv[bi[0]]).normalized().dot(bn[bi[0]])
	r.expect_near(box_sign, -1.0, 0.001, "Godot BoxMesh reference front-face cross opposes outward normal")
	var cat := MeshForge.build_catalog()
	r.expect(cat.size() >= 50, "full procedural catalog built (%d meshes)" % cat.size())
	var bad_meshes: Array[String] = []
	var total_tris := 0
	for key: StringName in cat:
		var d: Dictionary = cat[key]
		var v: PackedVector3Array = d["vertices"]
		var n: PackedVector3Array = d["normals"]
		var c: PackedColorArray = d["colors"]
		var uv: PackedVector2Array = d["uvs"]
		var idx: PackedInt32Array = d["indices"]
		var ok := not v.is_empty() and v.size() == n.size() and v.size() == c.size() and v.size() == uv.size() and idx.size() % 3 == 0 and not idx.is_empty()
		total_tris += idx.size() / 3
		for vi in range(v.size()):
			if not v[vi].is_finite() or not n[vi].is_finite() or absf(n[vi].length() - 1.0) > 0.003:
				ok = false
				break
		if key in [&"quad_xy", &"quad_xz", &"gas_quad"]:
			var min_u := 2.0
			var max_u := -1.0
			for q in uv:
				if q.x < -0.001 or q.x > 1.001 or q.y < -0.001 or q.y > 1.001:
					ok = false
				min_u = minf(min_u, q.x)
				max_u = maxf(max_u, q.x)
			if min_u > 0.001 or max_u < 0.999:
				ok = false
		if ok:
			for t in range(0, idx.size(), 3):
				var ia := idx[t]
				var ib2 := idx[t + 1]
				var ic := idx[t + 2]
				if ia < 0 or ib2 < 0 or ic < 0 or ia >= v.size() or ib2 >= v.size() or ic >= v.size():
					ok = false
					break
				var geo := (v[ib2] - v[ia]).cross(v[ic] - v[ia])
				if geo.length_squared() < 1e-10:
					continue
				var avg := n[ia] + n[ib2] + n[ic]
				if avg.length_squared() > 1e-8 and geo.normalized().dot(avg.normalized()) * signf(box_sign) < -0.05:
					ok = false
					break
		var am := MeshForge.to_mesh(d)
		if am.get_surface_count() != 1 or am.get_aabb().size.length() <= 0.0:
			ok = false
		am = null
		if not ok:
			bad_meshes.append(String(key))
	r.expect(bad_meshes.is_empty(), "all %d meshes valid (bad: %s)" % [cat.size(), ", ".join(bad_meshes)])
	for sid in ["kestrel", "morrow", "flint"]:
		r.expect(cat.has(StringName("hull_" + sid)) and cat.has(StringName("canopy_" + sid)), "distinct hull & canopy for %s" % sid)
	for arch in [0, 1, 2]:
		r.expect(cat.has(StringName("animal_body_%d" % arch)) and cat.has(StringName("animal_fin_l_%d" % arch)) and cat.has(StringName("animal_tail_%d" % arch)), "articulated wildlife parts for archetype %d" % arch)

	# 3) Planner fog/memory isolation, damage cracks, hazards, Full/Lite props & gas.
	r.expect_eq(Cavern25Planner.chunk_grid(GameRules.GRID_SIZE), Vector2i(4, 3), "64x48 grid -> 4x3 chunks of 16")
	r.expect_eq(Cavern25Planner.all_chunks(GameRules.GRID_SIZE).size(), 12, "12 chunk coordinates")
	var origin_dirty := Cavern25Planner.chunks_for_origins(Vector2i(-9999, -9999), Vector2i(5, 7), GameRules.SIGHT_RADIUS, GameRules.GRID_SIZE)
	r.expect(origin_dirty.has(Cavern25Planner.chunk_for_cell(Vector2i(5, 7))) and origin_dirty.size() <= 12, "sight-circle dirty set contains origin chunk")

	var walls_fx := {
		Vector2i(6, 6): CavernGrid.Mat.SHALE,
		Vector2i(6, 7): CavernGrid.Mat.SINTER,
		Vector2i(6, 8): CavernGrid.Mat.BEDROCK,
	}
	var layout25 := make_layout(Vector2i(18, 18), Vector2i(4, 7), [Vector2i(9, 7)], true, walls_fx)
	layout25.frost_slicks = [Vector2i(5, 6)] as Array[Vector2i]
	layout25.cinder_fissures = [Vector2i(5, 8)] as Array[Vector2i]
	var psim := make_sim(layout25)
	psim.ship_position = psim.grid.center(Vector2i(4, 7))
	psim.visibility.update(psim.grid, Vector2i(4, 7), GameRules.SIGHT_RADIUS, true)
	var hidden_cell := Vector2i(15, 15)
	r.expect_eq(StringName(Cavern25Planner.cell_state(psim, hidden_cell)["mode"]), &"void", "unexplored cell stays void")
	r.expect_eq(StringName(Cavern25Planner.cell_state(psim, Vector2i(6, 7))["mode"]), &"seen", "visible sinter seen")
	psim.grid.apply_cutter(Vector2i(6, 6), psim.stats.cutter_power, 0.08)
	var damaged_ratio := psim.grid.durability_ratio(Vector2i(6, 6))
	r.expect(damaged_ratio < 1.0 and damaged_ratio > 0.0, "fixture shale partially cut")
	var full_plan := Cavern25Planner.plan_chunk(psim, Vector2i.ZERO, "full", 16)
	var lite_plan := Cavern25Planner.plan_chunk(psim, Vector2i.ZERO, "lite", 16)
	r.expect(not (full_plan[&"crack"] as Array).is_empty(), "seen damaged shale emits 3D crack instance")
	r.expect(not (full_plan[&"frost"] as Array).is_empty() and not (full_plan[&"cinder"] as Array).is_empty(), "seen frost & cinder emit glaze/crack overlays")
	var full_props: int = (full_plan[&"prop_ice"] as Array).size() + (full_plan[&"prop_crystal"] as Array).size() + (full_plan[&"prop_fungal"] as Array).size()
	var lite_props: int = (lite_plan[&"prop_ice"] as Array).size() + (lite_plan[&"prop_crystal"] as Array).size() + (lite_plan[&"prop_fungal"] as Array).size()
	r.expect(full_props > 0 and lite_props == 0, "Full adds biome wall props (%d); Lite omits them (%d)" % [full_props, lite_props])
	r.expect_eq((full_plan[&"wall_shale"] as Array).size(), (lite_plan[&"wall_shale"] as Array).size(), "Full & Lite keep identical wall coverage")

	# Move away so cells become memory, then mutate live out-of-sight terrain/hazards.
	psim.ship_position = psim.grid.center(Vector2i(4, 15))
	psim.visibility.update(psim.grid, Vector2i(4, 15), GameRules.SIGHT_RADIUS, true)
	var mem_idx := psim.grid.index(Vector2i(6, 7))
	if psim.visibility.seen[mem_idx] == 0 and psim.visibility.explored[mem_idx] == 1:
		var memorized := psim.visibility.mapped_material[mem_idx]
		var mem_chunk_before := _view25_plan_digest(Cavern25Planner.plan_chunk(psim, Vector2i.ZERO, "lite", 16))
		psim.grid.set_material(Vector2i(6, 7), CavernGrid.Mat.FLOOR)
		# Also flip a verified unseen wall adjacent to a seen floor (sight-edge AO leak probe).
		var flipped_unseen := false
		for uy in range(2, 16):
			if flipped_unseen:
				break
			for ux in range(2, 16):
				if flipped_unseen:
					break
				var uc := Vector2i(ux, uy)
				var ui := psim.grid.index(uc)
				if psim.visibility.seen[ui] != 0 or not psim.grid.is_solid_cell(uc):
					continue
				for off: Vector2i in [Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT, Vector2i.UP]:
					var nc: Vector2i = uc + off
					var ni := psim.grid.index(nc)
					if psim.visibility.seen[ni] == 1 and psim.grid.material[ni] == CavernGrid.Mat.FLOOR:
						psim.grid.set_material(uc, CavernGrid.Mat.FLOOR)
						flipped_unseen = true
						break
		psim.gas.concentration[mem_idx] = 0.9
		var mem_state := Cavern25Planner.cell_state(psim, Vector2i(6, 7))
		r.expect_eq(StringName(mem_state["mode"]), &"memory", "explored unseen cell uses memory")
		r.expect_eq(int(mem_state["mat"]), int(memorized), "memory keeps mapped_material despite out-of-sight breach")
		r.expect_near(float(mem_state["gas"]), 0.0, 0.00001, "memory never leaks live gas")
		r.expect_eq(_view25_plan_digest(Cavern25Planner.plan_chunk(psim, Vector2i.ZERO, "lite", 16)), mem_chunk_before, "out-of-sight edits do not alter seen-boundary AO or memory chunk plan")
		var mem_frost := Cavern25Planner.cell_state(psim, Vector2i(5, 6))
		if mem_frost["mode"] == &"memory":
			r.expect(not bool(mem_frost["frost"]), "memory floor never leaks frost overlay")
	else:
		r.expect(false, "fixture cell (6,7) should be explored memory from (4,15)")

	var gas_sim := make_sim(make_layout(Vector2i(10, 10), Vector2i(4, 4), [Vector2i(6, 6)], true))
	gas_sim.ship_position = gas_sim.grid.center(Vector2i(4, 4))
	gas_sim.visibility.update(gas_sim.grid, Vector2i(4, 4), GameRules.SIGHT_RADIUS, true)
	var far_i := gas_sim.grid.index(Vector2i(8, 8))
	gas_sim.gas.concentration[far_i] = 0.8
	var hidden_gas := Cavern25Planner.build_gas_surface(gas_sim, 0.5)
	r.expect_eq((hidden_gas["vertices"] as PackedVector3Array).size(), 0, "gas in unseen cells emits zero 3D geometry")
	var gassy_cells := 0
	for cell in [Vector2i(4, 4), Vector2i(5, 4), Vector2i(4, 5)]:
		gas_sim.gas.concentration[gas_sim.grid.index(cell)] = 0.6
		if gas_sim.visibility.seen[gas_sim.grid.index(cell)] == 1:
			gassy_cells += 1
	var gas_data := Cavern25Planner.build_gas_surface(gas_sim, 0.5)
	var gv: PackedVector3Array = gas_data["vertices"]
	var gc_arr: PackedColorArray = gas_data["colors"]
	var gi: PackedInt32Array = gas_data["indices"]
	r.expect_eq(gv.size(), gassy_cells * 9, "indexed gas sheet uses 9 shared verts per gassy seen cell")
	r.expect_eq(gi.size(), gassy_cells * 24, "indexed gas sheet uses 8 tris per gassy seen cell")
	var gas_ok := gassy_cells > 0
	for vi in range(gv.size()):
		if not gv[vi].is_finite() or gv[vi].y < 2.19 or gc_arr[vi].a < -0.0001 or gc_arr[vi].a > 0.7201:
			gas_ok = false
	for t in range(0, gi.size(), 3):
		var cross := (gv[gi[t + 1]] - gv[gi[t]]).cross(gv[gi[t + 2]] - gv[gi[t]])
		if cross.y >= -1e-6:
			gas_ok = false
	r.expect(gas_ok, "gas sheet finite, lifted, alpha-bounded & +Y clockwise wound")

	# 4) Settings & overlay region contracts.
	r.expect_eq(Cavern25Planner.sanitize_view_mode("weird"), "2.5d", "unknown view mode -> 2.5d")
	r.expect_eq(Cavern25Planner.sanitize_view_mode("CLASSIC"), "classic", "classic case-insensitive")
	r.expect_eq(Cavern25Planner.sanitize_detail_mode("ultra"), "auto", "unknown detail -> auto")
	var cyc := Cavern25Planner.cycle_detail_mode(Cavern25Planner.cycle_detail_mode(Cavern25Planner.cycle_detail_mode("auto")))
	r.expect_eq(cyc, "auto", "detail cycle Auto -> Full -> Lite -> Auto")
	r.expect_eq(Cavern25Planner.resolve_detail("full"), "full", "explicit full")
	r.expect_eq(Cavern25Planner.resolve_detail("lite"), "lite", "explicit lite")
	r.expect(Cavern25Planner.resolve_detail("auto") in ["full", "lite"], "auto resolves to full or lite")
	r.expect_eq(Cavern25Planner.particle_cap("full"), 260, "full particle cap 260")
	r.expect_eq(Cavern25Planner.particle_cap("lite"), 110, "lite particle cap 110")

	var vpath := "user://_test_view25_%d.json" % Time.get_ticks_usec()
	var vsave := ProfileSave.new(vpath)
	vsave.delete_files()
	r.expect_eq(String(ProfileSave.defaults()["settings"]["view_mode"]), "2.5d", "default view_mode 2.5d")
	r.expect_eq(String(ProfileSave.defaults()["settings"]["detail_3d"]), "auto", "default detail_3d auto")
	vsave.data = {"settings": {"view_mode": "hologram", "detail_3d": "potato"}}
	vsave.save_to_disk()
	vsave.load_from_disk()
	r.expect_eq(String(vsave.settings()["view_mode"]), "2.5d", "save sanitizes invalid view_mode")
	r.expect_eq(String(vsave.settings()["detail_3d"]), "auto", "save sanitizes invalid detail_3d")
	vsave.update_setting("view_mode", "classic")
	vsave.update_setting("detail_3d", "lite")
	vsave.load_from_disk()
	r.expect_eq(String(vsave.settings()["view_mode"]), "classic", "view_mode persists")
	r.expect_eq(String(vsave.settings()["detail_3d"]), "lite", "detail_3d persists")
	vsave.delete_files()

	var pr_legacy := HUD.pause_regions(960, 540, false, false)
	var pr_25 := HUD.pause_regions(960, 540, true, false, true, "Auto·Full")
	var expected_actions: Array[StringName] = [&"resume", &"retry", &"abandon", &"toggle_mute"]
	for i in range(4):
		r.expect_eq(pr_legacy[i]["action"], expected_actions[i], "legacy pause index %d action preserved" % i)
	r.expect_eq(pr_25[4]["action"], &"toggle_view", "pause [4] toggles view")
	r.expect_eq(pr_25[5]["action"], &"cycle_detail", "pause [5] cycles detail")
	r.expect_eq(pr_25.size(), 9, "9 pause regions (6 renderer/run + 3 camera)")
	r.expect_eq(pr_25[6]["action"], &"cycle_camera", "pause [6] cycles Tactical/Chase")
	r.expect_eq(pr_25[7]["action"], &"zoom_out", "pause [7] zooms out")
	r.expect_eq(pr_25[8]["action"], &"zoom_in", "pause [8] zooms in")
	var card_rect := Rect2(Vector2((960 - HUD.PAUSE_CARD_SIZE.x) * 0.5, (540 - HUD.PAUSE_CARD_SIZE.y) * 0.5), HUD.PAUSE_CARD_SIZE)
	var rects_ok := HUD.PAUSE_CARD_SIZE == Vector2(500, 392)
	for i in range(pr_25.size()):
		var ra: Rect2 = pr_25[i]["rect"]
		if not card_rect.encloses(ra.grow(-0.01)):
			rects_ok = false
		for j in range(i + 1, pr_25.size()):
			if ra.intersects(pr_25[j]["rect"]):
				rects_ok = false
	r.expect(rects_ok, "all 9 pause buttons fit 500x392 card without overlap")
	var srows_ok := MenuScreen.SETTING_ROW_COUNT == 8 and MenuScreen.SETTING_ROW_RESET == 7
	var spanel := Rect2(24, 84, 912, 404)
	for i in range(MenuScreen.SETTING_ROW_COUNT):
		var sr := MenuScreen.settings_row_rect(i)
		if not spanel.encloses(sr):
			srows_ok = false
		for j in range(i + 1, MenuScreen.SETTING_ROW_COUNT):
			if sr.intersects(MenuScreen.settings_row_rect(j)):
				srows_ok = false
	r.expect(srows_ok, "8 Settings rows fit panel without overlap; Reset index 7")

	# 5) Live expedition scene: default 2.5D, sim non-mutation, V key, Pause View/FX, Lite/Full.
	var packed25 := ResourceLoader.load("res://presentation/expedition_scene.tscn", "PackedScene") as PackedScene
	var exp := packed25.instantiate() as ExpeditionController
	exp.defer_standalone = true
	tree.root.add_child(exp)
	var cfg25 := CampaignCatalog.mission_for_stage(5).to_run_config(&"kestrel", &"standard", {})
	cfg25.mode = &"quick"
	cfg25.allowed_ships = [&"kestrel", &"morrow", &"flint"]
	exp.launch(cfg25, false)
	for _i in range(3):
		await tree.process_frame
	var lsim := exp.sim
	r.expect(exp.is_25d() and exp.world_25.visible and not exp.world_view.visible, "2.5D view active by default")
	r.expect(exp.world_25.is_processing() and not exp.world_view.is_processing(), "only active renderer processes")
	r.expect(exp.world_25.camera_3d.current and not exp.camera.enabled, "Camera3D current & Camera2D disabled in 2.5D")
	var snap := exp.world_25.stats_snapshot()
	r.expect_eq(int(snap["meshes"]), cat.size(), "runtime view builds every catalog mesh")
	r.expect(int(snap["chunks"]) > 0 and int(snap["instances"]) > 0, "visible chunks & instances populated")
	r.expect_eq(int(snap["animal_rigs"]), lsim.wildlife.size(), "one 3D rig per wildlife entity")

	var cmd25 := SimCommand.new()
	cmd25.move = Vector2(0.4, 0.5)
	for _t in range(45):
		lsim.step_tick(cmd25)
		cmd25.clear_transients()
	lsim.set_paused(true)
	var tick_before := lsim.tick_count
	var digest_before := lsim.grid.terrain_digest()
	var vis_before := lsim.visibility.seen.duplicate()
	var gas_before := lsim.gas.concentration.duplicate()
	for _i in range(4):
		await tree.process_frame
	r.expect_eq(lsim.tick_count, tick_before, "paused sim tick count untouched by 2.5D frames")
	r.expect_eq(lsim.grid.terrain_digest(), digest_before, "rendering never mutates terrain")
	r.expect_eq(lsim.visibility.seen, vis_before, "rendering never mutates sight field")
	r.expect_eq(lsim.gas.concentration, gas_before, "rendering never mutates gas field")
	r.expect_eq(lsim.validate_invariants(), "", "sim invariants hold under 2.5D rendering")
	lsim.set_paused(false)

	var emissions: Array[Array] = []
	exp.view_settings_changed.connect(func(vm: String, d3: String) -> void: emissions.append([vm, d3]))
	var vkey := InputEventKey.new()
	vkey.physical_keycode = KEY_V
	vkey.keycode = KEY_V
	vkey.pressed = true
	exp._unhandled_input(vkey)
	await tree.process_frame
	r.expect(not exp.is_25d() and exp.world_view.visible and not exp.world_25.visible and exp.camera.enabled, "V switches live to Classic 2D")
	var vrel := InputEventKey.new()
	vrel.physical_keycode = KEY_V
	vrel.keycode = KEY_V
	vrel.pressed = false
	exp._unhandled_input(vrel)

	exp.apply_view_settings("2.5d", "lite", true)
	exp.world_25.burst_at(lsim.ship_position, HUD.MINT, 300, 90.0)
	await tree.process_frame
	r.expect(exp.is_25d() and exp.resolved_detail() == "lite", "switched back to 2.5D Lite")
	r.expect(exp.world_25.particles.size() <= 110, "Lite particle pool trimmed/capped at 110")
	exp.apply_view_settings("2.5d", "full", true)
	exp.world_25.burst_at(lsim.ship_position, HUD.AMBER, 300, 90.0)
	r.expect(exp.world_25.particles.size() <= 260 and int(exp.world_25.stats_snapshot()["particle_cap"]) == 260, "Full particle cap 260")
	r.expect(emissions.size() >= 3, "view_settings_changed emitted for live changes")

	lsim.set_paused(true)
	exp._overlay_lock = 0.0
	var pause_actions := exp.touch_controls.current_overlay_regions()
	r.expect_eq(pause_actions.size(), 9, "touch overlay exposes all 9 pause actions")
	exp._on_touch_overlay_action(pause_actions[4]["action"], 0)
	r.expect(not exp.is_25d() and lsim.paused, "pause View button switches to Classic while staying paused")
	r.expect_eq(exp.detail_3d, "full", "precondition: Full detail before FX tap")
	exp._on_touch_overlay_action(pause_actions[5]["action"], 0)
	r.expect_eq(exp.detail_3d, "lite", "pause FX button cycles Full -> Lite")
	exp._on_touch_overlay_action(pause_actions[5]["action"], 0)
	r.expect_eq(exp.detail_3d, "auto", "second FX tap cycles Lite -> Auto")
	exp._on_touch_overlay_action(&"toggle_view", 0)
	r.expect(exp.is_25d() and lsim.paused, "pause View button returns to 2.5D")
	exp.queue_free()
	await tree.process_frame

	# 6) Hub-managed persistence: V/FX changes write back to ProfileSave & next launch honors them.
	var gpath := "user://_test_view25_hub_%d.json" % Time.get_ticks_usec()
	var game := DeepreachGame.new()
	game.save_path_override = gpath
	game.profile = ProfileSave.new(gpath)
	game.profile.delete_files()
	tree.root.add_child(game)
	game.profile.update_setting("seen_intro", true)
	game.profile.update_setting("view_mode", "classic")
	game.profile.update_setting("detail_3d", "lite")
	game.start_campaign_stage(1)
	for _i in range(3):
		await tree.process_frame
	r.expect(game.expedition != null and not game.expedition.is_25d(), "hub launch honors saved Classic 2D")
	if game.expedition != null:
		game.expedition.toggle_view_mode()
		game.expedition.cycle_detail_3d(1) # lite -> auto
		game.expedition.cycle_detail_3d(1) # auto -> full
		await tree.process_frame
		r.expect_eq(String(game.profile.settings()["view_mode"]), "2.5d", "in-cave V persists view_mode to profile")
		r.expect_eq(String(game.profile.settings()["detail_3d"]), "full", "in-cave FX persists detail_3d to profile")
	game.queue_free()
	await tree.process_frame
	var check_save := ProfileSave.new(gpath)
	check_save.load_from_disk()
	r.expect_eq(String(check_save.settings()["view_mode"]), "2.5d", "persisted view_mode reloads from disk")
	r.expect_eq(String(check_save.settings()["detail_3d"]), "full", "persisted detail_3d reloads from disk")
	check_save.delete_files()
	r.note("%d meshes / %d tris; %d chunks; gas %dx indexed; V & Pause switch verified" % [cat.size(), total_tris, Cavern25Planner.all_chunks(GameRules.GRID_SIZE).size(), gassy_cells])


static func test_zoom25_camera(r: TestRunner, tree: SceneTree) -> void:
	r.begin("2.5D smooth zoom, north-up Chase, adaptive cutaway & pinch")
	var prev_win := tree.root.size
	tree.root.size = Vector2i(960, 540)
	await tree.process_frame

	# 1) Pure preset / zoom / frame math.
	r.expect_eq(Cavern25Math.sanitize_camera_preset(" CHASE "), "chase", "preset sanitized case/whitespace")
	r.expect_eq(Cavern25Math.sanitize_camera_preset("orbit"), "tactical", "unknown preset -> tactical")
	r.expect_eq(Cavern25Math.toggle_camera_preset("tactical"), "chase", "tactical toggles to chase")
	r.expect_eq(Cavern25Math.toggle_camera_preset("chase"), "tactical", "chase toggles to tactical")
	r.expect_near(Cavern25Math.sanitize_zoom(NAN), 1.0, 0.0001, "NaN zoom -> 1.0")
	r.expect_near(Cavern25Math.sanitize_zoom(INF), 1.0, 0.0001, "+Inf zoom -> 1.0")
	r.expect_near(Cavern25Math.sanitize_zoom(-INF), 1.0, 0.0001, "-Inf zoom -> 1.0")
	r.expect_near(Cavern25Math.sanitize_zoom(0.1), 0.85, 0.0001, "zoom clamped low to 0.85")
	r.expect_near(Cavern25Math.sanitize_zoom(9.0), 1.80, 0.0001, "zoom clamped high to 1.80")
	r.expect_near(Cavern25Math.sanitize_zoom(1.234), 1.23, 0.0001, "continuous pinch zoom snapped to 1%")
	r.expect_eq(Cavern25Math.zoom_percent(1.25), 125, "zoom_percent rounds cleanly")
	r.expect_near(Cavern25Math.step_zoom(1.0, 1), 1.05, 0.0001, "+1 step = +5%")
	r.expect_near(Cavern25Math.step_zoom(1.0, -1), 0.95, 0.0001, "-1 step = -5%")
	r.expect_near(Cavern25Math.step_zoom(0.85, -4), 0.85, 0.0001, "step clamps at 0.85")
	r.expect_near(Cavern25Math.step_zoom(1.80, 4), 1.80, 0.0001, "step clamps at 1.80")
	var steps_ok := true
	for st in range(Cavern25Math.ZOOM_MIN_STEPS, Cavern25Math.ZOOM_MAX_STEPS + 1):
		var z := float(st) / 20.0
		if st > Cavern25Math.ZOOM_MIN_STEPS and not is_equal_approx(Cavern25Math.step_zoom(Cavern25Math.step_zoom(z, -1), 1), z):
			steps_ok = false
		if st < Cavern25Math.ZOOM_MAX_STEPS and not is_equal_approx(Cavern25Math.step_zoom(Cavern25Math.step_zoom(z, 1), -1), z):
			steps_ok = false
	r.expect(steps_ok, "all integer 5% steps round-trip symmetrically across 0.85..1.80")

	var base_f := Cavern25Math.frame_for("tactical", 1.0)
	r.expect_near(float(base_f["distance"]), 600.0, 0.00001, "Tactical 100% preserves 600 px distance")
	r.expect_near(float(base_f["pitch_deg"]), 58.0, 0.00001, "Tactical 100% preserves 58 deg pitch")
	r.expect_near(float(base_f["north_bias"]), -34.0, 0.00001, "Tactical 100% preserves -34 px north bias")
	r.expect_near(float(base_f["fov_base"]), 48.0, 0.00001, "Tactical 100% preserves 48 deg FOV")

	var mono_ok := true
	var yaw_roll_ok := true
	var elev_ok := true
	for preset in ["tactical", "chase"]:
		var prev_d := INF
		for st in range(Cavern25Math.ZOOM_MIN_STEPS, Cavern25Math.ZOOM_MAX_STEPS + 1):
			var f := Cavern25Math.frame_for(preset, float(st) / 20.0)
			var d := float(f["distance"])
			var p := float(f["pitch_deg"])
			if d > prev_d + 0.001:
				mono_ok = false
			prev_d = d
			if preset == "tactical" and (d < 319.9 or d > 720.1 or p < 49.9 or p > 60.1):
				mono_ok = false
			if preset == "chase" and (d < 154.9 or d > 340.1 or p < 33.9 or p > 42.1):
				mono_ok = false
			if d * sin(deg_to_rad(p)) < 85.0:
				elev_ok = false
			var focus := Vector2(500, 400)
			var xf := Cavern25Math.camera_transform(focus, d, p)
			var fwd := -xf.basis.z
			# Zero yaw (fwd.x == 0) and zero roll (camera right axis stays horizontal).
			if absf(fwd.x) > 0.0001 or absf(xf.basis.x.y) > 0.0001:
				yaw_roll_ok = false
		var cf := Cavern25Math.frame_for("chase", 1.0)
		if float(cf["distance"]) >= float(base_f["distance"]) or float(cf["pitch_deg"]) >= float(base_f["pitch_deg"]):
			mono_ok = false
	r.expect(mono_ok, "distance decreases monotonically within preset bounds; Chase closer & lower")
	r.expect(elev_ok, "camera elevation stays >=85 px above target (well clear of 26 px caps)")
	r.expect(yaw_roll_ok, "every zoom/preset frame remains strictly north-up with zero roll")

	# 2) Default cutaway bit-parity, north invariance, broadened Chase window & ray clearance.
	r.expect(Cavern25Math.cutaway_window_for(58.0) == Vector2(84, 132), "58 deg window equals legacy (84,132)")
	var ship := Vector2(640, 500)
	var parity_max := 0.0
	var north_ok := true
	var bounds_h_ok := true
	for look in [Vector2(0, -34), Vector2(-45, -102.4), Vector2(45, 34.4)]:
		var d_cam := Cavern25Math.camera_transform(ship + look).origin
		for dy in range(-40, 160, 4):
			for dx in range(-128, 129, 8):
				var cc := ship + Vector2(dx, dy)
				for bh in [20.0, 23.0, 26.0]:
					var legacy := Cavern25Math.cutaway_height(cc, bh, ship)
					var cam_h := Cavern25Math.cutaway_height_for_camera(cc, bh, ship, 58.0, d_cam)
					parity_max = maxf(parity_max, absf(legacy - cam_h))
					if dy <= 0 and absf(cam_h - bh) > 0.0001:
						north_ok = false
					var ch_cam := Cavern25Math.cutaway_height_for_camera(cc, bh, ship, 34.0, d_cam)
					if ch_cam > bh + 0.0001 or ch_cam < minf(bh, Cavern25Math.MIN_CURB_HEIGHT) - 0.0001:
						bounds_h_ok = false
					if dy <= 0 and absf(ch_cam - bh) > 0.0001:
						north_ok = false
	r.expect_eq(parity_max, 0.0, "default Tactical 100% cutaway matches PR #4 bit-for-bit")
	r.expect(north_ok, "north-of-skiff caps never lower in any preset")
	r.expect(bounds_h_ok, "adaptive height never exceeds base or drops below min(base, 3.5)")

	var chase_f := Cavern25Math.frame_for("chase", 1.0)
	var chase_win := Cavern25Math.cutaway_window_for(float(chase_f["pitch_deg"]))
	r.expect(chase_win.x > 84.0 and chase_win.y > 200.0, "Chase window widens & deepens for near-lens caps")
	var chase_cam := Cavern25Math.camera_transform(ship + Vector2(0, float(chase_f["north_bias"])), chase_f["distance"], chase_f["pitch_deg"]).origin
	var far_south := ship + Vector2(0, 140)
	r.expect_near(Cavern25Math.cutaway_height(far_south, 26.0, ship), 26.0, 0.001, "legacy window leaves +140 px cap at full 26")
	r.expect(Cavern25Math.cutaway_height_for_camera(far_south, 26.0, ship, chase_f["pitch_deg"], chase_cam) <= 6.01, "Chase window lowers +140 px near-lens cap to curb")

	# Synthetic low sightline: full-weight crossing cap clears by >=3 px; near feather blends smoothly.
	var syn_target := Vector3(640, 8.5, 500)
	var syn_cam := Vector3(640, 65.0, 600)
	var syn_cc := Vector2(640, 520)
	var syn_t := (syn_cc.y - syn_target.z) / (syn_cam.z - syn_target.z)
	var syn_ray_y := lerpf(syn_target.y, syn_cam.y, syn_t)
	var syn_h := Cavern25Math.ray_limited_height(syn_cc, 26.0, syn_target, syn_cam)
	r.expect(syn_ray_y < 26.0 and syn_h <= syn_ray_y - Cavern25Math.RAY_CLEARANCE_MARGIN + 0.01, "ray limiter lowers a crossing 26 px cap below ray - 3 px")
	var feather_cam := Vector3(640, 62.0, 560)
	var feather_h := Cavern25Math.ray_limited_height(Vector2(640, 512), 26.0, syn_target, feather_cam)
	r.expect(feather_h < 25.99 and feather_h > 16.0, "near-feather ray limit blends smoothly without a hard step")
	r.expect_near(Cavern25Math.ray_limited_height(Vector2(640, 560), 26.0, syn_target, syn_cam), 26.0, 0.001, "ray limiter leaves clear caps untouched")

	# Exhaustive valid-cell sightline sweep (cell AABB outside ship collision radius r=9).
	var clear_ok := true
	var min_elev_margin := INF
	for preset in ["tactical", "chase"]:
		for z in [0.85, 1.0, 1.4, 1.8]:
			var f := Cavern25Math.frame_for(preset, z)
			for look in [Vector2(0, -68.4), Vector2(-42, 0), Vector2(42, 68.4)]:
				var fc: Vector2 = ship + look + Vector2(0, float(f["north_bias"]))
				var cam_o := Cavern25Math.camera_transform(fc, f["distance"], f["pitch_deg"]).origin
				var body := Vector3(ship.x, Cavern25Math.HOVER_SHIP + 1.0, ship.y)
				var apron := Vector3(ship.x, 2.0, ship.y + 10.0)
				for dy in range(-32, 220, 16):
					for dx in range(-96, 97, 16):
						var cc := ship + Vector2(dx, dy)
						var closest := Vector2(clampf(ship.x, cc.x - 16, cc.x + 16), clampf(ship.y, cc.y - 16, cc.y + 16))
						if closest.distance_to(ship) < GameRules.SHIP_RADIUS + 0.5:
							continue
						var hn := Cavern25Math.cutaway_height_for_camera(cc, 26.0, ship, f["pitch_deg"], cam_o)
						for tgt: Vector3 in [body, apron]:
							var dz: float = cc.y - tgt.z
							var dzc: float = cam_o.z - tgt.z
							if dz <= 0.0 or dzc < 30.0:
								continue
							var t := dz / dzc
							if t >= 1.0:
								continue
							var xr := lerpf(tgt.x, cam_o.x, t)
							if absf(cc.x - xr) > 16.0:
								continue
							var yr := lerpf(tgt.y, cam_o.y, t)
							min_elev_margin = minf(min_elev_margin, yr - hn)
							if hn > yr + 0.01:
								clear_ok = false
	r.expect(clear_ok and min_elev_margin > 0.0, "all placeable south wall caps clear skiff & apron sightlines (min %.2f px)" % min_elev_margin)

	# 3) Pure pinch ratio & pause focus geometry.
	r.expect_near(TouchControls.pinch_ratio(200, 204), 1.0, 0.0001, "pinch travel <=6 px deadband is neutral")
	r.expect_near(TouchControls.pinch_ratio(200, 206.01), 1.0, 0.001, "pinch ratio continuous at deadband edge")
	r.expect_near(TouchControls.pinch_ratio(200, 306), 1.5, 0.0001, "spread pinch scales zoom up")
	r.expect_near(TouchControls.pinch_ratio(200, 94), 0.5, 0.0001, "close pinch scales zoom down")
	r.expect_near(TouchControls.pinch_ratio(10, 100), 1.0, 0.0001, "tiny initial span guarded")
	r.expect_near(TouchControls.pinch_ratio(200, 2000), 2.5, 0.0001, "pinch ratio clamped high")
	r.expect_near(TouchControls.pinch_ratio(200, 0), 0.4, 0.0001, "pinch ratio clamped low")

	var preg := HUD.pause_regions(960, 540, true, false, true, "Auto·Full", "Tactical", 100)
	r.expect_eq(HUD.move_pause_focus(preg, 0, Vector2.UP), 6, "pause Up from Resume focuses Cam")
	r.expect_eq(HUD.move_pause_focus(preg, 6, Vector2.UP), 4, "pause Up from Cam focuses View")
	r.expect_eq(HUD.move_pause_focus(preg, 6, Vector2.RIGHT), 7, "pause Right from Cam focuses Zoom -")
	r.expect_eq(HUD.move_pause_focus(preg, 7, Vector2.RIGHT), 8, "pause Right from Zoom - focuses Zoom +")
	r.expect_eq(HUD.move_pause_focus(preg, 8, Vector2.RIGHT), 6, "pause Right at row end wraps to Cam")
	r.expect_eq(HUD.move_pause_focus(preg, 6, Vector2.DOWN), 0, "pause Down from Cam returns to Resume")
	var preg_2d := HUD.pause_regions(960, 540, true, false, false)
	r.expect_eq(HUD.move_pause_focus(preg_2d, 0, Vector2.UP), 4, "Classic 2D focus skips disabled 2.5D-only camera row")
	r.expect(not bool(preg_2d[6]["enabled"]) and not bool(preg_2d[7]["enabled"]) and not bool(preg_2d[8]["enabled"]), "Classic 2D marks camera buttons disabled")

	# 4) ProfileSave sanitization & round-trip for camera_25d / zoom_25d.
	var zpath := "user://_test_zoom25_%d.json" % Time.get_ticks_usec()
	var zsave := ProfileSave.new(zpath)
	zsave.delete_files()
	var defs: Dictionary = ProfileSave.defaults()["settings"]
	r.expect_eq(String(defs["camera_25d"]), "tactical", "default camera_25d tactical")
	r.expect_near(float(defs["zoom_25d"]), 1.0, 0.0001, "default zoom_25d 1.0")
	zsave.data = {"settings": {"camera_25d": "orbit", "zoom_25d": 99.0}}
	zsave.save_to_disk()
	zsave.load_from_disk()
	r.expect_eq(String(zsave.settings()["camera_25d"]), "tactical", "save sanitizes bad preset")
	r.expect_near(float(zsave.settings()["zoom_25d"]), 1.80, 0.0001, "save clamps zoom high")
	zsave.data = {"settings": {"camera_25d": "CHASE", "zoom_25d": NAN}}
	zsave.save_to_disk()
	zsave.load_from_disk()
	r.expect_eq(String(zsave.settings()["camera_25d"]), "chase", "save normalizes preset case")
	r.expect_near(float(zsave.settings()["zoom_25d"]), 1.0, 0.0001, "save guards NaN zoom")
	zsave.data = {"settings": {"view_mode": "2.5d"}}
	zsave.save_to_disk()
	zsave.load_from_disk()
	r.expect_eq(String(zsave.settings()["camera_25d"]), "tactical", "pre-zoom save defaults preset")
	r.expect_near(float(zsave.settings()["zoom_25d"]), 1.0, 0.0001, "pre-zoom save defaults zoom")
	zsave.data = {"settings": {"camera_25d": "chase", "zoom_25d": 1.25}}
	zsave.save_to_disk()
	zsave.load_from_disk()
	r.expect_eq(String(zsave.settings()["camera_25d"]), "chase", "save round-trips chase")
	r.expect_near(float(zsave.settings()["zoom_25d"]), 1.25, 0.0001, "save round-trips zoom")
	zsave.delete_files()

	# 5) Live scene: wheel, +/-/0/C keys, smoothed Camera3D glide, Classic no-op, paused non-mutation.
	var packed := ResourceLoader.load("res://presentation/expedition_scene.tscn", "PackedScene") as PackedScene
	var exp := packed.instantiate() as ExpeditionController
	exp.defer_standalone = true
	tree.root.add_child(exp)
	var cfg := CampaignCatalog.mission_for_stage(1).to_run_config(&"kestrel", &"standard", {})
	cfg.mode = &"quick"
	exp.launch(cfg, false)
	exp.apply_touch_settings("auto", 1.25)
	for _i in range(3):
		await tree.process_frame
	exp._overlay_lock = 0.0
	var lsim := exp.sim
	var w25 := exp.world_25
	var snap0 := w25.stats_snapshot()
	r.expect_near(float(snap0["distance"]), 600.0, 0.05, "launch snaps Tactical 100% distance")
	r.expect_near(float(snap0["pitch_deg"]), 58.0, 0.05, "launch snaps Tactical 100% pitch")

	_send_wheel(tree, MOUSE_BUTTON_WHEEL_UP)
	_send_wheel(tree, MOUSE_BUTTON_WHEEL_UP)
	await tree.process_frame
	r.expect_near(exp.zoom_25d, 1.10, 0.0001, "two wheel-up notches zoom to 110%")
	_send_wheel(tree, MOUSE_BUTTON_WHEEL_DOWN)
	await tree.process_frame
	r.expect_near(exp.zoom_25d, 1.05, 0.0001, "wheel-down steps back to 105%")
	_send_key(tree, KEY_EQUAL)
	await tree.process_frame
	r.expect_near(exp.zoom_25d, 1.10, 0.0001, "= / + key zooms in 5%")
	_send_key(tree, KEY_MINUS)
	await tree.process_frame
	r.expect_near(exp.zoom_25d, 1.05, 0.0001, "- key zooms out 5%")
	_send_key(tree, KEY_0)
	await tree.process_frame
	r.expect_near(exp.zoom_25d, 1.0, 0.0001, "0 resets zoom to 100%")
	_send_wheel(tree, MOUSE_BUTTON_WHEEL_UP, 0.5)
	await tree.process_frame
	r.expect_near(exp.zoom_25d, 1.0, 0.0001, "fractional trackpad wheel 0.5 accumulates without a jump")
	_send_wheel(tree, MOUSE_BUTTON_WHEEL_UP, 0.5)
	await tree.process_frame
	r.expect_near(exp.zoom_25d, 1.05, 0.0001, "second 0.5 wheel tick completes one 5% step")
	_send_key(tree, KEY_0)
	await tree.process_frame
	_send_key(tree, KEY_EQUAL)
	await tree.process_frame
	var dist_before_glide := float(w25.stats_snapshot()["distance"])
	for _i in range(3):
		await tree.process_frame
	var dist_mid_glide := float(w25.stats_snapshot()["distance"])
	r.expect(dist_before_glide > 580.0 and dist_mid_glide < dist_before_glide and dist_mid_glide > 572.0, "zoom glides smoothly instead of snapping (%.2f -> %.2f)" % [dist_before_glide, dist_mid_glide])

	_send_key(tree, KEY_C)
	await tree.process_frame
	r.expect_eq(exp.camera_25d, "chase", "C toggles into north-up Chase")
	r.expect_eq(exp.hud.camera_label, "Chase", "HUD camera readout updates to Chase")
	r.expect(float(w25.stats_snapshot()["distance"]) > 400.0, "Chase switch begins gliding from current distance")
	await tree.create_timer(0.85).timeout
	await tree.process_frame
	var chase_snap := w25.stats_snapshot()
	r.expect(absf(float(chase_snap["distance"]) - 275.0 / 1.05) < 3.0 and absf(float(chase_snap["pitch_deg"]) - float(Cavern25Math.frame_for("chase", 1.05)["pitch_deg"])) < 0.3, "Chase glide converges to target distance & pitch")
	r.expect(w25.camera_3d.current, "Camera3D remains current after preset switch")

	# Paused sim state is bit-identical across zoom/preset changes & rendered frames.
	exp._set_paused(true)
	var tick0 := lsim.tick_count
	var terr0 := lsim.grid.terrain_digest()
	var seen0 := lsim.visibility.seen.duplicate()
	var gas0 := lsim.gas.concentration.duplicate()
	var hull0 := lsim.hull
	var pos0 := lsim.ship_position
	r.expect_eq(exp.hud.pause_cursor, 0, "opening pause defaults focus to Resume")
	# Keyboard/gamepad focus: Up -> Cam [6], E activates Chase->Tactical while staying paused.
	await _tap_action(tree, &"ui_up")
	r.expect_eq(exp.hud.pause_cursor, 6, "ui_up moves pause focus to Cam")
	await _tap_action(tree, &"rescue")
	r.expect_eq(exp.camera_25d, "tactical", "E/A activates focused Cam button")
	r.expect(lsim.paused, "activating Cam keeps expedition paused")
	await _tap_action(tree, &"ui_right")
	r.expect_eq(exp.hud.pause_cursor, 7, "ui_right moves pause focus from Cam to Zoom -")
	await _tap_action(tree, &"rescue")
	r.expect_near(exp.zoom_25d, 1.0, 0.0001, "E/A on focused Zoom - steps 105% -> 100% while paused")
	exp._on_touch_overlay_action(&"zoom_in", 0)
	exp._on_touch_overlay_action(&"zoom_in", 0)
	r.expect_near(exp.zoom_25d, 1.10, 0.0001, "Pause Zoom + works live while paused")
	var dpad_bound := false
	for ie in InputMap.action_get_events(&"ui_up"):
		if ie is InputEventJoypadButton and (ie as InputEventJoypadButton).button_index == JOY_BUTTON_DPAD_UP:
			dpad_bound = true
	r.expect(dpad_bound, "ui_up retains D-pad Up binding for controller pause focus")
	exp.touch_controls.current_overlay_regions()
	for _i in range(6):
		await tree.process_frame
	r.expect_eq(lsim.tick_count, tick0, "paused tick_count unchanged by camera input")
	r.expect_eq(lsim.grid.terrain_digest(), terr0, "terrain digest unchanged by camera input")
	r.expect_eq(lsim.visibility.seen, seen0, "sight field unchanged by camera input")
	r.expect_eq(lsim.gas.concentration, gas0, "gas field unchanged by camera input")
	r.expect_near(lsim.hull, hull0, 0.0001, "hull unchanged by camera input")
	r.expect_eq(lsim.ship_position, pos0, "ship position unchanged by camera input")
	# Default focus Resume + E still resumes immediately.
	exp.hud.pause_cursor = 0
	await _tap_action(tree, &"rescue")
	r.expect(not lsim.paused, "default pause focus + E resumes immediately")

	# Classic 2D: camera inputs are strict no-ops.
	exp.toggle_view_mode()
	var classic_z := exp.zoom_25d
	var classic_p := exp.camera_25d
	_send_wheel(tree, MOUSE_BUTTON_WHEEL_UP)
	_send_key(tree, KEY_EQUAL)
	_send_key(tree, KEY_C)
	await tree.process_frame
	r.expect(not exp.is_25d() and is_equal_approx(exp.zoom_25d, classic_z) and exp.camera_25d == classic_p, "Classic 2D ignores wheel, + and C")
	exp.toggle_view_mode()
	exp.apply_camera_settings("tactical", 1.0, true, false)
	exp._set_paused(false)
	exp._overlay_lock = 0.0
	Input.flush_buffered_events()
	await tree.process_frame

	# 6) Live touch: steer + CUT never pinches; two world fingers pinch without stick jumps.
	var tc := exp.touch_controls
	_tap_touch(tree, 40, Vector2(480, 300))
	await tree.process_frame
	tc.cancel_all()
	r.expect(tc.active, "touch mode active for pinch test")
	var lay := tc.layout()
	var s_origin := Vector2(140, 400)
	var cut_c: Vector2 = lay["cut"]["center"]
	var starts := [0]
	var ends := [0]
	tc.pinch_started.connect(func() -> void: starts[0] += 1)
	tc.pinch_ended.connect(func() -> void: ends[0] += 1)

	tc.handle_touch(true, 20, s_origin)
	tc.handle_drag(20, s_origin + Vector2(50, 0))
	tc.handle_touch(true, 21, cut_c)
	r.expect(not tc.is_pinching() and tc.stick_vector().x > 0.5 and tc.is_button_held(&"cut"), "steer + CUT two-thumb play does not trigger pinch")
	r.expect_near(exp.zoom_25d, 1.0, 0.0001, "steer + CUT leaves zoom unchanged")
	tc.handle_touch(false, 20, s_origin)
	tc.handle_touch(false, 21, cut_c)

	var p_a := Vector2(180, 380)
	var p_b := Vector2(380, 380)
	tc.handle_touch(true, 22, p_a)
	tc.handle_drag(22, p_a + Vector2(30, 0))
	r.expect(tc.stick_vector().length() > 0.1, "first finger steers before second lands")
	tc.handle_drag(22, p_a) # exact 200 px span at second-finger touchdown
	tc.handle_touch(true, 23, p_b)
	r.expect(tc.is_pinching() and starts[0] == 1, "second non-button finger starts one pinch")
	r.expect_eq(tc.stick_vector(), Vector2.ZERO, "pinch releases floating stick cleanly")
	p_a = Vector2(180, 380)
	tc.handle_drag(23, p_b + Vector2(40, 0)) # span 200 -> 240: (200 + 34)/200 = 1.17
	r.expect_near(exp.zoom_25d, 1.17, 0.0001, "pinch spread updates zoom live to 117%")
	tc.handle_drag(22, p_a - Vector2(20, 0)) # span 260: (200 + 54)/200 = 1.27
	r.expect_near(exp.zoom_25d, 1.27, 0.0001, "moving either pinch finger updates ratio from baseline")
	r.expect_eq(tc.merge_command(SimCommand.new()).move, Vector2.ZERO, "merged move command is zero during pinch")
	tc.handle_drag(22, p_a)
	tc.handle_drag(23, p_b + Vector2(3, 0)) # span 203 within 6 px deadband -> back to 100%
	r.expect_near(exp.zoom_25d, 1.0, 0.0001, "returning span inside deadband restores baseline zoom")
	tc.handle_touch(false, 23, p_b + Vector2(3, 0))
	r.expect(not tc.is_pinching() and ends[0] == 1, "lifting one pinch finger ends gesture once")
	tc.handle_drag(22, Vector2(80, 380))
	r.expect_eq(tc.stick_vector(), Vector2.ZERO, "remaining finger cannot snap steering after pinch")
	tc.handle_touch(false, 22, Vector2(80, 380))
	tc.handle_touch(true, 22, s_origin)
	tc.handle_drag(22, s_origin + Vector2(40, 0))
	r.expect(tc.stick_vector().x > 0.3, "fresh press after pinch steers normally")
	tc.handle_touch(false, 22, s_origin)

	# Focus loss mid-pinch cancels cleanly and emits pinch_ended exactly once.
	var z_before_focus := exp.zoom_25d
	tc.handle_touch(true, 24, p_a)
	tc.handle_touch(true, 25, p_b)
	tc.handle_drag(25, p_b + Vector2(30, 0))
	r.expect(tc.is_pinching(), "second pinch active before focus loss")
	var ends_before: int = ends[0]
	tc.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	r.expect(not tc.is_pinching() and ends[0] == ends_before + 1, "focus-out ends active pinch once")
	r.expect_eq(tc.stick_vector(), Vector2.ZERO, "focus-out leaves zero stick")
	r.expect(exp.zoom_25d >= z_before_focus, "focus-out keeps last valid zoom")

	exp.queue_free()
	await tree.process_frame

	# 7) Hub-managed launch restore, single-write debounce & flush-on-exit persistence.
	var gpath := "user://_test_zoom25_hub_%d.json" % Time.get_ticks_usec()
	var game := DeepreachGame.new()
	game.save_path_override = gpath
	game.profile = ProfileSave.new(gpath)
	game.profile.delete_files()
	tree.root.add_child(game)
	game.profile.update_setting("seen_intro", true)
	game.profile.update_setting("view_mode", "2.5d")
	game.profile.update_setting("camera_25d", "chase")
	game.profile.update_setting("zoom_25d", 1.25)
	game.start_campaign_stage(1)
	for _i in range(3):
		await tree.process_frame
	r.expect(game.expedition != null, "hub expedition launched")
	if game.expedition != null:
		var gexp := game.expedition
		gexp._overlay_lock = 0.0
		r.expect_eq(gexp.camera_25d, "chase", "launch restores saved Chase preset")
		r.expect_near(gexp.zoom_25d, 1.25, 0.0001, "launch restores saved 125% zoom")
		r.expect_near(float(gexp.world_25.stats_snapshot()["distance"]), 220.0, 0.5, "launch snaps restored framing (275 / 1.25)")
		var saves: Array[Array] = []
		gexp.camera_settings_changed.connect(func(p: String, z: float) -> void: saves.append([p, z]))
		gexp.adjust_zoom(1)
		gexp.adjust_zoom(1)
		gexp.adjust_zoom(1)
		gexp.adjust_zoom(1)
		r.expect_near(gexp.zoom_25d, 1.45, 0.0001, "burst of 4 zoom steps applies live immediately")
		r.expect_eq(saves.size(), 0, "burst does not write synchronously per step")
		await tree.create_timer(ExpeditionController.CAMERA_SAVE_DEBOUNCE + 0.15).timeout
		await tree.process_frame
		r.expect_eq(saves.size(), 1, "burst coalesces into one debounced commit")
		r.expect_near(float(game.profile.settings()["zoom_25d"]), 1.45, 0.0001, "debounced commit writes zoom to profile")
		gexp.adjust_zoom(-1) # 1.40, then exit before debounce fires
		game.return_to_hub()
		r.expect_eq(saves.size(), 2, "hub exit flushes pending zoom exactly once")
	game.queue_free()
	await tree.process_frame
	var reload := ProfileSave.new(gpath)
	reload.load_from_disk()
	r.expect_eq(String(reload.settings()["camera_25d"]), "chase", "reloaded profile keeps Chase")
	r.expect_near(float(reload.settings()["zoom_25d"]), 1.40, 0.0001, "reloaded profile keeps flushed 140% zoom")
	reload.delete_files()

	tree.root.size = prev_win
	r.note("default parity 0.0; sightline margin >= %.2f px; wheel/keys/C/0, pinch & debounced save verified" % min_elev_margin)


static func _send_wheel(tree: SceneTree, button: MouseButton, factor: float = 1.0) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = button
	ev.pressed = true
	ev.factor = factor
	ev.position = Vector2(480, 300)
	ev.global_position = ev.position
	Input.parse_input_event(ev)
	var rel := InputEventMouseButton.new()
	rel.button_index = button
	rel.pressed = false
	rel.position = ev.position
	rel.global_position = ev.position
	Input.parse_input_event(rel)
	Input.flush_buffered_events()


static func _send_key(tree: SceneTree, keycode: Key) -> void:
	var ev := InputEventKey.new()
	ev.keycode = keycode
	ev.physical_keycode = keycode
	ev.pressed = true
	Input.parse_input_event(ev)
	Input.flush_buffered_events()
	var rel := InputEventKey.new()
	rel.keycode = keycode
	rel.physical_keycode = keycode
	rel.pressed = false
	Input.parse_input_event(rel)
	Input.flush_buffered_events()


static func _tap_action(tree: SceneTree, action: StringName) -> void:
	Input.action_press(action)
	await tree.physics_frame
	await tree.physics_frame
	Input.action_release(action)
	await tree.physics_frame


static func _view25_plan_digest(plan: Dictionary) -> String:
	var parts: Array[String] = []
	for key in Cavern25Planner.BUCKET_KEYS:
		var items: Array = plan[key]
		for item: Dictionary in items:
			var xf: Transform3D = item["transform"]
			var col: Color = item["color"]
			parts.append("%s:%s:%.3f,%.3f,%.3f:%.4f,%.4f,%.4f,%.4f" % [
				String(key), str(item["cell"]), xf.origin.x, xf.origin.y, xf.origin.z, col.r, col.g, col.b, col.a
			])
	var joined := "|".join(parts)
	return "%d#%s" % [parts.size(), joined.sha256_text().left(16)]
