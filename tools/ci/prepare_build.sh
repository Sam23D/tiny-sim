#!/usr/bin/env bash
# Prepares a checkout for a release build (CI, or a throwaway local worktree):
#   1. strips the editor-only Godot MCP Pro plugin and its autoloads from project.godot,
#   2. stamps application/config/version when a version is given,
#   3. imports resources headless (fresh checkouts have no .godot/).
# Usage: tools/ci/prepare_build.sh [version]    (GODOT=path/to/godot to override the binary)
# Never run it in your working copy: it edits project.godot.
set -euo pipefail
cd "$(dirname "$0")/../.."
GODOT="${GODOT:-godot}"
VERSION="${1:-}"
VERSION="${VERSION#v}"  # tag v0.6.0 -> 0.6.0

sed -i '/^MCP[A-Za-z]*="\*res:\/\/addons\/godot_mcp\//d' project.godot
sed -i 's|^enabled=PackedStringArray(.*godot_mcp.*)$|enabled=PackedStringArray()|' project.godot
if grep -q godot_mcp project.godot; then
	echo "prepare_build: project.godot still references godot_mcp" >&2
	exit 1
fi

if [[ -n "$VERSION" ]]; then
	sed -i "s|^config/version=.*|config/version=\"$VERSION\"|" project.godot
	grep -q "^config/version=\"$VERSION\"" project.godot
fi

# --import exits non-zero on some harmless warnings; script errors are caught by the tests.
"$GODOT" --headless --path . --import >/dev/null 2>&1 || true
echo "prepare_build: ready (version ${VERSION:-unchanged})"
