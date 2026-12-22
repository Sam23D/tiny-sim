class_name BuildingCommands
## PlaceBuilding{def_id, cell}: blueprint; workers clear, supply and build it.
## CancelBuilding{building_id}: drops a blueprint; delivered materials become a pile.
## Demolish{building_id}: removes a finished building (not the camp); stored goods become a pile.
## DebugPlaceBuilding{def_id, cell}: finished building on clear ground (dev scenes, tests).


static func register(gateway: CommandGateway) -> void:
	gateway.register(&"PlaceBuilding", BuildingCommands.place)
	gateway.register(&"CancelBuilding", BuildingCommands.cancel)
	gateway.register(&"Demolish", BuildingCommands.demolish)
	gateway.register(&"DebugPlaceBuilding", BuildingCommands.debug_place)


static func place(world: WorldState, _actor_id: int, cmd: Dictionary) -> Dictionary:
	var def_id := StringName(cmd.get("def_id", ""))
	Defs.ensure_loaded()
	if not Defs.buildings.has(def_id):
		return {ok = false, reason = &"unknown_building"}
	var town: Town = world.towns.get(int(cmd.get("town_id", world.first_town().id)))
	if not cmd.get("cell") is Vector2i:
		return {ok = false, reason = &"bad_cell"}
	var cell: Vector2i = cmd.cell
	var err := blueprint_error(world, Defs.building(def_id), cell, town)
	if err != &"":
		return {ok = false, reason = err}
	var events := WalkwayCommands.removed_under(world, _footprint(Defs.building(def_id), cell))
	events.append([&"BlueprintPlaced", {building_id = world.peek_id(), def_id = def_id, town_id = town.id, cell = cell}])
	return {ok = true, events = events}


static func cancel(world: WorldState, _actor_id: int, cmd: Dictionary) -> Dictionary:
	var b: Building = world.buildings.get(int(cmd.get("building_id", -1)))
	if b == null:
		return {ok = false, reason = &"no_building"}
	if b.is_complete():
		return {ok = false, reason = &"not_blueprint"}
	var events: Array = _end_jobs_for(world, b)
	if not b.delivered.is_empty():
		events.append([&"PileDropped", {cell = b.door_cell(), items = b.delivered.duplicate()}])
	events.append([&"BlueprintCancelled", {building_id = b.id, town_id = b.town_id}])
	return {ok = true, events = events}


static func demolish(world: WorldState, _actor_id: int, cmd: Dictionary) -> Dictionary:
	var b: Building = world.buildings.get(int(cmd.get("building_id", -1)))
	if b == null:
		return {ok = false, reason = &"no_building"}
	if not b.is_complete():
		return {ok = false, reason = &"is_blueprint"}
	if b.id == world.towns[b.town_id].hub_id:
		return {ok = false, reason = &"cant_demolish_camp"}
	var events: Array = []
	for wid in b.workers:
		events.append([&"WorkerUnassigned", {worker_id = wid, building_id = b.id}])
	events.append_array(_end_jobs_for(world, b))
	var dropped := b.storage.duplicate()
	var pen := b.def().get_component(AnimalPenComponent) as AnimalPenComponent
	if pen != null and b.produce > 0:  # the nest's eggs/milk aren't lost with the pen
		var product := Defs.animal(pen.animal).product
		dropped[product] = int(dropped.get(product, 0)) + b.produce
	if not dropped.is_empty():
		events.append([&"PileDropped", {cell = b.door_cell(), items = dropped}])
	events.append([&"BuildingDemolished", {building_id = b.id}])
	return {ok = true, events = events}


static func debug_place(world: WorldState, _actor_id: int, cmd: Dictionary) -> Dictionary:
	var def_id := StringName(cmd.get("def_id", ""))
	Defs.ensure_loaded()
	if not Defs.buildings.has(def_id):
		return {ok = false, reason = &"unknown_building"}
	if not cmd.get("cell") is Vector2i:
		return {ok = false, reason = &"bad_cell"}
	var cell: Vector2i = cmd.cell
	var err := placement_error(world, Defs.building(def_id), cell)
	if err != &"":
		return {ok = false, reason = err}
	var town_id: int = cmd.get("town_id", world.first_town().id)
	var events := WalkwayCommands.removed_under(world, _footprint(Defs.building(def_id), cell))
	events.append([&"BuildingPlaced", {building_id = world.peek_id(), def_id = def_id, town_id = town_id, cell = cell}])
	return {ok = true, events = events}


static func _footprint(def: BuildingDef, cell: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for y in def.footprint.y:
		for x in def.footprint.x:
			out.append(cell + Vector2i(x, y))
	return out


## Rejection reason for a blueprint at `cell` (top-left), &"" when it can go there.
## Trees, rocks and bushes on the footprint or door front are allowed: workers clear them.
static func blueprint_error(world: WorldState, def: BuildingDef, cell: Vector2i, town: Town) -> StringName:
	if not def.buildable:
		return &"not_buildable"
	var err := _shape_error(world, def, cell, false)
	if err != &"":
		return err
	if not town.can_afford(def.cost):
		return &"cant_afford"
	return &""


## Strict variant for finished buildings: nothing may be in the way.
static func placement_error(world: WorldState, def: BuildingDef, cell: Vector2i) -> StringName:
	return _shape_error(world, def, cell, true)


static func _shape_error(world: WorldState, def: BuildingDef, cell: Vector2i, nodes_block: bool) -> StringName:
	var footprint := {}
	for y in def.footprint.y:
		for x in def.footprint.x:
			var c := cell + Vector2i(x, y)
			if world.map.is_forest(c) or world.building_at.has(c) or world.piles.has(c):
				return &"blocked"
			if nodes_block and world.node_at.has(c):
				return &"blocked"
			if world.fields.has(c):
				return &"on_field"
			footprint[c] = true
	var front := cell + def.door + Vector2i.DOWN
	if world.map.is_forest(front) or world.building_at.has(front) or (nodes_block and world.node_at.has(front)):
		return &"door_blocked"
	for b: Building in world.buildings.values():
		if footprint.has(b.door_front()):
			return &"blocks_door"
	return &""


## JobEnded for every worker whose job serves `b` (as site, storage or workplace).
static func _end_jobs_for(world: WorldState, b: Building) -> Array:
	var events: Array = []
	for w: Worker in world.workers.values():
		var job := w.job
		if job != null and (job.site_id == b.id or job.building_id == b.id or job.storage_id == b.id):
			events.append([&"JobEnded", {worker_id = w.id, reason = &"building_gone"}])
	return events
