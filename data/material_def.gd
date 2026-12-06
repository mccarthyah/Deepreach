class_name MaterialDef
extends Resource
## Immutable terrain definition shared by simulation and presentation.

@export var id: int = 0
@export var display_name: String = "Floor"
@export var cuttable: bool = false
## Seconds of cutter contact required at cutter_power = 1.0.
@export var durability: float = 0.0
@export var base_color: Color = Color("#24404b")
@export var rim_color: Color = Color("#24404b")
@export var minimap_color: Color = Color("#3f6876")
