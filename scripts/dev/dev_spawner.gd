class_name DevSpawner
extends Node
## Dev only: after a new game, places finished buildings at the best spots in the clearing
## and assigns workers, using the same commands the player will. Add it to a dev scene.

## Building def id -> workers to assign.
@export var buildings: Dictionary = {&"woodcutter": 2, &"forager": 1, &"quarry": 1}
## Goods put in the camp first (DebugGrant), e.g. to afford `blueprints`.
@export var grant: Dictionary = {}
## Placed as real blueprints (PlaceBuilding) for idle workers to build.
@export var blueprints: Array[StringName] = []
## Field tiles painted around each farmhouse once it is placed.
@export var fields: int = 0
@export var extra_workers: int = 0
@export var auto_fill := false
## Start speed (SetSpeed multiplier); -1 keeps the default.
@export var speed := -1
@export var host: LocalHost

## Spots must keep every footprint cell this close to the map centre (clearing plus its rim).
const MAX_CENTER_DIST := 10.0

var _pending_assign: Dictionary = {}  # def id -> workers still to assign


func _ready() -> void:
	host.event_emitted.connect(_on_event)


func _on_event(ev: Dictionary) -> void:
	match ev.type:
		&"WorldCreated":
			_place_all()
		&"BuildingPlaced":
			if fields > 0 and ev.def_id == &"farmhouse":
				_paint_fields(host.world.buildings[ev.building_id])
			var count: int = _pending_assign.get(ev.def_id, 0)
			_pending_assign.erase(ev.def_id)
			for i in count:
				host.submit({type = &"AssignWorker", building_id = ev.building_id})


func _place_all() -> void:
	if not grant.is_empty():
		host.submit({type = &"DebugGrant", items = grant})
	if extra_workers > 0:
		host.submit({type = &"DebugSpawnWorkers", count = extra_workers})
	if auto_fill:
		host.submit({type = &"SetAutoFill", on = true})
	if speed >= 0:
		host.submit({type = &"SetSpeed", multiplier = speed})
	var reserved := {}
	for def_id: StringName in buildings:
		var spot: Variant = best_spot(host.world, def_id, reserved)
		if spot == null:
			push_warning("DevSpawner: no spot for %s" % def_id)
			continue
		_pending_assign[def_id] = buildings[def_id]
		host.submit({type = &"DebugPlaceBuilding", def_id = def_id, cell = spot})
	for def_id in blueprints:
		var spot: Variant = best_spot(host.world, def_id, reserved)
		if spot != null:
			host.submit({type = &"PlaceBuilding", def_id = def_id, cell = spot})


## The `fields` paintable cells nearest the farm's middle.
func _paint_fields(farm: Building) -> void:
	var radius := (farm.def().get_component(FarmComponent) as FarmComponent).radius
	var cells: Array[Vector2i] = []
	for dy in range(-radius, radius + 1):
		for dx in range(-radius, radius + 1):
			var c := Vector2i(farm.center().round()) + Vector2i(dx, dy)
			if FieldCommands.can_paint(host.world, c) and farm.center().distance_to(c) <= radius:
				cells.append(c)
	cells.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return farm.center().distance_squared_to(a) < farm.center().distance_squared_to(b))
	host.submit({type = &"PaintField", cells = cells.slice(0, fields)})


## Top-left cell inside the clearing with the most matching nodes in gather range.
## Cells in `reserved` (plus a 1-cell margin) are avoided, and the chosen footprint is added.
static func best_spot(world: WorldState, def_id: StringName, reserved: Dictionary) -> Variant:
	var def := Defs.building(def_id)
	var gather := def.get_component(GatherComponent) as GatherComponent
	var center := Vector2(world.map.size() / 2)
	var best: Variant = null
	var best_score := -1
	for y in world.map.height:
		for x in world.map.width:
			var cell := Vector2i(x, y)
			if not _fits(world, def, cell, center, reserved):
				continue
			var score := 0
			if gather != null:
				var mid := Vector2(cell) + Vector2(def.footprint - Vector2i.ONE) / 2.0
				for n: ResourceNode in world.nodes.values():
					if n.def().tag == gather.node_tag and n.is_harvestable() and mid.distance_to(n.cell) <= gather.radius + 0.5:
						score += 1
			if score > best_score:
				best_score = score
				best = cell
	if best != null:
		for y in range(-1, def.footprint.y + 2):
			for x in range(-1, def.footprint.x + 1):
				reserved[best + Vector2i(x, y)] = true
	return best


static func _fits(world: WorldState, def: BuildingDef, cell: Vector2i, center: Vector2, reserved: Dictionary) -> bool:
	for y in def.footprint.y:
		for x in def.footprint.x:
			var c := cell + Vector2i(x, y)
			if reserved.has(c) or center.distance_to(c) > MAX_CENTER_DIST:
				return false
	if reserved.has(cell + def.door + Vector2i.DOWN):
		return false
	return BuildingCommands.placement_error(world, def, cell) == &""
