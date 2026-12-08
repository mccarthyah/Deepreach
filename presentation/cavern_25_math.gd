class_name Cavern25Math
extends RefCounted
## Pure 2.5D coordinate, camera, cutaway, pose and lighting math.
## Never touches ExpeditionSim state or RNG; shared by runtime view and tests.

const PITCH_DEG := 58.0
const CAMERA_DISTANCE := 600.0
const BASE_FOV := 48.0
const MAX_SPEED_FOV_BOOST := 2.5
const TARGET_Y := 4.0
const NORTH_BIAS := -34.0
const LOOKAHEAD_HEADING := 26.0
const LOOKAHEAD_VELOCITY := 0.16
const CAMERA_DAMPING := 7.5

const HEIGHT_BEDROCK := 26.0
const HEIGHT_SINTER := 23.0
const HEIGHT_SHALE := 20.0
const CURB_HEIGHT := 6.0

const CUTAWAY_HALF_WIDTH := 84.0
const CUTAWAY_NEAR := 4.0
const CUTAWAY_DEPTH := 132.0
const CUTAWAY_FULL_DY := 20.0
const CUTAWAY_FADE_DY := 96.0

const HOVER_SHIP := 7.5
const ABYSS_Y := -7.0
const FLOOR_BEVEL_JITTER := 0.6

# Zoom & north-up close-chase framing (presentation-only; sim is never aware).
const CAMERA_PRESETS: Array[String] = ["tactical", "chase"]
const ZOOM_MIN := 0.85
const ZOOM_MAX := 1.80
const ZOOM_DEFAULT := 1.0
const ZOOM_STEP := 0.05
const ZOOM_MIN_STEPS := 17 # 17 / 20 = 0.85
const ZOOM_MAX_STEPS := 36 # 36 / 20 = 1.80
const CHASE_DISTANCE := 275.0
const CHASE_PITCH_DEG := 38.0
const FRAMING_DAMPING := 10.0
const MIN_CURB_HEIGHT := 3.5
const RAY_CLEARANCE_MARGIN := 3.0

static func height_for_material(mat: int) -> float:
	match mat:
		CavernGrid.Mat.BEDROCK:
			return HEIGHT_BEDROCK
		CavernGrid.Mat.SINTER:
			return HEIGHT_SINTER
		CavernGrid.Mat.SHALE:
			return HEIGHT_SHALE
		_:
			return 0.0

## Sim (x, y) on the gameplay plane -> world (x, elevation, y).
static func to_3d(point: Vector2, elevation: float = 0.0) -> Vector3:
	return Vector3(point.x, elevation, point.y)

static func to_2d(point: Vector3) -> Vector2:
	return Vector2(point.x, point.z)

## 2D angle (0 = +X/east, +PI/2 = +Y/south) -> Y rotation for +X-forward meshes.
## Rotating +X around +Y by yaw gives (cos yaw, 0, -sin yaw), so yaw = -angle.
static func yaw_for_angle(angle_2d: float) -> float:
	return -angle_2d

static func dir_to_3d(dir_2d: Vector2) -> Vector3:
	return Vector3(dir_2d.x, 0.0, dir_2d.y)

static func focus_point(ship_pos: Vector2, heading: Vector2, velocity: Vector2, north_bias: float = NORTH_BIAS) -> Vector2:
	var look := heading * LOOKAHEAD_HEADING + velocity * LOOKAHEAD_VELOCITY
	return ship_pos + look + Vector2(0.0, north_bias)

# --- Camera framing presets & zoom ------------------------------------------

static func sanitize_camera_preset(preset: String) -> String:
	return "chase" if preset.strip_edges().to_lower() == "chase" else "tactical"

static func toggle_camera_preset(preset: String) -> String:
	return "chase" if sanitize_camera_preset(preset) == "tactical" else "tactical"

static func camera_preset_label(preset: String) -> String:
	return "Chase" if sanitize_camera_preset(preset) == "chase" else "Tactical"

static func sanitize_zoom(zoom_value: float) -> float:
	if is_nan(zoom_value) or is_inf(zoom_value):
		return ZOOM_DEFAULT
	return snappedf(clampf(zoom_value, ZOOM_MIN, ZOOM_MAX), 0.01)

## Exact integer twentieth-steps so +5% / -5% wheel & key steps never drift.
static func step_zoom(zoom_value: float, steps: int) -> float:
	var safe := sanitize_zoom(zoom_value)
	var current := clampi(int(roundi(safe * 20.0)), ZOOM_MIN_STEPS, ZOOM_MAX_STEPS)
	var next := clampi(current + steps, ZOOM_MIN_STEPS, ZOOM_MAX_STEPS)
	return float(next) / 20.0

static func zoom_percent(zoom_value: float) -> int:
	return int(roundi(sanitize_zoom(zoom_value) * 100.0))

## Pure target framing for (preset, zoom). ("tactical", 1.0) is bit-identical to
## the PR #4 baseline (600 px, 58 deg, -34 north bias, y=4 target, 48 deg FOV).
static func frame_for(preset: String, zoom_value: float) -> Dictionary:
	var p := sanitize_camera_preset(preset)
	var z := sanitize_zoom(zoom_value)
	var out_frac := clampf((1.0 - z) / (1.0 - ZOOM_MIN), 0.0, 1.0)
	var in_frac := clampf((z - 1.0) / (ZOOM_MAX - 1.0), 0.0, 1.0)
	if p == "chase":
		var pitch := CHASE_PITCH_DEG
		if z < 1.0:
			pitch = lerpf(CHASE_PITCH_DEG, 42.0, out_frac)
		elif z > 1.0:
			pitch = lerpf(CHASE_PITCH_DEG, 34.0, in_frac)
		return {
			"preset": p, "zoom": z,
			"distance": clampf(CHASE_DISTANCE / z, 155.0, 340.0),
			"pitch_deg": pitch,
			"north_bias": lerpf(-18.0, -8.0, in_frac),
			"target_y": TARGET_Y, "fov_base": BASE_FOV, "near": 6.0,
		}
	var tpitch := PITCH_DEG
	if z < 1.0:
		tpitch = lerpf(PITCH_DEG, 60.0, out_frac)
	elif z > 1.0:
		tpitch = lerpf(PITCH_DEG, 50.0, in_frac)
	var dist := CAMERA_DISTANCE / z
	if is_equal_approx(z, ZOOM_DEFAULT):
		dist = CAMERA_DISTANCE
	return {
		"preset": p, "zoom": z,
		"distance": clampf(dist, 320.0, 720.0),
		"pitch_deg": tpitch,
		"north_bias": lerpf(NORTH_BIAS, -24.0, in_frac),
		"target_y": TARGET_Y, "fov_base": BASE_FOV, "near": 8.0,
	}

## North-up perspective camera transform looking down at TARGET_Y above focus.
static func camera_transform(
	focus_2d: Vector2,
	distance: float = CAMERA_DISTANCE,
	pitch_deg: float = PITCH_DEG,
	target_y: float = TARGET_Y,
	shake_2d: Vector2 = Vector2.ZERO
) -> Transform3D:
	var dist := maxf(40.0, distance)
	var pitch := deg_to_rad(clampf(pitch_deg, 25.0, 85.0))
	var target := Vector3(focus_2d.x, target_y, focus_2d.y)
	var offset := Vector3(0.0, dist * sin(pitch), dist * cos(pitch))
	var origin := target + offset + Vector3(shake_2d.x, 0.0, shake_2d.y)
	var forward := (target - origin).normalized()
	return Transform3D(Basis.looking_at(forward, Vector3.UP), origin)

static func fov_for_speed(velocity: Vector2, max_speed: float) -> float:
	var frac := clampf(velocity.length() / maxf(1.0, max_speed), 0.0, 1.0)
	return BASE_FOV + frac * MAX_SPEED_FOV_BOOST

## Returns [0..1] lowering weight for foreground blocks between camera and skiff.
## Only cells south of the skiff (toward the +Z camera) inside the window lower.
static func cutaway_factor(cell_center: Vector2, ship_pos: Vector2) -> float:
	var d := cell_center - ship_pos
	if d.y <= CUTAWAY_NEAR or d.y >= CUTAWAY_DEPTH or absf(d.x) >= CUTAWAY_HALF_WIDTH:
		return 0.0
	var wx := 1.0 - smoothstep(CUTAWAY_HALF_WIDTH * 0.55, CUTAWAY_HALF_WIDTH, absf(d.x))
	var near_w := smoothstep(CUTAWAY_NEAR, CUTAWAY_FULL_DY, d.y)
	var far_w := 1.0 - smoothstep(CUTAWAY_FADE_DY, CUTAWAY_DEPTH, d.y)
	return clampf(wx * near_w * far_w, 0.0, 1.0)

## Rendered wall height; never exceeds base_height and never drops below curb
## (or below base_height itself if a caller passes an already-low block).
static func cutaway_height(cell_center: Vector2, base_height: float, ship_pos: Vector2) -> float:
	if base_height <= 0.0:
		return maxf(0.0, base_height)
	var floor_h := minf(base_height, CURB_HEIGHT)
	return lerpf(base_height, floor_h, cutaway_factor(cell_center, ship_pos))

## Window grows smoothly as pitch lowers: exact (84, 132) at 58 deg, up to 2.1x
## in low Chase so caps whose overhang projects onto the skiff also lower.
static func cutaway_window_for(pitch_deg: float) -> Vector2:
	var pitch := deg_to_rad(clampf(pitch_deg, 30.0, 80.0))
	var scale := clampf(tan(deg_to_rad(PITCH_DEG)) / tan(pitch), 1.0, 2.1)
	return Vector2(minf(120.0, CUTAWAY_HALF_WIDTH * scale), CUTAWAY_DEPTH * scale)

static func cutaway_factor_window(cell_center: Vector2, ship_pos: Vector2, half_width: float, depth: float) -> float:
	var hw := maxf(24.0, half_width)
	var dep := maxf(48.0, depth)
	var d := cell_center - ship_pos
	if d.y <= CUTAWAY_NEAR or d.y >= dep or absf(d.x) >= hw:
		return 0.0
	var wx := 1.0 - smoothstep(hw * 0.55, hw, absf(d.x))
	var near_w := smoothstep(CUTAWAY_NEAR, CUTAWAY_FULL_DY, d.y)
	var fade_start := maxf(CUTAWAY_FULL_DY + 8.0, dep - (CUTAWAY_DEPTH - CUTAWAY_FADE_DY) * (dep / CUTAWAY_DEPTH))
	var far_w := 1.0 - smoothstep(fade_start, dep, d.y)
	return clampf(wx * near_w * far_w, 0.0, 1.0)

## Highest cap allowed at cell_center so the segment target_3d -> cam_origin keeps
## RAY_CLEARANCE_MARGIN above the rendered cap; returns base_height when clear.
static func ray_limited_height(cell_center: Vector2, base_height: float, target_3d: Vector3, cam_origin: Vector3, near_fade: Vector2 = Vector2(8.0, 18.0)) -> float:
	if base_height <= 0.0:
		return maxf(0.0, base_height)
	var dz_cam := cam_origin.z - target_3d.z
	if dz_cam < 30.0:
		return base_height
	var dz := cell_center.y - target_3d.z
	if dz <= near_fade.x:
		return base_height
	var t := dz / dz_cam
	if t >= 0.92:
		return base_height
	var x_ray := lerpf(target_3d.x, cam_origin.x, t)
	var dx := absf(cell_center.x - x_ray)
	if dx >= 42.0:
		return base_height
	var wx := 1.0 - smoothstep(24.0, 42.0, dx)
	var wnear := smoothstep(near_fade.x, maxf(near_fade.x + 1.0, near_fade.y), dz)
	var wfar := 1.0 - smoothstep(0.78, 0.92, t)
	var weight := clampf(wx * wnear * wfar, 0.0, 1.0)
	if weight <= 0.0:
		return base_height
	var y_ray := lerpf(target_3d.y, cam_origin.y, t)
	var allowed := maxf(MIN_CURB_HEIGHT, y_ray - RAY_CLEARANCE_MARGIN)
	return lerpf(base_height, minf(base_height, allowed), weight)

## Camera-aware cutaway combining the pitch-scaled window with exact sightline
## clearance to both the skiff body and its near-floor rescue apron. At the
## default Tactical 100% frame it matches cutaway_height() bit-for-bit.
static func cutaway_height_for_camera(cell_center: Vector2, base_height: float, ship_pos: Vector2, pitch_deg: float, cam_origin: Vector3) -> float:
	if base_height <= 0.0:
		return maxf(0.0, base_height)
	var win := cutaway_window_for(pitch_deg)
	var w := cutaway_factor_window(cell_center, ship_pos, win.x, win.y)
	var h := lerpf(base_height, minf(base_height, CURB_HEIGHT), w)
	var body := Vector3(ship_pos.x, HOVER_SHIP + 1.0, ship_pos.y)
	var apron := Vector3(ship_pos.x, 2.0, ship_pos.y + 10.0)
	h = minf(h, ray_limited_height(cell_center, base_height, body, cam_origin))
	h = minf(h, ray_limited_height(cell_center, base_height, apron, cam_origin, Vector2(4.0, 16.0)))
	return clampf(h, minf(base_height, MIN_CURB_HEIGHT), base_height)

## Visual-only roll (around +X forward axis) and pitch for the skiff rig.
static func bank_pitch(velocity: Vector2, heading: Vector2, max_speed: float) -> Vector2:
	var h := heading.normalized() if heading.length_squared() > 0.0001 else Vector2.RIGHT
	var side := h.orthogonal()
	var frac := clampf(max_speed, 1.0, INF)
	var forward_v := clampf(velocity.dot(h) / frac, -1.0, 1.0)
	var lateral_v := clampf(velocity.dot(side) / frac, -1.0, 1.0)
	# x = roll radians (bank into lateral drift), y = pitch radians.
	return Vector2(deg_to_rad(-11.0 * lateral_v), deg_to_rad(-5.0 * forward_v))

## Deterministic non-negative integer hash for purely visual cell variation.
static func cell_hash(cell: Vector2i, seed_salt: int = 0) -> int:
	var h := int((cell.x * 73856093) ^ (cell.y * 19349663) ^ (seed_salt * 83492791))
	return h & 0x7fffffff

static func unit_hash(cell: Vector2i, channel: int = 0, seed_salt: int = 0) -> float:
	var h := cell_hash(cell, seed_salt) ^ ((channel + 1) * 2654435761)
	h = (h ^ (h >> 13)) * 1274126177
	h = h & 0x7fffffff
	return float(h % 10000) / 10000.0

## Identical falloff to Classic 2D CavernView.light_sample (single source of truth).
static func light_sample(point: Vector2, ship_pos: Vector2, ship_heading: Vector2, dock_pos: Vector2) -> float:
	var ambient := 0.30
	var offset := point - ship_pos
	var dist := offset.length()
	var radial := clampf(1.0 - dist / 230.0, 0.0, 1.0)
	radial = radial * radial * 0.62
	var cone := 0.0
	if dist > 1.0 and dist < 340.0:
		var alignment := offset.normalized().dot(ship_heading)
		var cone_shape := smoothstep(0.35, 0.96, alignment)
		cone = cone_shape * pow(clampf(1.0 - dist / 340.0, 0.0, 1.0), 1.4) * 0.55
	var dock_light := 0.0
	var dock_dist := point.distance_to(dock_pos)
	if dock_dist < 150.0:
		dock_light = pow(1.0 - dock_dist / 150.0, 2.0) * 0.45
	return clampf(ambient + radial + cone + dock_light, 0.18, 1.25)
