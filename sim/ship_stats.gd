class_name ShipStats
extends RefCounted
## Effective per-run ship stats computed from base loadout, fitted equipment,
## permanent upgrades (Campaign) and run-only boons (Endless). Base resources
## are never mutated.

var ship_id: StringName = &"kestrel"
var display_name: String = "Kestrel"
var equipment_id: StringName = &"standard"
var equipment_name: String = "Standard Issue"
var hold_capacity: int = 2
var max_speed: float = 265.0
var acceleration: float = 980.0
var coast_drag: float = 420.0
var cutter_power: float = 1.0
var gas_threshold: float = 0.20
var hull_max: float = 100.0
var dock_repair_per_grazer: float = GameRules.DOCK_REPAIR_PER_GRAZER
var safe_regen: float = 0.0
var sonar_cooldown_mult: float = 1.0
var accent: Color = Color("#a9fff0")

static func compute(
	base: ShipLoadout,
	equipment: EquipmentDef = null,
	upgrades: Dictionary = {},
	boons: Dictionary = {}
) -> ShipStats:
	var s := ShipStats.new()
	s.ship_id = base.id
	s.display_name = base.display_name
	s.accent = base.accent
	if equipment != null:
		s.equipment_id = equipment.id
		s.equipment_name = equipment.display_name

	var eq_speed := equipment.speed_mult if equipment != null else 1.0
	var eq_accel := equipment.accel_mult if equipment != null else 1.0
	var eq_cutter := equipment.cutter_mult if equipment != null else 1.0
	var eq_thresh := equipment.threshold_bonus if equipment != null else 0.0
	var eq_hold := equipment.hold_bonus if equipment != null else 0
	var eq_hull := equipment.hull_bonus if equipment != null else 0.0
	var eq_repair := equipment.dock_repair_bonus if equipment != null else 0.0
	var eq_regen := equipment.safe_regen if equipment != null else 0.0
	var eq_sonar := equipment.sonar_cooldown_mult if equipment != null else 1.0

	var up_thr := clampi(int(upgrades.get(&"thrusters", upgrades.get("thrusters", 0))), 0, 3)
	var up_cut := clampi(int(upgrades.get(&"cutter", upgrades.get("cutter", 0))), 0, 3)
	var up_scr := clampi(int(upgrades.get(&"scrubber", upgrades.get("scrubber", 0))), 0, 3)
	var up_plt := clampi(int(upgrades.get(&"plating", upgrades.get("plating", 0))), 0, 3)

	var bn_thr := clampi(int(boons.get(&"thrusters", 0)), 0, 20)
	var bn_cut := clampi(int(boons.get(&"cutter", 0)), 0, 20)
	var bn_scr := clampi(int(boons.get(&"scrubber", 0)), 0, 20)
	var bn_plt := clampi(int(boons.get(&"plating", 0)), 0, 20)
	var bn_hold := clampi(int(boons.get(&"hold", 0)), 0, 4)
	var bn_nano := clampi(int(boons.get(&"nanorepair", 0)), 0, 20)
	var bn_sonar := clampi(int(boons.get(&"sonar", 0)), 0, 8)
	var bn_dock := clampi(int(boons.get(&"dock_surplus", 0)), 0, 20)

	var thr_mult := (1.0 + 0.05 * float(up_thr)) * (1.0 + 0.08 * float(bn_thr))
	s.max_speed = base.max_speed * eq_speed * thr_mult
	s.acceleration = base.acceleration * eq_accel * thr_mult
	s.coast_drag = base.coast_drag
	s.cutter_power = base.cutter_power * eq_cutter * (1.0 + 0.12 * float(up_cut)) * (1.0 + 0.20 * float(bn_cut))
	s.gas_threshold = clampf(
		base.gas_threshold + eq_thresh + 0.03 * float(up_scr) + 0.05 * float(bn_scr),
		0.0, 0.75
	)
	s.hull_max = maxf(40.0, base.hull_max + eq_hull + 10.0 * float(up_plt) + 20.0 * float(bn_plt))
	s.hold_capacity = clampi(base.hold_capacity + eq_hold + bn_hold, 1, 6)
	s.dock_repair_per_grazer = GameRules.DOCK_REPAIR_PER_GRAZER + eq_repair + 10.0 * float(bn_dock)
	s.safe_regen = eq_regen + 0.6 * float(bn_nano)
	s.sonar_cooldown_mult = maxf(0.25, eq_sonar * pow(0.80, float(bn_sonar)))
	return s
