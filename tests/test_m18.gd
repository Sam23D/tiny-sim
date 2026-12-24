extends SceneTree
## M18 checks: house needs. Pantry room rules (10 food, 4 of a kind, 4 wood); what a house fetches
## first; residents fetch one load each at nightfall; heat (1 wood = 2 nights, cold without);
## meals from the pantry first; the mood score and its parts; mood as the only leave rule (3 dawns
## below 30, cause = worst part); 1-3 newcomers by the town mood; the work bonus; save v8 and the
## v7 migration (goal step shift, countdowns kept); a demolished house drops its pantry; UI: house
## panel (needs row tinted green/red), worker panel, top bar, house view smoke, the goal step.
## Run: godot --headless --path . -s tests/test_m18.gd

const DAY := 360

var _failures: Array[String] = []


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame
	_test_room()
	_test_wanted()
	_test_scores()
	_test_shopping()
	_test_heat()
	_test_pantry_meals()
	_test_pantry_water()
	_test_leaving()
	_test_arrivals()
	_test_work_bonus()
	_test_saves()
	_test_demolish()
	await _test_ui()
	for f in _failures:
		printerr("FAIL: " + f)
	print("M18 tests: %s" % ("PASS" if _failures.is_empty() else "%d failed" % _failures.size()))
	quit(0 if _failures.is_empty() else 1)


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures.append(what)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _host(map_seed: int) -> LocalHost:
	var host := LocalHost.new()
	host.new_game(map_seed)
	return host


func _cmd(host: LocalHost, cmd: Dictionary) -> int:
	var id := host.world.peek_id()
	host.submit(cmd)
	host.advance_ticks(0)
	return id


func _count(host: LocalHost, type: StringName) -> Array:
	var seen := []
	host.event_emitted.connect(func(ev: Dictionary) -> void:
		if ev.type == type:
			seen.append(ev))
	return seen


func _house(host: LocalHost) -> Building:
	var spot: Variant = SitePicker.best_spot(host.world, &"house", {})
	var id := _cmd(host, {type = &"DebugPlaceBuilding", def_id = &"house", cell = spot})
	host.advance_ticks(1)  # HousingSystem gives out the beds
	return host.world.buildings.get(id)


func _houses(host: LocalHost, n: int) -> Array[Building]:
	var out: Array[Building] = []
	for i in n:
		out.append(_house(host))
	return out


## Ticks to the next dawn rollover (time_of_day 0).
func _to_dawn(host: LocalHost) -> void:
	host.advance_ticks(host.world.ticks_per_day - host.world.time_of_day())


func _to_night(host: LocalHost) -> void:
	var w := host.world
	host.advance_ticks((w.night_start() - w.time_of_day() + w.ticks_per_day) % w.ticks_per_day)


# --- pantry rules ---

func _test_room() -> void:
	Defs.ensure_loaded()
	_check(HouseNeeds.room({}, &"carrot") == 4, "4 of a kind")
	_check(HouseNeeds.room({&"carrot": 4}, &"carrot") == 0, "a full kind takes no more")
	_check(HouseNeeds.room({&"carrot": 4, &"corn": 4, &"egg": 1}, &"milk") == 1, "10 food at most (%d)" % HouseNeeds.room({&"carrot": 4, &"corn": 4, &"egg": 1}, &"milk"))
	_check(HouseNeeds.room({}, &"wood") == 4 and HouseNeeds.room({&"wood": 3}, &"wood") == 1, "4 wood")
	_check(HouseNeeds.room({}, &"water") == 4 and HouseNeeds.room({&"water": 3, &"carrot": 4}, &"water") == 1, "4 water, apart from food")
	_check(HouseNeeds.room({}, &"stone") == 0, "no stone at home")
	_check(HouseNeeds.kinds({&"carrot": 2, &"wood": 3, &"egg": 0, &"berries": 1}) == [&"berries", &"carrot"], "kinds count food only")


func _test_wanted() -> void:
	var host := _host(3)
	var w := host.world
	var house := _house(host)
	w.fixture_set_stock(&"berries", 20)
	w.fixture_set_stock(&"carrot", 30)
	w.fixture_set_stock(&"wood", 20)
	w.fixture_set_stock(&"water", 0)
	_check(HouseNeeds.wanted(w, house) == &"wood", "no wood at home: wood first")
	house.pantry = {&"wood": 1}
	_check(HouseNeeds.wanted(w, house) == &"carrot", "then a missing kind, the yard's most plentiful (%s)" % HouseNeeds.wanted(w, house))
	house.pantry = {&"wood": 1, &"carrot": 3}
	_check(HouseNeeds.wanted(w, house) == &"berries", "then the next missing kind")
	house.pantry = {&"wood": 1, &"carrot": 3, &"berries": 1}
	_check(HouseNeeds.wanted(w, house) == &"berries", "then the smallest kind")
	house.pantry = {&"wood": 1, &"carrot": 4, &"berries": 4}
	_check(HouseNeeds.wanted(w, house) == &"wood", "then wood up to 4 when the yard has spare")
	w.fixture_set_stock(&"wood", HouseNeeds.WOOD_SPARE)
	_check(HouseNeeds.wanted(w, house) == &"", "builders keep the last 10 wood")
	# Water (M18): first when the house has none, topped up before wood when the yard has spare.
	w.fixture_set_stock(&"water", 20)
	house.pantry = {}
	_check(HouseNeeds.wanted(w, house) == &"wood", "wood still first")
	house.pantry = {&"wood": 1}
	_check(HouseNeeds.wanted(w, house) == &"water", "then water, before food")
	house.pantry = {&"water": 1, &"wood": 1, &"carrot": 4, &"berries": 4}
	w.fixture_set_stock(&"wood", 20)
	_check(HouseNeeds.wanted(w, house) == &"water", "top up water first")
	w.fixture_set_stock(&"water", HouseNeeds.water_spare(w, w.first_town()))
	_check(HouseNeeds.wanted(w, house) == &"wood", "the yard keeps a dawn's water for the camp and pens")
	host.free()


# --- mood ---

func _test_scores() -> void:
	var host := _host(4)
	var w := host.world
	var house := _house(host)
	var wk: Worker = w.workers[house.residents[0]]
	var homeless: Worker = w.workers.values().filter(func(x: Worker) -> bool: return x.home < 0)[0]
	house.warm = true
	_check(HouseNeeds.score(HouseNeeds.parts_for(w, wk, {house.id: 1})) == 70, "housed, fed, warm, one kind = 70")
	_check(HouseNeeds.score(HouseNeeds.parts_for(w, wk, {house.id: 4})) == 100, "four kinds = 100")
	_check(HouseNeeds.score(HouseNeeds.parts_for(w, wk, {house.id: 3})) == 90, "three kinds = 90")
	house.warm = false
	_check(HouseNeeds.score(HouseNeeds.parts_for(w, wk, {})) == 50, "a cold house = 50")
	house.warm = true
	wk.hunger_days = 1
	_check(HouseNeeds.score(HouseNeeds.parts_for(w, wk, {})) == 20, "hungry in a warm house = 20")
	wk.hunger_days = 0
	wk.thirst_days = 1
	_check(HouseNeeds.score(HouseNeeds.parts_for(w, wk, {})) == 20, "thirsty in a warm house = 20")
	wk.thirst_days = 0
	_check(HouseNeeds.score(HouseNeeds.parts_for(w, homeless, {})) == 20, "homeless (the cold camp) = 20")
	homeless.mood_parts = HouseNeeds.parts_for(w, homeless, {})
	_check(HouseNeeds.leave_reason(homeless) == &"homeless", "the worst part names the cause (%s)" % HouseNeeds.leave_reason(homeless))
	_check(HouseNeeds.arrivals_for(20) == 1 and HouseNeeds.arrivals_for(74.9) == 1 and HouseNeeds.arrivals_for(75) == 2 \
		and HouseNeeds.arrivals_for(89) == 2 and HouseNeeds.arrivals_for(90) == 3 and HouseNeeds.arrivals_for(100) == 3, "arrival bands 1/2/3 at 75 and 90")
	_check(HouseNeeds.next_band(40) == 75 and HouseNeeds.next_band(80) == 90 and HouseNeeds.next_band(95) == -1, "next band")
	host.free()


# --- shopping ---

func _test_shopping() -> void:
	var host := _host(5)
	var w := host.world
	var house := _house(host)
	_check(house.residents.size() == 2, "two residents (%d)" % house.residents.size())
	w.fixture_set_stock(&"carrot", 20)  # more wanted than two loads: the once-a-night rule matters
	w.fixture_set_stock(&"water", 0)  # water has its own test
	var shop := []
	host.event_emitted.connect(func(ev: Dictionary) -> void:
		if ev.type == &"JobTaken" and ev.kind == Job.Kind.SHOP:
			shop.append(ev))
	var stocked := _count(host, &"PantryStocked")
	host.advance_ticks(w.night_start() - w.time_of_day() - 1)
	_check(shop.is_empty(), "nobody fetches during the day")
	host.advance_ticks(w.ticks_per_day - w.time_of_day() - 1)  # to the end of the night
	var by_worker := {}
	for ev: Dictionary in shop:
		by_worker[ev.worker_id] = by_worker.get(ev.worker_id, 0) + 1
	_check(by_worker.size() == 2 and by_worker.values().all(func(n: int) -> bool: return n == 1), "each resident fetches once a night (%s)" % [by_worker])
	_check(shop.all(func(ev: Dictionary) -> bool: return ev.building_id == house.id), "for their own house")
	_check(stocked.size() == 2, "two loads stocked (%d)" % stocked.size())
	_check(int(house.pantry.get(&"wood", 0)) > 0 and HouseNeeds.food_in(house.pantry) > 0, "wood and food at home: %s" % [house.pantry])
	_check(shop[0].item == &"wood" and shop[1].item == &"berries", "wood first, then food (%s, %s)" % [shop[0].item, shop[1].item])
	var homeless_shopped := shop.any(func(ev: Dictionary) -> bool: return (w.workers[ev.worker_id] as Worker).home < 0)
	_check(not homeless_shopped, "the homeless don't fetch")
	# Switched off: nobody fetches.
	HouseNeeds.enabled = false
	shop.clear()
	host.advance_ticks(DAY)
	_check(shop.is_empty(), "needs off: no trips")
	HouseNeeds.enabled = true
	host.free()


# --- heat ---

func _test_heat() -> void:
	var host := _host(6)
	var w := host.world
	var house := _house(host)
	w.fixture_set_stock(&"wood", 0)  # nothing to fetch: the pantry is all there is
	house.pantry = {&"wood": 1}
	var heated := _count(host, &"HouseHeated")
	var cold := _count(host, &"HouseCold")
	_to_dawn(host)
	_check(heated.size() == 1 and heated[0].burned == 1 and house.pantry.get(&"wood", 0) == 0 and house.heat_nights == 1 and house.warm,
		"dawn 1: the log burns, one night banked (%s)" % [heated])
	_to_dawn(host)
	_check(heated.size() == 2 and heated[1].burned == 0 and house.heat_nights == 0 and house.warm, "dawn 2: the banked night")
	_to_dawn(host)
	_check(cold.size() == 1 and not house.warm, "dawn 3: no wood, cold (%d)" % cold.size())
	var wk: Worker = w.workers[house.residents[0]]
	_check(wk.mood_parts.any(func(p: Array) -> bool: return p[0] == &"cold"), "residents feel the cold: %s" % [wk.mood_parts])
	var empty := _house(host)  # nobody in it yet? (beds fill at once: check an empty one only if any)
	if empty.residents.is_empty():
		_to_dawn(host)
		_check(not heated.any(func(ev: Dictionary) -> bool: return ev.building_id == empty.id), "an empty house burns nothing")
	host.free()


func _test_pantry_meals() -> void:
	HouseNeeds.enabled = true
	var host := _host(7)
	var w := host.world
	var town := w.first_town()
	var house := _house(host)
	house.pantry = {&"carrot": 1, &"egg": 3, &"wood": 2}
	w.fixture_set_stock(&"berries", 0)  # nothing to fetch: the pantry is what they have
	w.fixture_set_stock(&"wood", 0)
	var ate := _count(host, &"WorkerAte")
	var hungry := _count(host, &"WorkerHungry")
	host.advance_ticks(w.night_start() - w.time_of_day() + 10)
	var before := house.pantry.duplicate()  # after the nightfall trips
	_to_dawn(host)
	var at_home := ate.filter(func(ev: Dictionary) -> bool: return ev.has("building_id"))
	_check(at_home.size() == 2 and at_home.all(func(ev: Dictionary) -> bool: return ev.building_id == house.id), "both residents eat at home (%d)" % at_home.size())
	_check(at_home[0].item == &"egg", "the kind held most first (%s)" % at_home[0].item)
	_check(HouseNeeds.food_in(house.pantry) == HouseNeeds.food_in(before) - 2, "pantry down by 2")
	_check(ate.size() == 2 and hungry.size() == town.worker_ids.size() - 2, "a pantry feeds only its own house (%d hungry)" % hungry.size())
	var wk: Worker = w.workers[house.residents[0]]
	_check(wk.mood_parts.any(func(p: Array) -> bool: return p[0] == &"variety"), "two kinds at home: a variety part %s" % [wk.mood_parts])
	_check(HouseNeeds.pantry_food(w, town) == HouseNeeds.food_in(house.pantry), "pantry food counts for newcomers")
	host.free()


func _test_pantry_water() -> void:
	var host := _host(8)
	var w := host.world
	var town := w.first_town()
	var house := _house(host)
	w.fixture_set_stock(&"water", 20)
	w.fixture_set_stock(&"wood", 20)
	var shop := []
	host.event_emitted.connect(func(ev: Dictionary) -> void:
		if ev.type == &"JobTaken" and ev.kind == Job.Kind.SHOP and ev.building_id == house.id:
			shop.append(ev))
	host.advance_ticks(w.night_start() - w.time_of_day() + 40)
	_check(shop.size() == 2 and shop[0].item == &"wood" and shop[1].item == &"water", "nightfall: wood, then water (%s)" % [shop.map(func(e: Dictionary) -> StringName: return e.item)])
	_check(int(house.pantry.get(&"water", 0)) == HouseNeeds.WATER_CAP, "a load fills the 4 water (%s)" % [house.pantry])
	var drank := _count(host, &"WorkerDrank")
	var yard_before := town.amount(&"water")
	_to_dawn(host)
	var at_home := drank.filter(func(ev: Dictionary) -> bool: return ev.has("building_id"))
	_check(at_home.size() == 2 and at_home.all(func(ev: Dictionary) -> bool: return ev.building_id == house.id), "both residents drink at home (%d)" % at_home.size())
	_check(int(house.pantry.get(&"water", 0)) == HouseNeeds.WATER_CAP - 2, "pantry water down by 2")
	_check(drank.size() - at_home.size() == town.worker_ids.size() - 2 and town.amount(&"water") == yard_before - (town.worker_ids.size() - 2),
		"the others drink from the yard (%d)" % (drank.size() - at_home.size()))
	_check(HouseNeeds.pantry_water(w, town) == int(house.pantry.get(&"water", 0)) and HouseNeeds.town_water(w, town) == town.amount(&"water") + HouseNeeds.pantry_water(w, town),
		"pantry water counts for newcomers")
	w.fixture_set_stock(&"water", 0)
	house.pantry = {&"water": 2}
	var thirsty := _count(host, &"WorkerThirsty")
	_to_dawn(host)
	var house_thirsty := thirsty.filter(func(ev: Dictionary) -> bool: return house.residents.has(ev.worker_id))
	_check(house_thirsty.is_empty() and thirsty.size() == town.worker_ids.size() - 2, "a dry yard: only the house drinks (%d thirsty)" % thirsty.size())
	host.free()


# --- leaving and arrivals ---

func _test_leaving() -> void:
	var host := _host(8)
	var w := host.world
	var town := w.first_town()
	_houses(host, 3)
	w.fixture_set_stock(&"wood", 0)  # cold houses: unhappy (50) but staying
	w.fixture_set_stock(&"water", 100)
	w.fixture_set_stock(&"berries", 60)
	for b: Building in w.buildings.values():
		b.pantry.clear()
	var leaving := _count(host, &"WorkerLeaving")
	for d in 4:
		_to_dawn(host)
	var housed := town.worker_ids.filter(func(id: int) -> bool: return (w.workers[id] as Worker).home >= 0)
	_check(housed.all(func(id: int) -> bool: return (w.workers[id] as Worker).mood == 50), "cold, fed houses: mood 50")
	_check(leaving.is_empty(), "mood 50 stays (%d left)" % leaving.size())
	# A low streak resets when the mood recovers.
	var wk: Worker = w.workers[housed[0]]
	wk.low_mood_days = 2  # fixture
	_to_dawn(host)
	_check(wk.low_mood_days == 0, "a good dawn resets the streak")
	# Starving: 3 dawns below 30, then gone with reason hungry.
	w.fixture_set_stock(&"berries", 0)
	for b: Building in w.buildings.values():
		b.pantry.clear()
	_to_dawn(host)
	_to_dawn(host)
	_check(leaving.is_empty(), "two unhappy dawns: still here")
	var pop := town.worker_ids.size()
	_to_dawn(host)
	_check(leaving.size() == pop and leaving.all(func(ev: Dictionary) -> bool: return ev.reason == &"hungry"), "third unhappy dawn: all leave, hungry (%s)" % [leaving.map(func(e: Dictionary) -> StringName: return e.reason)])
	host.free()


func _test_arrivals() -> void:
	var host := _host(9)
	var w := host.world
	var town := w.first_town()
	_houses(host, 6)
	w.fixture_set_stock(&"berries", 60)
	w.fixture_set_stock(&"water", 50)
	w.fixture_set_stock(&"wood", 40)
	var arrived := _count(host, &"WorkerArrived")
	var skipped := _count(host, &"ArrivalSkipped")
	var founders := town.worker_ids.duplicate()
	_to_dawn(host)
	var moods: Array = founders.map(func(id: int) -> int: return (w.workers[id] as Worker).mood)
	_check(moods.all(func(m: int) -> bool: return m == 70), "housed, fed, warm founders: 70 (%s)" % [moods])
	_check(arrived.size() == 1 and skipped.is_empty(), "mood 70: 1 newcomer (%d)" % arrived.size())
	# Variety lifts the town: every pantry with 3 kinds -> 90 -> 3 a day.
	for b: Building in w.buildings.values():
		if HouseNeeds.is_house(b):
			b.pantry = {&"carrot": 3, &"egg": 3, &"corn": 3, &"wood": 2}
	arrived.clear()
	_to_dawn(host)
	var founder_mood: float = founders.map(func(id: int) -> int: return (w.workers[id] as Worker).mood).reduce(func(a: int, b: int) -> int: return a + b, 0) / float(founders.size())
	_check(founder_mood >= 90 and arrived.size() >= 2, "variety: %d newcomers (founders at mood %.0f)" % [arrived.size(), founder_mood])
	# Beds run out mid-dawn: the second check stops it quietly.
	host.free()
	var h2 := _host(9)
	var w2 := h2.world
	_houses(h2, 3)  # 6 beds for 5
	w2.fixture_set_stock(&"berries", 60)
	w2.fixture_set_stock(&"water", 50)
	w2.fixture_set_stock(&"wood", 40)
	var arrived2 := _count(h2, &"WorkerArrived")
	var skipped2 := _count(h2, &"ArrivalSkipped")
	_to_dawn(h2)
	_check(arrived2.size() == 1 and skipped2.is_empty(), "one bed left: 1 newcomer, no report (%d, %d)" % [arrived2.size(), skipped2.size()])
	_check(DaySystem.arrival_block(w2, w2.first_town()).get("reason", &"") == &"no_bed", "then no bed")
	h2.free()


func _test_work_bonus() -> void:
	var wk := Worker.new(1, 1, "Ada", Color.WHITE, Vector2i.ZERO)
	wk.home = 3
	wk.mood = 79
	_check(wk.work_ticks(10, 1.0) == 10, "mood 79: normal speed")
	wk.mood = 80
	_check(wk.work_ticks(10, 1.0) == 9, "mood 80: 10% faster")


# --- saves ---

func _test_saves() -> void:
	var host := _host(10)
	var w := host.world
	var town := w.first_town()
	var house := _house(host)
	house.pantry = {&"corn": 3, &"wood": 2}
	house.heat_nights = 1
	house.warm = false
	var wk: Worker = w.workers[house.residents[0]]
	wk.mood = 64
	wk.mood_parts = [[&"fed", 10], [&"cold", -10]]
	wk.low_mood_days = 1
	wk.shop_day = 3
	town.goal_step = GoalSystem.index_of(&"S_harvest")
	var data := JSON.parse_string(JSON.stringify(host.save_state())) as Dictionary
	_check(int(data.version) >= 8, "saves are version 8+")
	var back := LocalHost.new()
	_check(back.load_state(data.duplicate(true)), "v8 loads")
	var bh: Building = back.world.buildings[house.id]
	var bw: Worker = back.world.workers[wk.id]
	_check(bh.pantry == {&"corn": 3, &"wood": 2} and bh.heat_nights == 1 and not bh.warm, "house needs survive (%s)" % [bh.pantry])
	_check(bw.mood == 64 and bw.low_mood_days == 1 and bw.shop_day == 3 and bw.mood_parts == [[&"fed", 10], [&"cold", -10]], "mood survives (%s)" % [bw.mood_parts])
	_check(back.world.first_town().goal_step == GoalSystem.index_of(&"S_harvest"), "v8 goal step unchanged")
	# A v7 save: no pantry or mood; the goal step after the Farmhouse moves up one.
	for b: Dictionary in data.buildings:
		for k in ["pantry", "heat_nights", "warm"]:
			b.erase(k)
	for d: Dictionary in data.workers:
		for k in ["mood", "mood_parts", "low_mood_days", "shop_day"]:
			d.erase(k)
		if int(d.id) == wk.id:
			d.homeless_days = 2
	data.version = 7
	(data.towns[0] as Dictionary).goal_step = GoalSystem.OLD_V10_IDS.find(&"S_harvest") - 1  # S_harvest's v7 index
	(data.towns[0] as Dictionary).erase("goal_id")
	var old := LocalHost.new()
	_check(old.load_state(data), "a v7 save loads")
	var oh: Building = old.world.buildings[house.id]
	var ow: Worker = old.world.workers[wk.id]
	_check(oh.pantry.is_empty() and oh.warm and ow.mood == HouseNeeds.START_MOOD, "old houses start empty and warm, mood 50")
	_check(ow.low_mood_days == 2, "the old countdown is kept (%d)" % ow.low_mood_days)
	_check(old.world.first_town().goal_step == GoalSystem.index_of(&"S_harvest"), "v7 goal step shifted past the new step (%d)" % old.world.first_town().goal_step)
	old.free()
	back.free()
	host.free()


func _test_demolish() -> void:
	var host := _host(11)
	var w := host.world
	var house := _house(host)
	house.pantry = {&"carrot": 2, &"wood": 1}
	var door := house.door_cell()
	_cmd(host, {type = &"Demolish", building_id = house.id})
	var pile: Pile = w.piles.get(door)
	_check(pile != null and pile.items.get(&"carrot", 0) == 2 and pile.items.get(&"wood", 0) >= 1, "the pantry drops as a pile")
	host.free()


# --- UI ---

func _test_ui() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(3)
	var host: LocalHost = main.get_node("LocalHost")
	var w := host.world
	w.speed = 0
	var town := w.first_town()
	var tools: ToolController = main.get_node("Tools")
	var panel: BuildingPanel = main.get_node("UI/BuildingPanel")
	var house := _house(host)
	house.pantry = {&"carrot": 2, &"egg": 1, &"wood": 1}
	_to_dawn(host)
	tools.select(house.id)
	await _frames(2)
	var status: Label = panel.get_node("%Status")
	var goods: Label = panel.get_node("%Goods")
	var list: StorageList = panel.get_node("%StorageList")
	_check(status.text == "Mood %d" % HouseNeeds.house_mood(w, house), "house panel: mood (%s)" % status.text)
	var tip_of := func(id: String) -> String: return (panel.get_node("%Needs/Need_" + id) as Control).tooltip_text
	_check(tip_of.call("variety").contains("Food kinds") or tip_of.call("variety").contains("No food at home"), "house panel: variety line (%s)" % tip_of.call("variety"))
	_check(tip_of.call("heat").begins_with("Wood for") or tip_of.call("heat").begins_with("Cold"), "house panel: heat line (%s)" % tip_of.call("heat"))
	_check(tip_of.call("water").begins_with("Water "), "house panel: water count (%s)" % tip_of.call("water"))
	_check(not goods.visible, "needs row replaces the text lines")
	_check(list.visible, "house panel: the pantry list")
	var goals: Control = main.get_node("UI/GoalsPanel")
	_check(not goals.visible or not panel.get_global_rect().intersects(goals.get_global_rect()), "house panel clear of the goals")
	# Worker panel: mood line with parts.
	var wk: Worker = w.workers[house.residents[0]]
	var text := WorkerPanel.mood_text(wk)
	_check(text.begins_with("Mood %d: fed +10" % wk.mood), "worker mood line (%s)" % text)
	wk.mood = 20
	wk.low_mood_days = 1
	_check(WorkerPanel.mood_text(wk).ends_with("Unhappy: leaves in 2 days"), "countdown line (%s)" % WorkerPanel.mood_text(wk))
	# Top bar.
	var line := TopBar.mood_line(w, town)
	_check(line.begins_with("Mood %d:" % roundi(HouseNeeds.town_mood(w, town))) and line.contains("a day"), "top bar mood line (%s)" % line)
	# Needs row: in the house panel only, icons tinted red (missing) / green (met); no map badges.
	var needs: GridContainer = panel.get_node("%Needs")
	var tints := func() -> Dictionary:
		var out := {}
		for c in needs.get_children():
			var icon: TextureRect = c.get_node("Icon")
			out[String(c.name).trim_prefix("Need_")] = "met" if icon.modulate == BuildingPanel.NEED_MET \
				else ("missing" if icon.modulate == BuildingPanel.NEED_MISSING else "untinted")
		return out
	house.pantry = {}
	house.heat_nights = 0
	host.submit({type = &"DebugGrant", items = {&"wood": 1}})
	host.advance_ticks(0)
	await _frames(2)
	_check(needs.visible, "house panel: needs row")
	var bare_tints: Dictionary = tints.call()
	_check(bare_tints == {"water": "missing", "food": "missing", "heat": "missing", "variety": "missing"}, "bare house: needs red (%s)" % bare_tints)
	_check((needs.get_node("Need_food/Label") as Label).theme_type_variation == &"LabelWarn", "missing need label warns")
	house.pantry = {&"wood": 1, &"egg": 1, &"carrot": 1, &"water": 2}
	host.submit({type = &"DebugGrant", items = {&"wood": 1}})
	host.advance_ticks(0)
	await _frames(2)
	var full_tints: Dictionary = tints.call()
	_check(full_tints == {"water": "met", "food": "met", "heat": "met", "variety": "met"}, "stocked house: needs green (%s)" % full_tints)
	_check(HouseView.needs_smoke(house), "stocked: smoke at night")
	_check(not (load("res://view/house_view.gd") as GDScript).source_code.contains("draw_texture"), "no need icons over the house sprite")
	# Goal step: right after the Farmhouse; progress = the happiest house.
	_check(GoalSystem.index_of(&"S_happy") == GoalSystem.index_of(&"S_farmhouse") + 1, "the mood step follows the Farmhouse")
	var step: Dictionary = GoalSystem.STEPS[GoalSystem.index_of(&"S_happy")]
	_check(GoalSystem.progress(w, town, step) == HouseNeeds.house_mood(w, house), "progress = best house mood")
	town.goal_step = GoalSystem.index_of(&"S_happy")
	host.submit({type = &"DebugGrant", items = {&"wood": 1}})
	host.advance_ticks(0)
	await _frames(2)
	var built: Label = goals.get_node("%Built")
	_check(built.text.begins_with("Mood "), "goals panel counts mood (%s)" % built.text)
	main.queue_free()
	await _frames(1)
