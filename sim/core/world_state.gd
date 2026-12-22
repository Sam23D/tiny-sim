class_name WorldState
extends RefCounted
## Authoritative sim state. Only apply() mutates it; views, UI, systems and command handlers
## read it. Ids that an event introduces travel in the event (from peek_id()) so replay
## recreates the same ids.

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
var workers: Dictionary = {}      # int -> Worker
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
		&"BuildingPlaced":
			var b := _add_building(ev.building_id, ev.def_id, ev.cell, ev.town_id, ev.state)
			_block_building(b)
			towns[b.town_id].recompute(self)
		&"WorkerArrived":
			var w := Worker.new(ev.worker_id, ev.town_id, ev.name, ev.tint, ev.cell)
			_claim_id(w.id)
			workers[w.id] = w
			towns[w.town_id].worker_ids.append(w.id)
		&"WorkerAssigned":
			workers[ev.worker_id].assignment = ev.building_id
			buildings[ev.building_id].workers.append(ev.worker_id)
		&"WorkerUnassigned":
			workers[ev.worker_id].assignment = -1
			buildings[ev.building_id].workers.erase(ev.worker_id)
		&"JobTaken":
			var w: Worker = workers[ev.worker_id]
			w.job = Job.from_event(ev)
			w.path.assign(ev.path)
			if w.job.node_id >= 0:
				nodes[w.job.node_id].reserved_by = w.id
		&"JobPhaseChanged":
			var w: Worker = workers[ev.worker_id]
			w.job.phase = ev.phase
			w.job.work_until = ev.work_until
			w.job.storage_id = ev.storage_id
			w.path.assign(ev.path)
		&"JobEnded":
			var w: Worker = workers[ev.worker_id]
			_release_node(w)
			w.job = null
			w.path.clear()
		&"WorkerMoved":
			var w: Worker = workers[ev.worker_id]
			w.cell = ev.to
			w.path.pop_front()
		&"NodeHarvested":
			var w: Worker = workers[ev.worker_id]
			_release_node(w)
			w.carry_item = ev.item
			w.carry_qty += ev.qty
			_set_node_stage(nodes[ev.node_id], ev.stage)
		&"NodeStageChanged":
			_set_node_stage(nodes[ev.node_id], ev.stage)
		&"ItemsStored":
			var w: Worker = workers[ev.worker_id]
			var b: Building = buildings[ev.building_id]
			b.storage[ev.item] = b.storage.get(ev.item, 0) + ev.qty
			w.carry_qty -= ev.qty
			if w.carry_qty == 0:
				w.carry_item = &""
			towns[b.town_id].recompute(self)


## Id the next introduced entity will get. Put it in the event; apply() claims it.
func peek_id() -> int:
	return _next_id


## Tick within the current day, 0..ticks_per_day-1.
func time_of_day() -> int:
	return tick % ticks_per_day


## MVP has a single town; multi-town code should look towns up by id instead.
func first_town() -> Town:
	return towns.values()[0] if not towns.is_empty() else null


func is_walkable(cell: Vector2i) -> bool:
	return nav.is_walkable(cell)


func _next() -> int:
	_next_id += 1
	return _next_id - 1


func _claim_id(id: int) -> void:
	_next_id = maxi(_next_id, id + 1)


func _create_world(seed_value: int, width: int, height: int) -> void:
	map_seed = seed_value
	map = MapGen.generate(seed_value, width, height)
	rng = SimRng.new(seed_value ^ 0x5eed)
	var town := Town.new(_next(), "Hamlet")
	towns[town.id] = town
	for spawn in map.spawns:
		var n := ResourceNode.new(_next(), spawn.def, spawn.cell, spawn.stage, day)
		nodes[n.id] = n
		node_at[n.cell] = n.id
	var camp := _add_building(_next(), &"camp", map.camp_cell, town.id, Building.State.COMPLETE)
	camp.storage = START_STOCK.duplicate()
	town.hub_id = camp.id
	town.recompute(self)
	_rebuild_nav()


func _add_building(id: int, def_id: StringName, cell: Vector2i, town_id: int, state: Building.State) -> Building:
	_claim_id(id)
	var b := Building.new(id, def_id, town_id, cell, state)
	buildings[b.id] = b
	for c in b.cells():
		building_at[c] = b.id
	towns[town_id].building_ids.append(b.id)
	return b


func _block_building(b: Building) -> void:
	var door := b.door_cell()
	for c in b.cells():
		nav.set_blocked(c, c != door)


func _release_node(w: Worker) -> void:
	if w.job == null or w.job.node_id < 0:
		return
	var n: ResourceNode = nodes.get(w.job.node_id)
	if n != null and n.reserved_by == w.id:
		n.reserved_by = -1


## stage -1 removes the node and frees its cell.
func _set_node_stage(n: ResourceNode, stage: int) -> void:
	if stage == -1:
		nodes.erase(n.id)
		node_at.erase(n.cell)
		nav.set_blocked(n.cell, false)
		return
	n.stage = stage
	n.stage_day = day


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
		_block_building(b)
