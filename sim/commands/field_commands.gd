class_name FieldCommands
## PaintField{cells}: marks grass cells within a farmhouse radius as fields of the nearest farm.
## EraseField{cells}: removes fields.


static func register(gateway: CommandGateway) -> void:
	gateway.register(&"PaintField", FieldCommands.paint)
	gateway.register(&"EraseField", FieldCommands.erase)


static func paint(world: WorldState, _actor_id: int, cmd: Dictionary) -> Dictionary:
	var town: Town = world.towns.get(int(cmd.get("town_id", world.first_town().id)))
	var farms: Array[Building] = []
	for bid in town.building_ids:
		var b: Building = world.buildings[bid]
		if b.def().get_component(FarmComponent) != null:
			farms.append(b)
	if farms.is_empty():
		return {ok = false, reason = &"no_farm"}
	var by_farm := {}  # farm id -> Array[Vector2i]
	for c: Vector2i in cmd.get("cells", []):
		if not can_paint(world, c):
			continue
		var farm := nearest_farm(farms, c)
		if farm == null:
			continue
		if not by_farm.has(farm.id):
			by_farm[farm.id] = [] as Array[Vector2i]
		by_farm[farm.id].append(c)
	if by_farm.is_empty():
		return {ok = false, reason = &"no_valid_cells"}
	var events: Array = []
	for farm_id: int in by_farm:
		var crop := (world.buildings[farm_id].def().get_component(FarmComponent) as FarmComponent).crop
		events.append([&"FieldPainted", {cells = by_farm[farm_id], farm_id = farm_id, crop = crop}])
	return {ok = true, events = events}


static func erase(world: WorldState, _actor_id: int, cmd: Dictionary) -> Dictionary:
	var cells: Array[Vector2i] = []
	for c: Vector2i in cmd.get("cells", []):
		if world.fields.has(c):
			cells.append(c)
	if cells.is_empty():
		return {ok = false, reason = &"no_fields"}
	return {ok = true, events = [[&"FieldErased", {cells = cells}]]}


## Grass, nothing on it, and not already a field of a farm that still exists.
static func can_paint(world: WorldState, c: Vector2i) -> bool:
	if not world.map.in_bounds(c) or world.map.is_forest(c):
		return false
	if world.node_at.has(c) or world.building_at.has(c) or world.walkways.has(c) or world.storage.has(c):
		return false
	for b: Building in world.buildings.values():
		if b.door_front() == c:
			return false
	var f: FieldTile = world.fields.get(c)
	return f == null or not world.buildings.has(f.farm_id)


## Nearest farm whose radius covers `c`, or null.
static func nearest_farm(farms: Array[Building], c: Vector2i) -> Building:
	var best: Building = null
	var best_d := INF
	for farm in farms:
		var radius := (farm.def().get_component(FarmComponent) as FarmComponent).radius
		var d := farm.center().distance_to(c)
		if d <= radius + 0.5 and d < best_d:
			best = farm
			best_d = d
	return best
