class_name AutoFillSystem
## Open slots (M20: every slot starts open) are filled from idle workers (Jobs panel order)
## whenever a worker arrives or leaves, a building or blueprint appears or goes, or a slot
## opens or closes. A closed slot stays empty.
## While blueprints wait, one worker is kept free to build: if nobody is idle, the most
## recently assigned worker of the lowest-priority staffed workplace is released.
## Only villagers between jobs (or wandering) are taken. When an open slot stays empty because
## every spare villager is busy (stocking a house, hauling, building), the town stays dirty and
## the pass runs again next tick, so the slot fills as soon as one of them is free.


static func tick(world: WorldState, emit: Callable) -> void:
	for town: Town in world.towns.values():
		if not town.autofill_dirty:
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
			var slots := b.open_slots()
			while b.workers.size() < slots and not candidates.is_empty() and town.idle_count(world) > keep:
				var w: Worker = candidates.pop_front()
				emit.call(&"WorkerAssigned", {worker_id = w.id, building_id = b.id})
				if w.job != null:
					emit.call(&"JobEnded", {worker_id = w.id, reason = &"assigned"})
		if not _waiting(world, town, keep):
			emit.call(&"AutoFillApplied", {town_id = town.id})


## An open slot is still empty while more villagers are idle than the one kept to build: they're
## busy right now, so try again next tick.
static func _waiting(world: WorldState, town: Town, keep: int) -> bool:
	if town.idle_count(world) <= keep:
		return false
	for bid in town.job_order:
		var b: Building = world.buildings[bid]
		if b.workers.size() < b.open_slots():
			return true
	return false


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
