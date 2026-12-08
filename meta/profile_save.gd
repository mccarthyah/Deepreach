class_name ProfileSave
extends RefCounted
## Versioned persistent player profile with sanitized loads, atomic temp/backup
## writes, corruption quarantine and idempotent run reward commits.

const DEFAULT_PATH := "user://deepreach_profile_v1.json"
const MAX_RESIDENTS := 60

var path: String = DEFAULT_PATH
var data: Dictionary = {}
var last_load_recovered: bool = false
var last_save_ok: bool = true

func _init(custom_path: String = DEFAULT_PATH) -> void:
	path = custom_path
	data = defaults()

static func defaults() -> Dictionary:
	return {
		"schema": GameRules.SAVE_SCHEMA,
		"run_serial": 0,
		"salvage": 0,
		"lifetime_rescued": 0,
		"campaign_completed": 0,
		"campaign_stages": {},
		"unlocked_ships": ["kestrel"],
		"unlocked_equipment": ["standard"],
		"selected_ship": "kestrel",
		"selected_equipment": "standard",
		"upgrades": {"thrusters": 0, "cutter": 0, "scrubber": 0, "plating": 0},
		"sanctuary": [],
		"sanctuary_totals": {"by_biome": {}, "by_archetype": {}},
		"endless": {"best_depth": 0, "best_score": 0, "runs": 0, "total_extracted": 0},
		"settings": {
			"volume": 0.8, "muted": false, "screen_shake": true,
			"touch_mode": "auto", "touch_scale": 1.25, "seen_intro": false,
			"view_mode": "2.5d", "detail_3d": "auto",
			"camera_25d": "tactical", "zoom_25d": 1.0,
		},
	}

func next_run_serial() -> int:
	data["run_serial"] = int(data.get("run_serial", 0)) + 1
	save_to_disk()
	return int(data["run_serial"])

func load_from_disk() -> void:
	last_load_recovered = false
	if not FileAccess.file_exists(path):
		# Recover from a leftover backup if a prior process stopped mid-rename.
		if FileAccess.file_exists(path + ".bak"):
			var recovered := _read_dictionary(path + ".bak")
			if not recovered.is_empty():
				data = _sanitize(recovered)
				last_load_recovered = true
				save_to_disk()
				return
		data = defaults()
		save_to_disk()
		return

	var raw := FileAccess.get_file_as_string(path)
	var json := JSON.new()
	var parsed: Variant = null
	if json.parse(raw) == OK:
		parsed = json.data
	if not parsed is Dictionary:
		_quarantine_corrupt(raw)
		data = defaults()
		last_load_recovered = true
		save_to_disk()
		return
	data = _sanitize(parsed as Dictionary)

func _read_dictionary(file_path: String) -> Dictionary:
	if not FileAccess.file_exists(file_path):
		return {}
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(file_path)) != OK:
		return {}
	return (json.data as Dictionary) if json.data is Dictionary else {}

func _quarantine_corrupt(raw: String) -> void:
	var quarantine := path + ".corrupted"
	if FileAccess.file_exists(quarantine):
		quarantine = "%s.corrupted.%d" % [path, Time.get_ticks_msec()]
	var file := FileAccess.open(quarantine, FileAccess.WRITE)
	if file != null:
		file.store_string(raw)
		file.close()
	var abs_path := ProjectSettings.globalize_path(path)
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(abs_path)

func save_to_disk() -> bool:
	data = _sanitize(data)
	var abs_path := ProjectSettings.globalize_path(path)
	var base_dir := abs_path.get_base_dir()
	DirAccess.make_dir_recursive_absolute(base_dir)
	var abs_tmp := abs_path + ".tmp"
	var abs_bak := abs_path + ".bak"

	var file := FileAccess.open(path + ".tmp", FileAccess.WRITE)
	if file == null:
		last_save_ok = false
		return false
	file.store_string(JSON.stringify(data, "\t"))
	file.flush()
	file.close()

	if FileAccess.file_exists(abs_bak):
		DirAccess.remove_absolute(abs_bak)
	var had_existing := FileAccess.file_exists(abs_path)
	if had_existing:
		if DirAccess.rename_absolute(abs_path, abs_bak) != OK:
			DirAccess.remove_absolute(abs_tmp)
			last_save_ok = false
			return false
	if DirAccess.rename_absolute(abs_tmp, abs_path) != OK:
		if had_existing and FileAccess.file_exists(abs_bak):
			DirAccess.rename_absolute(abs_bak, abs_path)
		last_save_ok = false
		return false
	if FileAccess.file_exists(abs_bak):
		DirAccess.remove_absolute(abs_bak)
	last_save_ok = true
	return true

func reset_all() -> void:
	data = defaults()
	save_to_disk()

func delete_files() -> void:
	for suffix in ["", ".tmp", ".bak", ".corrupted"]:
		var target := ProjectSettings.globalize_path(path + suffix)
		if FileAccess.file_exists(target):
			DirAccess.remove_absolute(target)

# --- Sanitization -----------------------------------------------------------

func _sanitize(input: Dictionary) -> Dictionary:
	var clean := defaults()
	clean["run_serial"] = maxi(0, int(input.get("run_serial", 0)))
	clean["salvage"] = clampi(int(input.get("salvage", 0)), 0, 9999999)
	clean["lifetime_rescued"] = maxi(0, int(input.get("lifetime_rescued", 0)))
	clean["campaign_completed"] = clampi(int(input.get("campaign_completed", 0)), 0, CampaignCatalog.STAGE_COUNT)

	var valid_ships: Array = ["kestrel"]
	if int(clean["campaign_completed"]) >= 2:
		valid_ships.append("morrow")
	if int(clean["campaign_completed"]) >= 4:
		valid_ships.append("flint")
	# Preserve any explicitly stored unlock only if it corresponds to progress.
	var raw_ships: Variant = input.get("unlocked_ships", [])
	if raw_ships is Array:
		for ship_id in raw_ships:
			var s := String(ship_id)
			if s in valid_ships and not (clean["unlocked_ships"] as Array).has(s):
				(clean["unlocked_ships"] as Array).append(s)
	clean["unlocked_ships"] = valid_ships

	var valid_equipment: Array = []
	var completed := int(clean["campaign_completed"])
	for item in GameRules.load_equipment():
		if item.unlock_after_stage <= completed:
			valid_equipment.append(String(item.id))
	clean["unlocked_equipment"] = valid_equipment

	var selected_ship := String(input.get("selected_ship", "kestrel"))
	clean["selected_ship"] = selected_ship if valid_ships.has(selected_ship) else "kestrel"
	var selected_eq := String(input.get("selected_equipment", "standard"))
	clean["selected_equipment"] = selected_eq if valid_equipment.has(selected_eq) else "standard"

	var raw_upgrades: Variant = input.get("upgrades", {})
	if raw_upgrades is Dictionary:
		for track in GameRules.UPGRADE_TRACKS:
			var key := String(track)
			(clean["upgrades"] as Dictionary)[key] = clampi(int((raw_upgrades as Dictionary).get(key, 0)), 0, UpgradeCatalog.MAX_LEVEL)

	var raw_stages: Variant = input.get("campaign_stages", {})
	if raw_stages is Dictionary:
		for stage in range(1, CampaignCatalog.STAGE_COUNT + 1):
			var key := str(stage)
			if not (raw_stages as Dictionary).has(key):
				continue
			var rec: Variant = (raw_stages as Dictionary)[key]
			if not rec is Dictionary:
				continue
			var d := rec as Dictionary
			(clean["campaign_stages"] as Dictionary)[key] = {
				"stars": clampi(int(d.get("stars", 0)), 0, 3),
				"best_time": maxf(-1.0, float(d.get("best_time", -1.0))),
				"best_hull": clampf(float(d.get("best_hull", 0.0)), 0.0, 100.0),
				"completions": maxi(0, int(d.get("completions", 0))),
			}

	var raw_residents: Variant = input.get("sanctuary", [])
	if raw_residents is Array:
		var start := maxi(0, (raw_residents as Array).size() - MAX_RESIDENTS)
		for i in range(start, (raw_residents as Array).size()):
			var entry: Variant = (raw_residents as Array)[i]
			if entry is Dictionary and (entry as Dictionary).has("uid") and (entry as Dictionary).has("name"):
				var e := (entry as Dictionary).duplicate()
				e["archetype"] = clampi(int(e.get("archetype", 0)), 0, 2)
				var biome := String(e.get("biome", "lethra"))
				e["biome"] = biome if biome in ["lethra", "emberveil", "mycel"] else "lethra"
				e["tint"] = clampf(float(e.get("tint", 0.0)), -0.25, 0.25)
				(clean["sanctuary"] as Array).append(e)

	var raw_totals: Variant = input.get("sanctuary_totals", {})
	if raw_totals is Dictionary:
		var by_biome: Variant = (raw_totals as Dictionary).get("by_biome", {})
		var by_arch: Variant = (raw_totals as Dictionary).get("by_archetype", {})
		if by_biome is Dictionary:
			for biome_id in ["lethra", "emberveil", "mycel"]:
				if (by_biome as Dictionary).has(biome_id):
					((clean["sanctuary_totals"] as Dictionary)["by_biome"] as Dictionary)[biome_id] = maxi(0, int((by_biome as Dictionary)[biome_id]))
		if by_arch is Dictionary:
			for arch in ["0", "1", "2"]:
				if (by_arch as Dictionary).has(arch):
					((clean["sanctuary_totals"] as Dictionary)["by_archetype"] as Dictionary)[arch] = maxi(0, int((by_arch as Dictionary)[arch]))

	var raw_endless: Variant = input.get("endless", {})
	if raw_endless is Dictionary:
		var e := raw_endless as Dictionary
		clean["endless"] = {
			"best_depth": maxi(0, int(e.get("best_depth", 0))),
			"best_score": maxi(0, int(e.get("best_score", 0))),
			"runs": maxi(0, int(e.get("runs", 0))),
			"total_extracted": maxi(0, int(e.get("total_extracted", 0))),
		}

	var raw_settings: Variant = input.get("settings", {})
	if raw_settings is Dictionary:
		var s := raw_settings as Dictionary
		var touch_mode := String(s.get("touch_mode", "auto")).to_lower()
		if not touch_mode in ["auto", "on", "off"]:
			touch_mode = "auto"
		var raw_scale := snappedf(clampf(float(s.get("touch_scale", 1.25)), 1.0, 1.5), 0.25)
		var view_mode := String(s.get("view_mode", "2.5d")).to_lower()
		if view_mode not in ["2.5d", "classic"]:
			view_mode = "2.5d"
		var detail_3d := String(s.get("detail_3d", "auto")).to_lower()
		if detail_3d not in ["auto", "full", "lite"]:
			detail_3d = "auto"
		var camera_25d := Cavern25Math.sanitize_camera_preset(String(s.get("camera_25d", "tactical")))
		var zoom_raw: Variant = s.get("zoom_25d", 1.0)
		var zoom_25d := 1.0
		if zoom_raw is float or zoom_raw is int:
			zoom_25d = Cavern25Math.sanitize_zoom(float(zoom_raw))
		clean["settings"] = {
			"volume": clampf(float(s.get("volume", 0.8)), 0.0, 1.0),
			"muted": bool(s.get("muted", false)),
			"screen_shake": bool(s.get("screen_shake", true)),
			"touch_mode": touch_mode,
			"touch_scale": raw_scale,
			"seen_intro": bool(s.get("seen_intro", false)),
			"view_mode": view_mode,
			"detail_3d": detail_3d,
			"camera_25d": camera_25d,
			"zoom_25d": zoom_25d,
		}
	return clean

# --- Queries & Hangar -------------------------------------------------------

func salvage() -> int:
	return int(data["salvage"])

func add_salvage(amount: int) -> void:
	data["salvage"] = clampi(salvage() + amount, 0, 9999999)

func completed_stages() -> int:
	return int(data["campaign_completed"])

func is_stage_unlocked(stage: int) -> bool:
	return stage >= 1 and stage <= mini(CampaignCatalog.STAGE_COUNT, completed_stages() + 1)

func stage_record(stage: int) -> Dictionary:
	var stages: Dictionary = data["campaign_stages"]
	return (stages.get(str(stage), {"stars": 0, "best_time": -1.0, "best_hull": 0.0, "completions": 0}) as Dictionary).duplicate()

func total_stars() -> int:
	var total := 0
	for rec: Dictionary in (data["campaign_stages"] as Dictionary).values():
		total += int(rec.get("stars", 0))
	return total

func is_ship_unlocked(id: StringName) -> bool:
	return (data["unlocked_ships"] as Array).has(String(id))

func is_equipment_unlocked(id: StringName) -> bool:
	return (data["unlocked_equipment"] as Array).has(String(id))

func select_ship(id: StringName) -> bool:
	if not is_ship_unlocked(id):
		return false
	data["selected_ship"] = String(id)
	return save_to_disk()

func select_equipment(id: StringName) -> bool:
	if not is_equipment_unlocked(id):
		return false
	data["selected_equipment"] = String(id)
	return save_to_disk()

func selected_ship() -> StringName:
	return StringName(String(data["selected_ship"]))

func selected_equipment() -> StringName:
	return StringName(String(data["selected_equipment"]))

func upgrade_level(track: StringName) -> int:
	return int((data["upgrades"] as Dictionary).get(String(track), 0))

func upgrade_cost(track: StringName) -> int:
	return UpgradeCatalog.cost_for_level(upgrade_level(track))

func purchase_upgrade(track: StringName) -> bool:
	var cost := upgrade_cost(track)
	if cost < 0 or salvage() < cost:
		return false
	add_salvage(-cost)
	(data["upgrades"] as Dictionary)[String(track)] = upgrade_level(track) + 1
	return save_to_disk()

func campaign_ship_stats() -> ShipStats:
	return ShipStats.compute(
		GameRules.ship_by_id(selected_ship()),
		GameRules.equipment_by_id(selected_equipment()),
		data["upgrades"]
	)

func settings() -> Dictionary:
	return data["settings"]

func update_setting(key: String, value: Variant) -> void:
	(data["settings"] as Dictionary)[key] = value
	save_to_disk()

# --- Sanctuary --------------------------------------------------------------

func sanctuary_entries(biome_filter: StringName = &"") -> Array:
	var all: Array = data["sanctuary"]
	if biome_filter == &"" or biome_filter == &"all":
		return all.duplicate(true)
	var filtered: Array = []
	for entry: Dictionary in all:
		if String(entry.get("biome", "")) == String(biome_filter):
			filtered.append(entry.duplicate())
	return filtered

func biome_rescue_count(biome_id: String) -> int:
	return int(((data["sanctuary_totals"] as Dictionary)["by_biome"] as Dictionary).get(biome_id, 0))

func archetype_rescue_count(archetype: int) -> int:
	return int(((data["sanctuary_totals"] as Dictionary)["by_archetype"] as Dictionary).get(str(archetype), 0))

func add_rescued_animals(entries: Array[Dictionary]) -> int:
	var added := 0
	var residents: Array = data["sanctuary"]
	var totals: Dictionary = data["sanctuary_totals"]
	var by_biome: Dictionary = totals["by_biome"]
	var by_arch: Dictionary = totals["by_archetype"]
	for entry in entries:
		var uid := String(entry.get("uid", ""))
		if uid.is_empty():
			continue
		var duplicate_found := false
		for existing: Dictionary in residents:
			if String(existing.get("uid", "")) == uid:
				duplicate_found = true
				break
		if duplicate_found:
			continue
		var forged := NameForge.forge(uid)
		var archetype := clampi(int(entry.get("archetype", 0)), 0, 2)
		var biome := String(entry.get("biome", "lethra"))
		if not biome in ["lethra", "emberveil", "mycel"]:
			biome = "lethra"
		residents.append({
			"uid": uid,
			"name": String(forged["name"]),
			"serial": int(forged["serial"]),
			"archetype": archetype,
			"biome": biome,
			"source": String(entry.get("source", "Expedition")),
			"tint": float(forged["tint"]),
		})
		by_biome[biome] = int(by_biome.get(biome, 0)) + 1
		var arch_key := str(archetype)
		by_arch[arch_key] = int(by_arch.get(arch_key, 0)) + 1
		data["lifetime_rescued"] = int(data["lifetime_rescued"]) + 1
		added += 1
	while residents.size() > MAX_RESIDENTS:
		residents.pop_front()
	return added

func build_manifest(sim: ExpeditionSim, cfg: RunConfig) -> Array[Dictionary]:
	return cfg.delivered_manifest(sim.wildlife)

# --- Idempotent run settlement ---------------------------------------------

func record_campaign_result(cfg: RunConfig, sim: ExpeditionSim) -> Dictionary:
	if sim.outcome_committed:
		return sim.committed_summary
	sim.outcome_committed = true
	var won := sim.run_state == ExpeditionSim.RunState.WON
	var delivered := sim.delivered_count()
	var stage := clampi(cfg.stage, 1, CampaignCatalog.STAGE_COUNT)
	var mission := CampaignCatalog.mission_for_stage(stage)
	var rescued_added := add_rescued_animals(build_manifest(sim, cfg))
	var pod_bonus := sim.pods_disarmed * GameRules.POD_BONUS_SALVAGE
	var summary := {
		"mode": &"campaign",
		"stage": stage,
		"won": won,
		"delivered": delivered,
		"total": sim.required_deliveries,
		"rescued_added": rescued_added,
		"stars": 0,
		"new_stars": 0,
		"first_clear": false,
		"salvage_gained": 0,
		"pod_bonus": pod_bonus,
		"unlocked_ship": &"",
		"unlocked_equipment": &"",
	}

	if won:
		var stars := CampaignCatalog.calculate_stars(true, sim.hull, sim.stats.hull_max, sim.sim_time, cfg.par_time)
		var stages: Dictionary = data["campaign_stages"]
		var key := str(stage)
		var prev := stage_record(stage)
		var old_stars := int(prev.get("stars", 0))
		var first_clear := int(prev.get("completions", 0)) == 0
		var new_stars := maxi(0, stars - old_stars)
		var base_reward := cfg.salvage_reward if first_clear else int(roundi(float(cfg.salvage_reward) * 0.4))
		var salvage_gain := base_reward + 15 * new_stars + pod_bonus
		prev["stars"] = maxi(old_stars, stars)
		var old_time := float(prev.get("best_time", -1.0))
		prev["best_time"] = sim.sim_time if old_time < 0.0 else minf(old_time, sim.sim_time)
		prev["best_hull"] = maxf(float(prev.get("best_hull", 0.0)), sim.hull / maxf(1.0, sim.stats.hull_max) * 100.0)
		prev["completions"] = int(prev.get("completions", 0)) + 1
		stages[key] = prev
		data["campaign_completed"] = maxi(completed_stages(), stage)

		var unlocked_ship: StringName = &""
		if mission.unlock_ship != &"" and not (data["unlocked_ships"] as Array).has(String(mission.unlock_ship)):
			(data["unlocked_ships"] as Array).append(String(mission.unlock_ship))
			unlocked_ship = mission.unlock_ship
		var unlocked_eq: StringName = &""
		if mission.unlock_equipment != &"" and not (data["unlocked_equipment"] as Array).has(String(mission.unlock_equipment)):
			(data["unlocked_equipment"] as Array).append(String(mission.unlock_equipment))
			unlocked_eq = mission.unlock_equipment

		add_salvage(salvage_gain)
		summary["stars"] = stars
		summary["new_stars"] = new_stars
		summary["first_clear"] = first_clear
		summary["salvage_gained"] = salvage_gain
		summary["unlocked_ship"] = unlocked_ship
		summary["unlocked_equipment"] = unlocked_eq
	else:
		var consolation := delivered * 10 + pod_bonus
		add_salvage(consolation)
		summary["salvage_gained"] = consolation

	save_to_disk()
	sim.committed_summary = summary
	return summary

func record_endless_result(cfg: RunConfig, sim: ExpeditionSim, extracted: bool) -> Dictionary:
	if sim.outcome_committed:
		return sim.committed_summary
	sim.outcome_committed = true
	var banked := cfg.endless_accrued_salvage if extracted else int(cfg.endless_accrued_salvage / 4)
	var score := CampaignCatalog.endless_score(
		cfg.endless_cleared_depths, cfg.endless_total_delivered, sim.hull, extracted
	)
	var rescued_added := add_rescued_animals(cfg.endless_manifest)
	var endless: Dictionary = data["endless"]
	var new_best_depth := cfg.endless_cleared_depths > int(endless["best_depth"])
	var new_best_score := score > int(endless["best_score"])
	endless["best_depth"] = maxi(int(endless["best_depth"]), cfg.endless_cleared_depths)
	endless["best_score"] = maxi(int(endless["best_score"]), score)
	endless["runs"] = int(endless["runs"]) + 1
	if extracted:
		endless["total_extracted"] = int(endless["total_extracted"]) + 1
	add_salvage(banked)
	save_to_disk()
	var summary := {
		"mode": &"endless",
		"won": extracted,
		"extracted": extracted,
		"depth_reached": cfg.depth,
		"cleared_depths": cfg.endless_cleared_depths,
		"delivered": cfg.endless_total_delivered,
		"rescued_added": rescued_added,
		"salvage_gained": banked,
		"score": score,
		"new_best_depth": new_best_depth,
		"new_best_score": new_best_score,
	}
	sim.committed_summary = summary
	return summary
