extends SceneTree
## M14 checks: rule tips. Sim reports: ArrivalSkipped with the reason, NightFell, WorkplaceIdle
## and WorkplaceBusy, saves v5.
## Run: godot --headless --path . -s tests/test_m14.gd

var _failures: Array[String] = []


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame
	_test_arrival_reports()
	_test_night_and_idle_reports()
	for f in _failures:
		printerr("FAIL: " + f)
	print("M14 tests: %s" % ("PASS" if _failures.is_empty() else "%d failed" % _failures.size()))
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


func _count(host: LocalHost, type: StringName) -> Array:
	var seen := []
	host.event_emitted.connect(func(ev: Dictionary) -> void:
		if ev.type == type: seen.append(ev))
	return seen


func _set_stock(host: LocalHost, item: StringName, qty: int) -> void:
	var w := host.world
	var camp: Building = w.buildings[w.first_town().hub_id]
	camp.storage[item] = qty  # fixture
	if qty == 0:
		camp.storage.erase(item)
	w.first_town().recompute(w)


## Advances to just after the next dawn rollover.
func _to_dawn(host: LocalHost) -> void:
	host.advance_ticks(host.world.ticks_per_day - host.world.time_of_day())


func _place(host: LocalHost, def_id: StringName) -> Building:
	var spot: Variant = DevSpawner.best_spot(host.world, def_id, {})
	return host.world.buildings.get(_cmd(host, {type = &"DebugPlaceBuilding", def_id = def_id, cell = spot}))


## A real blueprint built by idle villagers (BuildingCompleted). With `toasts`, the toasts are
## cleared just before it completes, so only its own line remains.
func _build(host: LocalHost, def_id: StringName, toasts: Toasts = null) -> void:
	var w := host.world
	host.submit({type = &"DebugGrant", items = {&"wood": 40, &"stone": 20}})
	var spot: Variant = DevSpawner.best_spot(w, def_id, {})
	var id := _cmd(host, {type = &"PlaceBuilding", def_id = def_id, cell = spot})
	if not w.buildings.has(id):
		_check(false, "%s blueprint placed at %s" % [def_id, spot])
		return
	var b: Building = w.buildings[id]
	for i in 2000:
		if b.is_complete():
			break
		if toasts != null:
			toasts.clear()
		host.advance_ticks(1)
	await _frames(2)
	_check(b.is_complete(), "%s got built" % def_id)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


# --- sim ---

func _test_arrival_reports() -> void:
	var host := _host(1)
	var w := host.world
	var town := w.first_town()
	var skipped := _count(host, &"ArrivalSkipped")
	var arrived := _count(host, &"WorkerArrived")
	_to_dawn(host)
	_check(arrived.is_empty() and skipped.size() == 1 and skipped[0].reason == &"no_bed", "no house: ArrivalSkipped no_bed (%s)" % [skipped])
	_place(host, &"house")
	_place(host, &"house")
	_place(host, &"house")
	var pop := town.worker_ids.size()
	_set_stock(host, &"berries", 3)
	_to_dawn(host)  # everyone eats 1 first, then the check
	_check(skipped.size() == 2 and skipped[1].reason == &"food" and skipped[1].need == 2 * pop, "short food: reason food, need 2 per head (%s)" % [skipped[1] if skipped.size() > 1 else null])
	_set_stock(host, &"berries", 100)
	_set_stock(host, &"water", 0)
	_to_dawn(host)
	_check(skipped.size() == 3 and skipped[2].reason == &"water" and skipped[2].have == 0, "no water: reason water (%s)" % [skipped[2] if skipped.size() > 2 else null])
	_set_stock(host, &"water", 100)
	_to_dawn(host)
	_check(arrived.size() == 1 and skipped.size() == 3, "all met: an arrival, no report")
	_check(DaySystem.arrival_block(w, town).is_empty() or DaySystem.arrival_block(w, town).reason == &"no_bed", "arrival_block matches the dawn check")
	host.free()


func _test_night_and_idle_reports() -> void:
	var host := _host(2)
	var w := host.world
	var nights := _count(host, &"NightFell")
	host.advance_ticks(w.ticks_per_day * 2)
	_check(nights.size() == 2, "NightFell once a day (%d)" % nights.size())
	_check(nights.is_empty() or nights[0].tick % w.ticks_per_day == w.night_start(), "NightFell at night_start")
	# A staffed quarry whose rocks are gone reports once.
	var idle := _count(host, &"WorkplaceIdle")
	var busy := _count(host, &"WorkplaceBusy")
	var quarry := _place(host, &"quarry")
	_cmd(host, {type = &"AssignWorker", building_id = quarry.id})
	host.advance_ticks(GatherSystem.WATCH_EVERY)
	_check(idle.is_empty(), "rocks in reach: no report")
	for n: ResourceNode in w.nodes.values().duplicate():
		if n.def().tag == &"rock":
			w.nodes.erase(n.id)  # fixture: the rocks in reach are gone
			w.node_at.erase(n.cell)
	host.advance_ticks(GatherSystem.WATCH_EVERY * 3)
	_check(idle.size() == 1 and idle[0].building_id == quarry.id and quarry.idle_reported, "no rocks: WorkplaceIdle once (%d)" % idle.size())
	var data := host.save_state()
	_check(int(data.version) == 5, "saves are version 5")
	var back := LocalHost.new()
	back.load_state(JSON.parse_string(JSON.stringify(data)))
	_check((back.world.buildings[quarry.id] as Building).idle_reported, "idle_reported survives a save")
	# Targets back -> WorkplaceBusy (fixture: a woodcutter flagged idle while trees stand).
	var wood := _place(host, &"woodcutter")
	wood.idle_reported = true  # fixture
	host.advance_ticks(GatherSystem.WATCH_EVERY)
	_check(busy.size() == 1 and not wood.idle_reported, "targets in reach again: WorkplaceBusy (%d)" % busy.size())
	# An unstaffed gatherer with nothing in reach stays quiet.
	_cmd(host, {type = &"UnassignWorker", building_id = quarry.id})
	quarry.idle_reported = false  # fixture
	host.advance_ticks(GatherSystem.WATCH_EVERY * 2)
	_check(idle.size() == 1, "no workers: no report")
	host.free()
	back.free()
