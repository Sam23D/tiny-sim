class_name DaySystem
## Day rollover (spec §10): eat, emigrate, immigrate, growth, goals. Also walks leavers off.

const HUNGER_LIMIT := 2
const HOMELESS_LIMIT := 3
const FOOD_PER_HEAD := 2


static func rollover(world: WorldState, emit: Callable) -> void:
	for town: Town in world.towns.values():
		_eat(world, town, emit)
		_emigrate(world, town, emit)
		_immigrate(world, town, emit)
	GrowthSystem.on_day(world, emit)
	GoalSystem.on_day(world, emit)


## Leavers vanish once they reach the map edge (or get stuck on the way).
static func tick(world: WorldState, emit: Callable) -> void:
	for w: Worker in world.workers.values():
		if w.leaving and w.path.is_empty():
			emit.call(&"WorkerLeft", {worker_id = w.id})


## Each worker (id order) eats 1 of the most plentiful food, from the store holding most of it.
static func _eat(world: WorldState, town: Town, emit: Callable) -> void:
	for wid in town.worker_ids.duplicate():
		var item := _most_plentiful_food(town)
		if item == &"":
			emit.call(&"WorkerHungry", {worker_id = wid})
			continue
		emit.call(&"WorkerAte", {worker_id = wid, building_id = _richest_store(world, town, item), item = item})


static func _emigrate(world: WorldState, town: Town, emit: Callable) -> void:
	for wid in town.worker_ids.duplicate():
		var w: Worker = world.workers[wid]
		var reason := &""
		if w.hunger_days >= HUNGER_LIMIT:
			reason = &"hungry"
		elif w.homeless_days >= HOMELESS_LIMIT:
			reason = &"homeless"
		if reason == &"":
			continue
		if w.job != null:
			emit.call(&"JobEnded", {worker_id = w.id, reason = &"leaving"})
		if w.assignment >= 0:
			emit.call(&"WorkerUnassigned", {worker_id = w.id, building_id = w.assignment})
		if w.carry_qty > 0:
			emit.call(&"ItemsDropped", {worker_id = w.id, cell = w.cell, item = w.carry_item, qty = w.carry_qty})
		emit.call(&"WorkerLeaving", {worker_id = w.id, name = w.name, reason = reason})
		var path: Variant = _exit_path(world, w.cell)
		if path != null:
			emit.call(&"JobTaken", {worker_id = w.id, kind = Job.Kind.LEAVE, phase = Job.Phase.TO_TARGET, path = path})


## At most one immigrant a day, when there is a free bed and food for two days per head.
static func _immigrate(world: WorldState, town: Town, emit: Callable) -> void:
	if town.lost or town.free_beds(world) <= 0:
		return
	if town.food() < FOOD_PER_HEAD * town.worker_ids.size():
		return
	Population.arrive_at_camp(world, town, emit)


static func _most_plentiful_food(town: Town) -> StringName:
	var best := &""
	for item: StringName in town.stock:
		if town.stock[item] <= 0 or not Defs.item(item).has_tag(&"food"):
			continue
		if best == &"" or town.stock[item] > town.stock[best] or \
				(town.stock[item] == town.stock[best] and String(item) < String(best)):
			best = item
	return best


static func _richest_store(world: WorldState, town: Town, item: StringName) -> int:
	var best: Building = null
	for bid in town.building_ids:
		var b: Building = world.buildings[bid]
		if b.is_complete() and b.storage.get(item, 0) > (best.storage.get(item, 0) if best != null else 0):
			best = b
	return best.id


## Path to the reachable cell nearest a map edge (breadth-first, so ties go to the closest).
static func _exit_path(world: WorldState, from: Vector2i) -> Variant:
	var size := world.map.size()
	var best := from
	var best_d := _edge_distance(from, size)
	var seen := {from: true}
	var frontier: Array[Vector2i] = [from]
	while not frontier.is_empty():
		var c: Vector2i = frontier.pop_front()
		var d := _edge_distance(c, size)
		if d < best_d:
			best = c
			best_d = d
		for dir: Vector2i in MapGen.NEIGHBOURS:
			var n: Vector2i = c + dir
			if not seen.has(n) and world.is_walkable(n):
				seen[n] = true
				frontier.append(n)
	return world.nav.steps(from, best)


static func _edge_distance(c: Vector2i, size: Vector2i) -> int:
	return mini(mini(c.x, c.y), mini(size.x - 1 - c.x, size.y - 1 - c.y))
