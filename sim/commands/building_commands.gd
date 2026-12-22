class_name BuildingCommands
## DebugPlaceBuilding{def_id, cell}: drops a finished building (dev scenes and tests until
## M2 adds PlaceBuilding with blueprints and construction).


static func register(gateway: CommandGateway) -> void:
	gateway.register(&"DebugPlaceBuilding", BuildingCommands.debug_place)


static func debug_place(world: WorldState, _actor_id: int, cmd: Dictionary) -> Dictionary:
	var def_id := StringName(cmd.get("def_id", ""))
	Defs.ensure_loaded()
	if not Defs.buildings.has(def_id):
		return {ok = false, reason = &"unknown_building"}
	var cell: Vector2i = cmd.get("cell", Vector2i(-1, -1))
	var err := placement_error(world, Defs.building(def_id), cell)
	if err != &"":
		return {ok = false, reason = err}
	var town_id: int = cmd.get("town_id", world.first_town().id)
	return {ok = true, events = [[&"BuildingPlaced", {building_id = world.peek_id(), def_id = def_id,
		town_id = town_id, cell = cell, state = Building.State.COMPLETE}]]}


## &"" when `def` fits at `cell` (top-left); otherwise the rejection reason.
static func placement_error(world: WorldState, def: BuildingDef, cell: Vector2i) -> StringName:
	var footprint := {}
	for y in def.footprint.y:
		for x in def.footprint.x:
			var c := cell + Vector2i(x, y)
			if world.map.is_forest(c) or world.node_at.has(c) or world.building_at.has(c):
				return &"blocked"
			footprint[c] = true
	var front := cell + def.door + Vector2i.DOWN
	if world.map.is_forest(front) or world.node_at.has(front) or world.building_at.has(front):
		return &"door_blocked"
	for b: Building in world.buildings.values():
		if footprint.has(b.door_cell() + Vector2i.DOWN):
			return &"blocks_door"
	return &""
