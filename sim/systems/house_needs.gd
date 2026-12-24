class_name HouseNeeds
## House needs (M18): each house keeps a pantry of food, water and wood, filled by its residents
## on a trip to the yard at nightfall; residents eat and drink from it first; wood heats the
## house; at dawn every villager gets a mood from
## food, water, a bed, heat and the pantry's food variety. Mood is the only reason villagers
## leave (below 30 for 3 dawns) and the town's average sets 1-3 newcomers a day.
## Read-only helpers plus the SHOP job and the dawn steps DaySystem calls; state changes are events.

const FOOD_CAP := 10   # food a pantry holds
const KIND_CAP := 4    # of one food kind, so it keeps a mix
const WOOD_CAP := 4
const WATER_CAP := 4   # two residents, two days
const WATER := &"water"
## Wood the yard must keep before houses top up past their first log (builders come first).
const WOOD_SPARE := 10
const NIGHTS_PER_WOOD := 2
## In winter a log lasts one night (M26).
const WINTER_NIGHTS_PER_WOOD := 1
const FUEL := &"wood"

## Mood parts (spec §M18 P10).
const BASE := 40
const PARTS := {
	&"fed": 10, &"hungry": -40,
	&"thirsty": -50,
	&"home": 10, &"homeless": -20,
	&"warm": 10, &"cold": -10,
}
## Winter (M26): a cold house, and the camp, cost this instead of PARTS.cold.
const WINTER_COLD := -20
const VARIETY_EACH := 10
const VARIETY_MAX := 30
const LABELS := {&"fed": "Fed", &"hungry": "Hungry", &"thirsty": "Thirsty", &"home": "Own bed",
	&"homeless": "No bed", &"warm": "Warm", &"cold": "Cold", &"variety": "Variety"}
const LEAVE_BELOW := 30
const LEAVE_DAYS := 3
const START_MOOD := 50
## Mood at or above which a villager works 10 % faster.
const BONUS_AT := 80
const BONUS_SPEED := 0.9
## Town average mood -> newcomers a day, highest band first.
const ARRIVAL_BANDS := [[90, 3], [75, 2], [0, 1]]  # tuned (M18): variety is what grows a town

## Tests switch house needs off: no shopping, no heat (housed villagers count as warm), meals
## from the yard. Mood, leaving and arrivals still follow the rules above.
static var enabled := true


static func is_house(b: Building) -> bool:
	return b != null and b.is_complete() and b.def().get_component(HousingComponent) != null


static func is_food(item: StringName) -> bool:
	return Defs.item(item).has_tag(&"food")


## Food in a pantry (any kind).
static func food_in(pantry: Dictionary) -> int:
	var n := 0
	for item: StringName in pantry:
		if is_food(item):
			n += int(pantry[item])
	return n


## Food kinds in a pantry.
static func kinds(pantry: Dictionary) -> Array[StringName]:
	var out: Array[StringName] = []
	for item: StringName in pantry:
		if int(pantry[item]) > 0 and is_food(item):
			out.append(item)
	out.sort_custom(func(a: StringName, c: StringName) -> bool: return String(a) < String(c))
	return out


## How many of `item` still fit in `pantry`.
static func room(pantry: Dictionary, item: StringName) -> int:
	if item == FUEL:
		return maxi(WOOD_CAP - int(pantry.get(FUEL, 0)), 0)
	if item == WATER:
		return maxi(WATER_CAP - int(pantry.get(WATER, 0)), 0)
	if not is_food(item):
		return 0
	return maxi(mini(KIND_CAP - int(pantry.get(item, 0)), FOOD_CAP - food_in(pantry)), 0)


## The pantry plus what its residents are bringing home right now.
static func planned(world: WorldState, b: Building) -> Dictionary:
	var out := b.pantry.duplicate()
	for wid in b.residents:
		var w: Worker = world.workers.get(wid)
		if w == null or w.job == null or w.job.kind != Job.Kind.SHOP or w.job.building_id != b.id:
			continue
		var qty := w.carry_qty if w.job.phase == Job.Phase.TO_TARGET else w.job.amount
		out[w.job.item] = int(out.get(w.job.item, 0)) + qty
	return out


## What the house should fetch next (P7): wood when it has none (cold costs mood; dry or bare
## pantries fall back to the yard), water when it has none, a food
## kind it lacks (the yard's most plentiful), its smallest kind, then water and wood up to the
## caps if the yard has spare. &"" when nothing is needed or available.
static func wanted(world: WorldState, b: Building) -> StringName:
	var town: Town = world.towns[b.town_id]
	var plan := planned(world, b)
	if int(plan.get(FUEL, 0)) == 0 and town.amount(FUEL) > 0:
		return FUEL
	if int(plan.get(WATER, 0)) == 0 and town.amount(WATER) > 0:
		return WATER
	var best := &""
	for item: StringName in town.stock:
		if town.stock[item] <= 0 or not is_food(item) or int(plan.get(item, 0)) > 0 or room(plan, item) <= 0:
			continue
		if best == &"" or town.stock[item] > town.stock[best] or (town.stock[item] == town.stock[best] and String(item) < String(best)):
			best = item
	if best != &"":
		return best
	for item: StringName in plan:
		if not is_food(item) or town.amount(item) <= 0 or room(plan, item) <= 0:
			continue
		if best == &"" or int(plan[item]) < int(plan[best]) or (int(plan[item]) == int(plan[best]) and String(item) < String(best)):
			best = item
	if best != &"":
		return best
	if room(plan, WATER) > 0 and town.amount(WATER) > water_spare(world, town):
		return WATER
	if room(plan, FUEL) > 0 and town.amount(FUEL) > WOOD_SPARE:
		return FUEL
	return &""


## Yard water to keep before houses top up past their first load: a dawn's drink for the
## homeless and the pens' troughs.
static func water_spare(world: WorldState, town: Town) -> int:
	return town.homeless_count(world) + RanchSystem.daily_water(world, town)


# --- shopping (Job.Kind.SHOP) ---

## A resident at night with nothing to carry fetches one load for its home (once a night).
static func try_shop(world: WorldState, w: Worker, emit: Callable) -> bool:
	if not enabled or w.home < 0 or w.shop_day == world.day:
		return false
	var b: Building = world.buildings.get(w.home)
	if not is_house(b):
		return false
	var item := wanted(world, b)
	if item == &"":
		return false
	var route := Storage.pickup_route(world, w.town_id, item, w.cell, b.door_cell())
	if route.is_empty():
		return false
	var sq: StorageSquare = world.storage[route.cell]
	var amount := mini(mini(Worker.CARRY_MAX, room(planned(world, b), item)), sq.qty)
	if amount <= 0:
		return false
	emit.call(&"JobTaken", {worker_id = w.id, kind = Job.Kind.SHOP, phase = Job.Phase.TO_PICKUP,
		store_cell = route.cell, building_id = b.id, item = item, amount = amount, path = route.path})
	return true


static func tick(world: WorldState, emit: Callable) -> void:
	for w: Worker in world.workers.values():
		var job := w.job
		if job == null or job.kind != Job.Kind.SHOP or not w.path.is_empty():
			continue
		var b: Building = world.buildings.get(job.building_id)
		if not is_house(b) or w.home != b.id:
			emit.call(&"JobEnded", {worker_id = w.id, reason = &"home_gone"})
			continue
		if job.phase == Job.Phase.TO_PICKUP:
			var sq: StorageSquare = world.storage.get(job.store_cell)
			var qty := mini(sq.qty, job.amount) if sq != null and sq.item == job.item else 0
			if qty <= 0:
				emit.call(&"JobEnded", {worker_id = w.id, reason = &"no_stock"})
				continue
			emit.call(&"ItemsWithdrawn", {worker_id = w.id, cell = job.store_cell, item = job.item, qty = qty})
			var path: Variant = world.nav.steps(w.cell, b.door_cell())
			if path == null:
				emit.call(&"JobEnded", {worker_id = w.id, reason = &"no_path"})
				continue
			emit.call(&"JobPhaseChanged", {worker_id = w.id, phase = Job.Phase.TO_TARGET, work_until = -1,
				store_cell = job.store_cell, path = path})
		elif job.phase == Job.Phase.TO_TARGET:
			var qty := mini(w.carry_qty, room(b.pantry, w.carry_item))
			if qty > 0:
				emit.call(&"PantryStocked", {worker_id = w.id, building_id = b.id, item = w.carry_item, qty = qty})
			emit.call(&"JobEnded", {worker_id = w.id, reason = &"stocked"})


# --- dawn ---

## Food kinds in each house's pantry before anyone eats: house id -> count. The variety part.
static func variety_snapshot(world: WorldState, town: Town) -> Dictionary:
	var out := {}
	for bid in town.building_ids:
		var b: Building = world.buildings[bid]
		if is_house(b):
			out[b.id] = kinds(b.pantry).size()
	return out


## The pantry's most-held food (ties: id), or &"".
static func meal(b: Building) -> StringName:
	var best := &""
	for item: StringName in kinds(b.pantry):
		if best == &"" or int(b.pantry[item]) > int(b.pantry[best]):
			best = item
	return best


## Every occupied house burns wood for last night: 1 wood heats NIGHTS_PER_WOOD nights.
static func heat(world: WorldState, town: Town, emit: Callable) -> void:
	if not enabled:
		return
	for bid in town.building_ids:
		var b: Building = world.buildings[bid]
		if not is_house(b) or b.residents.is_empty():
			continue
		if b.heat_nights > 0:
			emit.call(&"HouseHeated", {building_id = b.id, burned = 0})
		elif int(b.pantry.get(FUEL, 0)) > 0:
			emit.call(&"HouseHeated", {building_id = b.id, burned = 1, nights = nights_per_wood(world.day)})
		else:
			emit.call(&"HouseCold", {building_id = b.id})


## Mood parts for `w` right after eating and drinking: [[part, points], ...].
static func parts_for(world: WorldState, w: Worker, variety: Dictionary) -> Array:
	var out := []
	out.append([&"fed", PARTS[&"fed"]] if w.hunger_days == 0 else [&"hungry", PARTS[&"hungry"]])
	if w.thirst_days > 0:
		out.append([&"thirsty", PARTS[&"thirsty"]])
	var b: Building = world.buildings.get(w.home) if w.home >= 0 else null
	var cold := cold_points(world.day)
	if b == null:
		out.append([&"homeless", PARTS[&"homeless"]])
		out.append([&"cold", cold])  # the camp is cold (freezing in winter)
		return out
	out.append([&"home", PARTS[&"home"]])
	var warm := b.warm or not enabled
	out.append([&"warm", PARTS[&"warm"]] if warm else [&"cold", cold])
	var n: int = variety.get(b.id, 0)
	if n > 1:
		out.append([&"variety", mini((n - 1) * VARIETY_EACH, VARIETY_MAX)])
	return out


static func score(parts: Array) -> int:
	var total := BASE
	for p: Array in parts:
		total += int(p[1])
	return clampi(total, 0, 100)


## Each villager's dawn mood (WorkerMood). Dawns in a row below LEAVE_BELOW count up.
static func moods(world: WorldState, town: Town, variety: Dictionary, emit: Callable) -> void:
	for wid in town.worker_ids.duplicate():
		var w: Worker = world.workers[wid]
		var parts := parts_for(world, w, variety)
		var mood := score(parts)
		emit.call(&"WorkerMood", {worker_id = w.id, mood = mood, parts = parts,
			low_days = w.low_mood_days + 1 if mood < LEAVE_BELOW else 0})


## Why an unhappy villager leaves: its most negative part (ties: first listed).
static func leave_reason(w: Worker) -> StringName:
	var worst := &"unhappy"
	var pts := 0
	for p: Array in w.mood_parts:
		if int(p[1]) < pts:
			pts = int(p[1])
			worst = p[0]
	return worst


static func town_mood(world: WorldState, town: Town) -> float:
	if town.worker_ids.is_empty():
		return 0.0
	var total := 0
	for wid in town.worker_ids:
		total += (world.workers[wid] as Worker).mood
	return float(total) / town.worker_ids.size()


static func arrivals_for(mood: float) -> int:
	for band: Array in ARRIVAL_BANDS:
		if mood >= band[0]:
			return band[1]
	return 1


## The average mood needed for one more newcomer a day, or -1 at the top band.
static func next_band(mood: float) -> int:
	var next := -1
	for band: Array in ARRIVAL_BANDS:
		if mood < band[0]:
			next = band[0]
	return next


## Newcomers at this dawn: none in winter (M26), else by the town's mood.
static func arrivals_today(world: WorldState, town: Town) -> int:
	if Calendar.is_winter(world.day):
		return 0
	return arrivals_for(town_mood(world, town))


## Nights one log heats a house on `day` (M26: one in winter).
static func nights_per_wood(day: int) -> int:
	return WINTER_NIGHTS_PER_WOOD if Calendar.is_winter(day) else NIGHTS_PER_WOOD


## A cold house's (or the camp's) mood part on `day` (M26: harsher in winter).
static func cold_points(day: int) -> int:
	return WINTER_COLD if Calendar.is_winter(day) else int(PARTS[&"cold"])


## Food held in the town's pantries (counts toward the newcomers' food check).
## What the rest of winter takes against what the town holds (M26 Pop tooltip, M27 Stash step):
## {food, food_need, wood, wood_need, days}. `days` is the rest of winter in winter, else a whole
## winter (7). Food: 1 a villager a day; firewood: 1 an occupied house a night. Counts the yard
## (and storage buildings) plus house pantries.
static func winter_needs(world: WorldState, town: Town) -> Dictionary:
	var days := Calendar.DAYS_PER_MONTH
	if Calendar.is_winter(world.day):
		days = Calendar.days_until(world.day, &"spring")
	var houses := 0
	var wood := town.amount(FUEL)
	for bid in town.building_ids:
		var b: Building = world.buildings[bid]
		if is_house(b) and not b.residents.is_empty():
			houses += 1
			wood += int(b.pantry.get(FUEL, 0))
	var pop := town.worker_ids.size()
	return {food = town.food() + pantry_food(world, town), food_need = pop * days,
		wood = wood, wood_need = houses * WINTER_NIGHTS_PER_WOOD * days, days = days}


static func pantry_food(world: WorldState, town: Town) -> int:
	var n := 0
	for bid in town.building_ids:
		var b: Building = world.buildings[bid]
		if is_house(b):
			n += food_in(b.pantry)
	return n


## Water held in the town's pantries (counts toward the newcomers' water check).
static func pantry_water(world: WorldState, town: Town) -> int:
	var n := 0
	for bid in town.building_ids:
		var b: Building = world.buildings[bid]
		if is_house(b):
			n += int(b.pantry.get(WATER, 0))
	return n


## Water the town can drink: the yard plus the pantries.
static func town_water(world: WorldState, town: Town) -> int:
	return town.amount(WATER) + (pantry_water(world, town) if enabled else 0)


## Average mood of a house's residents, or -1 when empty.
static func house_mood(world: WorldState, b: Building) -> int:
	if b.residents.is_empty():
		return -1
	var total := 0
	for wid in b.residents:
		total += (world.workers[wid] as Worker).mood
	return roundi(float(total) / b.residents.size())