class_name GatherSystem
## Workers in gather slots walk to a node in their building's radius, work it, then deliver.

## Nearest candidates tried for a reachable stand cell before giving up this tick.
const MAX_TRIES := 6
const SIDES: Array[Vector2i] = [Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP]


static func tick(world: WorldState, emit: Callable) -> void:
	for w: Worker in world.workers.values():
		var job := w.job
		if job == null or job.kind != Job.Kind.GATHER:
			continue
		if job.phase == Job.Phase.TO_TARGET and w.path.is_empty():
			_start_work(world, w, emit)
		elif job.phase == Job.Phase.WORKING and world.tick >= job.work_until:
			_harvest(world, w, emit)


## Gives an assigned idle worker a gather job. False when the building has nothing reachable.
static func try_take(world: WorldState, w: Worker, emit: Callable) -> bool:
	var b: Building = world.buildings[w.assignment]
	var gather := b.def().get_component(GatherComponent) as GatherComponent
	if gather == null:
		return false
	var candidates := _free_targets(world, b, gather)
	candidates.sort_custom(func(a: ResourceNode, c: ResourceNode) -> bool:
		var da := Vector2(a.cell).distance_squared_to(w.cell)
		var dc := Vector2(c.cell).distance_squared_to(w.cell)
		return da < dc or (da == dc and a.id < c.id))
	for i in mini(candidates.size(), MAX_TRIES):
		var node: ResourceNode = candidates[i]
		var path: Variant = path_to_side(world, w.cell, node.cell)
		if path == null:
			continue
		emit.call(&"JobTaken", {worker_id = w.id, kind = Job.Kind.GATHER, phase = Job.Phase.TO_TARGET,
			node_id = node.id, building_id = b.id, storage_id = -1, work_until = -1, path = path})
		return true
	return false


## Read-only: does this building have anything harvestable in range (reserved or not)?
## Every WATCH_EVERY ticks: a staffed gatherer whose last target in reach is gone reports
## WorkplaceIdle once; WorkplaceBusy when targets are back (trees regrow, rocks don't).
const WATCH_EVERY := 10


static func watch(world: WorldState, emit: Callable) -> void:
	if world.tick % WATCH_EVERY != 0:
		return
	for b: Building in world.buildings.values():
		if not b.is_complete() or b.def().get_component(GatherComponent) == null:
			continue
		var has := has_targets(world, b)
		if not has and not b.idle_reported and not b.workers.is_empty():
			emit.call(&"WorkplaceIdle", {building_id = b.id})
		elif has and b.idle_reported:
			emit.call(&"WorkplaceBusy", {building_id = b.id})


static func has_targets(world: WorldState, b: Building) -> bool:
	var gather := b.def().get_component(GatherComponent) as GatherComponent
	if gather == null:
		return true
	var center := b.center()
	for n: ResourceNode in world.nodes.values():
		if _in_range(n, gather, center):
			return true
	return false


static func _free_targets(world: WorldState, b: Building, gather: GatherComponent) -> Array[ResourceNode]:
	var out: Array[ResourceNode] = []
	var center := b.center()
	for n: ResourceNode in world.nodes.values():
		if n.reserved_by < 0 and _in_range(n, gather, center):
			out.append(n)
	return out


static func _in_range(n: ResourceNode, gather: GatherComponent, center: Vector2) -> bool:
	return n.def().tag == gather.node_tag and n.is_harvestable() \
		and center.distance_to(n.cell) <= gather.radius + 0.5


## Steps to a walkable cell beside `target` (null when none is reachable).
static func path_to_side(world: WorldState, from: Vector2i, target: Vector2i) -> Variant:
	for side in SIDES:
		var stand := target + side
		if stand != from and not world.is_walkable(stand):
			continue
		var path: Variant = world.nav.steps(from, stand)
		if path != null:
			return path
	return null


static func _start_work(world: WorldState, w: Worker, emit: Callable) -> void:
	var node: ResourceNode = world.nodes.get(w.job.node_id)
	if node == null or not node.is_harvestable():
		emit.call(&"JobEnded", {worker_id = w.id, reason = &"target_gone"})
		return
	var workplace := world.buildings[w.job.building_id].def().get_component(WorkplaceComponent) as WorkplaceComponent
	var ticks := w.work_ticks(node.def().work_ticks, workplace.work_speed)
	emit.call(&"JobPhaseChanged", {worker_id = w.id, phase = Job.Phase.WORKING,
		work_until = world.tick + ticks, storage_id = -1, path = []})


static func _harvest(world: WorldState, w: Worker, emit: Callable) -> void:
	var node: ResourceNode = world.nodes[w.job.node_id]
	var def := node.def()
	emit.call(&"NodeHarvested", {node_id = node.id, worker_id = w.id, item = def.yield_item,
		qty = mini(def.yield_qty, Worker.CARRY_MAX - w.carry_qty), stage = node.stage_def().harvest_to})
	HaulSystem.continue_to_storage(world, w, emit)
