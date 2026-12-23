class_name SitePicker
## Picks building spots in the starting clearing (used by the title demo and dev tools).
## Shipped in exports, unlike scripts/dev/.

## Spots must keep every footprint cell this close to the map centre (clearing plus its rim).
const MAX_CENTER_DIST := 10.0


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
