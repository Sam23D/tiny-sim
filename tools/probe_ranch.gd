extends SceneTree
## Balance probe for ranches (not a test): per seed, a town with a staffed well, Chicken Coop
## and Cow Pasture. Prints per day: animals, eggs/milk laid and stored, dry dawns, trough
## levels, how busy each rancher is, and the town's water.
## Run: godot --headless --path . -s tools/probe_ranch.gd   (SEEDS=1,2 DAYS=10 WELLS=2 to override)


func _initialize() -> void:
	var seeds := (OS.get_environment("SEEDS") if OS.has_environment("SEEDS") else "1,2,3,4,5").split(",")
	var days := int(OS.get_environment("DAYS")) if OS.has_environment("DAYS") else 10
	var totals := []
	for s in seeds:
		totals.append(_run(int(s), days))
	print("\nsummary per seed: [seed, coop full on day, pasture animals at end, eggs stored, milk stored, dry dawns, coop rancher busy %, pasture rancher busy %]")
	for t in totals:
		print("  ", t)
	quit()


func _run(map_seed: int, days: int) -> Array:
	var host := LocalHost.new()
	host.new_game(map_seed)
	var w := host.world
	var reserved := {}
	var place := func(def_id: StringName) -> Building:
		var id := w.peek_id()
		host.submit({type = &"DebugPlaceBuilding", def_id = def_id, cell = DevSpawner.best_spot(w, def_id, reserved)})
		host.advance_ticks(0)
		var b: Building = w.buildings.get(id)
		if b != null:
			host.submit({type = &"AssignWorker", building_id = b.id})
			host.advance_ticks(0)
		return b
	var well: Building = place.call(&"well")
	for i in int(OS.get_environment("WELLS")) - 1 if OS.has_environment("WELLS") else 0:
		place.call(&"well")
	var coop: Building = place.call(&"chicken_coop")
	var pasture: Building = place.call(&"cow_pasture")
	host.submit({type = &"DebugSpawnWorkers", count = 3 + (int(OS.get_environment("WELLS")) - 1 if OS.has_environment("WELLS") else 0)})  # someone left to forage/haul
	if not OS.has_environment("NO_STORE"):  # a sensible player adds storage as goods pile up
		host.submit({type = &"DebugPlaceBuilding", def_id = &"storehouse", cell = DevSpawner.best_spot(w, &"storehouse", reserved)})
		host.advance_ticks(0)
	for i in 4:  # beds for all 8, or they leave homeless on day 4
		host.submit({type = &"DebugPlaceBuilding", def_id = &"house", cell = DevSpawner.best_spot(w, &"house", reserved)})
		host.advance_ticks(0)
	host.submit({type = &"DebugGrant", items = {&"berries": 60}})
	host.advance_ticks(0)
	var stats := {eggs_laid = 0, milk_laid = 0, eggs_stored = 0, milk_stored = 0, dry = 0, busy_coop = 0, busy_pasture = 0}
	var on_ev := func(ev: Dictionary) -> void:
		if ev.type == &"PenProduced":
			if ev.building_id == coop.id: stats.eggs_laid += ev.made
			else: stats.milk_laid += ev.made
		elif ev.type == &"PenThirsty":
			stats.dry += 1
		elif ev.type == &"ItemsStored":
			if ev.item == &"egg": stats.eggs_stored += ev.qty
			elif ev.item == &"milk": stats.milk_stored += ev.qty
	host.event_emitted.connect(on_ev)
	print("\n== seed %d (well %s, coop %s, pasture %s)" % [map_seed, well != null, coop != null, pasture != null])
	print("day  chickens cows  laid e/m  stored e/m  trough c/p  water  dry  busy c/p")
	var full_day := -1
	for d in days:
		var busy := [0, 0]
		for t in w.ticks_per_day:
			host.advance_ticks(1)
			for i in 2:
				var b: Building = [coop, pasture][i]
				if b != null and not b.workers.is_empty():
					var job: Job = (w.workers[b.workers[0]] as Worker).job
					if job != null and job.kind == Job.Kind.TEND:
						busy[i] += 1
		stats.busy_coop += busy[0]
		stats.busy_pasture += busy[1]
		if full_day < 0 and coop.animals >= 6:
			full_day = w.day
		print("%3d  %8d %4d  %4d/%-4d %5d/%-4d %5d/%-4d %5d %4d  %3d%%/%d%%" % [w.day, coop.animals, pasture.animals,
			stats.eggs_laid, stats.milk_laid, stats.eggs_stored, stats.milk_stored, coop.trough, pasture.trough,
			w.first_town().amount(&"water"), stats.dry, 100 * busy[0] / w.ticks_per_day, 100 * busy[1] / w.ticks_per_day])
		if OS.has_environment("TRACE"):
			print("     pop %d, ranchers %s/%s, homeless %d, food %d, storage %d/%d, well: %s" % [w.first_town().worker_ids.size(), coop.workers, pasture.workers,
				w.first_town().homeless_count(w), w.first_town().food(), w.first_town().used(), w.first_town().capacity, ProductionSystem.status(w, well)])
	var total_ticks := days * w.ticks_per_day
	var out := [map_seed, full_day, pasture.animals, stats.eggs_stored, stats.milk_stored, stats.dry,
		100 * stats.busy_coop / total_ticks, 100 * stats.busy_pasture / total_ticks]
	host.free()
	return out
