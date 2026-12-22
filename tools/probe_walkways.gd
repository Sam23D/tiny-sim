extends SceneTree
## Balance probe for walkways (not a test): per seed, staffs a woodcutter, a well and a quarry,
## then compares two days with no roads against the same start with a stone road (or dirt path)
## from each workplace to the camp. Prints the average ticks a delivery leg takes, goods stored,
## and the cells/stone the roads cost.
## Run: godot --headless --path . -s tools/probe_walkways.gd   (SEEDS=1,2 DAYS=2 to override)

const WORKPLACES: Array[StringName] = [&"woodcutter", &"well", &"quarry"]


func _initialize() -> void:
	var seeds := (OS.get_environment("SEEDS") if OS.has_environment("SEEDS") else "1,2,3,4,5").split(",")
	var days := int(OS.get_environment("DAYS")) if OS.has_environment("DAYS") else 2
	print("seed  road        cells  leg_ticks  stored  (leg = carry from work spot to storage)")
	for s in seeds:
		for road: StringName in [&"", &"dirt_path", &"stone_road"]:
			var r := _run(int(s), days, road)
			print("%4d  %-10s  %5d  %9.1f  %6d" % [int(s), road if road != &"" else "none", r.cells, r.leg, r.stored])
	quit()


func _run(map_seed: int, days: int, road: StringName) -> Dictionary:
	var host := LocalHost.new()
	host.new_game(map_seed)
	var w := host.world
	var camp: Building = w.buildings[w.first_town().hub_id]
	camp.storage[&"water"] = 0  # fixture: give the well work
	w.first_town().recompute(w)
	var reserved := {}
	var cells := 0
	for def_id in WORKPLACES:
		var id := w.peek_id()
		host.submit({type = &"DebugPlaceBuilding", def_id = def_id, cell = DevSpawner.best_spot(w, def_id, reserved)})
		host.advance_ticks(0)
		var b: Building = w.buildings.get(id)
		if b == null:
			continue
		host.submit({type = &"AssignWorker", building_id = b.id})
		host.advance_ticks(0)
		if road != &"":
			var path := w.nav.find_path(b.door_front(), camp.door_front())
			var lay: Array[Vector2i] = []
			for c in path:
				if WalkwayCommands.plan_error(w, road, c) == &"":
					lay.append(c)
			if not lay.is_empty():
				host.submit({type = &"DebugBuildWalkway", def_id = road, cells = lay})
				host.advance_ticks(0)
				cells += lay.size()
	var leg_start := {}
	var legs := [0, 0]  # total ticks, count
	var stored := [0]
	var on_ev := func(ev: Dictionary) -> void:
		if ev.type == &"JobPhaseChanged" and ev.phase == Job.Phase.TO_STORAGE:
			leg_start[ev.worker_id] = ev.tick
		elif ev.type == &"ItemsStored":
			stored[0] += ev.qty
			if leg_start.has(ev.worker_id):
				legs[0] += ev.tick - leg_start[ev.worker_id]
				legs[1] += 1
				leg_start.erase(ev.worker_id)
	host.event_emitted.connect(on_ev)
	host.advance_ticks(w.ticks_per_day * days)
	host.free()
	return {cells = cells, leg = float(legs[0]) / maxi(legs[1], 1), stored = stored[0]}
