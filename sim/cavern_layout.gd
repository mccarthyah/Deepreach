class_name CavernLayout
extends RefCounted
## Immutable-by-convention output of CavernGenerator for one seed.

var grid: CavernGrid
var dock := Vector2i.ZERO
var vents: Array[Vector2i] = []
var wildlife_cells: Array[Vector2i] = []
var chamber_centers: Array[Vector2i] = []
var seed_value: int = 0
var generator_version: int = GameRules.GENERATOR_VERSION
var engine_version: String = ""
var attempts_used: int = 0
var used_fallback: bool = false

func layout_digest() -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(grid.terrain_digest().to_utf8_buffer())
	var coords := PackedInt32Array([dock.x, dock.y])
	for vent in vents:
		coords.append_array([vent.x, vent.y])
	for cell in wildlife_cells:
		coords.append_array([cell.x, cell.y])
	ctx.update(coords.to_byte_array())
	return ctx.finish().hex_encode()
