class_name AutoFillSystem
## With auto-fill on, empty slots are filled from idle workers (Jobs panel order) whenever a
## worker arrives or leaves, a building or blueprint appears or goes, or auto-fill is
## switched on. [-] parks a worker as idle and stays that way.
## While blueprints wait, one worker is kept free to build: if nobody is idle, the most
## recently assigned worker of the lowest-priority staffed workplace is released.


static func tick(world: WorldState, emit: Callable) -> void:
	for town: Town in world.towns.values():
		if not (town.auto_fill and town.autofill_dirty):
			continue
		var keep := 1 if town.blueprint_count(world) > 0 else 0
		if keep > 0 and town.idle_count(world) == 0:
			_release_one(world, town, emit)
		var candidates: Array[Worker] = []
		for wid in town.worker_ids:
			var w: Worker = world.workers[wid]
			if w.assignment < 0 and (w.job == null or w.job.kind == Job.Kind.WANDER):
				candidates.append(w)
		for bid in town.job_order:
			var b: Building = world.buildings[bid]
			var slots := (b.def().get_component(WorkplaceComponent) as WorkplaceComponent).slots
			while b.workers.size() < slots and not candidates.is_empty() and town.idle_count(world) > keep:
				var w: Worker = candidates.pop_front()
				emit.call(&"WorkerAssigned", {worker_id = w.id, building_id = b.id})
				if w.job != null:
					emit.call(&"JobEnded", {worker_id = w.id, reason = &"assigned"})
		emit.call(&"AutoFillApplied", {town_id = town.id})


static func _release_one(world: WorldState, town: Town, emit: Callable) -> void:
	for i in range(town.job_order.size() - 1, -1, -1):
		var b: Building = world.buildings[town.job_order[i]]
		if b.workers.is_empty():
			continue
		var wid: int = b.workers.back()
		var w: Worker = world.workers[wid]
		if w.job != null and w.carry_qty == 0:
			emit.call(&"JobEnded", {worker_id = wid, reason = &"released"})
		emit.call(&"WorkerUnassigned", {worker_id = wid, building_id = b.id})
		return
