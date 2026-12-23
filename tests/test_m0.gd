extends SceneTree
## M0 checks. Run: godot --headless --path . -s tests/test_m0.gd

var _failures: Array[String] = []


func _initialize() -> void:
	_test_map_is_deterministic()
	_test_start_area()
	_test_clock_and_days()
	_test_speed_command()
	_test_event_log_is_deterministic()
	_test_nav()
	for f in _failures:
		printerr("FAIL: " + f)
	print("M0 tests: %s" % ("PASS" if _failures.is_empty() else "%d failed" % _failures.size()))
	quit(0 if _failures.is_empty() else 1)


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures.append(what)


func _map_hash(m: MapData) -> int:
	return hash([m.terrain, m.spawns, m.camp_cell])


func _test_map_is_deterministic() -> void:
	var a := MapGen.generate(42, 64, 48)
	var b := MapGen.generate(42, 64, 48)
	var c := MapGen.generate(43, 64, 48)
	_check(_map_hash(a) == _map_hash(b), "same seed gives the same map")
	_check(_map_hash(a) != _map_hash(c), "different seed gives a different map")
	_check(a.spawns.size() > 100, "map has plenty of nodes (%d)" % a.spawns.size())


func _test_start_area() -> void:
	for map_seed in [1, 2, 3, 42, 1234]:
		var host := _host(map_seed)
		var w := host.world
		var camp: Building = w.buildings.values().filter(func(b: Building) -> bool: return b.def_id == &"camp")[0]
		var center := Vector2(w.map.size() / 2)
		var door := camp.door_cell()
		_check(w.is_walkable(door), "seed %d: camp door walkable" % map_seed)
		var counts := {}
		for n: ResourceNode in w.nodes.values():
			var d := Vector2(n.cell).distance_to(center)
			_check(d > MapGen.CLEARING_RADIUS, "seed %d: clearing has no nodes" % map_seed)
			if d <= MapGen.START_RADIUS and _reachable_neighbour(w, door, n.cell):
				counts[n.def_id] = counts.get(n.def_id, 0) + 1
		for def_id: StringName in MapGen.START_NODES:
			_check(counts.get(def_id, 0) >= MapGen.START_NODES[def_id],
				"seed %d: %d reachable %s near camp (got %d)" % [map_seed, MapGen.START_NODES[def_id], def_id, counts.get(def_id, 0)])
		var town := w.first_town()
		_check(town.amount(&"wood") == 25 and town.amount(&"berries") == 30, "seed %d: start stock" % map_seed)
		_check(town.capacity == 160 and town.squares == 16, "seed %d: start yard 4x4 holds 160" % map_seed)
		host.free()


func _test_clock_and_days() -> void:
	var clock := SimClock.new(2.0)
	_check(clock.advance(0.5, 1) == 1, "0.5 s at 1x = 1 tick")
	_check(clock.advance(0.5, 4) == 4, "0.5 s at 4x = 4 ticks")
	_check(clock.advance(1.0, 0) == 0, "paused = 0 ticks")
	_check(clock.advance(100.0, 4) == clock.max_ticks_per_frame, "catch-up is capped")

	var host := _host(1)
	host.advance_ticks(359)
	_check(host.world.day == 1, "day 1 before tick 360")
	host.advance_ticks(1)
	_check(host.world.day == 2 and host.world.time_of_day() == 0, "day 2 at tick 360")
	host.advance_ticks(720)
	_check(host.world.day == 4, "day 4 at tick 1080")
	host.free()


func _test_speed_command() -> void:
	var host := _host(1)
	var rejections: Array[StringName] = []
	host.command_rejected.connect(func(_a: int, _c: Dictionary, reason: StringName) -> void: rejections.append(reason))
	host.submit({type = &"SetSpeed", multiplier = 4})
	host.advance_ticks(0)
	_check(host.world.speed == 4, "SetSpeed 4 applies")
	host.submit({type = &"SetSpeed", multiplier = 3})
	host.submit({type = &"Nope"})
	host.advance_ticks(0)
	_check(host.world.speed == 4, "invalid speed ignored")
	_check(rejections == [&"invalid_speed", &"unknown_command"], "rejections reported: %s" % [rejections])
	host.free()


func _test_event_log_is_deterministic() -> void:
	var logs: Array[String] = []
	for i in 2:
		var host := LocalHost.new()
		host.bus.record = true
		host.new_game(7)
		host.advance_ticks(100)
		host.submit({type = &"SetSpeed", multiplier = 2})
		host.advance_ticks(700)
		logs.append(var_to_str(host.bus.history))
		host.free()
	_check(logs[0] == logs[1], "same seed + commands give the same event log")


func _test_nav() -> void:
	var host := _host(1)
	var w := host.world
	var camp: Building = w.buildings.values()[0]
	_check(not w.is_walkable(camp.cell), "camp footprint blocked")
	_check(not w.is_walkable(Vector2i(0, 0)), "border forest blocked")
	var tree: ResourceNode = w.nodes.values().filter(func(n: ResourceNode) -> bool: return n.def_id == &"tree")[0]
	# M10: trees are walkable, just slower than grass (a mature tree costs 2.5 ticks).
	_check(w.is_walkable(tree.cell) and w.move_cost(tree.cell) > MoveCosts.GRASS, "tree slows but doesn't block")
	var path := w.nav.find_path(camp.door_cell(), camp.door_cell() + Vector2i(5, 3))
	_check(path.size() >= 6, "path from camp door across the clearing (%d cells)" % path.size())
	host.free()


func _host(map_seed: int) -> LocalHost:
	var host := LocalHost.new()
	host.new_game(map_seed)
	return host


func _reachable_neighbour(w: WorldState, from: Vector2i, target: Vector2i) -> bool:
	for dir: Vector2i in MapGen.NEIGHBOURS:
		if not w.nav.find_path(from, target + dir).is_empty():
			return true
	return false
