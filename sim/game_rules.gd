class_name GameRules
extends RefCounted
## Pinned versions and shared tuning defaults for Deepreach.
## All values originate from the Deepreach design documents and prototype.

const ENGINE_PIN := "4.7.2-stable"
const ENGINE_BUILD_PIN := "4.7.2.stable.official.ed1daf0bf"
const GENERATOR_VERSION := 3
const SIM_VERSION := 2
const SAVE_SCHEMA := 1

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

# Phase 2-4 tuning.
const SONAR_COOLDOWN := 6.0
const SONAR_DURATION := 4.0
const SONAR_RANGE_CELLS := 22.0
const FROST_ACCEL_MULT := 0.55
const FROST_DRAG_MULT := 0.18
const CINDER_DPS := 6.0
const SURGE_TELEGRAPH_TICKS := 150
const SURGE_ERUPT_TICKS := 120
const SURGE_RADIUS := 96.0
const SURGE_DPS := 10.0
const SURGE_INJECT_MULT := 3.0
const POD_TRIGGER_RADIUS := 12.0
const POD_DISARM_TIME := 0.12
const POD_BLOOM := 0.65
const POD_BONUS_SALVAGE := 5
const DARTLING_TRIGGER_RANGE := 130.0
const DARTLING_SAFE_SPEED := 105.0
const DARTLING_FLEE_SPEED := 115.0
const DARTLING_TETHER_CELLS := 4.0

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
const BIOME_PATHS: Array[String] = [
	"res://data/biomes/lethra.tres",
	"res://data/biomes/emberveil.tres",
	"res://data/biomes/mycel.tres",
]
const EQUIPMENT_IDS: Array[StringName] = [
	&"standard", &"aegis", &"resonance", &"overdrive", &"compressor", &"nanoforge",
]
const WILDLIFE_PATHS: Array[String] = [
	"res://data/wildlife/glowfin.tres",
	"res://data/wildlife/dartling.tres",
	"res://data/wildlife/lantern.tres",
]
const UPGRADE_TRACKS: Array[StringName] = [&"thrusters", &"cutter", &"scrubber", &"plating"]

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

static func ship_by_id(id: StringName) -> ShipLoadout:
	for ship in load_ships():
		if ship.id == id:
			return ship
	return load_ships()[0]

static func load_biomes() -> Array[BiomeDef]:
	var result: Array[BiomeDef] = []
	for path in BIOME_PATHS:
		var def := ResourceLoader.load(path, "Resource", ResourceLoader.CACHE_MODE_REUSE) as BiomeDef
		if def != null:
			result.append(def)
	return result

static func biome_by_id(id: StringName) -> BiomeDef:
	var biomes := load_biomes()
	for biome in biomes:
		if biome.id == id:
			return biome
	return biomes[0]

static func load_equipment() -> Array[EquipmentDef]:
	var result: Array[EquipmentDef] = []
	for id in EQUIPMENT_IDS:
		var path := "res://data/equipment/%s.tres" % String(id)
		var def := ResourceLoader.load(path, "Resource", ResourceLoader.CACHE_MODE_REUSE) as EquipmentDef
		if def != null:
			result.append(def)
	return result

static func equipment_by_id(id: StringName) -> EquipmentDef:
	var all := load_equipment()
	for item in all:
		if item.id == id:
			return item
	return all[0]

static func load_wildlife_defs() -> Array[WildlifeDef]:
	var result: Array[WildlifeDef] = []
	for path in WILDLIFE_PATHS:
		var def := ResourceLoader.load(path, "Resource", ResourceLoader.CACHE_MODE_REUSE) as WildlifeDef
		if def != null:
			result.append(def)
	return result

static func wildlife_def(archetype: int) -> WildlifeDef:
	var defs := load_wildlife_defs()
	if archetype >= 0 and archetype < defs.size():
		return defs[archetype]
	return defs[0]

static func empty_upgrade_levels() -> Dictionary:
	return {&"thrusters": 0, &"cutter": 0, &"scrubber": 0, &"plating": 0}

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
