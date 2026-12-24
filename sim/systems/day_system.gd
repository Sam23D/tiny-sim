class_name DaySystem
## Day rollover (spec §10): season start (M24), drink, pens (drink/produce/breed), eat (home pantry first), heat,
## mood, emigrate (mood only, M18), immigrate (1-3 by town mood), growth, goals. Also walks
## leavers off.

## Leavers given a path per tick, so a mass departure doesn't spike one tick.
const DEPARTURES_PER_TICK := 3
## Dry dawns before a pen's animals start dying (M11). Villagers leave by mood since M18.
const THIRST_LIMIT := 2
const FOOD_PER_HEAD := 2
const WATER_PER_HEAD := 2


static func rollover(world: WorldState, emit: Callable) -> void:
	if Calendar.season_starts(world.day):  # M24: views and tips react; no rule reads it yet
		emit.call(&"SeasonStarted", {day = world.day, season = Calendar.season(world.day)})
	for town: Town in world.towns.values():
		_drink(world, town, emit)
	# Villagers drink first; pens drink only from their own troughs (M11).
	RanchSystem.on_day(world, emit)
	for town: Town in world.towns.values():
		var variety := HouseNeeds.variety_snapshot(world, town)  # before anyone eats
		_eat(world, town, emit)
		HouseNeeds.heat(world, town, emit)
		HouseNeeds.moods(world, town, variety, emit)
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


## Each worker (id order) drinks 1 water: from its home pantry (M18), else the smallest water
## stack, or goes thirsty.
static func _drink(world: WorldState, town: Town, emit: Callable) -> void:
	for wid in town.worker_ids.duplicate():
		var w: Worker = world.workers[wid]
		var home: Building = world.buildings.get(w.home) if w.home >= 0 else null
		if HouseNeeds.enabled and HouseNeeds.is_house(home) and int(home.pantry.get(HouseNeeds.WATER, 0)) > 0:
			emit.call(&"WorkerDrank", {worker_id = wid, building_id = home.id, item = &"water"})
			continue
		if town.amount(&"water") <= 0:
			emit.call(&"WorkerThirsty", {worker_id = wid})
			continue
		emit.call(&"WorkerDrank", {worker_id = wid, cell = Storage.smallest_stack(world, town.id, &"water"), item = &"water"})


## Each worker (id order) eats 1 food: from its home pantry (the kind it holds most, M18), else
## the town's most plentiful food from its smallest stack.
static func _eat(world: WorldState, town: Town, emit: Callable) -> void:
	for wid in town.worker_ids.duplicate():
		var w: Worker = world.workers[wid]
		var home: Building = world.buildings.get(w.home) if w.home >= 0 else null
		if HouseNeeds.enabled and HouseNeeds.is_house(home):
			var meal := HouseNeeds.meal(home)
			if meal != &"":
				emit.call(&"WorkerAte", {worker_id = wid, building_id = home.id, item = meal})
				continue
		var item := _most_plentiful_food(town)
		if item == &"":
			emit.call(&"WorkerHungry", {worker_id = wid})
			continue
		emit.call(&"WorkerAte", {worker_id = wid, cell = Storage.smallest_stack(world, town.id, item), item = item})


static func _emigrate(world: WorldState, town: Town, emit: Callable) -> void:
	for wid in town.worker_ids.duplicate():
		var w: Worker = world.workers[wid]
		if w.low_mood_days < HouseNeeds.LEAVE_DAYS:
			continue
		var reason := HouseNeeds.leave_reason(w)
		if w.job != null:
			emit.call(&"JobEnded", {worker_id = w.id, reason = &"leaving"})
		if w.assignment >= 0:
			emit.call(&"WorkerUnassigned", {worker_id = w.id, building_id = w.assignment})
		if w.carry_qty > 0:
			emit.call(&"ItemsDropped", {worker_id = w.id, cell = w.cell, item = w.carry_item, qty = w.carry_qty})
		emit.call(&"WorkerLeaving", {worker_id = w.id, name = w.name, reason = reason})


## 1-3 immigrants a day by the town's average mood (M18), each needing a free bed and food and
## water for two days per head (newcomers included). When nobody comes, ArrivalSkipped says why
## (M14: the UI explains the rule; apply is a no-op).
static func _immigrate(world: WorldState, town: Town, emit: Callable) -> void:
	if town.lost:
		return
	var count := HouseNeeds.arrivals_today(world, town)
	for i in count:
		var block := arrival_block(world, town)
		if not block.is_empty():
			if i == 0:
				block.town_id = town.id
				emit.call(&"ArrivalSkipped", block)
			return
		Population.arrive_at_camp(world, town, emit)


## What stops a newcomer right now: {reason = no_bed|food|water, have, need}, or {} if nothing.
static func arrival_block(world: WorldState, town: Town) -> Dictionary:
	var pop := town.worker_ids.size()
	if town.free_beds(world) - town.homeless_count(world) <= 0:  # newcomers today take beds next tick
		return {reason = &"no_bed", have = 0, need = 1}
	var food := town.food() + HouseNeeds.pantry_food(world, town)
	if food < FOOD_PER_HEAD * pop:
		return {reason = &"food", have = food, need = FOOD_PER_HEAD * pop}
	var water := HouseNeeds.town_water(world, town)
	if water < WATER_PER_HEAD * pop:
		return {reason = &"water", have = water, need = WATER_PER_HEAD * pop}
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
