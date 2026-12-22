class_name WorkerCommands
## AssignWorker{building_id}: nearest unassigned worker fills a free slot.
## UnassignWorker{building_id}: the most recently assigned worker goes back to idle.


static func register(gateway: CommandGateway) -> void:
	gateway.register(&"AssignWorker", WorkerCommands.assign)
	gateway.register(&"UnassignWorker", WorkerCommands.unassign)
	gateway.register(&"SetAutoFill", WorkerCommands.set_auto_fill)
	gateway.register(&"ReorderJobs", WorkerCommands.reorder_jobs)


## SetAutoFill{on}: see AutoFillSystem for when slots get filled.
static func set_auto_fill(world: WorldState, _actor_id: int, cmd: Dictionary) -> Dictionary:
	var town: Town = world.towns.get(int(cmd.get("town_id", world.first_town().id)))
	var on := bool(cmd.get("on", false))
	if on == town.auto_fill:
		return {ok = true, events = []}
	return {ok = true, events = [[&"AutoFillChanged", {town_id = town.id, on = on}]]}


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
	if b.workers.size() >= (check.workplace as WorkplaceComponent).slots:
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
	var events: Array = [[&"WorkerAssigned", {worker_id = best.id, building_id = b.id}]]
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
