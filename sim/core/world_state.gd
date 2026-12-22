class_name WorldState
extends RefCounted
## Authoritative sim state. Only apply() mutates it; views, UI and command handlers read it.

const START_STOCK := {&"berries": 30, &"wood": 25}

var map_seed: int = 0
var tick: int = 0
var day: int = 1
var speed: int = 1
var ticks_per_day: int = 360
var map: MapData
var nav: NavGrid
var rng: SimRng
var towns: Dictionary = {}        # int -> Town
var buildings: Dictionary = {}    # int -> Building
var nodes: Dictionary = {}        # int -> ResourceNode
var node_at: Dictionary = {}      # Vector2i -> node id
var building_at: Dictionary = {}  # Vector2i -> building id
var _next_id: int = 1


func apply(ev: Dictionary) -> void:
	match ev.type:
		&"WorldCreated":
			_create_world(ev.map_seed, ev.width, ev.height)
		&"ClockTicked":
			tick += 1
		&"DayStarted":
			day = ev.day
		&"SpeedChanged":
			speed = ev.speed


## Tick within the current day, 0..ticks_per_day-1.
func time_of_day() -> int:
	return tick % ticks_per_day


## MVP has a single town; multi-town code should look towns up by id instead.
func first_town() -> Town:
	return towns.values()[0] if not towns.is_empty() else null


func is_walkable(cell: Vector2i) -> bool:
	return nav.is_walkable(cell)


func next_id() -> int:
	_next_id += 1
	return _next_id - 1


func _create_world(seed_value: int, width: int, height: int) -> void:
	map_seed = seed_value
	map = MapGen.generate(seed_value, width, height)
	rng = SimRng.new(seed_value ^ 0x5eed)
	var town := Town.new(next_id(), "Hamlet")
	towns[town.id] = town
	for spawn in map.spawns:
		_add_node(spawn.def, spawn.cell, spawn.stage)
	var camp := _add_building(&"camp", map.camp_cell, town.id, Building.State.COMPLETE)
	camp.storage = START_STOCK.duplicate()
	town.recompute(self)
	_rebuild_nav()


func _add_node(def_id: StringName, cell: Vector2i, stage: int) -> ResourceNode:
	var n := ResourceNode.new(next_id(), def_id, cell, stage)
	nodes[n.id] = n
	node_at[cell] = n.id
	return n


func _add_building(def_id: StringName, cell: Vector2i, town_id: int, state: Building.State) -> Building:
	var b := Building.new(next_id(), def_id, town_id, cell, state)
	buildings[b.id] = b
	for c in b.cells():
		building_at[c] = b.id
	towns[town_id].building_ids.append(b.id)
	return b


func _rebuild_nav() -> void:
	nav = NavGrid.new(Vector2i(map.width, map.height))
	for y in map.height:
		for x in map.width:
			var c := Vector2i(x, y)
			if map.is_forest(c):
				nav.set_blocked(c, true)
	for c: Vector2i in node_at:
		nav.set_blocked(c, true)
	for b: Building in buildings.values():
		var door := b.door_cell()
		for c in b.cells():
			nav.set_blocked(c, c != door)
