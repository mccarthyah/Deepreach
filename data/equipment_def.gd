class_name EquipmentDef
extends Resource
## Immutable Hangar module fitted before a campaign expedition.

@export var id: StringName = &"standard"
@export var display_name: String = "Standard Issue"
@export_multiline var summary: String = ""
@export var unlock_after_stage: int = 0
@export var speed_mult: float = 1.0
@export var accel_mult: float = 1.0
@export var cutter_mult: float = 1.0
@export var threshold_bonus: float = 0.0
@export var hold_bonus: int = 0
@export var hull_bonus: float = 0.0
@export var dock_repair_bonus: float = 0.0
@export var safe_regen: float = 0.0
@export var sonar_cooldown_mult: float = 1.0
