class_name CavernRequest
extends RefCounted
## Generation-time parameters for CavernGenerator.generate_request.
## hazard_density defaults to 0 so plain requests reproduce Phase 1 layouts.

var seed_value: int = GameRules.DEFAULT_SEED
var biome: BiomeDef = null
var wildlife_archetypes: Array[int] = [0, 0, 0, 0]
var vent_count: int = 3
var hazard_density: float = 0.0
var thermal_surges_override: bool = false
var max_attempts: int = CavernGenerator.DEFAULT_MAX_ATTEMPTS
var force_fallback: bool = false
var grid_size: Vector2i = GameRules.GRID_SIZE

func resolved_biome() -> BiomeDef:
	return biome if biome != null else GameRules.biome_by_id(&"lethra")
