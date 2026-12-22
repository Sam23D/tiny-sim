class_name WalkwaySystem
## Idle unassigned villagers lay planned walkways (after construction, before hauling): walk to
## the nearest planned cell (fetching its material first for a stone road), work it, and the
## cell becomes faster ground. Job kind PAVE.

## Nearest candidates tried for a reachable cell before giving up this tick.
const MAX_TRIES := 6


static func tick(world: WorldState, emit: Callable) -> void:
	for w: Worker in world.workers.values():
		var job := w.job
		if job == null or job.kind != Job.Kind.PAVE or not w.path.is_empty():
			continue
		var wk: Walkway = world.walkways.get(job.cell)
		if wk == null or wk.built:
			emit.call(&"JobEnded", {worker_id = w.id, reason = &"target_gone"})
			continue
		match job.phase:
			Job.Phase.TO_PICKUP:
				_pick_up(world, w, wk, emit)
			Job.Phase.TO_TARGET:
				emit.call(&"JobPhaseChanged", {worker_id = w.id, phase = Job.Phase.WORKING,
					work_until = world.tick + w.work_ticks(wk.def().labour_ticks, 1.0), storage_id = job.storage_id, path = []})
			Job.Phase.WORKING:
				if world.tick >= job.work_until:
					emit.call(&"WalkwayBuilt", {worker_id = w.id, cell = wk.cell, def_id = wk.def_id})
					emit.call(&"JobEnded", {worker_id = w.id, reason = &"paved"})


## Gives an idle unassigned worker a planned cell to lay. False when there's none it can do.
static func try_take(world: WorldState, w: Worker, emit: Callable) -> bool:
	var town: Town = world.towns[w.town_id]
	var candidates: Array[Walkway] = []
	for wk: Walkway in world.walkways.values():
		if not wk.built and wk.reserved_by < 0 and wk.town_id == town.id and _materials_in_stock(town, wk):
			candidates.append(wk)
	candidates.sort_custom(func(a: Walkway, c: Walkway) -> bool:
		var da := Vector2(a.cell).distance_squared_to(w.cell)
		var dc := Vector2(c.cell).distance_squared_to(w.cell)
		return da < dc or (da == dc and (a.cell.y < c.cell.y or (a.cell.y == c.cell.y and a.cell.x < c.cell.x))))
	for i in mini(candidates.size(), MAX_TRIES):
		var wk: Walkway = candidates[i]
		if wk.def().cost.is_empty():
			var path: Variant = world.nav.steps(w.cell, wk.cell)
			if path == null:
				continue
			emit.call(&"JobTaken", {worker_id = w.id, kind = Job.Kind.PAVE, phase = Job.Phase.TO_TARGET,
				cell = wk.cell, storage_id = -1, path = path})
			return true
		var item: StringName = wk.def().cost.keys()[0]
		var store := _nearest_store(world, w, item)
		if store == null:
			continue
		var to_store: Variant = world.nav.steps(w.cell, store.door_cell())
		if to_store == null or world.nav.steps(store.door_cell(), wk.cell) == null:
			continue
		emit.call(&"JobTaken", {worker_id = w.id, kind = Job.Kind.PAVE, phase = Job.Phase.TO_PICKUP,
			cell = wk.cell, storage_id = store.id, item = item, amount = int(wk.def().cost[item]), path = to_store})
		return true
	return false


## Read-only: planned cells waiting, and how many lack materials.
static func pending(world: WorldState, town: Town) -> Dictionary:
	var planned := 0
	var waiting := 0
	for wk: Walkway in world.walkways.values():
		if wk.town_id == town.id and not wk.built:
			planned += 1
			if not _materials_in_stock(town, wk):
				waiting += 1
	return {planned = planned, waiting_for_materials = waiting}


static func _materials_in_stock(town: Town, wk: Walkway) -> bool:
	for item: StringName in wk.def().cost:
		if town.amount(item) < int(wk.def().cost[item]):
			return false
	return true


static func _nearest_store(world: WorldState, w: Worker, item: StringName) -> Building:
	var best: Building = null
	var best_d := INF
	for bid in world.towns[w.town_id].building_ids:
		var b: Building = world.buildings[bid]
		if not b.is_complete() or b.storage.get(item, 0) <= 0:
			continue
		var d := Vector2(b.door_cell()).distance_squared_to(w.cell)
		if d < best_d or (d == best_d and b.id < best.id):
			best = b
			best_d = d
	return best


static func _pick_up(world: WorldState, w: Worker, wk: Walkway, emit: Callable) -> void:
	var job := w.job
	var store: Building = world.buildings.get(job.storage_id)
	if store == null or store.storage.get(job.item, 0) < job.amount:
		emit.call(&"JobEnded", {worker_id = w.id, reason = &"no_stock"})
		return
	emit.call(&"ItemsWithdrawn", {worker_id = w.id, building_id = store.id, item = job.item, qty = job.amount})
	var path: Variant = world.nav.steps(w.cell, wk.cell)
	if path == null:
		emit.call(&"JobEnded", {worker_id = w.id, reason = &"no_path"})
		return
	emit.call(&"JobPhaseChanged", {worker_id = w.id, phase = Job.Phase.TO_TARGET,
		work_until = -1, storage_id = job.storage_id, path = path})
