class_name HaulSystem
## Carrying workers walk to the nearest storage with room and unload there. Goods with nowhere
## to go are dropped as a pile; idle workers haul piles back once there is room.


static func tick(world: WorldState, emit: Callable) -> void:
	for w: Worker in world.workers.values():
		var job := w.job
		if job == null or not w.path.is_empty():
			continue
		if job.phase == Job.Phase.TO_STORAGE:
			_unload(world, w, emit)
		elif job.kind == Job.Kind.HAUL and job.phase == Job.Phase.TO_PICKUP:
			_pick_up(world, w, emit)


## Idle worker with goods: start a delivery job, or drop the goods here when nothing has room.
static func deliver_or_drop(world: WorldState, w: Worker, emit: Callable) -> void:
	var route := _route_to_storage(world, w)
	if route.is_empty():
		emit.call(&"ItemsDropped", {worker_id = w.id, cell = w.cell, item = w.carry_item, qty = w.carry_qty})
		return
	emit.call(&"JobTaken", {worker_id = w.id, kind = Job.Kind.DELIVER, phase = Job.Phase.TO_STORAGE,
		storage_id = route.storage_id, path = route.path})


## Switches the worker's current job to its delivery leg (or ends it when nowhere has room;
## the goods are then delivered or dropped by the next idle pass).
static func continue_to_storage(world: WorldState, w: Worker, emit: Callable) -> void:
	var route := _route_to_storage(world, w)
	if route.is_empty():
		emit.call(&"JobEnded", {worker_id = w.id, reason = &"storage_full"})
		return
	emit.call(&"JobPhaseChanged", {worker_id = w.id, phase = Job.Phase.TO_STORAGE,
		work_until = -1, storage_id = route.storage_id, path = route.path})


## Idle unassigned worker: fetch the nearest free pile, if any storage has room.
static func try_haul(world: WorldState, w: Worker, emit: Callable) -> bool:
	if world.piles.is_empty() or not _any_room(world, w.town_id):
		return false
	var piles: Array = world.piles.values().filter(func(p: Pile) -> bool: return p.reserved_by < 0)
	piles.sort_custom(func(a: Pile, c: Pile) -> bool:
		var da := Vector2(a.cell).distance_squared_to(w.cell)
		var dc := Vector2(c.cell).distance_squared_to(w.cell)
		return da < dc or (da == dc and (a.cell.y < c.cell.y or (a.cell.y == c.cell.y and a.cell.x < c.cell.x))))
	for pile: Pile in piles:
		var path: Variant = world.nav.steps(w.cell, pile.cell)
		if path == null:
			continue
		emit.call(&"JobTaken", {worker_id = w.id, kind = Job.Kind.HAUL, phase = Job.Phase.TO_PICKUP,
			cell = pile.cell, path = path})
		return true
	return false


static func _unload(world: WorldState, w: Worker, emit: Callable) -> void:
	var b: Building = world.buildings.get(w.job.storage_id)
	var qty := 0 if b == null else mini(b.free_capacity(), w.carry_qty)
	if qty > 0:
		emit.call(&"ItemsStored", {worker_id = w.id, building_id = b.id, item = w.carry_item, qty = qty})
	if w.carry_qty > 0 and b != null:
		emit.call(&"ItemsDropped", {worker_id = w.id, cell = w.cell, item = w.carry_item, qty = w.carry_qty})
	emit.call(&"JobEnded", {worker_id = w.id, reason = &"delivered" if qty > 0 else &"storage_full"})


static func _pick_up(world: WorldState, w: Worker, emit: Callable) -> void:
	var pile: Pile = world.piles.get(w.job.cell)
	if pile == null:
		emit.call(&"JobEnded", {worker_id = w.id, reason = &"pile_gone"})
		return
	var item := pile.first_item()
	emit.call(&"ItemsPickedUp", {worker_id = w.id, cell = pile.cell, item = item,
		qty = mini(pile.items[item], Worker.CARRY_MAX)})
	continue_to_storage(world, w, emit)


## Read-only: does any storage in the town have room?
static func has_room(world: WorldState, town_id: int) -> bool:
	return _any_room(world, town_id)


static func _any_room(world: WorldState, town_id: int) -> bool:
	for bid in world.towns[town_id].building_ids:
		if (world.buildings[bid] as Building).free_capacity() > 0:
			return true
	return false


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
