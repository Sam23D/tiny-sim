extends SceneTree
## M1 checks: workers, assignment, gathering, hauling, regrowth.
## Run: godot --headless --path . -s tests/test_m1.gd

const SEEDS: Array[int] = [1, 2, 3, 42]
const TICKS_PER_DAY := 360

var _failures: Array[String] = []


func _initialize() -> void:
	_test_initial_workers()
	_test_assign_commands()
	for map_seed in SEEDS:
		_test_gathering(map_seed)
	_test_unassign_mid_job()
	_test_storage_capacity()
	_test_regrowth()
	_test_determinism()
	for f in _failures:
		printerr("FAIL: " + f)
	print("M1 tests: %s" % ("PASS" if _failures.is_empty() else "%d failed" % _failures.size()))
	quit(0 if _failures.is_empty() else 1)


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures.append(what)


func _host(map_seed: int) -> LocalHost:
	var host := LocalHost.new()
	host.new_game(map_seed)
	return host


## Places `def_id` at the best clearing spot and assigns `count` workers. Returns the building.
func _place(host: LocalHost, def_id: StringName, count: int, reserved: Dictionary) -> Building:
	var spot: Variant = DevSpawner.best_spot(host.world, def_id, reserved)
	if spot == null:
		_check(false, "no spot for %s" % def_id)
		return null
	var id := host.world.peek_id()
	host.submit({type = &"DebugPlaceBuilding", def_id = def_id, cell = spot, closed = true})
	host.advance_ticks(0)
	var b: Building = host.world.buildings.get(id)
	_check(b != null and b.def_id == def_id, "%s placed" % def_id)
	for i in count:  # exactly `count` open slots (M20), each taken by the nearest idle worker
		host.submit({type = &"SetSlotOpen", building_id = id, slot = i, open = true})
		host.submit({type = &"AssignWorker", building_id = id})
	host.advance_ticks(0)
	return b


func _test_initial_workers() -> void:
	var host := _host(1)
	var w := host.world
	_check(w.workers.size() == Population.START_WORKERS, "5 starting workers")
	var cells := {}
	for worker: Worker in w.workers.values():
		_check(w.is_walkable(worker.cell), "worker %d on a walkable cell" % worker.id)
		cells[worker.cell] = true
		_check(worker.assignment == -1 and worker.carry_qty == 0, "worker starts idle and empty-handed")
	_check(cells.size() == Population.START_WORKERS, "workers start on distinct cells")
	_check(w.first_town().worker_ids.size() == Population.START_WORKERS, "town knows its workers")
	host.free()


func _test_assign_commands() -> void:
	var host := _host(1)
	var reasons: Array[StringName] = []
	host.command_rejected.connect(func(_a: int, _c: Dictionary, r: StringName) -> void: reasons.append(r))
	var town := host.world.first_town()
	host.submit({type = &"AssignWorker", building_id = town.hub_id})
	host.submit({type = &"UnassignWorker", building_id = 99999})
	host.advance_ticks(0)
	_check(reasons == [&"not_workplace", &"no_building"], "camp/unknown rejected: %s" % [reasons])
	reasons.clear()

	var reserved := {}
	var wood := _place(host, &"woodcutter", 2, reserved)
	_check(wood.workers.size() == 2, "woodcutter has 2 workers")
	host.submit({type = &"AssignWorker", building_id = wood.id})
	host.advance_ticks(0)
	_check(reasons == [&"no_free_slot"], "third assign rejected: %s" % [reasons])
	reasons.clear()

	var forager := _place(host, &"forager", 2, reserved)
	var quarry := _place(host, &"quarry", 1, reserved)
	_check(town.idle_count(host.world) == 0, "everyone assigned")
	host.submit({type = &"SetSlotOpen", building_id = quarry.id, slot = 1, open = true})
	host.submit({type = &"AssignWorker", building_id = quarry.id})
	host.advance_ticks(0)
	_check(reasons == [&"no_idle_worker"], "assign with no idle worker rejected: %s" % [reasons])
	reasons.clear()

	var last: int = forager.workers.back()
	host.submit({type = &"UnassignWorker", building_id = forager.id})
	host.advance_ticks(0)
	_check(host.world.workers[last].assignment == -1, "unassign releases the most recent worker")
	_check(forager.workers.size() == 1, "forager down to 1")
	host.submit({type = &"UnassignWorker", building_id = forager.id})
	host.submit({type = &"UnassignWorker", building_id = forager.id})
	host.advance_ticks(0)
	_check(reasons == [&"slot_empty"], "unassign from an empty building rejected: %s" % [reasons])

	var placed_reasons: Array[StringName] = []
	host.command_rejected.connect(func(_a: int, _c: Dictionary, r: StringName) -> void: placed_reasons.append(r))
	host.submit({type = &"DebugPlaceBuilding", def_id = &"house", cell = wood.cell})
	host.submit({type = &"DebugPlaceBuilding", def_id = &"nope", cell = Vector2i(10, 10)})
	host.advance_ticks(0)
	_check(placed_reasons == [&"blocked", &"unknown_building"], "bad placements rejected: %s" % [placed_reasons])
	host.free()


## A woodcutter, forager and quarry with workers raise stock within a day, without two workers
## ever sharing a node and without anyone stepping onto a blocked cell.
func _test_gathering(map_seed: int) -> void:
	var host := _host(map_seed)
	var w := host.world
	var town := w.first_town()
	var reserved := {}
	_place(host, &"woodcutter", 2, reserved)
	_place(host, &"forager", 1, reserved)
	_place(host, &"quarry", 1, reserved)
	var start := town.stock.duplicate()
	var bad_moves := 0
	var shared := 0
	var harvested := {}
	var eaten := [0]
	var on_event := func(ev: Dictionary) -> void:
		if ev.type == &"WorkerMoved":
			var step: Vector2i = (ev.to - ev.from).abs()
			if not w.is_walkable(ev.to) or step.x > 1 or step.y > 1:
				bad_moves += 1
		elif ev.type == &"NodeHarvested":
			harvested[ev.item] = harvested.get(ev.item, 0) + ev.qty
		elif ev.type == &"WorkerAte" or ev.type == &"WorkerDrank":
			eaten[0] += 1  # eating and drinking both take 1 unit out of storage
	host.event_emitted.connect(on_event)
	for t in TICKS_PER_DAY:
		host.advance_ticks(1)
		var held := {}
		for worker: Worker in w.workers.values():
			if worker.job != null and worker.job.node_id >= 0 and worker.job.phase != Job.Phase.TO_STORAGE:
				if held.has(worker.job.node_id):
					shared += 1
				held[worker.job.node_id] = true
	var tag := "seed %d: " % map_seed
	_check(bad_moves == 0, tag + "no illegal moves (%d)" % bad_moves)
	_check(shared == 0, tag + "no node shared by two workers (%d)" % shared)
	for item: StringName in [&"wood", &"berries", &"stone"]:
		_check(town.amount(item) > start.get(item, 0), tag + "%s rose (%d -> %d)" % [item, start.get(item, 0), town.amount(item)])
	var stored := 0
	for item: StringName in town.stock:
		stored += town.stock[item] - start.get(item, 0)
	var carried := 0
	for worker: Worker in w.workers.values():
		carried += worker.carry_qty
	for pile: Pile in w.piles.values():
		carried += pile.total()
	var total_harvest := 0
	for qty: int in harvested.values():
		total_harvest += qty
	_check(stored + carried + eaten[0] == total_harvest,
		tag + "harvest = stored + carried/piled + eaten/drunk (%d = %d + %d + %d)" % [total_harvest, stored, carried, eaten[0]])
	host.free()


func _test_unassign_mid_job() -> void:
	var host := _host(1)
	var w := host.world
	var wood := _place(host, &"woodcutter", 1, {})
	var wid: int = wood.workers[0]
	var worker: Worker = w.workers[wid]
	var guard := 0
	while not worker.is_working() and guard < 200:
		host.advance_ticks(1)
		guard += 1
	_check(worker.is_working(), "woodcutter starts chopping")
	var node_id := worker.job.node_id
	host.submit({type = &"UnassignWorker", building_id = wood.id})
	host.advance_ticks(0)
	_check(worker.job == null or worker.job.kind == Job.Kind.WANDER, "unassigned worker drops the job")
	_check(w.nodes[node_id].reserved_by == -1, "reservation released")
	_check(worker.assignment == -1, "worker idle again")
	host.free()


func _test_storage_capacity() -> void:
	var host := _host(2)
	var w := host.world
	var town := w.first_town()
	# Fixture: every empty square holds stone; wood stacks 10, 10, 8 leave room for 2 more wood.
	w.fixture_set_stock(&"stone", town.empty_squares * StorageSquare.CAP)
	w.fixture_set_stock(&"wood", 28)
	_check(Storage.room_for(w, town.id, &"wood") == 2, "room for 2 more wood (%d)" % Storage.room_for(w, town.id, &"wood"))
	_place(host, &"woodcutter", 2, {})
	host.advance_ticks(TICKS_PER_DAY - 1)  # before the rollover, where eating frees room
	_check(town.amount(&"wood") == 30, "wood fills its squares, never more (%d)" % town.amount(&"wood"))
	_check(town.used() <= town.capacity, "storage never exceeds capacity")
	for sq: StorageSquare in w.storage.values():
		_check(sq.qty <= StorageSquare.CAP, "a square never holds more than 10")
	host.free()


func _test_regrowth() -> void:
	var host := _host(3)
	var w := host.world
	var tree: ResourceNode = null
	for n: ResourceNode in w.nodes.values():
		if n.def_id == &"tree" and n.is_harvestable():
			tree = n
			break
	tree.stage = 3  # fixture: freshly chopped
	tree.stage_day = w.day
	_check(tree.stage_def().name == &"stump", "tree is a stump")
	host.advance_ticks(TICKS_PER_DAY)
	_check(tree.stage_def().name == &"sapling", "stump -> sapling after a day")
	host.advance_ticks(TICKS_PER_DAY * 2)
	_check(tree.stage_def().name == &"mature", "sapling -> young -> mature after two more days")
	var bush: ResourceNode = null
	for n: ResourceNode in w.nodes.values():
		if n.def_id == &"berry_bush" and n.reserved_by < 0:
			bush = n
			break
	bush.stage = 1  # fixture: freshly picked
	bush.stage_day = w.day
	host.advance_ticks(TICKS_PER_DAY)
	_check(bush.stage_def().name == &"ripe", "picked bush ripens after a day")
	host.free()


func _test_determinism() -> void:
	var logs: Array[String] = []
	for i in 2:
		var host := LocalHost.new()
		host.bus.record = true
		host.new_game(11)
		var reserved := {}
		_place(host, &"woodcutter", 2, reserved)
		_place(host, &"forager", 2, reserved)
		host.advance_ticks(TICKS_PER_DAY * 2)
		logs.append(var_to_str(host.bus.history))
		host.free()
	_check(logs[0] == logs[1], "same seed + commands give the same event log with workers")
