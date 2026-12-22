extends SceneTree
## Balance probe for water (not a test): a sensible scripted town over 12 days per seed, printing
## water drawn/drunk per day, thirsty villagers, population and how busy the well's carrier is.
## Run: godot --headless --path . -s tools/probe_water.gd   (SEEDS=1,2,3 DAYS=12 to override)

const PLAN: Array[StringName] = [&"woodcutter", &"well", &"house", &"forager", &"house", &"house",
	&"quarry", &"storehouse", &"farmhouse", &"house", &"house", &"forager"]


func _initialize() -> void:
	var seeds := (OS.get_environment("SEEDS") if OS.has_environment("SEEDS") else "1,2,3,4,5").split(",")
	var days := int(OS.get_environment("DAYS")) if OS.has_environment("DAYS") else 12
	for s in seeds:
		_run(int(s), days)
	quit()


func _run(map_seed: int, days: int) -> void:
	var host := LocalHost.new()
	host.new_game(map_seed)
	var w := host.world
	var town := w.first_town()
	var stats := {drawn = 0, drunk = 0, thirsty = 0, left = 0}
	var on_event := func(ev: Dictionary) -> void:
		if ev.type == &"CraftCompleted":
			stats.drawn += ev.qty
		elif ev.type == &"WorkerDrank":
			stats.drunk += 1
		elif ev.type == &"WorkerThirsty":
			stats.thirsty += 1
		elif ev.type == &"WorkerLeaving":
			stats.left += 1
	host.event_emitted.connect(on_event)
	host.submit({type = &"SetAutoFill", on = true})
	host.advance_ticks(0)
	var plan := PLAN.duplicate()
	var reserved := {}
	var painted := false
	var busy := 0
	var awake := 0
	print("seed %d" % map_seed)
	for t in w.ticks_per_day * days:
		if not plan.is_empty() and town.blueprint_count(w) == 0 and town.can_afford(Defs.building(plan[0]).cost):
			var spot: Variant = DevSpawner.best_spot(w, plan[0], reserved)
			if spot == null:
				spot = DevSpawner.best_spot(w, plan[0], {})
			if spot != null:
				host.submit({type = &"PlaceBuilding", def_id = plan[0], cell = spot})
			plan.pop_front()
		if not painted:
			for b: Building in w.buildings.values():
				if b.def_id == &"farmhouse" and b.is_complete():
					painted = true
					var cells: Array[Vector2i] = []
					for dy in range(-2, 3):
						for dx in range(-3, 4):
							cells.append(Vector2i(b.center()) + Vector2i(dx, dy))
					host.submit({type = &"PaintField", cells = cells})
		host.advance_ticks(1)
		for b: Building in w.buildings.values():
			if b.def_id == &"well" and not b.workers.is_empty() and not w.is_night():
				var carrier: Worker = w.workers[b.workers[0]]
				awake += 1
				if carrier.job != null and carrier.job.kind != Job.Kind.WANDER:
					busy += 1
		if w.time_of_day() == 0:
			print("  d%2d pop %2d water %3d drawn %3d drunk %2d thirsty %d left %d food %3d used %3d/%3d carrier busy %3d%%" % [
				w.day, town.worker_ids.size(), town.amount(&"water"), stats.drawn, stats.drunk, stats.thirsty, stats.left,
				town.food(), town.used(), town.capacity, (100 * busy / awake) if awake > 0 else 0])
			for k in stats:
				stats[k] = 0  # in place: the event lambda holds this dictionary
			busy = 0
			awake = 0
	host.free()
