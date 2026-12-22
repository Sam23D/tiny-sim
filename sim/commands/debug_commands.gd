class_name DebugCommands
## Dev/test only (a NetHost would reject these). DebugGrant{items} puts goods in the camp, up to
## its capacity. DebugSpawnWorkers{count} adds villagers at the camp door.


static func register(gateway: CommandGateway) -> void:
	gateway.register(&"DebugGrant", DebugCommands.grant)
	gateway.register(&"DebugSpawnWorkers", DebugCommands.spawn_workers)


static func grant(world: WorldState, _actor_id: int, cmd: Dictionary) -> Dictionary:
	var town: Town = world.towns.get(int(cmd.get("town_id", world.first_town().id)))
	var hub: Building = world.buildings[town.hub_id]
	var room := hub.free_capacity()
	var items := {}
	for item in cmd.get("items", {}):
		var id := StringName(item)
		Defs.ensure_loaded()
		if not Defs.items.has(id):
			return {ok = false, reason = &"unknown_item"}
		var qty := mini(int(cmd.items[item]), room)
		if qty > 0:
			items[id] = qty
			room -= qty
	if items.is_empty():
		return {ok = false, reason = &"no_room"}
	return {ok = true, events = [[&"DebugItemsGranted", {building_id = hub.id, items = items}]]}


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
