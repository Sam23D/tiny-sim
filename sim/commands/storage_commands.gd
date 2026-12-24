class_name StorageCommands
## Storage yards (M16). PaintStorage{cells}: marks grass cells as storage squares of the town
## (free; same rules as fields minus the farm radius, see Storage.can_paint). EraseStorage{cells}:
## removes squares; goods on them become a pile on that cell for haulers to move. Sent by the Y
## tool's Ctrl+drag and the demolish tool's click (M21). Never touches a storage building's stacks.


static func register(gateway: CommandGateway) -> void:
	gateway.register(&"PaintStorage", StorageCommands.paint)
	gateway.register(&"EraseStorage", StorageCommands.erase)


static func paint(world: WorldState, _actor_id: int, cmd: Dictionary) -> Dictionary:
	var town: Town = world.towns.get(int(cmd.get("town_id", world.first_town().id)))
	if town == null:
		return {ok = false, reason = &"no_town"}
	var cells: Array[Vector2i] = []
	var seen := {}
	for c: Variant in cmd.get("cells", []):
		if c is Vector2i and not seen.has(c) and Storage.can_paint(world, c):
			seen[c] = true
			cells.append(c)
	if cells.is_empty():
		return {ok = false, reason = &"no_valid_cells"}
	return {ok = true, events = [[&"StoragePainted", {town_id = town.id, cells = cells}]]}


static func erase(world: WorldState, _actor_id: int, cmd: Dictionary) -> Dictionary:
	var cells: Array[Vector2i] = []
	var events: Array = []
	for c: Variant in cmd.get("cells", []):
		if not (c is Vector2i) or not world.storage.has(c) or cells.has(c):
			continue
		if (world.storage[c] as StorageSquare).building_id >= 0:  # a storage building's stack (M21)
			continue
		cells.append(c)
		var sq: StorageSquare = world.storage[c]
		if sq.qty > 0:
			events.append([&"PileDropped", {cell = c, items = {sq.item: sq.qty}}])
	if cells.is_empty():
		return {ok = false, reason = &"no_storage"}
	events.append([&"StorageErased", {cells = cells}])
	return {ok = true, events = events}
