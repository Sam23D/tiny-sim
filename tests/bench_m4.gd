extends SceneTree
## Perf bench (spec M4): 60 workers + the seeded map's ~630 nodes, busy workplaces, fields
## and auto-fill. Prints per-tick cost. At 4x the game runs 8 ticks/s, so one tick must fit
## comfortably inside a 16.6 ms frame.
## Run: godot --headless --path . -s tests/bench_m4.gd   (exit 1 if the max tick > BUDGET_MS)

const DAYS := 2
const BUDGET_MS := 8.0


func _initialize() -> void:
	var host := LocalHost.new()
	host.new_game(1)
	var w := host.world
	host.submit({type = &"DebugSpawnWorkers", count = 55})
	host.submit({type = &"DebugGrant", items = {&"wood": 60, &"stone": 30}})
	host.advance_ticks(0)
	var reserved := {}
	for def_id: StringName in [&"woodcutter", &"woodcutter", &"woodcutter", &"forager", &"forager",
			&"quarry", &"farmhouse", &"farmhouse", &"storehouse", &"house", &"house", &"house"]:
		var spot: Variant = DevSpawner.best_spot(w, def_id, reserved)
		if spot != null:
			host.submit({type = &"DebugPlaceBuilding", def_id = def_id, cell = spot})
			host.advance_ticks(0)
	for b: Building in w.buildings.values():
		if b.def_id == &"farmhouse":
			var cells: Array[Vector2i] = []
			for dy in range(-5, 6):
				for dx in range(-5, 6):
					cells.append(Vector2i(b.center()) + Vector2i(dx, dy))
			host.submit({type = &"PaintField", cells = cells})
	host.submit({type = &"DebugPlaceBuilding", def_id = &"house", cell = DevSpawner.best_spot(w, &"house", reserved)})
	host.submit({type = &"SetAutoFill", on = true})
	# Blueprints keep builders and haulers busy too.
	host.submit({type = &"DebugGrant", items = {&"wood": 40}})
	host.advance_ticks(0)
	for i in 3:
		var spot: Variant = DevSpawner.best_spot(w, &"house", reserved)
		if spot != null:
			host.submit({type = &"PlaceBuilding", def_id = &"house", cell = spot})
	host.advance_ticks(1)
	var times: Array[int] = []
	var counts := {}
	host.event_emitted.connect(func(ev: Dictionary) -> void: counts[ev.type] = counts.get(ev.type, 0) + 1)
	var slow := []
	for t in w.ticks_per_day * DAYS:
		var started := Time.get_ticks_usec()
		host.advance_ticks(1)
		var spent := Time.get_ticks_usec() - started
		times.append(spent)
		if spent > BUDGET_MS * 500:
			slow.append("t%d(tod %d) %.1fms" % [w.tick, w.time_of_day(), spent / 1000.0])
	times.sort()
	var events := 0
	for n: int in counts.values():
		events += n
	var total := 0
	for v in times:
		total += v
	var assigned := 0
	for wk: Worker in w.workers.values():
		if wk.assignment >= 0:
			assigned += 1
	var max_ms: float = times.back() / 1000.0
	print("bench: workers %d (assigned %d), nodes %d, fields %d, buildings %d, events %d over %d ticks" % [
		w.workers.size(), assigned, w.nodes.size(), w.fields.size(), w.buildings.size(), events, times.size()])
	print("bench: tick avg %.3f ms, p95 %.3f ms, p99 %.3f ms, max %.3f ms (budget %.1f)" % [
		total / 1000.0 / times.size(), times[int(times.size() * 0.95)] / 1000.0,
		times[int(times.size() * 0.99)] / 1000.0, max_ms, BUDGET_MS])
	if not slow.is_empty():
		print("bench: ticks over half budget: %s" % [slow.slice(0, 12)])
	host.free()
	quit(0 if max_ms <= BUDGET_MS else 1)
