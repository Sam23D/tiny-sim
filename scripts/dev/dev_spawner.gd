class_name DevSpawner
extends Node
## Dev only: after a new game, places finished buildings at the best spots in the clearing
## and assigns workers, using the same commands the player will. Add it to a dev scene.

## Building def id -> workers to assign.
@export var buildings: Dictionary = {&"woodcutter": 2, &"forager": 1, &"quarry": 1}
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
			var count: int = _pending_assign.get(ev.def_id, 0)
			_pending_assign.erase(ev.def_id)
			for i in count:
				host.submit({type = &"AssignWorker", building_id = ev.building_id})


func _place_all() -> void:
	var reserved := {}
	for def_id: StringName in buildings:
		var spot: Variant = best_spot(host.world, def_id, reserved)
		if spot == null:
			push_warning("DevSpawner: no spot for %s" % def_id)
			continue
		_pending_assign[def_id] = buildings[def_id]
		host.submit({type = &"DebugPlaceBuilding", def_id = def_id, cell = spot})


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
