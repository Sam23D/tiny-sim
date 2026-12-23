class_name HaulSystem
## Carrying workers walk to the nearest storage square with room for their good and unload there
## (M16: up to 10 of one good per square). Goods with nowhere to go are dropped as a pile; idle
## workers haul piles back once a square has room.


static func tick(world: WorldState, emit: Callable) -> void:
	for w: Worker in world.workers.values():
		var job := w.job
		if job == null or not w.path.is_empty():
			continue
		if job.phase == Job.Phase.TO_STORAGE:
			_unload(world, w, emit)
		elif job.kind == Job.Kind.HAUL and job.phase == Job.Phase.TO_PICKUP:
			_pick_up(world, w, emit)


## Idle worker with goods: start a delivery job, or drop the goods here when no square has room
## for them.
static func deliver_or_drop(world: WorldState, w: Worker, emit: Callable) -> void:
	var route := Storage.drop_target(world, w)
	if route.is_empty():
		emit.call(&"ItemsDropped", {worker_id = w.id, cell = w.cell, item = w.carry_item, qty = w.carry_qty})
		return
	emit.call(&"JobTaken", {worker_id = w.id, kind = Job.Kind.DELIVER, phase = Job.Phase.TO_STORAGE,
		store_cell = route.cell, path = route.path})


## Switches the worker's current job to its delivery leg (or ends it when no square has room;
## the goods are then delivered or dropped by the next idle pass).
static func continue_to_storage(world: WorldState, w: Worker, emit: Callable) -> void:
	var route := Storage.drop_target(world, w)
	if route.is_empty():
		emit.call(&"JobEnded", {worker_id = w.id, reason = &"storage_full"})
		return
	emit.call(&"JobPhaseChanged", {worker_id = w.id, phase = Job.Phase.TO_STORAGE,
		work_until = -1, store_cell = route.cell, path = route.path})


## Idle unassigned worker: fetch the nearest free pile whose goods have room somewhere.
static func try_haul(world: WorldState, w: Worker, emit: Callable) -> bool:
	if world.piles.is_empty():
		return false
	var piles: Array = world.piles.values().filter(func(p: Pile) -> bool:
		return p.reserved_by < 0 and Storage.has_room(world, w.town_id, p.first_item()))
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


## On the square: store what fits. Anything left goes on to the next square with room for that
## good (another carrier may have filled this one); dropped only when no square has room.
static func _unload(world: WorldState, w: Worker, emit: Callable) -> void:
	var sq: StorageSquare = world.storage.get(w.job.store_cell)
	var qty := 0
	if sq != null and sq.town_id == w.town_id:
		qty = mini(sq.room_for(w.carry_item), w.carry_qty)
	if qty > 0:
		emit.call(&"ItemsStored", {worker_id = w.id, cell = sq.cell, item = w.carry_item, qty = qty})
	if w.carry_qty <= 0:
		emit.call(&"JobEnded", {worker_id = w.id, reason = &"delivered"})
		return
	var route := Storage.drop_target(world, w)
	if not route.is_empty():
		emit.call(&"JobPhaseChanged", {worker_id = w.id, phase = Job.Phase.TO_STORAGE,
			work_until = -1, store_cell = route.cell, path = route.path})
		return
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


## Read-only: can the town store any more of `item`?
static func has_room(world: WorldState, town_id: int, item: StringName) -> bool:
	return Storage.has_room(world, town_id, item)
