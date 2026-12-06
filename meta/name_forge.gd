class_name NameForge
extends RefCounted
## Deterministic names and tint offsets for Sanctuary residents (FNV-1a 64-bit).

const STARTS: Array[String] = [
	"Lu", "Pi", "Sa", "Ni", "O", "Ve", "Mi", "Ko", "Ze", "Ta",
	"I", "Bri", "Ce", "No", "Fe", "A", "Sy", "Lo", "Ka", "Ru",
]
const MIDDLES: Array[String] = ["l", "r", "n", "m", "v", "s", "th", "f", "ph", "dr"]
const ENDINGS: Array[String] = ["a", "o", "i", "ee", "is", "en", "yn", "us", "elle", "ix"]

static func forge(uid: String) -> Dictionary:
	var h := fnv1a(uid)
	var start := STARTS[int(h % STARTS.size())]
	var mid := MIDDLES[int((h >> 8) % MIDDLES.size())]
	var end := ENDINGS[int((h >> 16) % ENDINGS.size())]
	var short_form := ((h >> 24) % 4) == 0
	var name := start + end if short_form else start + mid + end
	var tint := (float(int((h >> 32) % 241)) / 240.0 - 0.5) * 0.24
	return {"name": name, "tint": tint, "serial": int((h >> 40) % 90) + 10}

static func fnv1a(text: String) -> int:
	var hash: int = 1469598103934665603 # Fits in signed 64-bit (< 2^63).
	for byte in text.to_utf8_buffer():
		hash = (hash ^ int(byte)) & 0x7fffffffffffffff
		hash = (hash * 1099511628211) & 0x7fffffffffffffff
	return hash

static func apply_tint(base: Color, tint: float) -> Color:
	if tint >= 0.0:
		return base.lerp(Color.WHITE, tint)
	return base.lerp(Color(0.25, 0.35, 0.65), -tint)
