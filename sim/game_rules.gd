class_name GameRules
extends RefCounted
## Pinned versions and shared tuning defaults for Deepreach Phase 1.
## All values originate from GAME_DESIGN.md, TECHNICAL_DESIGN.md and the
## pre-existing Deepreach prototype.

const ENGINE_PIN := "4.7.2-stable"
const ENGINE_BUILD_PIN := "4.7.2.stable.official.ed1daf0bf"
const GENERATOR_VERSION := 2
const SIM_VERSION := 1

const GRID_SIZE := Vector2i(64, 48)
const CELL_SIZE := 32.0
const BORDER_THICKNESS := 2
const SHIP_RADIUS := 9.0

const SIM_HZ := 60
const SIM_DT := 1.0 / 60.0
const GAS_TICKS_PER_STEP := 6 # 10 Hz from the 60 Hz simulation clock.
const GAS_DT := 0.1

const GAS_DIFFUSION := 0.15
const GAS_DECAY := 0.997
const VENT_INJECTION := 0.22
## Hull points lost per second per unit of concentration above the ship filter.
const EXPOSURE_DAMAGE_PER_SECOND := 35.0

const WILDLIFE_COUNT := 4
const DEFAULT_SEED := 3071
const DOCK_RANGE := 48.0
const RESCUE_RANGE := 38.0
const DOCK_REPAIR_PER_GRAZER := 15.0
const CUTTER_RANGE := 62.0
const SIGHT_RADIUS := 8.25
const STICK_DEADZONE := 0.2

const MATERIAL_PATHS: Array[String] = [
	"res://data/materials/floor.tres",
	"res://data/materials/shale.tres",
	"res://data/materials/sinter.tres",
	"res://data/materials/bedrock.tres",
]
const SHIP_PATHS: Array[String] = [
	"res://data/ships/kestrel.tres",
	"res://data/ships/morrow.tres",
	"res://data/ships/flint.tres",
]

static func load_materials() -> Array[MaterialDef]:
	var result: Array[MaterialDef] = []
	for path in MATERIAL_PATHS:
		var def := ResourceLoader.load(path, "Resource", ResourceLoader.CACHE_MODE_REUSE) as MaterialDef
		if def != null:
			result.append(def)
	return result

static func load_ships() -> Array[ShipLoadout]:
	var result: Array[ShipLoadout] = []
	for path in SHIP_PATHS:
		var def := ResourceLoader.load(path, "Resource", ResourceLoader.CACHE_MODE_REUSE) as ShipLoadout
		if def != null:
			result.append(def)
	return result

static func engine_string() -> String:
	var info := Engine.get_version_info()
	return "%d.%d.%d.%s.%s.%s" % [
		int(info["major"]), int(info["minor"]), int(info["patch"]),
		String(info["status"]), String(info["build"]), String(info["hash"]).left(9),
	]

static func engine_matches_pin() -> bool:
	var info := Engine.get_version_info()
	return (
		int(info["major"]) == 4
		and int(info["minor"]) == 7
		and int(info["patch"]) == 2
		and String(info["status"]) == "stable"
	)
