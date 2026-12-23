class_name Storage
## Read-only helpers over the town's storage squares (M16). Every system that stores or takes
## goods goes through here, so the "10 of one good per square" rule lives in one place.

## Nearest candidates tried for a reachable square before giving up this tick.
const MAX_TRIES := 6
const NO_CELL := Vector2i(-1, -1)


## Squares of a town, in cell order (y, then x): the order every tie-break uses.
static func squares(world: WorldState, town_id: int) -> Array[StorageSquare]:
	var out: Array[StorageSquare] = []
	for sq: StorageSquare in world.storage.values():
		if sq.town_id == town_id:
			out.append(sq)
	out.sort_custom(func(a: StorageSquare, c: StorageSquare) -> bool: return _cell_less(a.cell, c.cell))
	return out


## How many of `item` the town can still store.
static func room_for(world: WorldState, town_id: int, item: StringName) -> int:
	var n := 0
	for sq: StorageSquare in world.storage.values():
		if sq.town_id == town_id:
			n += sq.room_for(item)
	return n


static func has_room(world: WorldState, town_id: int, item: StringName) -> bool:
	for sq: StorageSquare in world.storage.values():
		if sq.town_id == town_id and sq.room_for(item) > 0:
			return true
	return false


## {cell, path} where worker `w` should take what it carries: the nearest reachable square
## already holding that good with room, else the nearest reachable empty square; {} if none.
static func drop_target(world: WorldState, w: Worker) -> Dictionary:
	var item := w.carry_item
	var stacks: Array[StorageSquare] = []
	var empties: Array[StorageSquare] = []
	for sq: StorageSquare in world.storage.values():
		if sq.town_id != w.town_id or sq.room_for(item) <= 0:
			continue
		if sq.is_empty():
			empties.append(sq)
		else:
			stacks.append(sq)
	for group: Array[StorageSquare] in [stacks, empties]:
		var route := _first_reachable(world, group, w.cell)
		if not route.is_empty():
			return route
	return {}


## {cell, path} to the nearest reachable square holding `item`, from which `then_to` can also be
## reached; {} if none.
static func pickup_route(world: WorldState, town_id: int, item: StringName, from: Vector2i, then_to: Vector2i) -> Dictionary:
	var holding: Array[StorageSquare] = []
	for sq: StorageSquare in world.storage.values():
		if sq.town_id == town_id and sq.item == item and sq.qty > 0:
			holding.append(sq)
	_sort_near(holding, from)
	for i in mini(holding.size(), MAX_TRIES):
		var sq := holding[i]
		var path: Variant = world.nav.steps(from, sq.cell)
		if path == null or world.nav.steps(sq.cell, then_to) == null:
			continue
		return {cell = sq.cell, path = path}
	return {}


## Nearest square (straight distance) holding `item`, or NO_CELL.
static func nearest_with(world: WorldState, town_id: int, item: StringName, from: Vector2i) -> Vector2i:
	var holding: Array[StorageSquare] = []
	for sq: StorageSquare in world.storage.values():
		if sq.town_id == town_id and sq.item == item and sq.qty > 0:
			holding.append(sq)
	if holding.is_empty():
		return NO_CELL
	_sort_near(holding, from)
	return holding[0].cell


## The smallest stack of `item` (ties: cell order), or NO_CELL. Eating and drinking take from
## it, so squares empty out sooner.
static func smallest_stack(world: WorldState, town_id: int, item: StringName) -> Vector2i:
	var best: StorageSquare = null
	for sq: StorageSquare in squares(world, town_id):
		if sq.item == item and sq.qty > 0 and (best == null or sq.qty < best.qty):
			best = sq
	return best.cell if best != null else NO_CELL


## Where `items` would go: tops up stacks of the same good, then fills empty squares, in cell
## order (items in name order). {puts = [[cell, item, qty], ...], left = {item: qty}}.
static func fill_plan(world: WorldState, town_id: int, items: Dictionary) -> Dictionary:
	var sqs := squares(world, town_id)
	var held := {}  # cell -> [item, qty] as planned
	for sq in sqs:
		held[sq.cell] = [sq.item, sq.qty]
	var names: Array = items.keys()
	names.sort_custom(func(a: StringName, c: StringName) -> bool: return String(a) < String(c))
	var puts: Array = []
	var left := {}
	for item: StringName in names:
		var need := int(items[item])
		for pass_empty in [false, true]:
			for sq in sqs:
				if need <= 0:
					break
				var h: Array = held[sq.cell]
				var is_empty: bool = h[1] == 0
				if is_empty != pass_empty or (not is_empty and h[0] != item):
					continue
				var qty := mini(need, StorageSquare.CAP - int(h[1]))
				if qty <= 0:
					continue
				held[sq.cell] = [item, int(h[1]) + qty]
				puts.append([sq.cell, item, qty])
				need -= qty
		if need > 0:
			left[item] = need
	return {puts = puts, left = left}


## The yard `cell` belongs to: its square plus every square of the same town joined to it
## side by side, in cell order.
static func yard_of(world: WorldState, cell: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var start: StorageSquare = world.storage.get(cell)
	if start == null:
		return out
	var seen := {cell: true}
	var queue: Array[Vector2i] = [cell]
	while not queue.is_empty():
		var c: Vector2i = queue.pop_back()
		out.append(c)
		for d: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			var n := c + d
			var sq: StorageSquare = world.storage.get(n)
			if sq != null and sq.town_id == start.town_id and not seen.has(n):
				seen[n] = true
				queue.append(n)
	out.sort_custom(_cell_less)
	return out


## Grass with nothing on it: no node, building, door front, walkway, field, pile or square.
static func can_paint(world: WorldState, c: Vector2i) -> bool:
	if not world.map.in_bounds(c) or world.map.is_forest(c):
		return false
	if world.node_at.has(c) or world.building_at.has(c) or world.walkways.has(c):
		return false
	if world.fields.has(c) or world.piles.has(c) or world.storage.has(c):
		return false
	for b: Building in world.buildings.values():
		if b.door_front() == c:
			return false
	return true


static func _first_reachable(world: WorldState, group: Array[StorageSquare], from: Vector2i) -> Dictionary:
	_sort_near(group, from)
	for i in mini(group.size(), MAX_TRIES):
		var path: Variant = world.nav.steps(from, group[i].cell)
		if path != null:
			return {cell = group[i].cell, path = path}
	return {}


static func _sort_near(group: Array[StorageSquare], from: Vector2i) -> void:
	group.sort_custom(func(a: StorageSquare, c: StorageSquare) -> bool:
		var da := Vector2(a.cell).distance_squared_to(from)
		var dc := Vector2(c.cell).distance_squared_to(from)
		return da < dc or (da == dc and _cell_less(a.cell, c.cell)))


static func _cell_less(a: Vector2i, c: Vector2i) -> bool:
	return a.y < c.y or (a.y == c.y and a.x < c.x)
