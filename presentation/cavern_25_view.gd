class_name Cavern25View
extends Node3D
## True 3D ("2.5D") world presentation for ExpeditionSim on the XZ gameplay plane.
## Reads simulation state without mutating it; uses built-in StandardMaterial3D
## and real omni/spot/directional lights (no custom GLSL, no shadow maps) so the
## exact same scenes/resources run on desktop and the single-threaded HTML5 export.

const DOCK_ACCENT := CavernView.DOCK_ACCENT
const VENT_COLOR := CavernView.VENT_COLOR
const POD_COLOR := CavernView.POD_COLOR
const POD_CORE := CavernView.POD_CORE
const MAX_EVENT_RINGS := 14
const MAX_CHEVRONS := 12

var sim: ExpeditionSim
var visual_time: float = 0.0
var detail_mode: String = "auto"
var resolved_detail: String = "full"
var particles: Array[Dictionary] = []
var rings: Array[Dictionary] = []
var shake_offset: Vector2 = Vector2.ZERO

var camera_3d: Camera3D
var _env: Environment
var _key_light: DirectionalLight3D
var _ship_omni: OmniLight3D
var _ship_spot: SpotLight3D
var _dock_omni: OmniLight3D

var _meshes: Dictionary = {}
var _mats: Dictionary = {}
var _radial_tex: GradientTexture2D
var _caustic_tex: ImageTexture
var _caustic_mat: StandardMaterial3D
var _caustic_node: MeshInstance3D
var _abyss_node: MeshInstance3D
var _abyss_mat: StandardMaterial3D

# Chunk state: coord -> {"root": Node3D, "mmi": {bucket: MultiMeshInstance3D},
#   "walls": Array[{mm, index, center, height, scale}]}
var _chunks: Dictionary = {}
var _last_vis_rev: int = -1
var _last_origin := Vector2i(-9999, -9999)
var _last_gas_step: int = -1
var _last_biome_id: StringName = &""
var _last_loadout: StringName = &""
var _damage_marks: Dictionary = {}
var _last_cutaway_ship := Vector2(INF, INF)
var _cutaway_updates: int = 0

var _gas_mesh: MeshInstance3D
var _gas_mat: StandardMaterial3D

var _ship_root: Node3D
var _ship_tilt: Node3D
var _ship_canopy_mat: StandardMaterial3D
var _ship_thrusters: Array[MeshInstance3D] = []
var _ship_berths: Array[MeshInstance3D] = []
var _ship_shadow: MeshInstance3D
var _ship_halo: MeshInstance3D
var _ship_warn: MeshInstance3D
var _ship_cover: MeshInstance3D

var _animal_rigs: Array[Dictionary] = []
var _dock_root: Node3D
var _dock_ring_h: MeshInstance3D
var _dock_ring_v: MeshInstance3D
var _dock_core: MeshInstance3D
var _dock_pips: Array[MeshInstance3D] = []
var _dock_glow: MeshInstance3D
var _vent_rigs: Array[Dictionary] = []
var _pod_rigs: Array[Dictionary] = []

var _beam_root: Node3D
var _beam_outer: MeshInstance3D
var _beam_inner: MeshInstance3D
var _impact_node: MeshInstance3D
var _impact_halo: MeshInstance3D
var _progress_mesh: MeshInstance3D
var _last_progress_q: int = -1
var _last_progress_r: float = -1.0

var _sonar_ring: MeshInstance3D
var _sonar_pulse: MeshInstance3D
var _chevrons: Array[MeshInstance3D] = []
var _ring_nodes: Array[MeshInstance3D] = []
var _particle_mmi: MultiMeshInstance3D
var _spark_timer: float = 0.0

var _rng := RandomNumberGenerator.new()
var _focus_smooth := Vector2.ZERO
var _camera_snapped: bool = false
var camera_preset: String = "tactical"
var zoom_level: float = Cavern25Math.ZOOM_DEFAULT
var _frame_dist: float = Cavern25Math.CAMERA_DISTANCE
var _frame_pitch: float = Cavern25Math.PITCH_DEG
var _frame_north_bias: float = Cavern25Math.NORTH_BIAS
var _frame_near: float = 8.0
var _target_frame: Dictionary = {}

func _ready() -> void:
	_rng.randomize()
	resolved_detail = Cavern25Planner.resolve_detail(detail_mode)
	_build_textures()
	_build_materials()
	_build_meshes()
	_build_world_nodes()
	if sim != null:
		_rebuild_for_sim()

func get_camera() -> Camera3D:
	return camera_3d

func set_detail_mode(mode: String) -> void:
	detail_mode = Cavern25Planner.sanitize_detail_mode(mode)
	var next := Cavern25Planner.resolve_detail(detail_mode)
	if next != resolved_detail:
		resolved_detail = next
		_trim_particles_to_cap()
		if is_node_ready() and sim != null:
			_apply_biome_look()
			_refresh_all_chunks()

func set_shake(offset: Vector2) -> void:
	shake_offset = offset

## Sets target north-up framing; glides at FRAMING_DAMPING unless snap is set.
func set_camera_framing(preset: String, zoom_value: float, snap: bool = false) -> void:
	var f := Cavern25Math.frame_for(preset, zoom_value)
	camera_preset = String(f["preset"])
	zoom_level = float(f["zoom"])
	_target_frame = f
	_frame_near = float(f["near"])
	if camera_3d != null:
		camera_3d.near = _frame_near
	if snap or not _camera_snapped:
		_snap_framing()

func _snap_framing() -> void:
	if _target_frame.is_empty():
		_target_frame = Cavern25Math.frame_for(camera_preset, zoom_level)
	_frame_dist = float(_target_frame["distance"])
	_frame_pitch = float(_target_frame["pitch_deg"])
	_frame_north_bias = float(_target_frame["north_bias"])
	_frame_near = float(_target_frame["near"])

func reset_camera() -> void:
	_camera_snapped = false
	_snap_framing()
	if sim != null:
		_focus_smooth = Cavern25Math.focus_point(sim.ship_position, sim.heading, sim.ship_velocity, _frame_north_bias)

func bind_simulation(simulation: ExpeditionSim) -> void:
	sim = simulation
	_last_vis_rev = -1
	_last_origin = Vector2i(-9999, -9999)
	_last_gas_step = -1
	_last_biome_id = &""
	_last_loadout = &""
	_damage_marks.clear()
	_last_cutaway_ship = Vector2(INF, INF)
	clear_transients()
	reset_camera()
	if is_node_ready():
		_rebuild_for_sim()

func clear_transients() -> void:
	particles.clear()
	rings.clear()
	_spark_timer = 0.0
	_last_progress_q = -1

func refresh_cell(cell: Vector2i) -> void:
	if sim == null or sim.grid == null or not is_node_ready():
		return
	_damage_marks.erase(cell)
	_refresh_chunk(Cavern25Planner.chunk_for_cell(cell, Cavern25Planner.CHUNK_SIZE))

func burst_at(world_pos: Vector2, color: Color, count: int = 14, speed: float = 95.0) -> void:
	var cap := Cavern25Planner.particle_cap(resolved_detail)
	var allowed := mini(count, maxi(0, cap - particles.size()))
	var base := Vector3(world_pos.x, Cavern25Math.HOVER_SHIP, world_pos.y)
	for _i in range(allowed):
		var angle := _rng.randf() * TAU
		var planar := _rng.randf_range(speed * 0.25, speed)
		var life := _rng.randf_range(0.30, 0.68)
		particles.append({
			"pos": base + Vector3(0.0, _rng.randf_range(-1.5, 3.0), 0.0),
			"vel": Vector3(cos(angle) * planar, _rng.randf_range(14.0, speed * 0.55), sin(angle) * planar),
			"life": life, "max_life": life, "color": color,
			"size": _rng.randf_range(1.2, 2.6), "gravity": 95.0,
		})

func spark_at(world_pos: Vector2, normal: Vector2) -> void:
	var cap := Cavern25Planner.particle_cap(resolved_detail)
	if particles.size() >= cap:
		return
	var away := -normal.normalized()
	var angle := away.angle() + _rng.randf_range(-0.9, 0.9)
	var planar := _rng.randf_range(40.0, 130.0)
	particles.append({
		"pos": Vector3(world_pos.x, Cavern25Math.HOVER_SHIP + 1.0, world_pos.y),
		"vel": Vector3(cos(angle) * planar, _rng.randf_range(18.0, 60.0), sin(angle) * planar),
		"life": 0.22, "max_life": 0.22, "color": Color("#ffd48a"),
		"size": 1.25, "gravity": 140.0,
	})

func ring_at(world_pos: Vector2, color: Color, max_radius: float = 48.0) -> void:
	if rings.size() >= MAX_EVENT_RINGS:
		rings.pop_front()
	rings.append({
		"pos": world_pos, "color": color, "life": 0.55, "max_life": 0.55, "max_radius": max_radius,
	})

func stats_snapshot() -> Dictionary:
	var instances := 0
	var active_chunks := 0
	for cc in _chunks:
		var entry: Dictionary = _chunks[cc]
		var any := false
		var mmis: Dictionary = entry["mmi"]
		for key in mmis:
			var mmi := mmis[key] as MultiMeshInstance3D
			if mmi != null and mmi.multimesh != null and mmi.multimesh.instance_count > 0:
				instances += mmi.multimesh.instance_count
				any = true
		if any:
			active_chunks += 1
	return {
		"detail": resolved_detail,
		"chunks": active_chunks,
		"instances": instances,
		"particles": particles.size(),
		"particle_cap": Cavern25Planner.particle_cap(resolved_detail),
		"meshes": _meshes.size(),
		"animal_rigs": _animal_rigs.size(),
		"cutaway_updates": _cutaway_updates,
		"preset": camera_preset,
		"zoom": zoom_level,
		"distance": snappedf(_frame_dist, 0.01),
		"pitch_deg": snappedf(_frame_pitch, 0.01),
		"north_bias": snappedf(_frame_north_bias, 0.01),
	}

# --- Construction -------------------------------------------------------------

func _build_textures() -> void:
	var gradient := Gradient.new()
	gradient.set_color(0, Color(1, 1, 1, 0.85))
	gradient.set_color(1, Color(1, 1, 1, 0.0))
	gradient.add_point(0.32, Color(1, 1, 1, 0.30))
	_radial_tex = GradientTexture2D.new()
	_radial_tex.gradient = gradient
	_radial_tex.fill = GradientTexture2D.FILL_RADIAL
	_radial_tex.fill_from = Vector2(0.5, 0.5)
	_radial_tex.fill_to = Vector2(1.0, 0.5)
	_radial_tex.width = 128
	_radial_tex.height = 128

	# Synchronous 64x64 interference caustic tile (no worker-thread NoiseTexture).
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	for y in range(64):
		for x in range(64):
			var u := float(x) / 64.0 * TAU
			var v := float(y) / 64.0 * TAU
			var w := sin(u * 2.0 + sin(v * 3.0)) * cos(v * 2.0 + sin(u * 2.0))
			var ridge := pow(clampf(1.0 - absf(w), 0.0, 1.0), 7.0)
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, ridge * 0.22))
	_caustic_tex = ImageTexture.create_from_image(img)

func _opaque_mat(roughness: float, metallic: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = roughness
	m.metallic = metallic
	return m

func _alpha_mat(additive: bool, unshaded: bool = true, radial: bool = false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	if unshaded:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if additive:
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	if radial:
		m.albedo_texture = _radial_tex
	return m

func _build_materials() -> void:
	_mats[&"floor"] = _opaque_mat(0.88)
	_mats[&"wall_bedrock"] = _opaque_mat(0.92)
	_mats[&"wall_shale"] = _opaque_mat(0.85)
	_mats[&"wall_sinter"] = _opaque_mat(0.26, 0.18)
	_mats[&"prop_ice"] = _opaque_mat(0.14, 0.15)
	_mats[&"prop_crystal"] = _opaque_mat(0.20, 0.20)
	var fungal := _opaque_mat(0.55)
	fungal.emission_enabled = true
	fungal.emission = Color(0.45, 0.28, 0.65)
	fungal.emission_energy_multiplier = 0.35
	_mats[&"prop_fungal"] = fungal

	var frost := _alpha_mat(false, false)
	frost.roughness = 0.06
	frost.metallic = 0.30
	_mats[&"frost"] = frost
	_mats[&"cinder"] = _alpha_mat(true, true)
	_mats[&"crack"] = _alpha_mat(true, true)
	_mats[&"add"] = _alpha_mat(true, true)
	_mats[&"alpha_unshaded"] = _alpha_mat(false, true)
	_mats[&"shadow"] = _alpha_mat(false, true)
	_mats[&"halo"] = _alpha_mat(true, true, true)
	var bill_halo := _alpha_mat(true, true, true)
	bill_halo.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	_mats[&"bill_halo"] = bill_halo
	var wisp := _alpha_mat(false, true, true)
	wisp.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	_mats[&"wisp"] = wisp

	_gas_mat = _alpha_mat(false, false)
	_gas_mat.roughness = 1.0
	_gas_mat.emission_enabled = true
	_gas_mat.emission = Color(0.35, 0.28, 0.10)
	_gas_mat.emission_energy_multiplier = 0.25

	_mats[&"hull"] = _opaque_mat(0.36, 0.35)
	_ship_canopy_mat = _opaque_mat(0.10, 0.45)
	_ship_canopy_mat.emission_enabled = true
	_ship_canopy_mat.emission = Color(0.55, 0.95, 0.88)
	_ship_canopy_mat.emission_energy_multiplier = 0.45
	_mats[&"canopy"] = _ship_canopy_mat
	_mats[&"vent"] = _opaque_mat(0.72)
	var pod_mat := _opaque_mat(0.40)
	pod_mat.emission_enabled = true
	pod_mat.emission = Color(0.45, 0.30, 0.62)
	pod_mat.emission_energy_multiplier = 0.40
	_mats[&"pod"] = pod_mat
	var dock_mat := _opaque_mat(0.45, 0.25)
	dock_mat.emission_enabled = true
	dock_mat.emission = Color(0.15, 0.42, 0.38)
	dock_mat.emission_energy_multiplier = 0.35
	_mats[&"dock"] = dock_mat

	for arch in [WildlifeDef.Archetype.GLOWFIN, WildlifeDef.Archetype.DARTLING, WildlifeDef.Archetype.LANTERN]:
		var def := GameRules.wildlife_def(arch)
		var am := _opaque_mat(0.42)
		am.emission_enabled = true
		am.emission = def.body_color
		am.emission_energy_multiplier = 0.32 if arch != WildlifeDef.Archetype.LANTERN else 0.45
		_mats[StringName("animal_%d" % arch)] = am
		var fin := _alpha_mat(false, false)
		fin.emission_enabled = true
		fin.emission = def.fin_color
		fin.emission_energy_multiplier = 0.25
		fin.roughness = 0.5
		_mats[StringName("fin_%d" % arch)] = fin

func _build_meshes() -> void:
	var cat := MeshForge.build_catalog()
	for key in cat:
		_meshes[key] = MeshForge.to_mesh(cat[key])

func _mesh_node(mesh_key: StringName, mat_key: StringName, parent: Node3D, pos: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = _meshes.get(mesh_key, null)
	mi.material_override = _mats.get(mat_key, null)
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.set_meta(&"mesh_key", mesh_key)
	parent.add_child(mi)
	return mi

## Per-node tint via a lazily cloned StandardMaterial3D (MeshInstance3D has no
## CanvasItem.modulate). Soft discs use _radial_tex so falloff survives switching
## off vertex-color albedo replacement.
func _tint(mi: MeshInstance3D, col: Color) -> void:
	var m := mi.material_override as StandardMaterial3D
	if m == null:
		return
	if not mi.has_meta(&"unique_tint"):
		m = m.duplicate() as StandardMaterial3D
		m.vertex_color_use_as_albedo = false
		var mk := StringName(mi.get_meta(&"mesh_key", &""))
		if mk in [&"blob_ship", &"blob_animal", &"floor_glow"]:
			m.albedo_texture = _radial_tex
		mi.material_override = m
		mi.set_meta(&"unique_tint", true)
	m.albedo_color = col
	if m.emission_enabled:
		m.emission = Color(col.r, col.g, col.b)

func _build_world_nodes() -> void:
	_env = Environment.new()
	_env.background_mode = Environment.BG_COLOR
	_env.background_color = Color(0.0235, 0.0431, 0.0706)
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_env.ambient_light_color = Color(0.42, 0.56, 0.64)
	_env.ambient_light_energy = 0.55
	_env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	_env.fog_enabled = true
	_env.fog_mode = Environment.FOG_MODE_DEPTH
	_env.fog_depth_begin = 820.0
	_env.fog_depth_end = 1900.0
	_env.fog_depth_curve = 1.4
	_env.fog_light_color = Color(0.0235, 0.0431, 0.0706)
	_env.fog_density = 0.65
	var we := WorldEnvironment.new()
	we.name = "WorldEnvironment25"
	we.environment = _env
	add_child(we)

	_key_light = DirectionalLight3D.new()
	_key_light.name = "KeyLight"
	_key_light.rotation_degrees = Vector3(-56.0, -32.0, 0.0)
	_key_light.light_color = Color(0.72, 0.86, 0.96)
	_key_light.light_energy = 0.55
	_key_light.shadow_enabled = false
	add_child(_key_light)

	_ship_omni = OmniLight3D.new()
	_ship_omni.name = "ShipLamp"
	_ship_omni.omni_range = 225.0
	_ship_omni.omni_attenuation = 1.5
	_ship_omni.light_color = Color(0.72, 0.96, 0.92)
	_ship_omni.light_energy = 1.15
	_ship_omni.shadow_enabled = false
	add_child(_ship_omni)

	_ship_spot = SpotLight3D.new()
	_ship_spot.name = "ShipCone"
	_ship_spot.spot_range = 330.0
	_ship_spot.spot_angle = 38.0
	_ship_spot.spot_angle_attenuation = 1.1
	_ship_spot.spot_attenuation = 1.25
	_ship_spot.light_color = Color(0.82, 1.0, 0.95)
	_ship_spot.light_energy = 1.65
	_ship_spot.shadow_enabled = false
	add_child(_ship_spot)

	_dock_omni = OmniLight3D.new()
	_dock_omni.name = "DockLight"
	_dock_omni.omni_range = 165.0
	_dock_omni.omni_attenuation = 1.5
	_dock_omni.light_color = DOCK_ACCENT
	_dock_omni.light_energy = 1.1
	_dock_omni.shadow_enabled = false
	add_child(_dock_omni)

	_abyss_mat = _opaque_mat(0.92)
	_abyss_mat.vertex_color_use_as_albedo = false
	_abyss_mat.albedo_color = Color(0.035, 0.06, 0.09)
	_abyss_node = _mesh_node(&"abyss", &"floor", self, Vector3(0.0, Cavern25Math.ABYSS_Y, 0.0))
	_abyss_node.material_override = _abyss_mat

	_caustic_mat = _alpha_mat(true, true)
	_caustic_mat.vertex_color_use_as_albedo = false
	_caustic_mat.albedo_color = Color(0.45, 0.85, 0.90, 0.35)
	_caustic_mat.albedo_texture = _caustic_tex
	_caustic_mat.uv1_scale = Vector3(16.0, 12.0, 1.0)
	_caustic_node = _mesh_node(&"abyss", &"floor", self, Vector3(0.0, Cavern25Math.ABYSS_Y + 0.5, 0.0))
	_caustic_node.material_override = _caustic_mat

	_gas_mat.vertex_color_use_as_albedo = true
	_gas_mesh = MeshInstance3D.new()
	_gas_mesh.name = "GasSheet"
	_gas_mesh.material_override = _gas_mat
	_gas_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_gas_mesh)

	camera_3d = Camera3D.new()
	camera_3d.name = "Camera25"
	camera_3d.near = 8.0
	camera_3d.far = 2600.0
	camera_3d.fov = Cavern25Math.BASE_FOV
	add_child(camera_3d)

	_build_ship_rig(&"kestrel")
	_build_dock_rig()
	_build_fx_nodes()

func _clear_children(node: Node) -> void:
	for child in node.get_children():
		child.free()

func _build_ship_rig(ship_id: StringName) -> void:
	if _ship_root != null:
		_ship_root.free()
	_ship_thrusters.clear()
	_ship_berths.clear()
	_ship_root = Node3D.new()
	_ship_root.name = "SkiffRig"
	add_child(_ship_root)
	_ship_shadow = _mesh_node(&"blob_ship", &"shadow", _ship_root, Vector3(0.0, -Cavern25Math.HOVER_SHIP + 0.28, 0.0))
	_ship_tilt = Node3D.new()
	_ship_tilt.name = "Tilt"
	_ship_root.add_child(_ship_tilt)
	_mesh_node(StringName("hull_" + String(ship_id)), &"hull", _ship_tilt, Vector3(0.0, -3.2, 0.0))
	_mesh_node(StringName("canopy_" + String(ship_id)), &"canopy", _ship_tilt, Vector3(0.0, -3.2, 0.0))
	if sim != null and sim.stats != null:
		_ship_canopy_mat.emission = sim.stats.accent

	var nozzle_x := -13.0
	var nozzle_spread := 7.6
	match ship_id:
		&"morrow":
			nozzle_x = -14.5
			nozzle_spread = 6.8
		&"flint":
			nozzle_x = -13.5
			nozzle_spread = 4.2
	for side in [-1.0, 1.0]:
		var th := _mesh_node(&"thruster", &"add", _ship_tilt, Vector3(nozzle_x, 2.1, side * nozzle_spread))
		th.scale = Vector3(10.0, 3.0, 3.0)
		_ship_thrusters.append(th)
	for slot in range(6):
		var row := slot / 2
		var side_sign := -1.0 if slot % 2 == 0 else 1.0
		var spread := 5.2 if ship_id != &"morrow" else 9.6
		var pod := _mesh_node(&"berth_pod", &"alpha_unshaded", _ship_tilt, Vector3(-1.5 - float(row) * 4.2, 4.6, side_sign * spread))
		pod.visible = false
		_ship_berths.append(pod)
	_ship_halo = _mesh_node(&"halo", &"bill_halo", _ship_root, Vector3(0.0, 2.5, 0.0))
	_ship_halo.scale = Vector3(52.0, 52.0, 52.0)
	_ship_warn = _mesh_node(&"ring_soft", &"add", _ship_root, Vector3(0.0, 0.6, 0.0))
	_ship_warn.scale = Vector3(17.5, 1.0, 17.5)
	_ship_warn.visible = false
	_ship_cover = _mesh_node(&"ring_arc", &"add", _ship_root, Vector3(0.0, 0.8, 0.0))
	_ship_cover.scale = Vector3(17.5, 1.0, 17.5)
	_ship_cover.visible = false
	_last_loadout = ship_id

func _build_dock_rig() -> void:
	_dock_root = Node3D.new()
	_dock_root.name = "RelayDockRig"
	add_child(_dock_root)
	_mesh_node(&"dock_pad", &"dock", _dock_root)
	for arm in range(4):
		var a := float(arm) * PI * 0.5 + PI * 0.25
		_mesh_node(&"dock_pylon", &"dock", _dock_root, Vector3(cos(a) * 23.5, 2.0, sin(a) * 23.5))
	_dock_ring_h = _mesh_node(&"torus_dock", &"add", _dock_root, Vector3(0.0, 4.4, 0.0))
	_dock_ring_v = _mesh_node(&"torus_dock", &"add", _dock_root, Vector3(0.0, 16.0, 0.0))
	_dock_ring_v.scale = Vector3(0.62, 0.62, 0.62)
	_dock_ring_v.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	_dock_core = _mesh_node(&"pip", &"add", _dock_root, Vector3(0.0, 11.0, 0.0))
	_dock_core.scale = Vector3(1.8, 1.8, 1.8)
	_dock_glow = _mesh_node(&"floor_glow", &"add", _dock_root, Vector3(0.0, 0.45, 0.0))
	_dock_glow.scale = Vector3(95.0, 1.0, 95.0)
	for i in range(10):
		var pip := _mesh_node(&"pip", &"alpha_unshaded", _dock_root)
		pip.visible = false
		_dock_pips.append(pip)

func _build_fx_nodes() -> void:
	_beam_root = Node3D.new()
	_beam_root.name = "CutterRig"
	add_child(_beam_root)
	_beam_outer = _mesh_node(&"beam", &"add", _beam_root)
	_beam_inner = _mesh_node(&"beam", &"add", _beam_root)
	_impact_node = _mesh_node(&"spark", &"add", _beam_root)
	_impact_halo = _mesh_node(&"halo", &"bill_halo", _beam_root)
	_progress_mesh = _mesh_node(&"ring_progress", &"add", _beam_root)
	_beam_root.visible = false

	_sonar_ring = _mesh_node(&"ring_soft", &"add", self)
	_sonar_ring.visible = false
	_sonar_pulse = _mesh_node(&"torus_unit", &"add", self)
	_sonar_pulse.visible = false
	for _i in range(MAX_CHEVRONS):
		var ch := _mesh_node(&"chevron", &"add", self)
		ch.visible = false
		_chevrons.append(ch)
	for _i in range(MAX_EVENT_RINGS):
		var rn := _mesh_node(&"ring_soft", &"add", self)
		rn.visible = false
		_ring_nodes.append(rn)

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = _meshes[&"spark"]
	mm.instance_count = Cavern25Planner.FULL_PARTICLE_CAP
	mm.visible_instance_count = 0
	_particle_mmi = MultiMeshInstance3D.new()
	_particle_mmi.name = "ParticlePool"
	_particle_mmi.multimesh = mm
	_particle_mmi.material_override = _mats[&"add"]
	_particle_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_particle_mmi)

func _make_animal_rig(archetype: int) -> Dictionary:
	var def := GameRules.wildlife_def(archetype)
	var root := Node3D.new()
	root.name = "WildlifeRig"
	add_child(root)
	var shadow_scale := def.body_radius / 8.0
	var shadow := _mesh_node(&"blob_animal", &"shadow", root)
	shadow.scale = Vector3(shadow_scale, 1.0, shadow_scale)
	var body_root := Node3D.new()
	root.add_child(body_root)
	var am := StringName("animal_%d" % archetype)
	var fm := StringName("fin_%d" % archetype)
	_mesh_node(StringName("animal_body_%d" % archetype), am, body_root)
	_mesh_node(StringName("animal_eyes_%d" % archetype), am, body_root)
	var hinge_z := 2.6 if archetype == WildlifeDef.Archetype.DARTLING else (4.5 if archetype == WildlifeDef.Archetype.LANTERN else 3.4)
	var fin_l := _mesh_node(StringName("animal_fin_l_%d" % archetype), fm, body_root, Vector3(0.0, 0.3, -hinge_z))
	var fin_r := _mesh_node(StringName("animal_fin_r_%d" % archetype), fm, body_root, Vector3(0.0, 0.3, hinge_z))
	var tail_x := -6.5 if archetype == WildlifeDef.Archetype.DARTLING else -8.0
	var tail := _mesh_node(StringName("animal_tail_%d" % archetype), fm, body_root, Vector3(tail_x * 0.15, 0.0, 0.0))
	var lure: MeshInstance3D = null
	if archetype == WildlifeDef.Archetype.LANTERN:
		lure = _mesh_node(&"lure", &"add", body_root)
	var halo := _mesh_node(&"halo", &"bill_halo", root, Vector3(0.0, 1.0, 0.0))
	var hd := def.body_radius * 3.2
	halo.scale = Vector3(hd, hd, hd)
	_tint(halo, Color(def.body_color, 0.22))
	var board_ring := _mesh_node(&"ring_soft", &"add", root, Vector3(0.0, 0.45, 0.0))
	var br := def.body_radius + 8.0
	board_ring.scale = Vector3(br, 1.0, br)
	board_ring.visible = false
	var pips: Array[MeshInstance3D] = []
	for slot in range(maxi(1, def.berth_cost)):
		var p := _mesh_node(&"pip", &"add", body_root, Vector3(0.0, def.body_radius + 7.5, -3.5 + float(slot) * 7.0))
		p.scale = Vector3(0.9, 0.9, 0.9)
		p.visible = false
		pips.append(p)
	var startle := _mesh_node(&"pip", &"add", body_root, Vector3(0.0, def.body_radius + 6.5, 0.0))
	startle.scale = Vector3(0.45, 1.8, 0.45)
	startle.visible = false
	root.visible = false
	return {
		"root": root, "body_root": body_root, "shadow": shadow,
		"fin_l": fin_l, "fin_r": fin_r, "tail": tail, "lure": lure,
		"halo": halo, "board_ring": board_ring, "pips": pips, "startle": startle,
		"hover_y": 9.6 if archetype == WildlifeDef.Archetype.LANTERN else (6.2 if archetype == WildlifeDef.Archetype.DARTLING else 6.8),
	}

func _make_vent_rig() -> Dictionary:
	var root := Node3D.new()
	root.name = "VentRig"
	add_child(root)
	_mesh_node(&"vent", &"vent", root)
	var glow := _mesh_node(&"floor_glow", &"add", root, Vector3(0.0, 0.5, 0.0))
	glow.scale = Vector3(34.0, 1.0, 34.0)
	var telegraph := _mesh_node(&"ring_soft", &"add", root, Vector3(0.0, 0.7, 0.0))
	telegraph.visible = false
	var wave := _mesh_node(&"ring_soft", &"add", root, Vector3(0.0, 0.9, 0.0))
	wave.visible = false
	var plume := _mesh_node(&"halo", &"bill_halo", root, Vector3(0.0, 18.0, 0.0))
	plume.scale = Vector3(26.0, 26.0, 26.0)
	var motes: Array[MeshInstance3D] = []
	for _m in range(4):
		var mote := _mesh_node(&"halo", &"bill_halo", root)
		mote.scale = Vector3(3.0, 3.0, 3.0)
		motes.append(mote)
	root.visible = false
	return {"root": root, "glow": glow, "telegraph": telegraph, "wave": wave, "plume": plume, "motes": motes}

func _make_pod_rig() -> Dictionary:
	var root := Node3D.new()
	root.name = "SporePodRig"
	add_child(root)
	_mesh_node(&"blob_animal", &"shadow", root, Vector3(0.0, 0.25, 0.0)).scale = Vector3(0.65, 1.0, 0.65)
	_mesh_node(&"pod_stalk", &"pod", root)
	var bulb := _mesh_node(&"pod_bulb", &"pod", root)
	var halo := _mesh_node(&"halo", &"bill_halo", root, Vector3(0.5, 8.2, 0.0))
	halo.scale = Vector3(22.0, 22.0, 22.0)
	var target := _mesh_node(&"ring_soft", &"add", root, Vector3(0.0, 0.6, 0.0))
	target.scale = Vector3(12.0, 1.0, 12.0)
	target.visible = false
	root.visible = false
	return {"root": root, "bulb": bulb, "halo": halo, "target": target}

# --- Simulation binding & chunk updates --------------------------------------

func _rebuild_for_sim() -> void:
	_clear_chunks()
	for rig in _animal_rigs:
		(rig["root"] as Node3D).free()
	_animal_rigs.clear()
	for rig in _vent_rigs:
		(rig["root"] as Node3D).free()
	_vent_rigs.clear()
	for rig in _pod_rigs:
		(rig["root"] as Node3D).free()
	_pod_rigs.clear()
	if sim == null or sim.grid == null or sim.layout == null:
		return
	_apply_biome_look()
	var grid_center := Vector2(sim.grid.size) * sim.grid.cell_size * 0.5
	_abyss_node.position = Vector3(grid_center.x, Cavern25Math.ABYSS_Y, grid_center.y)
	_abyss_node.scale = Vector3(float(sim.grid.size.x) * sim.grid.cell_size * 0.55, 1.0, float(sim.grid.size.y) * sim.grid.cell_size * 0.55)
	_caustic_node.position = Vector3(grid_center.x, Cavern25Math.ABYSS_Y + 0.5, grid_center.y)
	_caustic_node.scale = _abyss_node.scale
	_build_ship_rig(sim.stats.ship_id)
	for grazer in sim.wildlife:
		_animal_rigs.append(_make_animal_rig(grazer.archetype))
	for _vent in sim.layout.vents:
		_vent_rigs.append(_make_vent_rig())
	for _pod in sim.pods:
		_pod_rigs.append(_make_pod_rig())
	_dock_root.position = Cavern25Math.to_3d(sim.grid.center(sim.layout.dock), 0.0)
	while _dock_pips.size() < sim.required_deliveries:
		_dock_pips.append(_mesh_node(&"pip", &"alpha_unshaded", _dock_root))
	_refresh_all_chunks()
	_rebuild_gas()
	_last_vis_rev = sim.visibility.revision
	_last_origin = sim.grid.world_to_cell(sim.ship_position)
	_last_gas_step = sim.tick_count / GameRules.GAS_TICKS_PER_STEP

func _apply_biome_look() -> void:
	if sim == null or sim.biome == null:
		return
	var b := sim.biome
	_last_biome_id = b.id
	_env.background_color = b.abyss_color
	_env.fog_light_color = b.abyss_color
	var amb := b.floor_color.lerp(b.accent, 0.22)
	_env.ambient_light_color = Color(clampf(amb.r + 0.20, 0.0, 1.0), clampf(amb.g + 0.24, 0.0, 1.0), clampf(amb.b + 0.28, 0.0, 1.0))
	_env.ambient_light_energy = 0.55 if resolved_detail == "full" else 0.60
	match String(b.id):
		"emberveil":
			_key_light.light_color = Color(1.0, 0.80, 0.70)
			_key_light.light_energy = 0.50
			_ship_omni.light_color = Color(0.92, 0.95, 0.90)
		"mycel":
			_key_light.light_color = Color(0.80, 0.74, 1.0)
			_key_light.light_energy = 0.52
			_ship_omni.light_color = Color(0.78, 0.96, 0.92)
		_:
			_key_light.light_color = Color(0.72, 0.88, 1.0)
			_key_light.light_energy = 0.58
			_ship_omni.light_color = Color(0.72, 0.96, 0.92)
	_abyss_mat.albedo_color = b.abyss_color.lightened(0.025)
	_caustic_mat.albedo_color = Color(b.accent.r, b.accent.g, b.accent.b, 0.28)
	_caustic_node.visible = resolved_detail == "full"
	_gas_mat.emission = Color(b.gas_color.r * 0.35, b.gas_color.g * 0.30, b.gas_color.b * 0.12)

func _clear_chunks() -> void:
	for cc in _chunks:
		var root: Node3D = (_chunks[cc] as Dictionary)["root"]
		root.free()
	_chunks.clear()

func _refresh_all_chunks() -> void:
	if sim == null or sim.grid == null:
		return
	for cc in Cavern25Planner.all_chunks(sim.grid.size, Cavern25Planner.CHUNK_SIZE):
		_refresh_chunk(cc)
	_last_cutaway_ship = Vector2(INF, INF)

func _mesh_key_for_bucket(bucket: StringName) -> StringName:
	match bucket:
		&"prop_ice":
			return &"ice_shard"
		&"prop_crystal":
			return &"crystal"
		&"prop_fungal":
			return &"fungal_shelf"
		_:
			return bucket

func _refresh_chunk(cc: Vector2i) -> void:
	if sim == null or sim.grid == null:
		return
	var plan := Cavern25Planner.plan_chunk(sim, cc, resolved_detail, Cavern25Planner.CHUNK_SIZE)
	var entry: Dictionary = _chunks.get(cc, {})
	if entry.is_empty():
		var root := Node3D.new()
		root.name = "Chunk_%d_%d" % [cc.x, cc.y]
		add_child(root)
		entry = {"root": root, "mmi": {}, "walls": []}
		_chunks[cc] = entry
	entry["walls"] = []
	var mmis: Dictionary = entry["mmi"]
	for key in Cavern25Planner.BUCKET_KEYS:
		var items: Array = plan[key]
		if items.is_empty():
			if mmis.has(key):
				(mmis[key] as MultiMeshInstance3D).visible = false
			continue
		var mmi: MultiMeshInstance3D = mmis.get(key, null)
		if mmi == null:
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_colors = true
			mm.mesh = _meshes[_mesh_key_for_bucket(key)]
			mmi = MultiMeshInstance3D.new()
			mmi.name = String(key)
			mmi.multimesh = mm
			mmi.material_override = _mats[key]
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			(entry["root"] as Node3D).add_child(mmi)
			mmis[key] = mmi
		mmi.visible = true
		var mesh_data := mmi.multimesh
		mesh_data.instance_count = items.size()
		var is_wall := key in Cavern25Planner.WALL_KEYS
		var is_crack := key == &"crack"
		for i in range(items.size()):
			var item: Dictionary = items[i]
			mesh_data.set_instance_transform(i, item["transform"])
			mesh_data.set_instance_color(i, item["color"])
			if is_wall or is_crack:
				var cell: Vector2i = item["cell"]
				var h: float = item["height"]
				(entry["walls"] as Array).append({
					"mm": mesh_data, "index": i, "center": sim.grid.center(cell),
					"height": h, "base": item["transform"] as Transform3D, "scale": 1.0,
				})

func _rebuild_gas() -> void:
	if sim == null:
		return
	var data := Cavern25Planner.build_gas_surface(sim, visual_time)
	var mesh := MeshForge.to_mesh(data)
	_gas_mesh.mesh = mesh

func _update_dirty_state() -> void:
	var origin := sim.grid.world_to_cell(sim.ship_position)
	var rev := sim.visibility.revision
	if sim.biome.id != _last_biome_id:
		_apply_biome_look()
		_refresh_all_chunks()
		_rebuild_gas()
	elif rev != _last_vis_rev:
		var dirty := Cavern25Planner.chunks_for_origins(_last_origin, origin, GameRules.SIGHT_RADIUS, sim.grid.size, Cavern25Planner.CHUNK_SIZE)
		if _last_vis_rev < 0 or dirty.size() > 8:
			_refresh_all_chunks()
		else:
			for cc in dirty:
				_refresh_chunk(cc)
		_last_cutaway_ship = Vector2(INF, INF)
		_rebuild_gas()
		_last_vis_rev = rev
		_last_origin = origin

	if sim.stats.ship_id != _last_loadout:
		_ship_canopy_mat.emission = sim.stats.accent
		_build_ship_rig(sim.stats.ship_id)

	# Track cutter damage only on the targeted cuttable cell.
	var target := sim.cutter_target
	if sim.cutter_active and target.x >= 0 and sim.grid.is_cuttable(target):
		var q := int(clampf(sim.grid.durability_ratio(target), 0.0, 1.0) * 40.0)
		if int(_damage_marks.get(target, -1)) != q:
			_damage_marks[target] = q
			refresh_cell(target)

	var gas_step := sim.tick_count / GameRules.GAS_TICKS_PER_STEP
	if gas_step != _last_gas_step:
		_last_gas_step = gas_step
		_rebuild_gas()

# --- Per-frame update ---------------------------------------------------------

func _process(delta: float) -> void:
	if sim == null or sim.grid == null or not visible:
		return
	_update_dirty_state()
	var active_play := not sim.paused and sim.run_state == ExpeditionSim.RunState.ACTIVE
	var dt := delta if active_play else 0.0
	visual_time += dt
	_update_transients(dt)
	if active_play and sim.cutter_active and (sim.cutter_target.x >= 0 or sim.cutter_pod_index >= 0):
		_spark_timer -= delta
		if _spark_timer <= 0.0:
			_spark_timer = 0.035 if resolved_detail == "full" else 0.06
			spark_at(sim.cutter_hit_position, sim.heading)

	_update_camera(delta)
	_update_cutaway(delta)
	_update_ship()
	_update_animals()
	_update_dock()
	_update_vents_and_pods()
	_update_cutter()
	_update_sonar()
	_update_particle_pool()
	_update_event_rings()
	if _caustic_node.visible:
		_caustic_mat.uv1_offset = Vector3(visual_time * 0.012, visual_time * 0.008, 0.0)

func _update_camera(delta: float) -> void:
	if _target_frame.is_empty():
		_target_frame = Cavern25Math.frame_for(camera_preset, zoom_level)
	var want_dist := float(_target_frame["distance"])
	var want_pitch := float(_target_frame["pitch_deg"])
	var want_bias := float(_target_frame["north_bias"])
	var target := Cavern25Math.focus_point(sim.ship_position, sim.heading, sim.ship_velocity, _frame_north_bias)
	if not _camera_snapped:
		_focus_smooth = target
		_snap_framing()
		_camera_snapped = true
	else:
		var dt := maxf(0.0, delta)
		var weight := 1.0 - exp(-Cavern25Math.CAMERA_DAMPING * dt)
		_focus_smooth = _focus_smooth.lerp(target, weight)
		var fw := 1.0 - exp(-Cavern25Math.FRAMING_DAMPING * dt)
		_frame_dist = lerpf(_frame_dist, want_dist, fw)
		_frame_pitch = lerpf(_frame_pitch, want_pitch, fw)
		_frame_north_bias = lerpf(_frame_north_bias, want_bias, fw)
	camera_3d.transform = Cavern25Math.camera_transform(
		_focus_smooth, _frame_dist, _frame_pitch,
		Cavern25Math.TARGET_Y, shake_offset
	)
	camera_3d.near = _frame_near
	camera_3d.fov = lerpf(camera_3d.fov, Cavern25Math.fov_for_speed(sim.ship_velocity, sim.stats.max_speed), clampf(delta * 4.0, 0.0, 1.0))

func _update_cutaway(delta: float) -> void:
	var ship := sim.ship_position
	_cutaway_updates = 0
	var pad := Cavern25Planner.CHUNK_SIZE * GameRules.CELL_SIZE
	var win := Cavern25Math.cutaway_window_for(_frame_pitch)
	var half_span := maxf(win.x + 44.0, Cavern25Math.CUTAWAY_HALF_WIDTH + 44.0) + pad
	var depth_span := maxf(win.y + 20.0, Cavern25Math.CUTAWAY_DEPTH + 20.0) + pad * 2.0
	var window := Rect2(ship - Vector2(half_span, pad), Vector2(half_span * 2.0, depth_span))
	var prev_window := window
	if _last_cutaway_ship.x < INF * 0.5:
		prev_window = Rect2(_last_cutaway_ship - Vector2(half_span, pad), window.size)
	var bounds := window.merge(prev_window)
	var grid := sim.grid
	var c0 := Cavern25Planner.chunk_for_cell(grid.world_to_cell(bounds.position).clamp(Vector2i.ZERO, grid.size - Vector2i.ONE))
	var c1 := Cavern25Planner.chunk_for_cell(grid.world_to_cell(bounds.end).clamp(Vector2i.ZERO, grid.size - Vector2i.ONE))
	var snap := _last_cutaway_ship.x >= INF * 0.5
	var lerp_w := 1.0 if snap else clampf(maxf(0.0, delta) * 14.0, 0.0, 1.0)
	var cam_origin := camera_3d.transform.origin
	for cy in range(c0.y, c1.y + 1):
		for cx in range(c0.x, c1.x + 1):
			var cc := Vector2i(cx, cy)
			if not _chunks.has(cc):
				continue
			var walls: Array = (_chunks[cc] as Dictionary)["walls"]
			for w: Dictionary in walls:
				var center: Vector2 = w["center"]
				var prev_s: float = w["scale"]
				# Revisit lowered walls even if a zoom-out shrank the active bounds.
				if not bounds.has_point(center) and prev_s >= 0.9995:
					continue
				var h: float = w["height"]
				if h <= 0.0:
					continue
				var target_h := Cavern25Math.cutaway_height_for_camera(center, h, ship, _frame_pitch, cam_origin)
				var target_s := target_h / h
				if not snap and is_equal_approx(prev_s, 1.0) and is_equal_approx(target_s, 1.0):
					continue
				var next_s := target_s if snap else lerpf(prev_s, target_s, lerp_w)
				if not snap and absf(next_s - target_s) < 0.003:
					next_s = target_s
				if absf(next_s - prev_s) < 0.0005 and not snap:
					continue
				var base: Transform3D = w["base"]
				var b := base.basis
				b.y = b.y.normalized() * next_s
				(w["mm"] as MultiMesh).set_instance_transform(int(w["index"]), Transform3D(b, base.origin))
				w["scale"] = next_s
				_cutaway_updates += 1
	_last_cutaway_ship = ship

func _update_ship() -> void:
	var pos := sim.ship_position
	var bob := sin(visual_time * 2.4) * 0.7
	_ship_root.position = Vector3(pos.x, Cavern25Math.HOVER_SHIP + bob, pos.y)
	_ship_root.rotation.y = Cavern25Math.yaw_for_angle(sim.heading.angle())
	_ship_shadow.position.y = -_ship_root.position.y + 0.30
	var bp := Cavern25Math.bank_pitch(sim.ship_velocity, sim.heading, sim.stats.max_speed)
	_ship_tilt.rotation = Vector3(bp.x, 0.0, bp.y)

	var speed_frac := clampf(sim.ship_velocity.length() / maxf(1.0, sim.stats.max_speed), 0.0, 1.0)
	var thrust := maxf(sim.last_thrust, speed_frac * 0.5)
	var firing := thrust > 0.05 and sim.run_state == ExpeditionSim.RunState.ACTIVE and not sim.paused
	var flicker := sin(visual_time * 40.0) * 1.6
	var plume_col := Color(0.45, 0.98, 0.90, 0.55)
	for th in _ship_thrusters:
		th.visible = firing
		th.scale = Vector3(8.0 + thrust * 13.0 + flicker, 2.6 + thrust * 1.2, 2.6 + thrust * 1.2)
		_tint(th, plume_col)

	var slot := 0
	for grazer in sim.wildlife:
		if grazer.status != WildlifeState.Status.ABOARD:
			continue
		var gcol := grazer.definition().body_color
		for _u in range(grazer.berth_cost()):
			if slot < _ship_berths.size():
				_ship_berths[slot].visible = true
				_tint(_ship_berths[slot], gcol)
				slot += 1
	for i in range(slot, _ship_berths.size()):
		_ship_berths[i].visible = false

	_tint(_ship_halo, Color(sim.stats.accent, 0.14))
	var hurting := sim.exposure_rate > 0.0 or sim.hazard_damage_rate > 0.0
	_ship_warn.visible = hurting
	if hurting:
		var warn := Color(1.0, 0.42, 0.22, 0.45 + 0.35 * sin(visual_time * 10.0)) if sim.hazard_damage_rate > 0.0 else Color(1.0, 0.68, 0.25, 0.55)
		_tint(_ship_warn, warn)
	_ship_cover.visible = not hurting and sim.surge_in_cover
	if _ship_cover.visible:
		_tint(_ship_cover, Color(DOCK_ACCENT, 0.80))
		_ship_cover.rotation.y = -visual_time * 0.9

	var lamp_pos := Vector3(pos.x, Cavern25Math.HOVER_SHIP + 7.0, pos.y)
	_ship_omni.position = lamp_pos
	_ship_spot.position = Vector3(pos.x + sim.heading.x * 8.0, Cavern25Math.HOVER_SHIP + 5.5, pos.y + sim.heading.y * 8.0)
	var cone_dir := Vector3(sim.heading.x, -0.16, sim.heading.y).normalized()
	_ship_spot.basis = Basis.looking_at(cone_dir, Vector3.UP)

func _update_animals() -> void:
	var grid := sim.grid
	var nearby := sim.nearest_field_grazer(GameRules.RESCUE_RANGE * 1.9)
	for i in range(mini(_animal_rigs.size(), sim.wildlife.size())):
		var grazer := sim.wildlife[i]
		var rig: Dictionary = _animal_rigs[i]
		var root := rig["root"] as Node3D
		if grazer.status != WildlifeState.Status.FIELD:
			root.visible = false
			continue
		var cell := grid.world_to_cell(grazer.position)
		if not grid.inside(cell) or sim.visibility.seen[grid.index(cell)] == 0:
			root.visible = false
			continue
		root.visible = true
		var hover: float = rig["hover_y"]
		var bob := sin(visual_time * 3.0 + grazer.phase) * 1.5
		root.position = Vector3(grazer.position.x, hover + bob, grazer.position.y)
		root.rotation.y = Cavern25Math.yaw_for_angle(grazer.facing)
		(rig["shadow"] as MeshInstance3D).position.y = -root.position.y + 0.30
		var fleeing := grazer.flee_cooldown > 0.0
		var flap_speed := 11.0 if fleeing else (5.5 if grazer.archetype != WildlifeDef.Archetype.LANTERN else 3.6)
		var flap := sin(visual_time * flap_speed + grazer.phase)
		(rig["fin_l"] as Node3D).rotation.x = -flap * 0.42
		(rig["fin_r"] as Node3D).rotation.x = flap * 0.42
		(rig["tail"] as Node3D).rotation.y = sin(visual_time * flap_speed * 0.85 + grazer.phase) * (0.35 if fleeing else 0.22)
		if rig["lure"] != null:
			(rig["lure"] as Node3D).rotation.z = sin(visual_time * 2.2 + grazer.phase) * 0.08
		var startle := rig["startle"] as MeshInstance3D
		startle.visible = fleeing
		if fleeing:
			_tint(startle, Color(0.75, 0.94, 1.0, 0.85))
		var highlighted := grazer == nearby
		var bring := rig["board_ring"] as MeshInstance3D
		bring.visible = highlighted
		var col := DOCK_ACCENT if sim.can_board(grazer) else Color("#ffcd77")
		col.a = 0.55 + 0.35 * sin(visual_time * 6.0)
		if highlighted:
			_tint(bring, col)
			bring.rotation.y = visual_time * 0.6
		var pips: Array = rig["pips"]
		for p: MeshInstance3D in pips:
			p.visible = highlighted and pips.size() > 1
			_tint(p, col)

func _update_dock() -> void:
	var seen := sim.visibility.is_seen(sim.grid, sim.layout.dock)
	_dock_root.visible = seen
	_dock_omni.visible = seen
	if not seen:
		return
	var dock_pos := sim.grid.center(sim.layout.dock)
	var pulse := 0.5 + 0.5 * sin(visual_time * 2.6)
	_dock_omni.position = Vector3(dock_pos.x, 18.0, dock_pos.y)
	_dock_ring_h.rotation.y = visual_time * 0.8
	_tint(_dock_ring_h, Color(DOCK_ACCENT, 0.85))
	_dock_ring_v.rotation.z = visual_time * 0.55
	_tint(_dock_ring_v, Color(DOCK_ACCENT, 0.42 + 0.15 * pulse))
	_dock_core.position.y = 11.0 + pulse * 2.0
	_dock_core.rotation.y = visual_time * 1.4
	_tint(_dock_core, DOCK_ACCENT)
	_tint(_dock_glow, Color(0.35, 0.95, 0.82, 0.20 + 0.08 * pulse))
	var safe := sim.delivered_count()
	var total := sim.required_deliveries
	for i in range(_dock_pips.size()):
		var pip := _dock_pips[i]
		pip.visible = i < total
		if not pip.visible:
			continue
		var angle := -PI * 0.85 + (float(i) / maxf(1.0, float(maxi(1, total - 1)))) * PI * 1.7
		pip.position = Vector3(cos(angle) * 15.5, 4.0, sin(angle) * 15.5)
		var col := Color("#27505c")
		if i < safe and i < sim.wildlife.size():
			col = sim.wildlife[i].definition().body_color if sim.wildlife[i].status == WildlifeState.Status.DELIVERED else DOCK_ACCENT
		_tint(pip, col)

func _update_vents_and_pods() -> void:
	var grid := sim.grid
	for i in range(mini(_vent_rigs.size(), sim.layout.vents.size())):
		var cell: Vector2i = sim.layout.vents[i]
		var rig: Dictionary = _vent_rigs[i]
		var root := rig["root"] as Node3D
		if not grid.inside(cell) or not sim.visibility.is_seen(grid, cell):
			root.visible = false
			continue
		root.visible = true
		var pos := grid.center(cell)
		root.position = Vector3(pos.x, 0.0, pos.y)
		_tint((rig["glow"] as MeshInstance3D), Color(0.96, 0.68, 0.30, 0.22))
		var tele := rig["telegraph"] as MeshInstance3D
		tele.visible = sim.surge_telegraph
		if sim.surge_telegraph:
			var period := float(maxi(1, sim.biome.surge_period_ticks))
			var warn_span := float(GameRules.SURGE_TELEGRAPH_TICKS + GameRules.SURGE_ERUPT_TICKS) / period
			var erupt_span := float(GameRules.SURGE_ERUPT_TICKS) / period
			var t := clampf((sim.surge_progress() - (1.0 - warn_span)) / maxf(0.001, warn_span - erupt_span), 0.0, 1.0)
			var rr := lerpf(56.0, 18.0, t)
			tele.scale = Vector3(rr, 1.0, rr)
			_tint(tele, Color(1.0, 0.62, 0.25, 0.45 + 0.45 * t))
		var wave := rig["wave"] as MeshInstance3D
		wave.visible = sim.surge_erupting
		var plume := rig["plume"] as MeshInstance3D
		if sim.surge_erupting:
			var wphase := fposmod(visual_time * 2.4, 1.0)
			var wr := lerpf(18.0, GameRules.SURGE_RADIUS, wphase)
			wave.scale = Vector3(wr, 1.0, wr)
			_tint(wave, Color(1.0, 0.55, 0.22, (1.0 - wphase) * 0.85))
			plume.scale = Vector3(54.0, 54.0, 54.0)
			_tint(plume, Color(1.0, 0.48, 0.18, 0.30))
		else:
			plume.scale = Vector3(24.0, 24.0, 24.0)
			_tint(plume, Color(VENT_COLOR, 0.18))
		var motes: Array = rig["motes"]
		for m in range(motes.size()):
			var mote := motes[m] as MeshInstance3D
			var phase := fposmod(visual_time * 0.7 + float(m) * 0.25 + float(cell.y) * 0.13, 1.0)
			mote.position = Vector3(sin(phase * 5.0 + m) * 6.5, 4.0 + phase * 24.0, cos(phase * 4.0 + m) * 6.5)
			mote.visible = resolved_detail == "full" or m < 2
			_tint(mote, Color(VENT_COLOR, (1.0 - phase) * 0.65))

	for i in range(mini(_pod_rigs.size(), sim.pods.size())):
		var pod: Dictionary = sim.pods[i]
		var cell: Vector2i = pod["cell"]
		var rig: Dictionary = _pod_rigs[i]
		var root := rig["root"] as Node3D
		if not bool(pod["intact"]) or not grid.inside(cell) or sim.visibility.seen[grid.index(cell)] == 0:
			root.visible = false
			continue
		root.visible = true
		var pos := grid.center(cell)
		root.position = Vector3(pos.x, 0.0, pos.y)
		var pulse := 0.5 + 0.5 * sin(visual_time * 3.4 + pos.x * 0.05)
		var sc := 0.96 + pulse * 0.10
		(rig["bulb"] as Node3D).scale = Vector3(sc, sc, sc)
		_tint((rig["halo"] as MeshInstance3D), Color(POD_COLOR, 0.20 + 0.12 * pulse))
		var target := rig["target"] as MeshInstance3D
		target.visible = i == sim.cutter_pod_index
		if target.visible:
			_tint(target, Color(POD_CORE, 0.80))
			target.rotation.y = visual_time * 1.8

func _set_progress_ring(fraction: float, radius: float, col: Color) -> void:
	var q := clampi(int(fraction * 32.0), 0, 32)
	if q != _last_progress_q or not is_equal_approx(radius, _last_progress_r):
		_last_progress_q = q
		_last_progress_r = radius
		var arc := TAU * (float(q) / 32.0)
		if q > 0:
			_progress_mesh.mesh = MeshForge.to_mesh(MeshForge.ring_surface(radius * 0.80, radius, maxi(2, q), Color.WHITE, Color.WHITE, 0.0, arc))
			_progress_mesh.visible = true
		else:
			_progress_mesh.visible = false
	_tint(_progress_mesh, col)

func _update_cutter() -> void:
	if not sim.cutter_active:
		_beam_root.visible = false
		_last_progress_q = -1
		return
	_beam_root.visible = true
	var pod_mode := sim.cutter_pod_index >= 0
	var start := sim.ship_position + sim.heading * 15.0
	var finish := sim.ship_position + sim.heading * 54.0
	var blocked := false
	if pod_mode or sim.cutter_target.x >= 0:
		finish = sim.cutter_hit_position
		blocked = not pod_mode and not sim.grid.is_cuttable(sim.cutter_target)
	var length := maxf(4.0, start.distance_to(finish))
	var beam_y := Cavern25Math.HOVER_SHIP + 1.2
	_beam_root.position = Vector3(start.x, beam_y, start.y)
	_beam_root.rotation.y = Cavern25Math.yaw_for_angle(sim.heading.angle())
	var flicker := 0.85 + 0.15 * sin(visual_time * 55.0)
	var outer_col := Color(0.45, 1.0, 0.78, 0.22 * flicker) if pod_mode else Color(1.0, 0.72, 0.32, 0.20 * flicker)
	var inner_col := Color(0.62, 1.0, 0.84, 0.85 * flicker) if pod_mode else Color(1.0, 0.80, 0.45, 0.80 * flicker)
	var core := Color("#d8fff0") if pod_mode else (Color("#ff9d8a") if blocked else Color("#fff1cf"))
	_beam_outer.scale = Vector3(length, 6.5, 6.5)
	_tint(_beam_outer, outer_col)
	_beam_inner.scale = Vector3(length, 2.2, 2.2)
	_tint(_beam_inner, inner_col)
	var local_end := Vector3(length, 0.0, 0.0)
	_impact_node.visible = pod_mode or sim.cutter_target.x >= 0
	_impact_halo.visible = _impact_node.visible
	_impact_node.position = local_end
	_impact_node.scale = Vector3.ONE * (2.8 + flicker * 1.2)
	_impact_node.rotation = Vector3(visual_time * 9.0, visual_time * 7.0, 0.0)
	_tint(_impact_node, core)
	_impact_halo.position = local_end
	_impact_halo.scale = Vector3(14.0, 14.0, 14.0)
	_tint(_impact_halo, Color(core, 0.45))

	if sim.cutter_target.x >= 0 and sim.grid.is_cuttable(sim.cutter_target):
		_set_progress_ring(1.0 - sim.grid.durability_ratio(sim.cutter_target), 9.0, Color("#ffd48a"))
	elif sim.cutter_pod_index >= 0 and sim.cutter_pod_index < sim.pods.size():
		var pod: Dictionary = sim.pods[sim.cutter_pod_index]
		_set_progress_ring(clampf(float(pod["progress"]) / GameRules.POD_DISARM_TIME, 0.0, 1.0), 11.0, POD_CORE)
	else:
		_progress_mesh.visible = false
		_last_progress_q = -1

func _update_sonar() -> void:
	if sim.sonar_wave_age < 1.15:
		var t := sim.sonar_wave_age / 1.15
		var r := lerpf(16.0, 540.0, t)
		_sonar_ring.visible = true
		_sonar_ring.position = Vector3(sim.ship_position.x, 1.1, sim.ship_position.y)
		_sonar_ring.scale = Vector3(r, 1.0, r)
		_tint(_sonar_ring, Color(DOCK_ACCENT, (1.0 - t) * 0.55))
		_sonar_pulse.visible = t < 0.45
		if _sonar_pulse.visible:
			var pt := t / 0.45
			var pr := lerpf(12.0, 42.0, pt)
			_sonar_pulse.position = Vector3(sim.ship_position.x, Cavern25Math.HOVER_SHIP + 2.0 + pt * 22.0, sim.ship_position.y)
			_sonar_pulse.scale = Vector3(pr, pr * 0.5, pr)
			_tint(_sonar_pulse, Color(DOCK_ACCENT, (1.0 - pt) * 0.65))
	else:
		_sonar_ring.visible = false
		_sonar_pulse.visible = false

	var idx := 0
	if sim.sonar_active_left > 0.0:
		var fade := clampf(sim.sonar_active_left / 0.8, 0.0, 1.0)
		for ping in sim.sonar_pings():
			if idx >= _chevrons.size():
				break
			if bool(ping["seen"]) and float(ping["distance"]) < 250.0:
				continue
			var dir: Vector2 = ping["dir"]
			var p := sim.ship_position + dir * 34.0
			var col := DOCK_ACCENT if ping["kind"] == &"dock" else GameRules.wildlife_def(int(ping["archetype"])).body_color
			col.a = fade * 0.9
			var ch := _chevrons[idx]
			ch.visible = true
			ch.position = Vector3(p.x, Cavern25Math.HOVER_SHIP + 8.0 + sin(visual_time * 5.0 + float(idx)) * 1.2, p.y)
			ch.rotation.y = Cavern25Math.yaw_for_angle(dir.angle())
			_tint(ch, col)
			idx += 1
	for i in range(idx, _chevrons.size()):
		_chevrons[i].visible = false

func _trim_particles_to_cap() -> void:
	var cap := Cavern25Planner.particle_cap(resolved_detail)
	while particles.size() > cap:
		particles.pop_front()

func _update_transients(dt: float) -> void:
	if dt <= 0.0:
		return
	for i in range(particles.size() - 1, -1, -1):
		var p := particles[i]
		p["life"] = float(p["life"]) - dt
		if float(p["life"]) <= 0.0:
			particles.remove_at(i)
			continue
		var vel: Vector3 = p["vel"]
		vel.y -= float(p["gravity"]) * dt
		var next: Vector3 = (p["pos"] as Vector3) + vel * dt
		if next.y < 0.6:
			next.y = 0.6
			vel.y = absf(vel.y) * 0.25
		vel *= maxf(0.0, 1.0 - 3.0 * dt)
		p["pos"] = next
		p["vel"] = vel
	for i in range(rings.size() - 1, -1, -1):
		rings[i]["life"] = float(rings[i]["life"]) - dt
		if float(rings[i]["life"]) <= 0.0:
			rings.remove_at(i)

func _update_particle_pool() -> void:
	var mm := _particle_mmi.multimesh
	var count := mini(particles.size(), Cavern25Planner.particle_cap(resolved_detail))
	mm.visible_instance_count = count
	for i in range(count):
		var p := particles[i]
		var frac := clampf(float(p["life"]) / float(p["max_life"]), 0.0, 1.0)
		var s: float = float(p["size"]) * (0.5 + 0.5 * frac)
		var pos: Vector3 = p["pos"]
		var b := Basis.from_scale(Vector3(s, s * 1.4, s))
		mm.set_instance_transform(i, Transform3D(b, pos))
		var col: Color = p["color"]
		col.a = frac
		mm.set_instance_color(i, col)

func _update_event_rings() -> void:
	for i in range(_ring_nodes.size()):
		var node := _ring_nodes[i]
		if i >= rings.size():
			node.visible = false
			continue
		var ring: Dictionary = rings[i]
		var t := 1.0 - float(ring["life"]) / float(ring["max_life"])
		var r := lerpf(8.0, float(ring["max_radius"]), t)
		var col: Color = ring["color"]
		col.a = (1.0 - t) * 0.85
		var p: Vector2 = ring["pos"]
		node.visible = true
		node.position = Vector3(p.x, 0.9, p.y)
		node.scale = Vector3(r, 1.0, r)
		_tint(node, col)
