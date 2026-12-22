class_name AutoFillSystem
## With auto-fill on, empty slots are filled from idle workers (Jobs panel order) whenever a
## worker arrives, a workplace finishes or is demolished, or auto-fill is switched on.
## [-] parks a worker as idle and stays that way. One worker stays free to build while
## blueprints are waiting.


static func tick(world: WorldState, emit: Callable) -> void:
	for town: Town in world.towns.values():
		if not (town.auto_fill and town.autofill_dirty):
			continue
		var candidates: Array[Worker] = []
		for wid in town.worker_ids:
			var w: Worker = world.workers[wid]
			if w.assignment < 0 and (w.job == null or w.job.kind == Job.Kind.WANDER):
				candidates.append(w)
		var keep := 1 if town.blueprint_count(world) > 0 else 0
		for bid in town.job_order:
			var b: Building = world.buildings[bid]
			var slots := (b.def().get_component(WorkplaceComponent) as WorkplaceComponent).slots
			while b.workers.size() < slots and not candidates.is_empty() and town.idle_count(world) > keep:
				var w: Worker = candidates.pop_front()
				emit.call(&"WorkerAssigned", {worker_id = w.id, building_id = b.id})
				if w.job != null:
					emit.call(&"JobEnded", {worker_id = w.id, reason = &"assigned"})
		emit.call(&"AutoFillApplied", {town_id = town.id})
