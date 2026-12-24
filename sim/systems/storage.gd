class_name Storage
## Read-only helpers over the town's storage: yard squares (M16) and storage buildings' stacks
## (M21), all StorageSquares in `world.storage`. Every system that stores or takes goods goes
## through here, so the "10 of one good per stack" rule lives in one place. Distances and paths
## use stand(): the square itself, or the building's door front.

## Nearest candidates tried for a reachable square before giving up this tick.
const MAX_TRIES := 6
const NO_CELL := Vector2i(-1, -1)


## Key of stack `i` of storage building `building_id` (M21). x <= -2 is never a map cell nor
## next to one, so map code (painting, fields, yard_of) never meets these keys.
static func stack_key(building_id: int, i: int) -> Vector2i:
	return Vector2i(-2 - building_id, i)


## Where a carrier stands to use `sq`: the square itself, or its building's door front.
static func stand(world: WorldState, sq: StorageSquare) -> Vector2i:
	if sq.building_id < 0:
		return sq.cell
	return (world.buildings[sq.building_id] as Building).door_front()


## Stacks of storage building `b`, in index order (empty unless it's a finished storage building).
static func stacks_of(world: WorldState, b: Building) -> Array[StorageSquare]:
	var out: Array[StorageSquare] = []
	var i := 0
	while world.storage.has(stack_key(b.id, i)):
		out.append(world.storage[stack_key(b.id, i)])
		i += 1
	return out


## Stacks a finished `def_id` adds (0 when it isn't a storage building).
static func stack_count(def_id: StringName) -> int:
	var comp := Defs.building(def_id).get_component(StorageComponent) as StorageComponent
	return comp.stacks if comp != null else 0


## A town's stacks: yard squares in cell order (y, then x), then building stacks by building
## id and index. The order every tie-break uses (the start stock fills the yard first).
static func squares(world: WorldState, town_id: int) -> Array[StorageSquare]:
	var out: Array[StorageSquare] = []
	for sq: StorageSquare in world.storage.values():
		if sq.town_id == town_id:
			out.append(sq)
	out.sort_custom(_stack_less)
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
	_sort_near(world, holding, from)
	for i in mini(holding.size(), MAX_TRIES):
		var sq := holding[i]
		var at := stand(world, sq)
		var path: Variant = world.nav.steps(from, at)
		if path == null or world.nav.steps(at, then_to) == null:
			continue
		return {cell = sq.cell, path = path}
	return {}


## Key of the nearest stack (straight distance to where you'd stand) holding `item`, or NO_CELL.
static func nearest_with(world: WorldState, town_id: int, item: StringName, from: Vector2i) -> Vector2i:
	var holding: Array[StorageSquare] = []
	for sq: StorageSquare in world.storage.values():
		if sq.town_id == town_id and sq.item == item and sq.qty > 0:
			holding.append(sq)
	if holding.is_empty():
		return NO_CELL
	_sort_near(world, holding, from)
	return holding[0].cell


## Key of the smallest stack of `item` (ties: stack order), or NO_CELL. Eating and drinking
## take from it, so stacks empty out sooner.
static func smallest_stack(world: WorldState, town_id: int, item: StringName) -> Vector2i:
	var best: StorageSquare = null
	for sq: StorageSquare in squares(world, town_id):
		if sq.item == item and sq.qty > 0 and (best == null or sq.qty < best.qty):
			best = sq
	return best.cell if best != null else NO_CELL


## Where `items` would go: tops up stacks of the same good, then fills empty stacks, in stack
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
	_sort_near(world, group, from)
	for i in mini(group.size(), MAX_TRIES):
		var path: Variant = world.nav.steps(from, stand(world, group[i]))
		if path != null:
			return {cell = group[i].cell, path = path}
	return {}


## Nearest first by straight distance from `from` to where a carrier stands (ties: stack order).
static func _sort_near(world: WorldState, group: Array[StorageSquare], from: Vector2i) -> void:
	var dist := {}
	for sq in group:
		dist[sq.cell] = Vector2(stand(world, sq)).distance_squared_to(from)
	group.sort_custom(func(a: StorageSquare, c: StorageSquare) -> bool:
		var da: float = dist[a.cell]
		var dc: float = dist[c.cell]
		return da < dc or (da == dc and _stack_less(a, c)))


## Yard squares first in cell order, then building stacks by building id and index.
static func _stack_less(a: StorageSquare, c: StorageSquare) -> bool:
	if (a.building_id >= 0) != (c.building_id >= 0):
		return a.building_id < 0
	if a.building_id >= 0:
		return a.building_id < c.building_id or (a.building_id == c.building_id and a.cell.y < c.cell.y)
	return _cell_less(a.cell, c.cell)


static func _cell_less(a: Vector2i, c: Vector2i) -> bool:
	return a.y < c.y or (a.y == c.y and a.x < c.x)
