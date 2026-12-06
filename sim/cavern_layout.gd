class_name CavernLayout
extends RefCounted
## Immutable-by-convention output of CavernGenerator for one request/seed.

var grid: CavernGrid
var dock := Vector2i.ZERO
var vents: Array[Vector2i] = []
var wildlife_cells: Array[Vector2i] = []
var wildlife_archetypes: Array[int] = []
var chamber_centers: Array[Vector2i] = []
var frost_slicks: Array[Vector2i] = []
var cinder_fissures: Array[Vector2i] = []
var spore_pods: Array[Vector2i] = []
var biome_id: StringName = &"lethra"
var thermal_surges: bool = false
var vent_rate_mult: float = 1.0
var gas_decay: float = GameRules.GAS_DECAY
var seed_value: int = 0
var generator_version: int = GameRules.GENERATOR_VERSION
var engine_version: String = ""
var attempts_used: int = 0
var used_fallback: bool = false

func layout_digest() -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(grid.terrain_digest().to_utf8_buffer())
	ctx.update(String(biome_id).to_utf8_buffer())
	var coords := PackedInt32Array([dock.x, dock.y, int(thermal_surges), roundi(vent_rate_mult * 1000.0), roundi(gas_decay * 1000000.0)])
	for vent in vents:
		coords.append_array([vent.x, vent.y])
	for i in range(wildlife_cells.size()):
		var cell := wildlife_cells[i]
		var arch := wildlife_archetypes[i] if i < wildlife_archetypes.size() else 0
		coords.append_array([cell.x, cell.y, arch])
	for group in [frost_slicks, cinder_fissures, spore_pods]:
		coords.append(group.size())
		for cell: Vector2i in group:
			coords.append_array([cell.x, cell.y])
	ctx.update(coords.to_byte_array())
	return ctx.finish().hex_encode()
