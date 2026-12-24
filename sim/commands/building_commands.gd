class_name BuildingCommands
## PlaceBuilding{def_id, cell}: blueprint; workers clear, supply and build it.
## CancelBuilding{building_id}: drops a blueprint; delivered materials become a pile.
## Demolish{building_id}: removes a finished building (not the camp); stored goods become a pile.
## DebugPlaceBuilding{def_id, cell}: finished building on clear ground (dev scenes, tests).
## MoveBuilding{building_id, cell} (M19): a movable hut (or its blueprint) to a new top-left cell.


static func register(gateway: CommandGateway) -> void:
	gateway.register(&"PlaceBuilding", BuildingCommands.place)
	gateway.register(&"CancelBuilding", BuildingCommands.cancel)
	gateway.register(&"Demolish", BuildingCommands.demolish)
	gateway.register(&"DebugPlaceBuilding", BuildingCommands.debug_place)
	gateway.register(&"SetFarmCrop", BuildingCommands.set_farm_crop)
	gateway.register(&"MoveBuilding", BuildingCommands.move)


## MoveBuilding{building_id, cell} (M19): instant and free. A finished hut needs clear ground
## (like DebugPlaceBuilding); a blueprint follows the blueprint rules (workers clear trees) and
## keeps its delivered materials and work. Its own cells never block it. Workers stay assigned;
## jobs serving it end and re-plan from the new spot.
static func move(world: WorldState, _actor_id: int, cmd: Dictionary) -> Dictionary:
	var b: Building = world.buildings.get(int(cmd.get("building_id", -1)))
	if b == null:
		return {ok = false, reason = &"no_building"}
	if not cmd.get("cell") is Vector2i:
		return {ok = false, reason = &"bad_cell"}
	var cell: Vector2i = cmd.cell
	var err := move_error(world, b, cell)
	if err != &"":
		return {ok = false, reason = err}
	var events: Array = _end_jobs_for(world, b, &"building_moved")
	var old := {}
	for c in b.cells():
		old[c] = true
	var new_cells := _footprint(b.def(), cell).filter(func(c: Vector2i) -> bool: return not old.has(c))
	events.append_array(WalkwayCommands.removed_under(world, new_cells))
	events.append([&"BuildingMoved", {building_id = b.id, town_id = b.town_id, from = b.cell, cell = cell}])
	return {ok = true, events = events}


## Why `b` can't move to `cell` (top-left), &"" when it can. Used by the command and the ghost.
static func move_error(world: WorldState, b: Building, cell: Vector2i) -> StringName:
	if not b.def().movable or b.id == (world.towns[b.town_id] as Town).hub_id:
		return &"not_movable"
	if cell == b.cell:
		return &"same_cell"
	var err := _shape_error(world, b.def(), cell, b.is_complete(), b.id)
	if err == &"blocked" and b.is_complete() and _shape_error(world, b.def(), cell, false, b.id) == &"":
		return &"needs_clear"  # only trees, rocks or bushes in the way
	if err == &"door_blocked" and b.is_complete() and _shape_error(world, b.def(), cell, false, b.id) == &"":
		return &"needs_clear"
	if err != &"":
		return err
	if seals_door(world, b.def(), cell, world.towns[b.town_id], b.id):
		return &"seals_door"
	return &""


## SetFarmCrop{building_id, crop} (M17): what a Farmhouse sows from now on. Growing fields keep theirs.
static func set_farm_crop(world: WorldState, _actor_id: int, cmd: Dictionary) -> Dictionary:
	var b: Building = world.buildings.get(int(cmd.get("building_id", -1)))
	if b == null:
		return {ok = false, reason = &"no_building"}
	if b.def().get_component(FarmComponent) == null:
		return {ok = false, reason = &"not_a_farm"}
	var crop = cmd.get("crop")
	if not (crop is StringName or crop is String):
		return {ok = false, reason = &"unknown_crop"}
	Defs.ensure_loaded()
	if not Defs.crops.has(StringName(crop)):
		return {ok = false, reason = &"unknown_crop"}
	if FarmSystem.crop_of(b) == StringName(crop):
		return {ok = true, events = []}
	return {ok = true, events = [[&"FarmCropSet", {building_id = b.id, crop = StringName(crop)}]]}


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
	var dropped := {}
	var pen := b.def().get_component(AnimalPenComponent) as AnimalPenComponent
	if pen != null and b.produce > 0:  # the nest's eggs/milk aren't lost with the pen
		var product := Defs.animal(pen.animal).product
		dropped[product] = int(dropped.get(product, 0)) + b.produce
	for item: StringName in b.pantry:  # a house's food and wood (M18)
		if int(b.pantry[item]) > 0:
			dropped[item] = int(dropped.get(item, 0)) + int(b.pantry[item])
	for sq in Storage.stacks_of(world, b):  # a storage building's goods (M21)
		if sq.qty > 0:
			dropped[sq.item] = int(dropped.get(sq.item, 0)) + sq.qty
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
	var id := world.peek_id()
	events.append([&"BuildingPlaced", {building_id = id, def_id = def_id, town_id = town_id, cell = cell}])
	if cmd.get("closed", false):  # fixtures: every slot starts closed (M20)
		for i in Building.default_slots(def_id).size():
			events.append([&"SlotChanged", {building_id = id, town_id = town_id, slot = i, open = false}])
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
	if seals_door(world, def, cell, town):
		return &"seals_door"
	return &""


## True when a building at `cell` would cut the camp off from its own door or from any door
## the camp can reach today (e.g. a farmhouse walling a house's doorstep into a pocket, where
## villagers get stuck). Flood fill from the camp's doorstep; buildings and blueprints are
## solid except their door cells; nodes and fields are passable (they only slow).
static func seals_door(world: WorldState, def: BuildingDef, cell: Vector2i, town: Town, ignore_id: int = -1) -> bool:
	var hub: Building = world.buildings.get(town.hub_id)
	if hub == null:
		return false
	var footprint := {}
	for y in def.footprint.y:
		for x in def.footprint.x:
			footprint[cell + Vector2i(x, y)] = true
	var new_door := cell + def.door
	var before := _reach(world, hub.door_front(), {}, Vector2i(-1, -1))
	var after := _reach(world, hub.door_front(), footprint, new_door, ignore_id)
	if not after.has(new_door + Vector2i.DOWN):
		return true
	for b: Building in world.buildings.values():
		if b.id == ignore_id:
			continue
		if before.has(b.door_front()) and not after.has(b.door_front()):
			return true
	return false


## `ignore_id`: a building being moved; its current cells count as open ground.
static func _reach(world: WorldState, start: Vector2i, extra_solid: Dictionary, extra_door: Vector2i, ignore_id: int = -1) -> Dictionary:
	var seen := {start: true}
	var queue: Array[Vector2i] = [start]
	var doors := {}
	for b: Building in world.buildings.values():
		if b.id != ignore_id:
			doors[b.door_cell()] = true
	var i := 0
	while i < queue.size():
		var c := queue[i]
		i += 1
		for d: Vector2i in [Vector2i.RIGHT, Vector2i.LEFT, Vector2i.DOWN, Vector2i.UP]:
			var n := c + d
			if seen.has(n) or not world.map.in_bounds(n) or world.map.is_forest(n):
				continue
			if extra_solid.has(n) and n != extra_door:
				continue
			if world.building_at.has(n) and not doors.has(n) and world.building_at[n] != ignore_id:
				continue
			seen[n] = true
			if not doors.has(n) and n != extra_door:  # doors are dead ends: you go in, not through
				queue.append(n)
	return seen


## Strict variant for finished buildings: nothing may be in the way.
static func placement_error(world: WorldState, def: BuildingDef, cell: Vector2i) -> StringName:
	return _shape_error(world, def, cell, true)


## `ignore_id`: a building being moved; its own cells and door don't count against it.
static func _shape_error(world: WorldState, def: BuildingDef, cell: Vector2i, nodes_block: bool, ignore_id: int = -1) -> StringName:
	var footprint := {}
	var other := func(c: Vector2i) -> bool: return world.building_at.has(c) and world.building_at[c] != ignore_id
	for y in def.footprint.y:
		for x in def.footprint.x:
			var c := cell + Vector2i(x, y)
			if world.map.is_forest(c) or other.call(c) or world.piles.has(c):
				return &"blocked"
			if nodes_block and world.node_at.has(c):
				return &"blocked"
			if world.fields.has(c):
				return &"on_field"
			if world.storage.has(c):
				return &"on_storage"
			footprint[c] = true
	var front := cell + def.door + Vector2i.DOWN
	if world.map.is_forest(front) or other.call(front) or (nodes_block and world.node_at.has(front)):
		return &"door_blocked"
	for b: Building in world.buildings.values():
		if b.id != ignore_id and footprint.has(b.door_front()):
			return &"blocks_door"
	return &""


## JobEnded for every worker whose job serves `b` (as site or workplace).
static func _end_jobs_for(world: WorldState, b: Building, reason: StringName = &"building_gone") -> Array:
	var events: Array = []
	for w: Worker in world.workers.values():
		var job := w.job
		if job != null and (job.site_id == b.id or job.building_id == b.id):
			events.append([&"JobEnded", {worker_id = w.id, reason = reason}])
	return events
