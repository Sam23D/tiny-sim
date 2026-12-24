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
	host.world.fixture_set_stock(item, qty)  # fixture: storage squares (M16)


func _count(host: LocalHost, type: StringName) -> Array:
	var seen := []
	host.event_emitted.connect(func(ev: Dictionary) -> void:
		if ev.type == type:
			seen.append(ev))
	return seen


func _test_night() -> void:
	HouseNeeds.enabled = false  # sleeping only: no trips home for food or wood (M18)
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
	HouseNeeds.enabled = true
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


## M18: hunger makes a villager unhappy (mood 20 in a house); 3 unhappy dawns and they leave.
func _test_hunger_leaves() -> void:
	HouseNeeds.enabled = false  # the yard feeds everyone; no pantry keeps carrots back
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
	_check(leaving.is_empty(), "hungry twice: unhappy but still here (%d)" % leaving.size())
	host.advance_ticks(DAY)
	_check(leaving.size() >= 2, "unhappy 3 dawns (hungry) -> leaving (%d)" % leaving.size())
	_check(leaving.all(func(ev: Dictionary) -> bool: return ev.reason == &"hungry"), "reason: hungry")
	_check(town.worker_ids.size() == 5 - leaving.size(), "leavers are out of the town at once")
	host.advance_ticks(DAY / 2)
	_check(left.size() == leaving.size(), "leavers walk off and are removed (%d/%d)" % [left.size(), leaving.size()])
	for b: Building in w.buildings.values():
		for wid in b.residents + b.workers:
			_check(w.workers.has(wid), "no building keeps a departed worker")
	HouseNeeds.enabled = true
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
	_set_stock(host, &"berries", 60)  # 6 squares, 6 for water, 3 for wood: the start yard holds 16
	_set_stock(host, &"water", 60)  # immigrants also need 2 water per head (M9)
	var arrived := _count(host, &"WorkerArrived")
	host.advance_ticks(DAY)
	var band := HouseNeeds.arrivals_today(w, town)  # by the town mood at dawn (M18)
	_check(arrived.size() == band and band >= 1, "newcomers by mood band: %d (band %d, mood %.0f)" % [arrived.size(), band, HouseNeeds.town_mood(w, town)])
	host.advance_ticks(1)
	_check(town.homeless_count(w) == 0, "the newcomers got beds")
	host.advance_ticks(DAY * 3)
	_check(town.worker_ids.size() == 8, "fills the 8 beds, then stops (%d)" % town.worker_ids.size())
	_set_stock(host, &"berries", 3)
	_debug_place(host, &"house", reserved)
	host.advance_ticks(DAY)
	_check(town.worker_ids.size() == 8, "no immigrant without 2 food per head")
	host.free()


## Exit criterion: a reasonable player reaches 20 villagers (the last goal step) on day 12-24
## (16-24 before M18; happy towns now get up to 3 newcomers a day).
func _test_scripted_win() -> void:
	# SEEDS=1,2,3 TRACE=1 runs more maps with the per-day and per-step log (the goal-steps probe).
	var seeds: Array = Array(OS.get_environment("SEEDS").split(",")).map(func(s: String) -> int: return int(s)) \
		if OS.has_environment("SEEDS") else [11, 21]
	for map_seed: int in seeds:
		var result := _play_to_win(map_seed, 60)
		var day: int = result.day
		_check(result.founded, "seed %d: town founded (day %d, step %s)" % [map_seed, day, result.goals])
		# M27: founded at a spring dawn after surviving a winter: day 29, or day 57 a year later.
		_check(day == 29 or day == 57, "seed %d: founded on day %d, target the first or second spring (29 or 57)" % [map_seed, day])
		print("  scripted win seed %d: day %d (%s)" % [map_seed, day, result.log])


## With `play_on_to` > 0 the player keeps going after the win until that day (winter probes,
## tools/probe_winter.gd), and the result gains `seasons`: per-season leavers by reason, cold
## house-nights, hungry villager-dawns, and the population at each season's last dawn.
func _play_to_win(map_seed: int, max_days: int, play_on_to := -1) -> Dictionary:
	var host := _host(map_seed)
	var w := host.world
	var town := w.first_town()
	var seasons := {}
	if play_on_to > 0:
		host.event_emitted.connect(func(ev: Dictionary) -> void:
			var key := "y%d %s" % [Calendar.year(w.day), Calendar.season(w.day)]
			if not seasons.has(key):
				seasons[key] = {left = {}, cold = 0, hungry = 0, thirsty = 0, pop = 0}
			var s: Dictionary = seasons[key]
			match ev.type:
				&"WorkerLeaving":
					s.left[ev.reason] = int(s.left.get(ev.reason, 0)) + 1
				&"HouseCold":
					s.cold += 1
				&"WorkerHungry":
					s.hungry += 1
				&"WorkerThirsty":
					s.thirsty += 1
			s.pop = town.worker_ids.size())
	# The player adds a well early, then follows the goal steps (M13): a chicken coop and 10 houses
	# for 20 beds, plus more wells and a forager as the hamlet grows (stone-free: the quarry crew
	# moved to the farm). Storage (M16): the yard grows by 8 squares for the storage step and
	# whenever fewer than 3 squares are empty.
	var plan: Array[StringName] = [&"woodcutter", &"well", &"house", &"forager", &"house", &"house",
		&"quarry", &"farmhouse", &"house", &"house", &"forager", &"chicken_coop",
		&"house", &"well", &"house", &"house", &"forager", &"house", &"house", &"well"]
	var reserved := {}
	var painted := false
	var carrots := false
	var farmed := {}  # farmhouse id -> true once its fields are painted
	var log := PackedStringArray()
	if OS.has_environment("TRACE"):
		host.event_emitted.connect(func(ev: Dictionary) -> void:
			if ev.type == &"WorkerLeaving":
				print("    s%d d%d %s left: %s" % [map_seed, w.day, ev.name, ev.reason]))
	var founded_day := -1
	if OS.has_environment("TRACE"):
		host.event_emitted.connect(func(ev: Dictionary) -> void:
			if ev.type == &"GoalCompleted":
				print("    s%d d%d step %d done: %s" % [map_seed, w.day, ev.index + 1, ev.step]))
	for t in DAY * max_days:
		if not plan.is_empty() and town.blueprint_count(w) == 0:
			var def := Defs.building(plan[0])
			if town.can_afford(def.cost):
				var spot: Variant = _player_spot(w, plan[0], reserved)
				if spot == null and OS.has_environment("TRACE"):
					print("    s%d d%d no spot for %s" % [map_seed, w.day, plan[0]])
				if spot != null:
					_cmd(host, {type = &"PlaceBuilding", def_id = plan[0], cell = spot})
					log.append("%s@d%d" % [plan[0], w.day])
				plan.pop_front()
		# M27: from the variety step on, the farms grow carrots: a third kind beside the stored
		# cabbage and berries, and a crop that waits in the ground through winter.
		if not carrots and GoalSystem.index_of(GoalSystem.current(town).get("id", &"")) >= GoalSystem.index_of(&"S_variety"):
			carrots = true
			for b: Building in w.buildings.values():
				if b.def_id == &"farmhouse":
					_cmd(host, {type = &"SetFarmCrop", building_id = b.id, crop = &"carrot"})
			log.append("carrots@d%d" % w.day)
		if not painted:
			for b: Building in w.buildings.values():
				if b.def_id == &"farmhouse" and b.is_complete():
					painted = true
					# M17: the player picks a crop (CROP=corn etc. to compare; carrot = the old game).
					_cmd(host, {type = &"SetFarmCrop", building_id = b.id,
						crop = StringName(OS.get_environment("CROP")) if OS.has_environment("CROP") else &"cabbage"})
					# The player moves one quarrier to the farm (stone needs are mostly met by now).
					for q: Building in w.buildings.values():
						if q.def_id == &"quarry" and not q.workers.is_empty():
							_cmd(host, {type = &"UnassignWorker", building_id = q.id})
							_cmd(host, {type = &"AssignWorker", building_id = b.id})
					var cells: Array[Vector2i] = []
					for dy in range(-5, 6):
						for dx in range(-5, 6):
							cells.append(Vector2i(b.center()) + Vector2i(dx, dy))
					_cmd(host, {type = &"PaintField", cells = cells})
					# Keep only 8 fields: enough for the harvest step without starving the builders.
					var extra: Array[Vector2i] = []
					for c: Vector2i in w.fields:
						if w.fields.size() - extra.size() > 8:
							extra.append(c)
					if not extra.is_empty():
						_cmd(host, {type = &"EraseField", cells = extra})
		# M27 stash step: when the food falls short of what winter takes, another farmhouse (3 at
		# most) with 8 carrot fields; open slots take the idle villagers.
		if w.time_of_day() == 0 and GoalSystem.current(town).get("kind", &"") == &"winter_stock" and not plan.has(&"farmhouse") \
				and town.blueprint_count(w) == 0:
			var need := HouseNeeds.winter_needs(w, town)
			if need.food < need.food_need and w.buildings.values().filter(func(f: Building) -> bool: return f.def_id == &"farmhouse").size() < 3:
				plan.push_front(&"farmhouse")
		if painted:
			for b: Building in w.buildings.values():
				if b.def_id != &"farmhouse" or not b.is_complete() or farmed.has(b.id):
					continue
				farmed[b.id] = true
				if w.fields.values().any(func(f: FieldTile) -> bool: return f.farm_id == b.id):
					continue  # the first farm, painted above
				_cmd(host, {type = &"SetFarmCrop", building_id = b.id, crop = &"carrot"})
				var cells: Array[Vector2i] = []
				for dy in range(-5, 6):
					for dx in range(-5, 6):
						var c := Vector2i(b.center()) + Vector2i(dx, dy)
						if not w.fields.has(c):
							cells.append(c)
				_cmd(host, {type = &"PaintField", cells = cells})
				var mine: Array[Vector2i] = []
				for c: Vector2i in w.fields:
					if (w.fields[c] as FieldTile).farm_id == b.id:
						mine.append(c)
				if mine.size() > 8:
					_cmd(host, {type = &"EraseField", cells = mine.slice(8)})
				log.append("farm2@d%d" % w.day)
		var storage_step: bool = GoalSystem.current(town).get("kind", &"") == &"storage_stacks"
		if (town.empty_squares < 3 or (storage_step and town.stacks < int(GoalSystem.current(town).target))) and w.time_of_day() % 20 == 0:
			_grow_yard(host, 8)
		# Water is what limits a big hamlet (arrivals need 2 per head): when the dawn stock falls
		# short, the player digs another well (at most one waiting).
		if w.time_of_day() == 0 and town.amount(&"water") < 2 * town.worker_ids.size() and not plan.has(&"well") \
				and town.blueprint_count(w) == 0 and town.worker_ids.size() >= 10:
			plan.push_front(&"well")
		# The next building needs stone nobody can quarry (the rocks in reach are gone): the
		# player opens a quarry where rocks are left.
		if w.time_of_day() == 0 and not plan.is_empty() and plan[0] != &"quarry" and town.blueprint_count(w) == 0 \
				and town.amount(&"stone") < int(Defs.building(plan[0]).cost.get(&"stone", 0)) \
				and w.buildings.values().all(func(q: Building) -> bool: return q.def_id != &"quarry" or (q.is_complete() and not JobSystem.has_work(w, q))) \
				and w.buildings.values().filter(func(q: Building) -> bool: return q.def_id == &"quarry").size() < 3:
			plan.push_front(&"quarry")
		# Still can't afford the next one: build the first stone-free thing that is affordable
		# meanwhile (it mustn't spend the stone the next one is waiting for).
		if w.time_of_day() == 0 and not plan.is_empty() and town.blueprint_count(w) == 0 \
				and not town.can_afford(Defs.building(plan[0]).cost):
			for i in range(1, plan.size()):
				var c: Dictionary = Defs.building(plan[i]).cost
				if not c.has(&"stone") and town.can_afford(c):
					plan.push_front(plan.pop_at(i))
					break
		host.advance_ticks(1)
		if w.time_of_day() == 0 and OS.has_environment("TRACE"):
			print("    s%d d%d pop %d idle %d homeless %d food %d water %d wood %d stone %d step %d fields %d harvested %d" % [map_seed, w.day,
				town.worker_ids.size(), town.idle_count(w), town.homeless_count(w), town.food(), town.amount(&"water"),
				town.amount(&"wood"), town.amount(&"stone"), town.goal_step, w.fields.size(), town.harvested_cells.size()])
			var bps := PackedStringArray()
			for b: Building in w.buildings.values():
				if not b.is_complete():
					bps.append("%s(%s)" % [b.def_id, ConstructionSystem.stage_of(w, b)])
			print("      next %s, blueprints %s, beds free %d, storage %d/%d" % [plan.slice(0, 2), bps, town.free_beds(w), town.used(), town.capacity])
			if OS.has_environment("TRACE_PANTRY"):
				var pantries := PackedStringArray()
				for b: Building in w.buildings.values():
					if HouseNeeds.is_house(b):
						pantries.append(str(b.pantry))
				print("      stock %s pantries %s" % [town.stock, " ".join(pantries)])
				for b: Building in w.buildings.values():
					if b.def_id == &"chicken_coop":
						print("      coop animals %d trough %d eggs %d workers %s" % [b.animals, b.trough, b.eggs if &"eggs" in b else -1, b.workers])
		if town.founded and founded_day < 0:
			founded_day = w.day
			if play_on_to <= 0:
				break
		if play_on_to > 0 and w.day > play_on_to:
			break
		if town.lost:
			break
	var result := {founded = town.founded, day = founded_day if founded_day > 0 else w.day,
		goals = town.goal_step, log = " ".join(log), pop = town.worker_ids.size(), food = town.food(),
		seasons = seasons, lost = town.lost, last_day = w.day}
	host.free()
	return result


## Paints `n` squares around the yard, nearest ring first (a player extending the yard).
func _grow_yard(host: LocalHost, n: int) -> void:
	var w := host.world
	var cells: Array[Vector2i] = []
	for ring in range(1, 6):
		for c in SaveGame._ring_around_yard(w, w.first_town().id, ring):
			if not cells.has(c) and cells.size() < n:
				cells.append(c)
		if cells.size() >= n:
			break
	if not cells.is_empty():
		_cmd(host, {type = &"PaintStorage", cells = cells})


## Workplaces go where DevSpawner scores best; houses near the camp. When the spacing ring
## DevSpawner keeps around earlier picks leaves no room, try
## again without it: placement rules (overlap, blocked doors) still apply.
func _player_spot(w: WorldState, def_id: StringName, reserved: Dictionary) -> Variant:
	var def := Defs.building(def_id)
	var town := w.first_town()
	for spot: Variant in [DevSpawner.best_spot(w, def_id, reserved), DevSpawner.best_spot(w, def_id, {})]:
		if spot != null and BuildingCommands.blueprint_error(w, def, spot, town) == &"":
			return spot
	return _nearest_free(w, def_id)


## Last resort for a crowded centre (20 villagers need ~10 houses): the valid spot nearest the
## camp, ring by ring, like a player building further out.
func _nearest_free(w: WorldState, def_id: StringName) -> Variant:
	var def := Defs.building(def_id)
	var town := w.first_town()
	var camp: Building = w.buildings[town.hub_id]
	for r in range(2, 40):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var cell := camp.cell + Vector2i(dx, dy)
				if BuildingCommands.blueprint_error(w, def, cell, town) != &"":
					continue
				var door := cell + def.door + Vector2i(0, 1)  # the cell in front of the door
				if w.is_walkable(door) and w.nav.steps(camp.door_front(), door) != null:
					return cell
	return null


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
