#!/usr/bin/env bash
# Installs the Godot editor binary and only the single-threaded web export templates
# (the full template archive is 1.3 GB; the two web templates are ~20 MB, so CI caches those).
# Usage: tools/ci/install_godot.sh [godot_version]
#   binary    -> ${GODOT_HOME:-~/.godot-ci}/godot
#   templates -> ~/.local/share/godot/export_templates/<version>.stable/
# Skips whatever is already installed, so it is safe to run after a cache restore.
set -euo pipefail
V="${1:-4.5.1}"
BIN_DIR="${GODOT_HOME:-$HOME/.godot-ci}"
TPL_DIR="$HOME/.local/share/godot/export_templates/${V}.stable"
URL="${GODOT_DOWNLOADS:-https://github.com/godotengine/godot-builds/releases/download/${V}-stable}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$BIN_DIR" "$TPL_DIR"

if [[ ! -x "$BIN_DIR/godot" ]]; then
	curl -fsSL -o "$TMP/godot.zip" "$URL/Godot_v${V}-stable_linux.x86_64.zip"
	unzip -q "$TMP/godot.zip" -d "$TMP"
	mv "$TMP/Godot_v${V}-stable_linux.x86_64" "$BIN_DIR/godot"
	chmod +x "$BIN_DIR/godot"
fi

if [[ ! -f "$TPL_DIR/web_nothreads_release.zip" ]]; then
	curl -fsSL -o "$TMP/templates.tpz" "$URL/Godot_v${V}-stable_export_templates.tpz"
	unzip -q -j -o "$TMP/templates.tpz" templates/version.txt 'templates/web_nothreads_*' -d "$TPL_DIR"
fi

"$BIN_DIR/godot" --headless --version
ls "$TPL_DIR"
