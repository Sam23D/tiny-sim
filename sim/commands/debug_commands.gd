class_name DebugCommands
## Dev/test only (a NetHost would reject these). DebugGrant{items} puts goods in the town's storage
## squares (stacks first, then empty squares); what doesn't fit is skipped. DebugSpawnWorkers{count} adds villagers at the camp door.


static func register(gateway: CommandGateway) -> void:
	gateway.register(&"DebugGrant", DebugCommands.grant)
	gateway.register(&"DebugSpawnWorkers", DebugCommands.spawn_workers)
	gateway.register(&"DebugBuildWalkway", DebugCommands.build_walkway)


static func grant(world: WorldState, _actor_id: int, cmd: Dictionary) -> Dictionary:
	var town: Town = world.towns.get(int(cmd.get("town_id", world.first_town().id)))
	var items := {}
	for item in cmd.get("items", {}):
		var id := StringName(item)
		Defs.ensure_loaded()
		if not Defs.items.has(id):
			return {ok = false, reason = &"unknown_item"}
		if int(cmd.items[item]) > 0:
			items[id] = int(cmd.items[item])
	var plan := Storage.fill_plan(world, town.id, items)
	if plan.puts.is_empty():
		return {ok = false, reason = &"no_room"}
	return {ok = true, events = [[&"DebugItemsGranted", {town_id = town.id, puts = plan.puts}]]}


## DebugBuildWalkway{def_id, cells}: finished walkways at once (no labour, no materials).
static func build_walkway(world: WorldState, _actor_id: int, cmd: Dictionary) -> Dictionary:
	var def_id := StringName(cmd.get("def_id", ""))
	Defs.ensure_loaded()
	if not Defs.walkways.has(def_id):
		return {ok = false, reason = &"unknown_walkway"}
	var cells: Array[Vector2i] = []
	for c: Variant in cmd.get("cells", []):
		if c is Vector2i and WalkwayCommands.plan_error(world, def_id, c) == &"":
			cells.append(c)
	if cells.is_empty():
		return {ok = false, reason = &"no_valid_cells"}
	var events: Array = [[&"WalkwayPlanned", {cells = cells, def_id = def_id, town_id = world.first_town().id}]]
	for c in cells:
		events.append([&"WalkwayBuilt", {cell = c, def_id = def_id, worker_id = -1}])
	return {ok = true, events = events}


static func spawn_workers(world: WorldState, _actor_id: int, cmd: Dictionary) -> Dictionary:
	var town: Town = world.towns.get(int(cmd.get("town_id", world.first_town().id)))
	var events: Array = []
	var capture := func(type: StringName, payload: Dictionary) -> void: events.append([type, payload])
	var count := clampi(int(cmd.get("count", 1)), 1, 100)
	var hub: Building = world.buildings[town.hub_id]
	var cells := Population._open_cells_near(world, hub.door_front(), count)
	var next_id := world.peek_id()
	for cell in cells:
		Population.arrive(world, town, cell, capture)
		events.back()[1].worker_id = next_id
		next_id += 1
	return {ok = true, events = events}
