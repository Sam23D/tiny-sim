extends SceneTree
## M3 checks: night and sleep, eating, hunger and homeless emigration, immigration, goals,
## win and loss, restart, determinism, and that presentation code never writes the sim.
## Run: godot --headless --path . -s tests/test_m3.gd

const DAY := 360

var _failures: Array[String] = []


func _initialize() -> void:
	_test_night()
	_test_eating()
	_test_hunger_leaves()
	_test_homeless_do_nothing()
	_test_immigration()
	_test_goals_g1_g4()
	_test_scripted_win()
	_test_restart()
	_test_determinism()
	_test_presentation_is_read_only()
	for f in _failures:
		printerr("FAIL: " + f)
	print("M3 tests: %s" % ("PASS" if _failures.is_empty() else "%d failed" % _failures.size()))
	quit(0 if _failures.is_empty() else 1)


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures.append(what)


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


func _set_stock(host: LocalHost, item: StringName, qty: int) -> void:
	var w := host.world
	var camp: Building = w.buildings[w.first_town().hub_id]
	camp.storage[item] = qty  # fixture
	if qty == 0:
		camp.storage.erase(item)
	w.first_town().recompute(w)


func _count(host: LocalHost, type: StringName) -> Array:
	var seen := []
	host.event_emitted.connect(func(ev: Dictionary) -> void:
		if ev.type == type:
			seen.append(ev))
	return seen


func _test_night() -> void:
	var host := _host(1)
	var w := host.world
	var reserved := {}
	_debug_place(host, &"house", reserved)
	_debug_place(host, &"woodcutter", reserved)
	host.advance_ticks(1)
	var wood: Building = w.buildings.values().filter(func(b: Building) -> bool: return b.def_id == &"woodcutter")[0]
	_cmd(host, {type = &"AssignWorker", building_id = wood.id})
	host.advance_ticks(w.night_start() - w.tick + 40)
	var asleep := 0
	var indoors := 0
	for worker: Worker in w.workers.values():
		if worker.job != null and worker.job.kind == Job.Kind.SLEEP and worker.job.phase == Job.Phase.WORKING:
			asleep += 1
		if SleepSystem.is_indoors(worker):
			indoors += 1
	_check(asleep == 5, "everyone asleep 40 ticks into the night (%d)" % asleep)
	_check(indoors == 2, "the two residents sleep indoors (%d)" % indoors)
	var reserved_nodes := w.nodes.values().filter(func(n: ResourceNode) -> bool: return n.reserved_by >= 0).size()
	_check(reserved_nodes == 0, "no node stays reserved overnight (%d)" % reserved_nodes)
	host.advance_ticks(DAY - w.time_of_day() + SleepSystem.WAKE_SPREAD + 1)
	var sleeping := w.workers.values().filter(func(x: Worker) -> bool: return x.job != null and x.job.kind == Job.Kind.SLEEP).size()
	_check(sleeping == 0, "everyone up after dawn (%d)" % sleeping)
	host.free()


func _test_eating() -> void:
	var host := _host(2)
	var w := host.world
	var town := w.first_town()
	_set_stock(host, &"carrot", 40)
	var ate := _count(host, &"WorkerAte")
	host.advance_ticks(DAY)
	_check(ate.size() == 5, "5 meals at the rollover (%d)" % ate.size())
	_check(ate.all(func(ev: Dictionary) -> bool: return ev.item == &"carrot"), "eats the most plentiful food first")
	_check(town.amount(&"carrot") == 35 and town.amount(&"berries") == 30, "stock down by 5 carrots")
	for worker: Worker in w.workers.values():
		_check(worker.hunger_days == 0 and worker.homeless_days == 1, "fed, one homeless night")
	host.free()


func _test_hunger_leaves() -> void:
	var host := _host(3)
	var w := host.world
	var town := w.first_town()
	var reserved := {}
	for i in 3:
		_debug_place(host, &"house", reserved)
	_set_stock(host, &"berries", 0)
	_set_stock(host, &"carrot", 3)
	var first: Worker = w.workers.values()[0]
	first.carry_item = &"wood"  # fixture: leaves while carrying
	first.carry_qty = 2
	var leaving := _count(host, &"WorkerLeaving")
	var left := _count(host, &"WorkerLeft")
	host.advance_ticks(DAY - 1)
	first.carry_item = &"wood"
	first.carry_qty = 2
	if first.job != null:
		first.job = null  # keep the fixture carry from being delivered before the rollover
		first.path.clear()
	host.advance_ticks(1)
	_check(town.food() == 0, "3 carrots eaten on day 1")
	var hungry := w.workers.values().filter(func(x: Worker) -> bool: return x.hunger_days == 1).size()
	_check(hungry == 2, "the 2 workers without food went hungry (%d)" % hungry)
	host.advance_ticks(DAY)
	_check(leaving.size() >= 2, "hungry twice -> leaving (%d)" % leaving.size())
	_check(leaving.all(func(ev: Dictionary) -> bool: return ev.reason == &"hungry"), "reason: hungry")
	_check(town.worker_ids.size() == 5 - leaving.size(), "leavers are out of the town at once")
	host.advance_ticks(DAY / 2)
	_check(left.size() == leaving.size(), "leavers walk off and are removed (%d/%d)" % [left.size(), leaving.size()])
	for b: Building in w.buildings.values():
		for wid in b.residents + b.workers:
			_check(w.workers.has(wid), "no building keeps a departed worker")
	host.free()


## Exit criterion: a do-nothing run fails before day 10.
func _test_homeless_do_nothing() -> void:
	var host := _host(4)
	var w := host.world
	var town := w.first_town()
	var lost := _count(host, &"TownLost")
	var reasons := {}
	host.event_emitted.connect(func(ev: Dictionary) -> void:
		if ev.type == &"WorkerLeaving":
			reasons[ev.reason] = reasons.get(ev.reason, 0) + 1)
	for d in 10:
		host.advance_ticks(DAY)
		if town.lost:
			break
	_check(lost.size() == 1, "do-nothing run is lost before day 10 (day %d)" % w.day)
	_check(reasons.get(&"homeless", 0) == 5, "everyone left homeless: %s" % [reasons])
	print("  do-nothing: lost on day %d" % w.day)
	host.free()


func _test_immigration() -> void:
	var host := _host(5)
	var w := host.world
	var town := w.first_town()
	var reserved := {}
	for i in 4:
		_debug_place(host, &"house", reserved)
	_set_stock(host, &"berries", 100)
	_set_stock(host, &"water", 100)  # immigrants also need 2 water per head (M9)
	var arrived := _count(host, &"WorkerArrived")
	host.advance_ticks(DAY)
	_check(arrived.size() == 1, "one immigrant per day (%d)" % arrived.size())
	host.advance_ticks(1)
	_check(town.homeless_count(w) == 0, "the immigrant got a bed")
	host.advance_ticks(DAY * 3)
	_check(town.worker_ids.size() == 8, "fills the 8 beds, then stops (%d)" % town.worker_ids.size())
	_set_stock(host, &"berries", 3)
	_debug_place(host, &"house", reserved)
	host.advance_ticks(DAY)
	_check(town.worker_ids.size() == 8, "no immigrant without 2 food per head")
	host.free()


func _test_goals_g1_g4() -> void:
	var host := _host(6)
	var w := host.world
	var town := w.first_town()
	var reserved := {}
	var goals := _count(host, &"GoalCompleted")
	for i in 3:
		_debug_place(host, &"house", reserved)
	host.advance_ticks(1)
	_check(town.goals.has(&"G1"), "G1 completes as soon as 3 houses stand")
	_set_stock(host, &"berries", 70)
	host.advance_ticks(DAY - w.time_of_day() - 1)
	_check(not town.goals.has(&"G4"), "G4 waits for the rollover")
	host.advance_ticks(1)
	_check(town.goals.has(&"G4"), "G4 at dawn with 65 food left")
	_check(goals.size() == 2 and not town.founded, "two goals, not founded yet")
	host.free()


## Exit criterion: a reasonable player wins in about 25-35 minutes at 1x (8-12 days).
func _test_scripted_win() -> void:
	for map_seed in [11, 21]:
		var result := _play_to_win(map_seed, 16)
		var day: int = result.day
		_check(result.founded, "seed %d: town founded (day %d, goals %s)" % [map_seed, day, result.goals])
		_check(day >= 7 and day <= 13, "seed %d: win on day %d, target 8-12" % [map_seed, day])
		print("  scripted win seed %d: day %d (%s)" % [map_seed, day, result.log])


func _play_to_win(map_seed: int, max_days: int) -> Dictionary:
	var host := _host(map_seed)
	var w := host.world
	var town := w.first_town()
	# Water (M9) shares storage, so the player adds a well early and a storehouse once stone flows.
	var plan: Array[StringName] = [&"woodcutter", &"well", &"house", &"forager", &"house", &"house",
		&"quarry", &"storehouse", &"farmhouse", &"house", &"house", &"forager"]
	var reserved := {}
	var painted := false
	var log := PackedStringArray()
	_cmd(host, {type = &"SetAutoFill", on = true})
	if OS.has_environment("TRACE"):
		host.event_emitted.connect(func(ev: Dictionary) -> void:
			if ev.type == &"WorkerLeaving":
				print("    s%d d%d %s left: %s" % [map_seed, w.day, ev.name, ev.reason]))
	var founded_day := -1
	for t in DAY * max_days:
		if not plan.is_empty() and town.blueprint_count(w) == 0:
			var def := Defs.building(plan[0])
			if town.can_afford(def.cost):
				var spot: Variant = _player_spot(w, plan[0], reserved)
				if spot != null:
					_cmd(host, {type = &"PlaceBuilding", def_id = plan[0], cell = spot})
					log.append("%s@d%d" % [plan[0], w.day])
				plan.pop_front()
		if not painted:
			for b: Building in w.buildings.values():
				if b.def_id == &"farmhouse" and b.is_complete():
					painted = true
					# The player moves the quarry crew to the farm (stone needs are met by now).
					for q: Building in w.buildings.values():
						if q.def_id == &"quarry":
							for i in q.workers.size():
								_cmd(host, {type = &"UnassignWorker", building_id = q.id})
								_cmd(host, {type = &"AssignWorker", building_id = b.id})
					var cells: Array[Vector2i] = []
					for dy in range(-5, 6):
						for dx in range(-5, 6):
							cells.append(Vector2i(b.center()) + Vector2i(dx, dy))
					_cmd(host, {type = &"PaintField", cells = cells})
					# Keep only 8 fields: enough for G2 without starving the builders.
					var extra: Array[Vector2i] = []
					for c: Vector2i in w.fields:
						if w.fields.size() - extra.size() > 8:
							extra.append(c)
					if not extra.is_empty():
						_cmd(host, {type = &"EraseField", cells = extra})
		host.advance_ticks(1)
		if w.time_of_day() == 0 and OS.has_environment("TRACE"):
			print("    s%d d%d pop %d idle %d homeless %d food %d water %d wood %d stone %d goals %s fields %d harvested %d" % [map_seed, w.day,
				town.worker_ids.size(), town.idle_count(w), town.homeless_count(w), town.food(), town.amount(&"water"),
				town.amount(&"wood"), town.amount(&"stone"), town.goals.keys(), w.fields.size(), town.harvested_cells.size()])
		if town.founded:
			founded_day = w.day
			break
		if town.lost:
			break
	var result := {founded = town.founded, day = founded_day if founded_day > 0 else w.day,
		goals = town.goals.keys(), log = " ".join(log), pop = town.worker_ids.size(), food = town.food()}
	host.free()
	return result


## Workplaces go where DevSpawner scores best; houses near the camp. When the spacing ring
## DevSpawner keeps around earlier picks leaves no room (the 3x6 storehouse eats a lot), try
## again without it: placement rules (overlap, blocked doors) still apply.
func _player_spot(w: WorldState, def_id: StringName, reserved: Dictionary) -> Variant:
	var spot: Variant = DevSpawner.best_spot(w, def_id, reserved)
	return spot if spot != null else DevSpawner.best_spot(w, def_id, {})


func _test_restart() -> void:
	var host := LocalHost.new()
	host.bus.record = true
	host.new_game(7)
	var opening := var_to_str(host.bus.history)
	host.advance_ticks(DAY * 2)
	host.bus.history.clear()
	host.bus.last_event_id = 0
	host.new_game(7)
	_check(host.world.day == 1 and host.world.workers.size() == 5, "restart gives a fresh world")
	_check(var_to_str(host.bus.history) == opening, "restart replays the same opening")
	host.free()


func _test_determinism() -> void:
	var logs: Array[String] = []
	for i in 2:
		var host := LocalHost.new()
		host.bus.record = true
		host.new_game(12)
		var reserved := {}
		_debug_place(host, &"house", reserved)
		_set_stock(host, &"berries", 4)
		host.advance_ticks(DAY * 3)
		logs.append(var_to_str(host.bus.history))
		host.free()
	_check(logs[0] == logs[1], "same seed + commands give the same log through night, hunger and leaving")


## DoD: no UI/view/input code mutates WorldState.
func _test_presentation_is_read_only() -> void:
	var writes := RegEx.create_from_string("world\\.[\\w\\.\\[\\]\"&]+\\s*([+\\-*/]?=)(?!=)|\\.apply\\(|\\.(storage|stock|workers|residents)\\[[^\\]]+\\]\\s*=")
	for dir in ["res://ui", "res://view", "res://input", "res://scripts"]:
		for path in _gd_files(dir):
			if path.contains("/dev/"):
				continue
			var lines := FileAccess.get_file_as_string(path).split("\n")
			for i in lines.size():
				if writes.search(lines[i]) != null:
					_check(false, "%s:%d writes the sim: %s" % [path, i + 1, lines[i].strip_edges()])


func _gd_files(dir: String) -> Array[String]:
	var out: Array[String] = []
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".gd"):
			out.append(dir.path_join(f))
	for d in DirAccess.get_directories_at(dir):
		out.append_array(_gd_files(dir.path_join(d)))
	return out
