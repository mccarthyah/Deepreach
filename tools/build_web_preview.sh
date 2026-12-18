#!/usr/bin/env bash
# Builds Deepreach's .pck from the canonical "HTML5" export preset
# (export_presets.cfg, Godot 4 platform="Web") with the pinned Godot editor and
# pairs it with official Godot 4.7.2 single-threaded web runtime files.
#
# Required env:
#   GODOT_BIN               Path to Godot_v4.7.2-stable_linux.x86_64
#   GODOT_WEB_RUNTIME_DIR   Directory containing official 4.7.2 index.js,
#                           index.wasm and audio worklet scripts.
# Optional env:
#   OUT_DIR                 Output directory (default: build/web, gitignored).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
: "${GODOT_BIN:?Set GODOT_BIN to the Godot 4.7.2-stable binary}"
: "${GODOT_WEB_RUNTIME_DIR:?Set GODOT_WEB_RUNTIME_DIR to official 4.7.2 web runtime files}"
OUT_DIR="${OUT_DIR:-$ROOT/build/web}"

mkdir -p "$OUT_DIR"
"$GODOT_BIN" --headless --path "$ROOT" --import >/dev/null
"$GODOT_BIN" --headless --path "$ROOT" --export-pack "HTML5" "$OUT_DIR/index.pck"

for file in index.js index.wasm index.audio.worklet.js index.audio.position.worklet.js; do
	if [[ ! -f "$GODOT_WEB_RUNTIME_DIR/$file" ]]; then
		echo "Missing web runtime file: $GODOT_WEB_RUNTIME_DIR/$file" >&2
		exit 1
	fi
	cp "$GODOT_WEB_RUNTIME_DIR/$file" "$OUT_DIR/$file"
done

# Static favicon assets (excluded from the .pck; served beside index.html).
cp "$ROOT"/tools/web_icons/*.png "$OUT_DIR/"

PCK_SIZE="$(stat -c %s "$OUT_DIR/index.pck")"
WASM_SIZE="$(stat -c %s "$OUT_DIR/index.wasm")"
sed -e "s/__PCK_SIZE__/$PCK_SIZE/g" -e "s/__WASM_SIZE__/$WASM_SIZE/g" \
	"$ROOT/tools/web_shell.html" > "$OUT_DIR/index.html"

echo "Web build ready in $OUT_DIR (pck=$PCK_SIZE bytes, wasm=$WASM_SIZE bytes)"
echo "Serve with: python3 $ROOT/tools/serve_web.py $OUT_DIR"
