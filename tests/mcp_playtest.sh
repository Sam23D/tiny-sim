#!/usr/bin/env bash
# MVP smoke playtest through Godot MCP Pro (spec §18): start -> place house -> assign
# woodcutter -> advance 1 day -> assert stock changed. Needs the editor open on this project.
# Usage: MCP_CLI=/path/to/server/build/cli.js tests/mcp_playtest.sh
set -euo pipefail
CLI="${MCP_CLI:-$HOME/Downloads/godot-mcp-pro-v1.14.1/server/build/cli.js}"

mcp() {
	for _ in 1 2 3 4; do
		if out=$(node "$CLI" "$@" 2>&1); then printf '%s\n' "$out"; return 0; fi
		sleep 2
	done
	printf '%s\n' "$out" >&2
	return 1
}

mcp scene play --mode main >/dev/null
sleep 4
result=$(mcp runtime exec --code 'var host = get_node("/root/Main/LocalHost")
var w = host.world
var town = w.first_town()
var before = town.stock.duplicate()
var reserved = {}
var house = DevSpawner.best_spot(w, &"house", reserved)
var wood = DevSpawner.best_spot(w, &"woodcutter", reserved)
host.submit({type = &"PlaceBuilding", def_id = &"house", cell = house})
var wood_id = w.peek_id() + 1
host.submit({type = &"DebugPlaceBuilding", def_id = &"woodcutter", cell = wood})
host.advance_ticks(0)
host.submit({type = &"AssignWorker", building_id = wood_id})
host.advance_ticks(360)
var ok = town.stock != before and w.buildings[wood_id].workers.size() == 1 and w.day == 2
return "%s day %d before %s after %s" % ["PASS" if ok else "FAIL", w.day, before, town.stock]' | grep return_value)
mcp scene stop >/dev/null
echo "$result"
[[ "$result" == *PASS* ]]
