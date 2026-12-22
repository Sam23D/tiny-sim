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
	_test_walkway_defs()
	_test_road_speed_and_route()
	_test_plan_rules()
	_test_paving()
	_test_build_over_walkway()
	_test_walkway_save()
	_test_router()
	await _test_ui()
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


# --- walkways ---

func _set_stock(host: LocalHost, item: StringName, qty: int) -> void:
	var w := host.world
	var camp: Building = w.buildings[w.first_town().hub_id]
	camp.storage[item] = qty  # fixture
	if qty == 0:
		camp.storage.erase(item)
	w.first_town().recompute(w)


## Grass cells in a row east of the camp door front, clear of nodes/fields (fixture clears them).
func _lane(host: LocalHost, length: int, dy: int = 2) -> Array[Vector2i]:
	var w := host.world
	var camp: Building = w.buildings[w.first_town().hub_id]
	var start := camp.door_front() + Vector2i(1, dy)
	var out: Array[Vector2i] = []
	for i in length:
		var c := start + Vector2i(i, 0)
		if w.node_at.has(c):
			w._set_node_stage(w.nodes[w.node_at[c]], -1)  # fixture
		out.append(c)
	return out


func _test_walkway_defs() -> void:
	var ids := Defs.walkway_list().map(func(d: WalkwayDef) -> StringName: return d.id)
	_check(ids == [&"dirt_path", &"stone_road"], "walkways in menu order (%s)" % [ids])
	var dirt := Defs.walkway(&"dirt_path")
	var stone := Defs.walkway(&"stone_road")
	_check(dirt.move_cost == 75 and dirt.cost.is_empty() and dirt.labour_ticks == 6, "dirt path: 75, free, 6 ticks")
	_check(stone.move_cost == 60 and stone.cost == {&"stone": 1} and stone.labour_ticks == 10, "stone road: 60, 1 stone, 10 ticks")
	var min_cost := 1000
	for d: WalkwayDef in Defs.walkway_list():
		min_cost = mini(min_cost, d.move_cost)
	_check(MoveCosts.FASTEST == min_cost, "MoveCosts.FASTEST is the cheapest walkway (%d vs %d)" % [MoveCosts.FASTEST, min_cost])


func _test_road_speed_and_route() -> void:
	var host := _host(4)
	var w := host.world
	var strip := _walk_strip(host, 10, func(_c: Vector2i) -> void: pass)
	_cmd(host, {type = &"DebugBuildWalkway", def_id = &"stone_road", cells = strip[2]})
	_check(w.move_cost(strip[2][0]) == 60, "a built stone road costs 60")
	var t := _ticks_to_walk(host, strip[0], strip[2])
	_check(t == 6, "10 stone-road cells take 6 ticks (%d)" % t)
	host.free()

	host = _host(4)
	strip = _walk_strip(host, 10, func(_c: Vector2i) -> void: pass)
	_cmd(host, {type = &"DebugBuildWalkway", def_id = &"dirt_path", cells = strip[2]})
	t = _ticks_to_walk(host, strip[0], strip[2])
	_check(t == 8, "10 dirt-path cells take 8 ticks (75 each) (%d)" % t)
	host.free()

	# In a real world: a road loop beats the straight grass line, and workers route along it.
	host = _host(5)
	w = host.world
	var a := Vector2i(10, 10)
	var b := Vector2i(22, 10)
	for y in range(7, 12):
		for x in range(9, 24):
			var c := Vector2i(x, y)
			if w.node_at.has(c):
				w._set_node_stage(w.nodes[w.node_at[c]], -1)  # fixture: open ground
			w.map.set_terrain(c, MapData.Terrain.GRASS)
			w._refresh_cost(c)
	var loop: Array[Vector2i] = [Vector2i(10, 9), Vector2i(10, 8)]
	for x in range(10, 23):
		loop.append(Vector2i(x, 7))
	loop.append_array([Vector2i(22, 8), Vector2i(22, 9)])
	_cmd(host, {type = &"DebugBuildWalkway", def_id = &"stone_road", cells = loop})
	var path: Array = w.nav.steps(a, b)
	_check(path.any(func(c: Vector2i) -> bool: return c.y == 7), "routes over the road loop: 17 road + 1 grass beats 12 grass (%s)" % [path])
	host.free()


func _test_plan_rules() -> void:
	var host := _host(6)
	var w := host.world
	var camp: Building = w.buildings[w.first_town().hub_id]
	var lane := _lane(host, 3)
	_check(_cmd(host, {type = &"PlanWalkway", def_id = &"dirt_path", cells = lane}) >= 0, "plan accepted")
	_check(lane.all(func(c: Vector2i) -> bool: return w.walkways.has(c) and not w.walkways[c].built), "3 dirt cells planned")
	_check(w.move_cost(lane[0]) == MoveCosts.GRASS, "a planned cell still walks like grass")
	var rejected := []
	host.command_rejected.connect(func(_a: int, _c: Dictionary, reason: StringName) -> void: rejected.append(reason))
	host.submit({type = &"PlanWalkway", def_id = &"dirt_path", cells = [camp.cell]})
	host.submit({type = &"PlanWalkway", def_id = &"dirt_path", cells = [Vector2i(0, 0)]})
	host.submit({type = &"PlanWalkway", def_id = &"dirt_path", cells = [lane[0]]})  # same type again
	var tree: ResourceNode = w.nodes.values()[0]
	host.submit({type = &"PlanWalkway", def_id = &"stone_road", cells = [tree.cell]})
	host.advance_ticks(0)
	_check(rejected.size() == 4, "building, forest, same type and node cells rejected (%s)" % [rejected])
	_cmd(host, {type = &"PlanWalkway", def_id = &"stone_road", cells = [lane[0]]})
	_check(w.walkways[lane[0]].def_id == &"stone_road", "dirt can be upgraded to stone")
	host.submit({type = &"PlanWalkway", def_id = &"dirt_path", cells = [lane[0]]})
	host.advance_ticks(0)
	_check(w.walkways[lane[0]].def_id == &"stone_road", "stone isn't downgraded to dirt")
	_cmd(host, {type = &"RemoveWalkway", cells = [lane[1]]})
	_check(not w.walkways.has(lane[1]), "RemoveWalkway erases a cell")
	_check(not FieldCommands.can_paint(w, lane[2]), "fields can't be painted over walkways")
	host.free()


func _test_paving() -> void:
	# Dirt: free, laid by idle villagers within a day.
	var host := _host(7)
	var w := host.world
	var lane := _lane(host, 6)
	_cmd(host, {type = &"PlanWalkway", def_id = &"dirt_path", cells = lane})
	var built := []
	host.event_emitted.connect(func(ev: Dictionary) -> void:
		if ev.type == &"WalkwayBuilt": built.append(ev))
	host.advance_ticks(200)
	_check(lane.all(func(c: Vector2i) -> bool: return w.walkways[c].built), "6 dirt cells laid within 200 ticks (%d)" % built.size())
	_check(w.move_cost(lane[0]) == 75, "laid dirt costs 75")
	_check(w.walkways.values().all(func(k: Walkway) -> bool: return k.reserved_by < 0), "no reservation left")
	host.free()

	# Stone: each cell takes 1 stone from storage; none in stock -> waits, then resumes.
	host = _host(8)
	w = host.world
	var town := w.first_town()
	lane = _lane(host, 4)
	_set_stock(host, &"stone", 0)
	_cmd(host, {type = &"PlanWalkway", def_id = &"stone_road", cells = lane})
	host.advance_ticks(100)
	_check(lane.all(func(c: Vector2i) -> bool: return not w.walkways[c].built), "no stone -> nothing laid")
	_check(WalkwaySystem.pending(w, town) == {planned = 4, waiting_for_materials = 4}, "pending: %s" % [WalkwaySystem.pending(w, town)])
	_set_stock(host, &"stone", 3)
	host.advance_ticks(250)
	var done := lane.filter(func(c: Vector2i) -> bool: return w.walkways[c].built).size()
	_check(done == 3, "3 stone -> 3 cells laid (%d)" % done)
	var carried := 0
	for x: Worker in w.workers.values():
		if x.carry_item == &"stone":
			carried += x.carry_qty
	_check(town.amount(&"stone") + carried == 0, "stone spent, none lost or duplicated (stock %d, carried %d)" % [town.amount(&"stone"), carried])
	host.free()


func _test_build_over_walkway() -> void:
	var host := _host(9)
	var w := host.world
	var reserved := {}
	var spot: Vector2i = DevSpawner.best_spot(w, &"house", reserved)
	var cells: Array[Vector2i] = []
	for x in range(-1, 4):
		cells.append(spot + Vector2i(x, 1))
	_cmd(host, {type = &"DebugBuildWalkway", def_id = &"dirt_path", cells = cells})
	var before := w.walkways.size()
	_check(before > 0, "fixture: walkway under the house spot (%d)" % before)
	_cmd(host, {type = &"PlaceBuilding", def_id = &"house", cell = spot})
	var house: Building = w.buildings.values().filter(func(b: Building) -> bool: return b.def_id == &"house")[0]
	_check(house != null, "house blueprint placed over a walkway")
	_check(house.cells().all(func(c: Vector2i) -> bool: return not w.walkways.has(c)), "walkways under the footprint removed")
	_check(w.walkways.size() > 0 and w.walkways.size() < before, "walkways outside the footprint stay (%d -> %d)" % [before, w.walkways.size()])
	host.free()


func _test_walkway_save() -> void:
	var host := _host(10)
	var lane := _lane(host, 4)
	_cmd(host, {type = &"DebugBuildWalkway", def_id = &"stone_road", cells = lane.slice(0, 2)})
	_cmd(host, {type = &"PlanWalkway", def_id = &"dirt_path", cells = lane.slice(2, 4)})
	var data := host.save_state()
	_check(int(data.version) >= 2 and data.has("walkways"), "saves are version 2+ with walkways")
	var back := LocalHost.new()
	_check(back.load_state(JSON.parse_string(JSON.stringify(data))), "v2 save loads through JSON")
	var bw := back.world
	_check(bw.walkways.size() == 4 and bw.walkways[lane[0]].built and not bw.walkways[lane[2]].built, "walkways restored")
	_check(bw.move_cost(lane[0]) == 60 and bw.nav.cost(lane[0]) == 60, "restored road is fast in nav too")
	data.version = 1
	data.erase("walkways")
	var old := LocalHost.new()
	_check(old.load_state(data) and old.world.walkways.is_empty(), "a version 1 save loads without walkways")
	host.free()
	back.free()
	old.free()


# --- drag routing ---

## Fixture: open grass in `rect` (no nodes, fields, walkways or forest).
func _clear_area(host: LocalHost, rect: Rect2i) -> void:
	var w := host.world
	for y in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			var c := Vector2i(x, y)
			if w.node_at.has(c):
				w._set_node_stage(w.nodes[w.node_at[c]], -1)
			w.fields.erase(c)
			w.walkways.erase(c)
			w.map.set_terrain(c, MapData.Terrain.GRASS)
			w._refresh_cost(c)


func _contiguous(cells: Array[Vector2i]) -> bool:
	for i in range(1, cells.size()):
		if absi(cells[i].x - cells[i - 1].x) + absi(cells[i].y - cells[i - 1].y) != 1:
			return false
	return true


func _turns(cells: Array[Vector2i]) -> int:
	var n := 0
	for i in range(2, cells.size()):
		if cells[i] - cells[i - 1] != cells[i - 1] - cells[i - 2]:
			n += 1
	return n


func _test_router() -> void:
	var host := _host(12)
	var w := host.world
	var area := Rect2i(4, 4, 20, 12)
	_clear_area(host, area)
	var a := Vector2i(6, 8)
	var b := Vector2i(18, 8)
	var straight := WalkwayRouter.route(w, &"dirt_path", a, b)
	_check(straight == ToolController.path_line(a, b), "open ground: a straight drag stays straight (%s)" % [straight])

	var corner := WalkwayRouter.route(w, &"dirt_path", a, Vector2i(14, 13))
	_check(corner.size() == 8 + 5 + 1 and _turns(corner) == 1 and corner[1] == a + Vector2i.RIGHT,
		"open L: shortest with one bend, horizontal first (%d cells, %d turns)" % [corner.size(), _turns(corner)])
	var shifted := WalkwayRouter.route(w, &"dirt_path", a, Vector2i(14, 13), true)
	_check(shifted[1] == a + Vector2i.DOWN and _turns(shifted) == 1, "Shift: vertical first")

	# A tree and a rock in the way: the route steps around them, no gaps.
	_fixture_node(w, &"tree", 2, Vector2i(10, 8))
	_fixture_node(w, &"rock", 0, Vector2i(14, 8))
	var around := WalkwayRouter.route(w, &"dirt_path", a, b)
	_check(not around.has(Vector2i(10, 8)) and not around.has(Vector2i(14, 8)), "route avoids the tree and the rock")
	_check(_contiguous(around) and around[0] == a and around.back() == b, "route is unbroken end to end")
	_check(around.all(func(c: Vector2i) -> bool: return WalkwayRouter.passable(w, &"dirt_path", c)), "every routed cell can take a path")
	_check(around.size() == straight.size() + 2, "the detour is the shortest one (%d vs %d)" % [around.size(), straight.size()])
	_check(_turns(around) <= 4, "and stays tidy: one side-step past both obstacles (%d turns)" % _turns(around))

	# A building in the way.
	_cmd(host, {type = &"DebugPlaceBuilding", def_id = &"house", cell = Vector2i(8, 11)})
	var past := WalkwayRouter.route(w, &"dirt_path", Vector2i(6, 12), Vector2i(14, 12))
	_check(past.size() > 0 and _contiguous(past) and past.all(func(c: Vector2i) -> bool: return not w.building_at.has(c)),
		"route goes around a house (%s)" % [past])

	# An end on an obstacle snaps to the nearest open cell next to it.
	var to_tree := WalkwayRouter.route(w, &"dirt_path", a, Vector2i(10, 8))
	_check(to_tree.size() > 0 and to_tree.back() != Vector2i(10, 8) and
		absi(to_tree.back().x - 10) + absi(to_tree.back().y - 8) == 1, "dragging onto a tree stops next to it (%s)" % [to_tree.back() if to_tree.size() > 0 else null])

	# Existing walkways are reused (passable, not charged).
	_cmd(host, {type = &"DebugBuildWalkway", def_id = &"stone_road", cells = ToolController.path_line(Vector2i(6, 5), Vector2i(18, 5))})
	var reuse := WalkwayRouter.route(w, &"dirt_path", Vector2i(6, 5), Vector2i(18, 5))
	_check(reuse == ToolController.path_line(Vector2i(6, 5), Vector2i(18, 5)), "routes along an existing road")

	# Walled in: no route (the tool then falls back to the L-line).
	var pocket := Vector2i(21, 13)
	for d: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN, Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1)]:
		w.map.set_terrain(pocket + d, MapData.Terrain.FOREST)
		w._refresh_cost(pocket + d)
	_check(WalkwayRouter.route(w, &"dirt_path", a, pocket).is_empty(), "no route into a walled-in cell")

	# Fast enough to run on every mouse move: corner to corner of the whole map.
	var t0 := Time.get_ticks_usec()
	var far := WalkwayRouter.route(w, &"dirt_path", Vector2i(3, 3), Vector2i(w.map.width - 4, w.map.height - 4))
	var ms := (Time.get_ticks_usec() - t0) / 1000.0
	_check(ms < 150.0, "a map-wide route takes %.1f ms (< 150)" % ms)
	_check(far.is_empty() or _contiguous(far), "map-wide route is unbroken")
	host.free()


# --- UI ---

func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _mouse(tools: ToolController, cell: Vector2i, button: bool, pressed: bool, ctrl: bool = false) -> void:
	var pos := tools.get_canvas_transform() * (Vector2(cell * 16) + Vector2(8, 8))
	var ev: InputEventMouse
	if button:
		var mb := InputEventMouseButton.new()
		mb.button_index = MOUSE_BUTTON_LEFT
		mb.pressed = pressed
		mb.ctrl_pressed = ctrl
		ev = mb
	else:
		ev = InputEventMouseMotion.new()
	ev.position = pos
	tools._unhandled_input(ev)


func _test_ui() -> void:
	_check(ToolController.path_line(Vector2i(0, 0), Vector2i(3, 2)) == [Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 0),
		Vector2i(3, 0), Vector2i(3, 1), Vector2i(3, 2)], "L-line goes along x first")
	_check(ToolController.path_line(Vector2i(0, 0), Vector2i(3, 2), true)[1] == Vector2i(0, 1), "Shift: y first")
	_check(ToolController.path_line(Vector2i(2, 2), Vector2i(2, 2)) == [Vector2i(2, 2)], "a click is one tile")

	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(3)
	var host: LocalHost = main.get_node("LocalHost")
	var w := host.world
	w.speed = 0
	var tools: ToolController = main.get_node("Tools")
	var ui := main.get_node("UI")
	var menu: BlueprintMenu = ui.get_node("BlueprintMenu")
	var bar: BuildMenu = ui.get_node("BuildMenu")
	menu.open()
	menu.select_tab(&"paths")
	await _frames(2)
	var row := menu.row_button(&"stone_road")
	_check(row != null and menu.row_button(&"dirt_path") != null, "menu has dirt path and stone road rows")
	row.mouse_entered.emit()
	_check((menu.get_node("%Facts") as Label).text == "1.7x walking speed, 10 ticks a tile", "stone road facts (%s)" % (menu.get_node("%Facts") as Label).text)
	row.pressed.emit()
	await _frames(2)
	_check(tools.mode == ToolController.Mode.PATH and tools.def_id == &"stone_road" and not menu.visible, "picking Stone road starts PATH mode and closes the menu")
	_check(row.button_pressed, "the row stays pressed while drawing")

	var lane := _lane(host, 7)
	_mouse(tools, lane[0], true, true)
	_mouse(tools, lane[6], false, false)
	await _frames(1)
	_check(tools.hint == "Stone road: 7 tiles, 7 stone", "drag hint (%s)" % tools.hint)
	_check((bar.get_node("%Hint") as Label).text == tools.hint, "bottom bar shows the PATH hint")
	_mouse(tools, lane[6], true, false)
	host.advance_ticks(0)
	await _frames(2)
	var planned := lane.filter(func(c: Vector2i) -> bool: return w.walkways.has(c))
	_check(planned.size() == 7, "drag planned 7 stone tiles (%d)" % planned.size())
	var plans: TileMapLayer = main.get_node("WorldView/WalkwayPlans")
	_check(plans.get_cell_source_id(lane[3]) >= 0, "planned tiles drawn as ghosts")
	_check(tools.mode == ToolController.Mode.PATH, "PATH mode stays on after a drag")

	# Dragging across a tree routes around it: no gap, the tree cell untouched.
	var trow := _lane(host, 9, 4)
	_fixture_node(w, &"tree", 2, trow[4])
	tools.set_mode(ToolController.Mode.PATH, &"dirt_path")
	_mouse(tools, trow[0], true, true)
	_mouse(tools, trow[8], false, false)
	await _frames(1)
	_check(tools.hint == "Dirt path: 11 tiles", "hint counts the routed tiles (%s)" % tools.hint)
	_mouse(tools, trow[8], true, false)
	host.advance_ticks(0)
	await _frames(1)
	_check(not w.walkways.has(trow[4]) and w.walkways.has(trow[0]) and w.walkways.has(trow[8]), "drag across a tree plans both ends, not the tree")
	_check(w.walkways.size() >= 7 + 11, "the detour got planned too (%d walkways)" % w.walkways.size())
	_cmd(host, {type = &"RemoveWalkway", cells = w.walkways.keys().filter(func(c: Vector2i) -> bool: return c.y != lane[0].y)})
	tools.set_mode(ToolController.Mode.PATH, &"stone_road")

	# Ctrl+drag erases.
	_mouse(tools, lane[5], true, true, true)
	_mouse(tools, lane[6], false, false)
	_mouse(tools, lane[6], true, false)
	host.advance_ticks(0)
	await _frames(1)
	_check(not w.walkways.has(lane[5]) and not w.walkways.has(lane[6]) and w.walkways.has(lane[4]), "Ctrl+drag erases 2 tiles")

	# Built tiles draw on the walkway layer; Demolish removes one.
	_cmd(host, {type = &"RemoveWalkway", cells = lane.slice(0, 5)})
	_cmd(host, {type = &"DebugBuildWalkway", def_id = &"dirt_path", cells = lane.slice(0, 3)})
	await _frames(1)
	var built: TileMapLayer = main.get_node("WorldView/Walkways")
	_check(built.get_cell_atlas_coords(lane[1]) == Defs.walkway(&"dirt_path").atlas, "built dirt drawn")
	tools.set_mode(ToolController.Mode.DEMOLISH)
	_mouse(tools, lane[1], false, false)
	_mouse(tools, lane[1], true, true)
	host.advance_ticks(0)
	await _frames(1)
	_check(not w.walkways.has(lane[1]) and built.get_cell_source_id(lane[1]) < 0, "Demolish removes a walkway tile")
	tools.set_mode(ToolController.Mode.SELECT)

	var overlay: SpeedOverlay = main.get_node("WorldView/SpeedOverlay")
	_check(not overlay.visible, "speed overlay starts hidden")
	_check(SpeedOverlay.color_for(60).g > 0.9 and SpeedOverlay.color_for(100).a == 0.0 and SpeedOverlay.color_for(333).g < 0.3,
		"overlay: green for roads, clear for grass, red for rocks")
	main.queue_free()
	await _frames(1)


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
