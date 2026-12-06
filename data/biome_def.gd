class_name BiomeDef
extends Resource
## Immutable biome palette, rock mix, gas tuning and hazard densities.

@export var id: StringName = &"lethra"
@export var display_name: String = "Lethra Sub-Ice"
@export_multiline var tagline: String = ""
@export var accent: Color = Color("#83f5db")
@export var floor_color: Color = Color(0.13, 0.235, 0.28, 1)
@export var wall_tint: Color = Color(1, 1, 1, 1)
@export var memory_tint: Color = Color(0.42, 0.52, 0.66, 1)
@export var gas_color: Color = Color(0.86, 0.73, 0.25)
@export var abyss_color: Color = Color("#060b12")
@export var shale_ratio: float = 0.64
@export var gas_decay: float = 0.997
@export var vent_rate_mult: float = 1.0
@export var frost_slick_count: int = 0
@export var cinder_fissure_count: int = 0
@export var spore_pod_count: int = 0
@export var thermal_surges: bool = false
@export var surge_period_ticks: int = 840 # 14 s at 60 Hz
@export var hazard_summary: String = ""
