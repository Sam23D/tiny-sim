class_name HaulSystem
## Carrying workers walk to the nearest storage with room and unload there.


static func tick(world: WorldState, emit: Callable) -> void:
	for w: Worker in world.workers.values():
		var job := w.job
		if job == null or job.phase != Job.Phase.TO_STORAGE or not w.path.is_empty():
			continue
		var b: Building = world.buildings.get(job.storage_id)
		var qty := 0 if b == null else mini(b.free_capacity(), w.carry_qty)
		if qty > 0:
			emit.call(&"ItemsStored", {worker_id = w.id, building_id = b.id, item = w.carry_item, qty = qty})
		emit.call(&"JobEnded", {worker_id = w.id, reason = &"delivered" if w.carry_qty == 0 else &"storage_full"})


## Idle worker with goods: start a delivery job. False when no storage has room or is reachable.
static func try_deliver(world: WorldState, w: Worker, emit: Callable) -> bool:
	var route := _route_to_storage(world, w)
	if route.is_empty():
		return false
	emit.call(&"JobTaken", {worker_id = w.id, kind = Job.Kind.DELIVER, phase = Job.Phase.TO_STORAGE,
		node_id = -1, building_id = -1, storage_id = route.storage_id, work_until = -1, path = route.path})
	return true


## Switches the worker's current job to its delivery leg (or ends it when nowhere has room).
static func continue_to_storage(world: WorldState, w: Worker, emit: Callable) -> void:
	var route := _route_to_storage(world, w)
	if route.is_empty():
		emit.call(&"JobEnded", {worker_id = w.id, reason = &"storage_full"})
		return
	emit.call(&"JobPhaseChanged", {worker_id = w.id, phase = Job.Phase.TO_STORAGE,
		work_until = -1, storage_id = route.storage_id, path = route.path})


## {storage_id, path} to the nearest storage in the worker's town with room; {} if none.
static func _route_to_storage(world: WorldState, w: Worker) -> Dictionary:
	var stores: Array[Building] = []
	for bid in world.towns[w.town_id].building_ids:
		var b: Building = world.buildings[bid]
		if b.free_capacity() > 0:
			stores.append(b)
	stores.sort_custom(func(a: Building, c: Building) -> bool:
		var da := Vector2(a.door_cell()).distance_squared_to(w.cell)
		var dc := Vector2(c.door_cell()).distance_squared_to(w.cell)
		return da < dc or (da == dc and a.id < c.id))
	for b in stores:
		var path: Variant = world.nav.steps(w.cell, b.door_cell())
		if path != null:
			return {storage_id = b.id, path = path}
	return {}
