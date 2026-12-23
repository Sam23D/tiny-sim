class_name WalkwayCommands
## PlanWalkway{def_id, cells}: marks cells for a dirt path or stone road; idle villagers lay them.
## Grass only (no node, field, building, pile or forest). A planned or built dirt path may be
## upgraded to stone; the same type or a downgrade is skipped.
## RemoveWalkway{cells}: erases planned and built walkways (stone isn't refunded).


static func register(gateway: CommandGateway) -> void:
	gateway.register(&"PlanWalkway", WalkwayCommands.plan)
	gateway.register(&"RemoveWalkway", WalkwayCommands.remove)


static func plan(world: WorldState, _actor_id: int, cmd: Dictionary) -> Dictionary:
	var def_id := StringName(cmd.get("def_id", ""))
	Defs.ensure_loaded()
	if not Defs.walkways.has(def_id):
		return {ok = false, reason = &"unknown_walkway"}
	var town: Town = world.towns.get(int(cmd.get("town_id", world.first_town().id)))
	var cells: Array[Vector2i] = []
	var events: Array = []
	for c: Variant in cmd.get("cells", []):
		if not c is Vector2i or cells.has(c):
			continue
		if plan_error(world, def_id, c) != &"":
			continue
		cells.append(c)
		events.append_array(_end_paving(world, c))
	if cells.is_empty():
		return {ok = false, reason = &"no_valid_cells"}
	events.append([&"WalkwayPlanned", {cells = cells, def_id = def_id, town_id = town.id}])
	return {ok = true, events = events}


static func remove(world: WorldState, _actor_id: int, cmd: Dictionary) -> Dictionary:
	var cells: Array[Vector2i] = []
	for c: Variant in cmd.get("cells", []):
		if c is Vector2i and world.walkways.has(c) and not cells.has(c):
			cells.append(c)
	if cells.is_empty():
		return {ok = false, reason = &"no_walkway"}
	var events: Array = []
	for c in cells:
		events.append_array(_end_paving(world, c))
	events.append([&"WalkwayRemoved", {cells = cells}])
	return {ok = true, events = events}


## Why `def_id` can't be planned at `c` (&"" when it can).
static func plan_error(world: WorldState, def_id: StringName, c: Vector2i) -> StringName:
	if not world.map.in_bounds(c) or world.map.is_forest(c):
		return &"blocked"
	if world.building_at.has(c) or world.node_at.has(c) or world.piles.has(c):
		return &"blocked"
	if world.fields.has(c):
		return &"on_field"
	if world.storage.has(c):
		return &"on_storage"
	var existing: Walkway = world.walkways.get(c)
	if existing != null and Defs.walkway(def_id).move_cost >= existing.def().move_cost:
		return &"already_paved"
	return &""


## Walkways under a building footprint: removed when the blueprint goes down (spec P10).
static func removed_under(world: WorldState, cells: Array) -> Array:
	var under: Array[Vector2i] = []
	for c: Vector2i in cells:
		if world.walkways.has(c):
			under.append(c)
	if under.is_empty():
		return []
	var events: Array = []
	for c in under:
		events.append_array(_end_paving(world, c))
	events.append([&"WalkwayRemoved", {cells = under}])
	return events


static func _end_paving(world: WorldState, c: Vector2i) -> Array:
	var wk: Walkway = world.walkways.get(c)
	if wk == null or wk.reserved_by < 0:
		return []
	return [[&"JobEnded", {worker_id = wk.reserved_by, reason = &"target_gone"}]]
