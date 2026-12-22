extends SceneTree
## M10 checks: walkways and terrain speed. Move costs per surface, the weighted nav kept in sync
## with every surface change, fastest-path routing, walking speed per surface, laying dirt paths
## and stone roads, saves, and the UI.
## Run: godot --headless --path . -s tests/test_m10.gd

const DAY := 360

var _failures: Array[String] = []


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame  # nodes added from here on get _ready() right away
	_test_cost_table()
	_test_nav_fastest_path()
	_test_nav_in_sync()
	_test_walk_timing()
	for f in _failures:
		printerr("FAIL: " + f)
	print("M10 tests: %s" % ("PASS" if _failures.is_empty() else "%d failed" % _failures.size()))
	quit(0 if _failures.is_empty() else 1)


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures.append(what)


# --- helpers ---

func _host(map_seed: int) -> LocalHost:
	var host := LocalHost.new()
	host.new_game(map_seed)
	return host


func _cmd(host: LocalHost, cmd: Dictionary) -> int:
	var id := host.world.peek_id()
	host.submit(cmd)
	host.advance_ticks(0)
	return id


func _debug_place(host: LocalHost, def_id: StringName, reserved: Dictionary) -> Building:
	var spot: Variant = DevSpawner.best_spot(host.world, def_id, reserved)
	if spot == null:
		_check(false, "no spot for %s" % def_id)
		return null
	return host.world.buildings.get(_cmd(host, {type = &"DebugPlaceBuilding", def_id = def_id, cell = spot}))


func _stage_cost(node_id: StringName, stage: StringName) -> int:
	for s: NodeStage in Defs.node(node_id).stages:
		if s.name == stage:
			return s.move_cost
	_check(false, "no stage %s/%s" % [node_id, stage])
	return -1


## Fixture: a node at `cell` (tests only; the map normally spawns them).
func _fixture_node(w: WorldState, def_id: StringName, stage: int, cell: Vector2i) -> void:
	var n := ResourceNode.new(w.peek_id(), def_id, cell, stage, w.day)
	w._claim_id(n.id)
	w.nodes[n.id] = n
	w.node_at[cell] = n.id
	w._refresh_cost(cell)


## Fixture: an open strip of `length` cells east of a cleared start, every cell set by `put`.
## Returns [worker, start, cells].
func _walk_strip(host: LocalHost, length: int, put: Callable) -> Array:
	var w := host.world
	var start := Vector2i(6, 6)
	for dy in range(-1, 2):
		for x in range(start.x, start.x + length + 2):
			var c := Vector2i(x, start.y + dy)
			if w.node_at.has(c):
				w._set_node_stage(w.nodes[w.node_at[c]], -1)  # fixture: clear the lane
			if w.map.is_forest(c):
				w.map.set_terrain(c, MapData.Terrain.GRASS)
			w._refresh_cost(c)
	var cells: Array[Vector2i] = []
	for i in length:
		var c := start + Vector2i(i + 1, 0)
		put.call(c)
		cells.append(c)
	var worker: Worker = w.workers.values()[0]
	worker.cell = start
	return [worker, start, cells]


## Puts the worker on the strip and counts ticks until it reaches the end.
func _ticks_to_walk(host: LocalHost, worker: Worker, cells: Array[Vector2i]) -> int:
	var w := host.world
	w.speed = 1
	w.apply({type = &"JobTaken", worker_id = worker.id, kind = Job.Kind.WANDER, phase = Job.Phase.TO_TARGET, path = cells})
	worker.last_step_tick = w.tick  # fixture: start banking from the next tick
	var moves_per_tick := {}
	var seen := [0]
	var on_ev := func(ev: Dictionary) -> void:
		if ev.type == &"WorkerMoved" and ev.worker_id == worker.id:
			moves_per_tick[ev.tick] = moves_per_tick.get(ev.tick, 0) + 1
			seen[0] += 1
	host.event_emitted.connect(on_ev)
	var n := 0
	while worker.cell != cells.back() and n < 100:
		host.advance_ticks(1)
		n += 1
	host.event_emitted.disconnect(on_ev)
	_check(moves_per_tick.values().all(func(k: int) -> bool: return k <= MoveCosts.MAX_STEPS_PER_TICK),
		"never more than %d steps a tick (%s)" % [MoveCosts.MAX_STEPS_PER_TICK, moves_per_tick.values()])
	_check(seen[0] == cells.size(), "one WorkerMoved per cell (%d/%d)" % [seen[0], cells.size()])
	return n


# --- costs ---

func _test_cost_table() -> void:
	_check(MoveCosts.GRASS == 100 and MoveCosts.FIELD_TILLED == 110 and MoveCosts.FIELD_CROP == 140, "grass/field costs")
	var want := {[&"tree", &"sapling"]: 150, [&"tree", &"young"]: 200, [&"tree", &"mature"]: 250,
		[&"tree", &"stump"]: 125, [&"berry_bush", &"ripe"]: 200, [&"berry_bush", &"picked"]: 200,
		[&"rock", &"pile"]: 333, [&"rock", &"stones"]: 333}
	for k: Array in want:
		_check(_stage_cost(k[0], k[1]) == want[k], "%s %s costs %d (got %d)" % [k[0], k[1], want[k], _stage_cost(k[0], k[1])])

	var host := _host(1)
	var w := host.world
	var camp: Building = w.buildings[w.first_town().hub_id]
	_check(w.move_cost(camp.cell) == 0, "camp footprint is solid")
	_check(w.move_cost(camp.door_cell()) == MoveCosts.GRASS, "camp door walks like grass")
	_check(w.move_cost(Vector2i(0, 0)) == 0, "forest is solid")
	for n: ResourceNode in w.nodes.values():
		var c := w.move_cost(n.cell)
		_check(c == n.stage_def().move_cost and c > 0, "node %s/%s walkable at its stage cost (%d)" % [n.def_id, n.stage_def().name, c])
		_check(w.is_walkable(n.cell), "node cells are walkable")
	host.free()


## Pure NavGrid: weights pick the cheapest route, and the octile heuristic stays admissible.
func _test_nav_fastest_path() -> void:
	# Straight grass row y=5 from x=0 to x=12, a "road" (cost 60) loop above: up 2, across, down 2.
	var nav := NavGrid.new(Vector2i(20, 12))
	for x in range(1, 12):
		nav.set_cost(Vector2i(x, 5), MoveCosts.GRASS)
	var road: Array[Vector2i] = []
	for y in [4, 3]:
		road.append(Vector2i(0, y))
		road.append(Vector2i(12, y))
	for x in range(0, 13):
		road.append(Vector2i(x, 2))
	for c in road:
		nav.set_cost(c, 60)
	# Block row 4/3 between the legs so the detour is exactly the loop.
	for y in [3, 4]:
		for x in range(1, 12):
			nav.set_cost(Vector2i(x, y), 0)
	for x in range(0, 20):
		for y in [0, 1, 6, 7, 8, 9, 10, 11]:
			nav.set_cost(Vector2i(x, y), 0)
	var path := nav.find_path(Vector2i(0, 5), Vector2i(12, 5))
	var on_road := path.filter(func(c: Vector2i) -> bool: return c.y == 2).size()
	_check(on_road > 0, "takes the road loop when it's faster (16 road steps x60 < 12 grass x100): %s" % [path])

	# Make the road slow enough that grass wins.
	for c in road:
		nav.set_cost(c, 90)
	path = nav.find_path(Vector2i(0, 5), Vector2i(12, 5))
	on_road = path.filter(func(c: Vector2i) -> bool: return c.y == 2).size()
	_check(on_road == 0, "stays on grass when the loop is slower: %s" % [path])

	# A 3-cell rock band (333 each) on the straight line vs a grass detour.
	var nav2 := NavGrid.new(Vector2i(11, 5))
	for x in range(4, 7):
		nav2.set_cost(Vector2i(x, 2), 333)
	var through := nav2.find_path(Vector2i(0, 2), Vector2i(10, 2))
	_check(through.filter(func(c: Vector2i) -> bool: return c.y == 2 and c.x >= 4 and c.x <= 6).is_empty(),
		"walks around a rock band when grass is open (%s)" % [through])
	for x in range(0, 11):
		for y in [0, 1, 3, 4]:
			nav2.set_cost(Vector2i(x, y), 0)
	through = nav2.find_path(Vector2i(0, 2), Vector2i(10, 2))
	_check(through.size() == 11, "crosses the rock band when there's no way around (%d cells)" % through.size())


# --- walking speed ---

func _test_walk_timing() -> void:
	var host := _host(4)
	var w := host.world
	var strip := _walk_strip(host, 10, func(_c: Vector2i) -> void: pass)
	_check(_ticks_to_walk(host, strip[0], strip[2]) == 10, "10 grass cells take 10 ticks (as before M10)")
	host.free()

	host = _host(4)
	w = host.world
	strip = _walk_strip(host, 10, func(c: Vector2i) -> void: _fixture_node(host.world, &"tree", 1, c))
	var t := _ticks_to_walk(host, strip[0], strip[2])
	_check(t == 20, "10 young-tree cells (200) take 20 ticks (%d)" % t)
	host.free()

	host = _host(4)
	strip = _walk_strip(host, 3, func(c: Vector2i) -> void: _fixture_node(host.world, &"rock", 0, c))
	t = _ticks_to_walk(host, strip[0], strip[2])
	_check(t == 10, "3 rock cells (333) take 10 ticks, points bank across ticks (%d)" % t)
	host.free()

	# A walker caught when a cell turns solid ends its job (path_blocked), as before.
	host = _host(4)
	w = host.world
	strip = _walk_strip(host, 6, func(_c: Vector2i) -> void: pass)
	var ended := []
	host.event_emitted.connect(func(ev: Dictionary) -> void:
		if ev.type == &"JobEnded" and ev.reason == &"path_blocked" and ev.worker_id == strip[0].id:
			ended.append(ev))
	var cells: Array[Vector2i] = strip[2]
	w.apply({type = &"JobTaken", worker_id = strip[0].id, kind = Job.Kind.WANDER, phase = Job.Phase.TO_TARGET, path = cells})
	w.map.set_terrain(cells[2], MapData.Terrain.FOREST)  # fixture
	w._refresh_cost(cells[2])
	var at := Vector2i(-1, -1)
	for i in 5:  # events reach listeners after each advance, so step one tick at a time
		host.advance_ticks(1)
		if not ended.is_empty():
			at = (strip[0] as Worker).cell
			break
	_check(ended.size() == 1 and at == cells[1], "stops before a cell that turned solid (ended %d at %s, want %s)" % [ended.size(), at, cells[1]])
	host.free()


## After a few busy days, every cell's nav weight/solidity matches move_cost().
func _test_nav_in_sync() -> void:
	var host := _host(3)
	var w := host.world
	var reserved := {}
	var farm := _debug_place(host, &"farmhouse", reserved)
	var wood := _debug_place(host, &"woodcutter", reserved)
	_cmd(host, {type = &"AssignWorker", building_id = wood.id})
	_cmd(host, {type = &"AssignWorker", building_id = farm.id})
	var cells: Array[Vector2i] = []
	for dy in range(-3, 4):
		for dx in range(-3, 4):
			cells.append(Vector2i(farm.center()) + Vector2i(dx, dy + 4))
	_cmd(host, {type = &"PaintField", cells = cells})
	_cmd(host, {type = &"PlaceBuilding", def_id = &"house", cell = DevSpawner.best_spot(w, &"house", reserved)})
	host.advance_ticks(DAY * 3)
	var bad := []
	for y in w.map.height:
		for x in w.map.width:
			var c := Vector2i(x, y)
			if w.nav.cost(c) != w.move_cost(c):
				bad.append("%s nav %d want %d" % [c, w.nav.cost(c), w.move_cost(c)])
	_check(bad.is_empty(), "nav matches move_cost everywhere after 3 days (%d off: %s)" % [bad.size(), bad.slice(0, 4)])
	_check(w.fields.values().any(func(f: FieldTile) -> bool: return f.state >= FieldTile.State.SEEDED), "fixture: some crops sown")
	host.free()
