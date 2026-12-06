class_name WildlifeDef
extends Resource
## Immutable wildlife archetype shared by simulation, HUD and Sanctuary.

enum Archetype {
	GLOWFIN = 0,
	DARTLING = 1,
	LANTERN = 2,
}

@export var id: int = 0
@export var code: StringName = &"glowfin"
@export var display_name: String = "Glowfin Grazer"
@export var plural_name: String = "glowfins"
@export_multiline var behavior_note: String = ""
@export var berth_cost: int = 1
@export var skittish: bool = false
@export var orbit_radius: Vector2 = Vector2(15.0, 13.0)
@export var body_radius: float = 8.5
@export var body_color: Color = Color("#eea0cd")
@export var fin_color: Color = Color(0.97, 0.77, 0.89, 0.78)
@export var eye_color: Color = Color("#fff2d8")
