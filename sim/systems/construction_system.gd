class_name ConstructionSystem
## Blueprints get built by idle unassigned workers: clear nodes on the footprint and door
## front, bring the cost from storage, then put in labour in chunks.

const BUILD_CHUNK := 10


static func tick(world: WorldState, emit: Callable) -> void:
	for w: Worker in world.workers.values():
		var job := w.job
		if job == null or not job.is_construction():
			continue
		match job.kind:
			Job.Kind.CLEAR:
				_run_clear(world, w, emit)
			Job.Kind.SUPPLY:
				_run_supply(world, w, emit)
			Job.Kind.BUILD:
				_run_build(world, w, emit)


## Gives an idle unassigned worker construction work, oldest blueprint first.
static func try_take(world: WorldState, w: Worker, emit: Callable) -> bool:
	for bid in world.towns[w.town_id].building_ids:
		var site: Building = world.buildings[bid]
		if site.is_complete():
			continue
		if _take_clear(world, w, site, emit):
			return true
		if not clear_nodes(world, site).is_empty():
			continue
		if _take_supply(world, w, site, emit):
			return true
		if site.fully_supplied() and _take_build(world, w, site, emit):
			return true
	return false


## Nodes that must go before materials arrive: on the footprint or in front of the door.
static func clear_nodes(world: WorldState, site: Building) -> Array[ResourceNode]:
	var out: Array[ResourceNode] = []
	var cells := site.cells()
	cells.append(site.door_front())
	for c in cells:
		if world.node_at.has(c):
			out.append(world.nodes[world.node_at[c]])
	return out


## Human-readable stage for UI.
static func stage_of(world: WorldState, site: Building) -> String:
	if site.is_complete():
		return "Complete"
	var nodes := clear_nodes(world, site)
	if not nodes.is_empty():
		return "Clearing (%d left)" % nodes.size()
	if not site.fully_supplied():
		var parts := PackedStringArray()
		for item: StringName in site.def().cost:
			parts.append("%s %d/%d" % [Defs.item(item).display_name, site.delivered.get(item, 0), site.def().cost[item]])
		return "Delivering " + ", ".join(parts)
	return "Building %d%%" % int(100.0 * site.work_done / maxi(site.def().build_work, 1))


static func _take_clear(world: WorldState, w: Worker, site: Building, emit: Callable) -> bool:
	var candidates := clear_nodes(world, site).filter(func(n: ResourceNode) -> bool: return n.reserved_by < 0)
	candidates.sort_custom(func(a: ResourceNode, c: ResourceNode) -> bool:
		var da := Vector2(a.cell).distance_squared_to(w.cell)
		var dc := Vector2(c.cell).distance_squared_to(w.cell)
		return da < dc or (da == dc and a.id < c.id))
	for node: ResourceNode in candidates:
		var path: Variant = GatherSystem.path_to_side(world, w.cell, node.cell)
		if path == null:
			continue
		emit.call(&"JobTaken", {worker_id = w.id, kind = Job.Kind.CLEAR, phase = Job.Phase.TO_TARGET,
			node_id = node.id, site_id = site.id, path = path})
		return true
	return false


static func _take_supply(world: WorldState, w: Worker, site: Building, emit: Callable) -> bool:
	var needed := site.supply_needed()
	for item: StringName in needed:
		var stores: Array[Building] = []
		for bid in world.towns[w.town_id].building_ids:
			var b: Building = world.buildings[bid]
			if b.is_complete() and b.storage.get(item, 0) > 0:
				stores.append(b)
		stores.sort_custom(func(a: Building, c: Building) -> bool:
			var da := Vector2(a.door_cell()).distance_squared_to(w.cell)
			var dc := Vector2(c.door_cell()).distance_squared_to(w.cell)
			return da < dc or (da == dc and a.id < c.id))
		for store in stores:
			var path: Variant = world.nav.steps(w.cell, store.door_cell())
			if path == null or world.nav.steps(store.door_cell(), site.door_cell()) == null:
				continue
			var amount := mini(mini(needed[item], Worker.CARRY_MAX), store.storage[item])
			emit.call(&"JobTaken", {worker_id = w.id, kind = Job.Kind.SUPPLY, phase = Job.Phase.TO_PICKUP,
				storage_id = store.id, site_id = site.id, item = item, amount = amount, path = path})
			return true
	return false


static func _take_build(world: WorldState, w: Worker, site: Building, emit: Callable) -> bool:
	var remaining := site.def().build_work - site.work_done - site.labor_reserved
	if remaining <= 0:
		return false
	var path: Variant = world.nav.steps(w.cell, site.door_cell())
	if path == null:
		return false
	emit.call(&"JobTaken", {worker_id = w.id, kind = Job.Kind.BUILD, phase = Job.Phase.TO_TARGET,
		site_id = site.id, amount = mini(BUILD_CHUNK, remaining), path = path})
	return true


static func _run_clear(world: WorldState, w: Worker, emit: Callable) -> void:
	var job := w.job
	var node: ResourceNode = world.nodes.get(job.node_id)
	if job.phase == Job.Phase.TO_TARGET and w.path.is_empty():
		if node == null:
			emit.call(&"JobEnded", {worker_id = w.id, reason = &"target_gone"})
			return
		emit.call(&"JobPhaseChanged", {worker_id = w.id, phase = Job.Phase.WORKING,
			work_until = world.tick + node.def().work_ticks, storage_id = -1, path = []})
	elif job.phase == Job.Phase.WORKING and world.tick >= job.work_until:
		var def := node.def()
		var qty := mini(def.yield_qty, Worker.CARRY_MAX - w.carry_qty) if node.is_harvestable() else 0
		emit.call(&"NodeHarvested", {node_id = node.id, worker_id = w.id, item = def.yield_item, qty = qty, stage = -1})
		if w.carry_qty > 0:
			HaulSystem.continue_to_storage(world, w, emit)
		else:
			emit.call(&"JobEnded", {worker_id = w.id, reason = &"cleared"})


static func _run_supply(world: WorldState, w: Worker, emit: Callable) -> void:
	var job := w.job
	if not w.path.is_empty() or job.phase == Job.Phase.TO_STORAGE:
		return
	var site: Building = world.buildings.get(job.site_id)
	if site == null or site.is_complete():
		emit.call(&"JobEnded", {worker_id = w.id, reason = &"site_gone"})
		return
	if job.phase == Job.Phase.TO_PICKUP:
		var store: Building = world.buildings.get(job.storage_id)
		var qty := 0 if store == null else mini(job.amount, store.storage.get(job.item, 0))
		if qty == 0:
			emit.call(&"JobEnded", {worker_id = w.id, reason = &"no_stock"})
			return
		emit.call(&"ItemsWithdrawn", {worker_id = w.id, building_id = store.id, item = job.item, qty = qty})
		var path: Variant = world.nav.steps(w.cell, site.door_cell())
		if path == null:
			emit.call(&"JobEnded", {worker_id = w.id, reason = &"no_path"})
			return
		emit.call(&"JobPhaseChanged", {worker_id = w.id, phase = Job.Phase.TO_TARGET,
			work_until = -1, storage_id = job.storage_id, path = path})
	elif job.phase == Job.Phase.TO_TARGET:
		emit.call(&"MaterialsDelivered", {worker_id = w.id, building_id = site.id, item = job.item, qty = w.carry_qty})
		emit.call(&"JobEnded", {worker_id = w.id, reason = &"delivered"})


static func _run_build(world: WorldState, w: Worker, emit: Callable) -> void:
	var job := w.job
	var site: Building = world.buildings.get(job.site_id)
	if site == null or site.is_complete():
		emit.call(&"JobEnded", {worker_id = w.id, reason = &"site_gone"})
		return
	if job.phase == Job.Phase.TO_TARGET and w.path.is_empty():
		emit.call(&"JobPhaseChanged", {worker_id = w.id, phase = Job.Phase.WORKING,
			work_until = world.tick + job.amount, storage_id = -1, path = []})
	elif job.phase == Job.Phase.WORKING and world.tick >= job.work_until:
		emit.call(&"BuildProgress", {worker_id = w.id, building_id = site.id, amount = job.amount})
		if site.work_done >= site.def().build_work:
			emit.call(&"BuildingCompleted", {building_id = site.id})
		emit.call(&"JobEnded", {worker_id = w.id, reason = &"built"})
