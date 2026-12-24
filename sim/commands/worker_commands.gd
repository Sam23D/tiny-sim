class_name WorkerCommands
## SetSlotOpen{building_id, slot, open} (M20): opens or closes one worker slot; closing a
## filled slot sends the worker shown in it back to idle. Open slots fill from idle villagers
## on their own (AutoFillSystem).
## AssignWorker{building_id} / UnassignWorker{building_id}: dev tools and tests only (no UI
## since M20), the old manual [+]/[-]: the nearest unassigned worker takes a free slot, opening
## the first closed one if every open slot is taken / the newest worker goes idle and their slot
## closes, so nobody refills it. With every slot closed (DebugPlaceBuilding closed = true) they
## staff a building exactly as before M20.


static func register(gateway: CommandGateway) -> void:
	gateway.register(&"AssignWorker", WorkerCommands.assign)
	gateway.register(&"UnassignWorker", WorkerCommands.unassign)
	gateway.register(&"SetSlotOpen", WorkerCommands.set_slot_open)
	gateway.register(&"ReorderJobs", WorkerCommands.reorder_jobs)


## Works on blueprints too, so slots can be closed before the building is finished.
static func set_slot_open(world: WorldState, _actor_id: int, cmd: Dictionary) -> Dictionary:
	var b: Building = world.buildings.get(int(cmd.get("building_id", -1)))
	if b == null:
		return {ok = false, reason = &"no_building"}
	if b.slot_open.is_empty():
		return {ok = false, reason = &"not_workplace"}
	var slot := int(cmd.get("slot", -1))
	if slot < 0 or slot >= b.slot_open.size():
		return {ok = false, reason = &"bad_slot"}
	var open := bool(cmd.get("open", true))
	if b.slot_open[slot] == open:
		return {ok = false, reason = &"same_state"}
	var events: Array = []
	var shown: Dictionary = b.slot_view()[slot]
	if not open and shown.state == &"filled":
		var w: Worker = world.workers[shown.worker_id]
		events.append([&"WorkerUnassigned", {worker_id = w.id, building_id = b.id}])
		if w.job != null and w.job.building_id == b.id:
			events.append([&"JobEnded", {worker_id = w.id, reason = &"slot_closed"}])
	events.append([&"SlotChanged", {building_id = b.id, town_id = b.town_id, slot = slot, open = open}])
	return {ok = true, events = events}


## ReorderJobs{ids}: new fill priority; must list exactly the town's workplaces.
static func reorder_jobs(world: WorldState, _actor_id: int, cmd: Dictionary) -> Dictionary:
	var town: Town = world.towns.get(int(cmd.get("town_id", world.first_town().id)))
	var ids: Array[int] = []
	ids.assign(cmd.get("ids", []))
	var a := ids.duplicate()
	var b := town.job_order.duplicate()
	a.sort()
	b.sort()
	if a != b:
		return {ok = false, reason = &"order_mismatch"}
	return {ok = true, events = [[&"JobsReordered", {town_id = town.id, ids = ids}]]}


static func assign(world: WorldState, _actor_id: int, cmd: Dictionary) -> Dictionary:
	var check := _workplace(world, cmd)
	if check.has("reason"):
		return check
	var b: Building = check.building
	var opens := -1
	if b.workers.size() >= b.open_slots():
		opens = b.slot_open.find(false)
		if opens < 0:
			return {ok = false, reason = &"no_free_slot"}
	var door := Vector2(b.door_cell())
	var best: Worker = null
	for w: Worker in world.workers.values():
		if w.town_id != b.town_id or w.assignment >= 0:
			continue
		if best == null or door.distance_squared_to(w.cell) < door.distance_squared_to(best.cell):
			best = w
	if best == null:
		return {ok = false, reason = &"no_idle_worker"}
	var events: Array = []
	if opens >= 0:
		events.append([&"SlotChanged", {building_id = b.id, town_id = b.town_id, slot = opens, open = true}])
	events.append([&"WorkerAssigned", {worker_id = best.id, building_id = b.id}])
	if best.job != null and best.job.kind == Job.Kind.WANDER:
		events.append([&"JobEnded", {worker_id = best.id, reason = &"assigned"}])
	return {ok = true, events = events}


static func unassign(world: WorldState, _actor_id: int, cmd: Dictionary) -> Dictionary:
	var check := _workplace(world, cmd)
	if check.has("reason"):
		return check
	var b: Building = check.building
	if b.workers.is_empty():
		return {ok = false, reason = &"slot_empty"}
	var w: Worker = world.workers[b.workers.back()]
	var events: Array = [[&"WorkerUnassigned", {worker_id = w.id, building_id = b.id}]]
	if w.job != null and w.job.building_id == b.id:
		events.append([&"JobEnded", {worker_id = w.id, reason = &"unassigned"}])
	var view := b.slot_view()
	for i in view.size():
		if view[i].worker_id == w.id:
			events.append([&"SlotChanged", {building_id = b.id, town_id = b.town_id, slot = i, open = false}])
	return {ok = true, events = events}


static func _workplace(world: WorldState, cmd: Dictionary) -> Dictionary:
	var b: Building = world.buildings.get(int(cmd.get("building_id", -1)))
	if b == null:
		return {ok = false, reason = &"no_building"}
	var workplace := b.def().get_component(WorkplaceComponent) as WorkplaceComponent
	if workplace == null:
		return {ok = false, reason = &"not_workplace"}
	if b.state != Building.State.COMPLETE:
		return {ok = false, reason = &"not_built"}
	return {building = b, workplace = workplace}
