class_name ShipLoadout
extends Resource
## Immutable ship loadout definition selectable at Relay Dock.

@export var id: StringName = &"kestrel"
@export var display_name: String = "Kestrel"
@export_multiline var summary: String = ""
@export var hold_capacity: int = 2
@export var max_speed: float = 265.0
@export var acceleration: float = 980.0
## Passive deceleration when no thrust is applied; gives a brief coast.
@export var coast_drag: float = 420.0
@export var cutter_power: float = 1.0
## Gas concentration at or below this threshold causes no hull damage.
@export var gas_threshold: float = 0.20
@export var hull_max: float = 100.0
@export var accent: Color = Color("#a9fff0")
