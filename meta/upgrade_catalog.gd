class_name UpgradeCatalog
extends RefCounted
## Permanent Hangar upgrade tracks (Campaign) and run-only boons (Endless).

const MAX_LEVEL := 3
const COSTS: Array[int] = [60, 120, 220]

const TRACKS: Array[Dictionary] = [
	{
		"id": &"thrusters",
		"name": "Ion Thrusters",
		"per_level": "+5% speed & acceleration",
		"summary": "Faster cruise and tighter lane changes.",
	},
	{
		"id": &"cutter",
		"name": "Cutter Array",
		"per_level": "+12% cutter power",
		"summary": "Opens shale and sinter shortcuts sooner.",
	},
	{
		"id": &"scrubber",
		"name": "Gas Scrubber",
		"per_level": "+3% safe gas threshold",
		"summary": "Delays hull exposure in tainted air.",
	},
	{
		"id": &"plating",
		"name": "Hull Plating",
		"per_level": "+10 max hull",
		"summary": "More margin for long return trips.",
	},
]

const BOONS: Array[Dictionary] = [
	{"id": &"thrusters", "name": "Overburn Jets", "desc": "+8% speed & acceleration", "max_stacks": 99},
	{"id": &"cutter", "name": "Harmonic Emitter", "desc": "+20% cutter power", "max_stacks": 99},
	{"id": &"scrubber", "name": "Deep Scrubber", "desc": "+5% safe gas threshold", "max_stacks": 99},
	{"id": &"plating", "name": "Ablative Lattice", "desc": "+20 max hull · restores 20 hull", "max_stacks": 99},
	{"id": &"hold", "name": "Berth Cradle", "desc": "+1 hold capacity", "max_stacks": 3},
	{"id": &"nanorepair", "name": "Nano Swarm", "desc": "+0.6 hull/s in clean air", "max_stacks": 99},
	{"id": &"sonar", "name": "Sonar Capacitor", "desc": "-20% sonar cooldown", "max_stacks": 4},
	{"id": &"dock_surplus", "name": "Dock Surplus", "desc": "+10 dock repair per animal", "max_stacks": 99},
]

static func cost_for_level(current_level: int) -> int:
	if current_level < 0 or current_level >= MAX_LEVEL:
		return -1
	return COSTS[current_level]

static func track_by_id(id: StringName) -> Dictionary:
	for track in TRACKS:
		if track["id"] == id:
			return track
	return {}

static func boon_by_id(id: StringName) -> Dictionary:
	for boon in BOONS:
		if boon["id"] == id:
			return boon
	return {}

static func add_boon(boons: Dictionary, id: StringName) -> Dictionary:
	var next := boons.duplicate()
	var def := boon_by_id(id)
	if def.is_empty():
		return next
	var current := int(next.get(id, 0))
	next[id] = mini(int(def["max_stacks"]), current + 1)
	return next

## Deterministic 3-card boon draft for (run_seed, cleared_depth).
static func roll_boons(run_seed: int, depth: int, current_boons: Dictionary = {}) -> Array[Dictionary]:
	var rng := RandomNumberGenerator.new()
	rng.seed = CampaignCatalog.endless_seed(run_seed, depth * 7919 + 17)
	var pool: Array[Dictionary] = []
	for boon in BOONS:
		var id: StringName = boon["id"]
		if int(current_boons.get(id, 0)) < int(boon["max_stacks"]):
			pool.append(boon)
	for i in range(pool.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp := pool[i]
		pool[i] = pool[j]
		pool[j] = tmp
	return pool.slice(0, mini(3, pool.size()))
