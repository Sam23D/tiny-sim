class_name DaySystem
## Day rollover (spec §10): drink, pens (drink/produce/breed), eat, emigrate, immigrate,
## growth, goals. Also walks leavers off.

## Leavers given a path per tick, so a mass departure doesn't spike one tick.
const DEPARTURES_PER_TICK := 3
const HUNGER_LIMIT := 2
const THIRST_LIMIT := 2
const HOMELESS_LIMIT := 3
const FOOD_PER_HEAD := 2
const WATER_PER_HEAD := 2


static func rollover(world: WorldState, emit: Callable) -> void:
	for town: Town in world.towns.values():
		_drink(world, town, emit)
	# Villagers drink first; pens drink only from their own troughs (M11).
	RanchSystem.on_day(world, emit)
	for town: Town in world.towns.values():
		_eat(world, town, emit)
		_emigrate(world, town, emit)
		_immigrate(world, town, emit)
	GrowthSystem.on_day(world, emit)
	GoalSystem.on_day(world, emit)


## Leavers get a path to the exit (a few per tick) and vanish once there or stuck.
static func tick(world: WorldState, emit: Callable) -> void:
	var budget := DEPARTURES_PER_TICK
	var exit: Variant = null
	for w: Worker in world.workers.values():
		if not w.leaving:
			continue
		if w.job != null:
			if w.path.is_empty():
				emit.call(&"WorkerLeft", {worker_id = w.id})
			continue
		if budget == 0:
			continue
		budget -= 1
		if exit == null:
			exit = _exit_cell(world, (world.buildings[(world.towns[w.town_id] as Town).hub_id] as Building).door_front())
		var path: Variant = world.nav.steps(w.cell, exit)
		if path == null or (path as Array).is_empty():
			emit.call(&"WorkerLeft", {worker_id = w.id})
		else:
			emit.call(&"JobTaken", {worker_id = w.id, kind = Job.Kind.LEAVE, phase = Job.Phase.TO_TARGET, path = path})


## Each worker (id order) drinks 1 water from the store holding most of it, or goes thirsty.
static func _drink(world: WorldState, town: Town, emit: Callable) -> void:
	for wid in town.worker_ids.duplicate():
		if town.amount(&"water") <= 0:
			emit.call(&"WorkerThirsty", {worker_id = wid})
			continue
		emit.call(&"WorkerDrank", {worker_id = wid, building_id = _richest_store(world, town, &"water"), item = &"water"})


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
		elif w.thirst_days >= THIRST_LIMIT:
			reason = &"thirsty"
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


## At most one immigrant a day, when there is a free bed and food and water for two days per head.
## When nobody comes, ArrivalSkipped says why (M14: the UI explains the rule; apply is a no-op).
static func _immigrate(world: WorldState, town: Town, emit: Callable) -> void:
	if town.lost:
		return
	var block := arrival_block(world, town)
	if not block.is_empty():
		block.town_id = town.id
		emit.call(&"ArrivalSkipped", block)
		return
	Population.arrive_at_camp(world, town, emit)


## What stops a newcomer right now: {reason = no_bed|food|water, have, need}, or {} if nothing.
static func arrival_block(world: WorldState, town: Town) -> Dictionary:
	var pop := town.worker_ids.size()
	if town.free_beds(world) <= 0:
		return {reason = &"no_bed", have = 0, need = 1}
	if town.food() < FOOD_PER_HEAD * pop:
		return {reason = &"food", have = town.food(), need = FOOD_PER_HEAD * pop}
	if town.amount(&"water") < WATER_PER_HEAD * pop:
		return {reason = &"water", have = town.amount(&"water"), need = WATER_PER_HEAD * pop}
	return {}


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


## Reachable cell nearest a map edge, searched from `from` (breadth-first: ties go to the closest).
static func _exit_cell(world: WorldState, from: Vector2i) -> Vector2i:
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
	return best


static func _edge_distance(c: Vector2i, size: Vector2i) -> int:
	return mini(mini(c.x, c.y), mini(size.x - 1 - c.x, size.y - 1 - c.y))
