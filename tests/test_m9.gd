extends SceneTree
## M9 checks: water and the well. Data (water item, well def, start water), drawing water at a
## well with CRAFT jobs, the reserve cap and full storage, drinking at dawn, thirst emigration,
## immigration needing water, conservation, save/load, and the HUD and panels.
## Run: godot --headless --path . -s tests/test_m9.gd

const DAY := 360

var _failures: Array[String] = []


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame  # nodes added from here on get _ready() right away
	_test_defs()
	_test_draw()
	_test_reserve_and_full()
	_test_draw_save_load()
	_test_drinking()
	_test_thirst_leaves()
	_test_immigration_needs_water()
	_test_thirst_saved()
	_test_conservation_over_days()
	await _test_ui()
	for f in _failures:
		printerr("FAIL: " + f)
	print("M9 tests: %s" % ("PASS" if _failures.is_empty() else "%d failed" % _failures.size()))
	quit(0 if _failures.is_empty() else 1)


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures.append(what)


func _test_defs() -> void:
	var water := Defs.item(&"water")
	_check(water.has_tag(&"drink") and not water.has_tag(&"food"), "water is a drink, not food")
	var well := Defs.building(&"well")
	var recipe := well.get_component(RecipeComponent) as RecipeComponent
	_check(well.get_component(WorkplaceComponent) != null, "well is a workplace")
	_check(recipe != null and recipe.inputs.is_empty() and recipe.output == &"water" and recipe.output_qty == 4,
		"well recipe: no inputs, 4 water")
	_check(recipe != null and recipe.keep_per_head > 0, "well stops at a per-villager reserve")
	_check(well.cost.keys() == [&"wood"], "well costs wood only (%s)" % [well.cost])
	_check(well.footprint == Vector2i(1, 2) and well.category == &"water", "well is 1x2 under Water")


# --- helpers (same shapes as test_m3) ---

func _host(map_seed: int) -> LocalHost:
	var host := LocalHost.new()
	host.new_game(map_seed)
	return host


func _cmd(host: LocalHost, cmd: Dictionary) -> int:
	var id := host.world.peek_id()
	host.submit(cmd)
	host.advance_ticks(0)
	return id


func _debug_place(host: LocalHost, def_id: StringName, reserved: Dictionary) -> Building:
	var spot: Variant = DevSpawner.best_spot(host.world, def_id, reserved)
	if spot == null:
		_check(false, "no spot for %s" % def_id)
		return null
	return host.world.buildings.get(_cmd(host, {type = &"DebugPlaceBuilding", def_id = def_id, cell = spot}))


func _set_stock(host: LocalHost, item: StringName, qty: int) -> void:
	var w := host.world
	var camp: Building = w.buildings[w.first_town().hub_id]
	camp.storage[item] = qty  # fixture
	if qty == 0:
		camp.storage.erase(item)
	w.first_town().recompute(w)


func _count(host: LocalHost, type: StringName) -> Array:
	var seen := []
	host.event_emitted.connect(func(ev: Dictionary) -> void:
		if ev.type == type:
			seen.append(ev))
	return seen


## Water drawn so far must sit in storage, in someone's hands or in a pile.
func _water_everywhere(w: WorldState) -> int:
	var total := w.first_town().amount(&"water")
	for worker: Worker in w.workers.values():
		if worker.carry_item == &"water":
			total += worker.carry_qty
	for pile: Pile in w.piles.values():
		total += pile.items.get(&"water", 0)
	return total


func _well_with_worker(host: LocalHost) -> Building:
	var well := _debug_place(host, &"well", {})
	_cmd(host, {type = &"AssignWorker", building_id = well.id})
	return well


# --- drawing water ---

func _test_draw() -> void:
	var host := _host(1)
	var w := host.world
	_set_stock(host, &"water", 0)
	var crafted := _count(host, &"CraftCompleted")
	var well := _well_with_worker(host)
	_check(well.workers.size() == 1, "one worker on the well")
	_check(JobSystem.has_work(w, well), "a well with room and no water has work")
	host.advance_ticks(90)
	_check(crafted.size() >= 1, "water drawn within 90 ticks (%d trips)" % crafted.size())
	_check(crafted.all(func(ev: Dictionary) -> bool: return ev.item == &"water" and ev.qty == 4), "each trip draws 4 water")
	_check(w.first_town().amount(&"water") >= 4, "water reached storage (%d)" % w.first_town().amount(&"water"))
	var drawn: int = crafted.reduce(func(acc: int, ev: Dictionary) -> int: return acc + ev.qty, 0)
	_check(_water_everywhere(w) == drawn, "water conserved: drawn %d, found %d" % [drawn, _water_everywhere(w)])
	host.free()


func _test_reserve_and_full() -> void:
	# Reserve: 5 villagers x 4 = 20 (keep_min 20). The carrier stops once the town holds it.
	var host := _host(2)
	var w := host.world
	_set_stock(host, &"water", 0)
	var well := _well_with_worker(host)
	host.advance_ticks(w.night_start() - w.tick - 1)
	var water := w.first_town().amount(&"water")
	_check(water >= 20 and water <= 24, "stops at the reserve, one load over at most (%d)" % water)
	_check(not JobSystem.has_work(w, well), "no work once the reserve is met")
	_check(ProductionSystem.status(w, well).begins_with("Enough water stored"), "status: %s" % ProductionSystem.status(w, well))
	host.free()

	# Full storage: nothing is drawn and nothing is dropped.
	host = _host(3)
	w = host.world
	_set_stock(host, &"water", 0)
	var camp: Building = w.buildings[w.first_town().hub_id]
	_set_stock(host, &"wood", camp.def().get_component(StorageComponent).capacity - camp.stored_total() + camp.storage.get(&"wood", 0))
	_check(camp.free_capacity() == 0, "fixture: camp is full")
	var crafted := _count(host, &"CraftCompleted")
	well = _well_with_worker(host)
	host.advance_ticks(100)
	_check(crafted.is_empty(), "no water drawn with storage full (%d)" % crafted.size())
	_check(w.piles.values().all(func(p: Pile) -> bool: return not p.items.has(&"water")), "no water piles")
	_check(ProductionSystem.status(w, well) == "Storage full", "status: %s" % ProductionSystem.status(w, well))
	host.free()


# --- drinking and thirst ---

func _test_drinking() -> void:
	_check(WorldState.START_STOCK.get(&"water", 0) == 20, "new games start with 20 water")
	var host := _host(5)
	var w := host.world
	var town := w.first_town()
	var drank := _count(host, &"WorkerDrank")
	host.advance_ticks(DAY)
	_check(drank.size() == 5, "5 drinks at the rollover (%d)" % drank.size())
	_check(town.amount(&"water") == 15, "water down by 5 (%d)" % town.amount(&"water"))
	_check(w.workers.values().all(func(x: Worker) -> bool: return x.thirst_days == 0), "nobody thirsty")
	_check(town.food() == 25, "food still eaten as before (%d)" % town.food())
	host.free()


func _test_thirst_leaves() -> void:
	var host := _host(6)
	var w := host.world
	var town := w.first_town()
	var reserved := {}
	for i in 3:
		_debug_place(host, &"house", reserved)  # beds, so nobody leaves homeless first
	_set_stock(host, &"water", 2)
	var leaving := _count(host, &"WorkerLeaving")
	host.advance_ticks(DAY)
	var thirsty := w.workers.values().filter(func(x: Worker) -> bool: return x.thirst_days == 1).size()
	_check(thirsty == 3, "the 3 without water went thirsty (%d)" % thirsty)
	_check(town.amount(&"water") == 0, "the 2 water were drunk")
	host.advance_ticks(DAY)
	_check(leaving.size() == 3, "thirsty twice -> 3 leave (%d)" % leaving.size())
	_check(leaving.all(func(ev: Dictionary) -> bool: return ev.reason == &"thirsty"), "reason: thirsty")
	_check(town.worker_ids.size() == 2, "2 stay (%d)" % town.worker_ids.size())
	host.free()


func _test_immigration_needs_water() -> void:
	var host := _host(7)
	var w := host.world
	var town := w.first_town()
	var reserved := {}
	for i in 4:
		_debug_place(host, &"house", reserved)
	_set_stock(host, &"berries", 100)
	_set_stock(host, &"water", 14)  # 5 drink -> 9 left, under 2 x 5
	var arrived := _count(host, &"WorkerArrived")
	host.advance_ticks(DAY)
	_check(arrived.is_empty(), "no immigrant without 2 water per head (%d)" % arrived.size())
	_set_stock(host, &"water", 100)
	host.advance_ticks(DAY)
	_check(arrived.size() == 1, "an immigrant once there is water (%d)" % arrived.size())
	host.free()


func _test_thirst_saved() -> void:
	var host := _host(8)
	var first: Worker = host.world.workers.values()[0]
	first.thirst_days = 1  # fixture
	var data := host.save_state()
	var back := LocalHost.new()
	_check(back.load_state(data), "save with thirst loads")
	_check((back.world.workers[first.id] as Worker).thirst_days == 1, "thirst_days survives save/load")
	for d: Dictionary in data.workers:
		d.erase("thirst_days")  # a save from before M9
	var old := LocalHost.new()
	_check(old.load_state(data), "a save without thirst_days loads")
	_check(old.world.workers.values().all(func(x: Worker) -> bool: return x.thirst_days == 0), "old saves start unthirsty")
	host.free()
	back.free()
	old.free()


func _test_conservation_over_days() -> void:
	var host := _host(9)
	var w := host.world
	var crafted := _count(host, &"CraftCompleted")
	var drank := _count(host, &"WorkerDrank")
	_well_with_worker(host)
	host.advance_ticks(DAY * 3)
	var drawn: int = crafted.reduce(func(acc: int, ev: Dictionary) -> int: return acc + ev.qty, 0)
	_check(drawn > 0 and drank.size() == 15, "3 days: drew %d, %d drinks" % [drawn, drank.size()])
	_check(20 + drawn - drank.size() == _water_everywhere(w),
		"water conserved over 3 days: 20 + %d - %d == %d" % [drawn, drank.size(), _water_everywhere(w)])
	host.free()


# --- HUD and panels ---

func _test_ui() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(3)
	var host: LocalHost = main.get_node("LocalHost")
	var w := host.world
	var tools: ToolController = main.get_node("Tools")
	var ui := main.get_node("UI")
	var bar: Control = ui.get_node("TopBar")
	var stock: Label = bar.get_node("%Stock")
	w.speed = 0
	var water_amount: Label = bar.get_node("%Chips/Chip_water/Amount")
	_check(water_amount.text == "20", "top bar shows water (%s)" % water_amount.text)
	var reserved := {}
	for i in 3:
		_debug_place(host, &"house", reserved)  # beds for all, so only water can warn
	host.advance_ticks(1)
	await _frames(2)
	_check(w.first_town().homeless_count(w) == 0, "fixture: nobody homeless")
	_check(stock.theme_type_variation == &"HudLabel", "no warning with water for everyone")
	_check(bar.size.x <= 640.0 and stock.get_minimum_size().x + stock.global_position.x <= 640.0,
		"top bar still fits 640 px (bar %s, stock ends at %s)" % [bar.size.x, stock.get_minimum_size().x + stock.global_position.x])
	_set_stock(host, &"water", 3)
	host.submit({type = &"DebugGrant", items = {&"wood": 1}})  # a real event marks the bar dirty
	host.advance_ticks(0)
	await _frames(2)
	_check(stock.theme_type_variation == &"HudWarn", "warns when water won't cover the next dawn (3 for 5)")

	# Thirst on the worker panel, after a dawn with too little water.
	_set_stock(host, &"water", 0)
	w.speed = 1
	host.advance_ticks(w.ticks_per_day - w.time_of_day())
	w.speed = 0
	var thirsty: Worker = w.workers.values().filter(func(x: Worker) -> bool: return x.thirst_days > 0)[0]
	tools.select_worker(thirsty.id)
	await _frames(3)
	var needs: Label = ui.get_node("WorkerPanel").get_node("%Needs")
	_check(needs.text.begins_with("Thirsty") and needs.theme_type_variation == &"LabelWarn", "worker panel shows thirst (%s)" % needs.text)
	tools.select_worker(-1)

	# Well panel status.
	var well := _debug_place(host, &"well", {})
	tools.select(well.id)
	await _frames(3)
	var status: Label = ui.get_node("BuildingPanel").get_node("%Status")
	_check(status.text == "No workers", "well panel status without workers (%s)" % status.text)
	_cmd(host, {type = &"AssignWorker", building_id = well.id})
	await _frames(3)
	_check(status.text == "Making water", "well panel status with a worker (%s)" % status.text)
	tools.select(-1)
	main.queue_free()
	await _frames(1)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _test_draw_save_load() -> void:
	var host := _host(4)
	_set_stock(host, &"water", 0)
	_well_with_worker(host)
	host.advance_ticks(30)
	var back := LocalHost.new()
	_check(back.load_state(host.save_state()), "save mid-draw loads")
	var before := back.world.first_town().amount(&"water")
	back.advance_ticks(120)
	_check(back.world.first_town().amount(&"water") > before, "the loaded well keeps drawing (%d -> %d)" % [before, back.world.first_town().amount(&"water")])
	host.free()
	back.free()
