extends SceneTree
## M11 checks: animals and ranches. Egg/milk food, chicken/cow defs, Chicken Coop and Cow
## Pasture pens (fence stamp, gate door), founding pair, dawn drink/produce/breed, thirst and
## losses, the rancher's TEND jobs (fill the trough, collect products), eggs as food, the
## well's reserve counting animals, saves v3, and the UI.
## Run: godot --headless --path . -s tests/test_m11.gd

const DAY := 360

var _failures: Array[String] = []


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame  # nodes added from here on get _ready() right away
	_test_defs()
	_test_founding_pair()
	_test_dawn()
	_test_neglect()
	_test_tending()
	_test_eggs_are_food()
	_test_well_reserve()
	_test_save()
	await _test_ui()
	for f in _failures:
		printerr("FAIL: " + f)
	print("M11 tests: %s" % ("PASS" if _failures.is_empty() else "%d failed" % _failures.size()))
	quit(0 if _failures.is_empty() else 1)


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures.append(what)


# --- helpers ---

func _host(map_seed: int) -> LocalHost:
	var host := LocalHost.new()
	host.new_game(map_seed)
	return host


func _cmd(host: LocalHost, cmd: Dictionary) -> int:
	var id := host.world.peek_id()
	host.submit(cmd)
	host.advance_ticks(0)
	return id


func _debug_place(host: LocalHost, def_id: StringName, reserved: Dictionary = {}) -> Building:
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


## Advances to just after the next dawn rollover.
func _to_dawn(host: LocalHost) -> void:
	var w := host.world
	host.advance_ticks(w.ticks_per_day - w.time_of_day())


func _count(host: LocalHost, type: StringName) -> Array:
	var seen := []
	host.event_emitted.connect(func(ev: Dictionary) -> void:
		if ev.type == type: seen.append(ev))
	return seen


func _carried(w: WorldState, item: StringName) -> int:
	var n := 0
	for x: Worker in w.workers.values():
		if x.carry_item == item:
			n += x.carry_qty
	return n


func _piled(w: WorldState, item: StringName) -> int:
	var n := 0
	for p: Pile in w.piles.values():
		n += int(p.items.get(item, 0))
	return n


# --- data ---

func _test_defs() -> void:
	Defs.ensure_loaded()
	for id: StringName in [&"egg", &"milk"]:
		_check(Defs.items.has(id) and Defs.item(id).has_tag(&"food"), "%s is a food item" % id)
	_check(Defs.item(&"egg").icon_source == 1 and Defs.item(&"egg").icon_atlas == Vector2i(5, 10), "egg icon Farm (5,10)")
	_check(Defs.item(&"milk").icon_atlas == Vector2i(3, 10), "milk icon Farm (3,10)")
	var chicken := Defs.animal(&"chicken")
	var cow := Defs.animal(&"cow")
	_check(chicken.product == &"egg" and chicken.product_per_day == 1 and chicken.water_per_day == 1 and chicken.breed_days == 2,
		"chicken: 1 egg, 1 water, breeds every 2 days")
	_check(cow.product == &"milk" and cow.product_per_day == 2 and cow.water_per_day == 2 and cow.breed_days == 4,
		"cow: 2 milk, 2 water, breeds every 4 days")
	_check(chicken.atlas == Vector2i(2, 10) and cow.atlas == Vector2i(1, 10), "animal sprites")
	var want := {&"chicken_coop": [Vector2i(5, 4), Vector2i(2, 3), {&"wood": 10}, &"chicken", 6],
		&"cow_pasture": [Vector2i(6, 5), Vector2i(2, 4), {&"wood": 16, &"stone": 4}, &"cow", 4]}
	for id: StringName in want:
		var d := Defs.building(id)
		var spec: Array = want[id]
		var pen := d.get_component(AnimalPenComponent) as AnimalPenComponent
		_check(pen != null and pen.animal == spec[3] and pen.capacity == spec[4] and pen.starting == 2, "%s pen: %s up to %d, starts 2" % [id, spec[3], spec[4]])
		_check(d.footprint == spec[0] and d.door == spec[1] and d.cost == spec[2], "%s shape/cost" % id)
		_check(d.category == &"ranching" and d.buildable, "%s in the Ranching category" % id)
		_check(d.stamp_at(d.door) == Vector2i(-1, -1), "%s door is the open gate" % id)
		_check(d.stamp_at(Vector2i(0, 0)) == Vector2i(8, 3) and d.stamp_at(d.footprint - Vector2i.ONE) == Vector2i(11, 5), "%s fence corners" % id)
		var wp := d.get_component(WorkplaceComponent) as WorkplaceComponent
		_check(wp != null and wp.slots == 1, "%s has 1 rancher slot" % id)
		_check(pen.trough_atlas.size() == 2, "%s trough art" % id)


# --- sim ---

func _test_founding_pair() -> void:
	var host := _host(1)
	var coop := _debug_place(host, &"chicken_coop")
	_check(coop.animals == 2 and coop.trough == 0 and coop.produce == 0, "a finished coop starts with 2 chickens, empty trough and nest")
	var house := _debug_place(host, &"house")
	_check(house.animals == 0, "non-pens hold no animals")
	coop.produce = 4  # fixture
	_cmd(host, {type = &"Demolish", building_id = coop.id})
	var pile: Pile = host.world.piles.get(coop.door_cell())
	_check(pile != null and int(pile.items.get(&"egg", 0)) == 4, "demolishing a pen drops its waiting eggs")
	host.free()


func _test_dawn() -> void:
	var host := _host(2)
	var w := host.world
	var coop := _debug_place(host, &"chicken_coop")
	coop.trough = 12  # fixture
	var produced := _count(host, &"PenProduced")
	var born := _count(host, &"AnimalBorn")
	_to_dawn(host)
	_check(produced.size() == 1 and coop.trough == 10 and coop.produce == 2, "dawn: 2 chickens drink 2, lay 2 (trough %d, eggs %d)" % [coop.trough, coop.produce])
	_check(born.is_empty() and coop.animals == 2, "no birth after 1 watered day")
	_to_dawn(host)
	_check(born.size() == 1 and coop.animals == 3, "a chick after 2 watered days (%d)" % coop.animals)
	_check(coop.produce == 4, "eggs pile up in the nest (%d)" % coop.produce)
	coop.trough = 100  # fixture: plenty
	for i in 12:
		_to_dawn(host)
	_check(coop.animals == 6, "breeding stops at capacity 6 (%d)" % coop.animals)
	_check(coop.produce == 12, "the nest holds at most 12 (%d)" % coop.produce)
	# A single animal never breeds.
	var lone := _debug_place(host, &"chicken_coop")
	lone.animals = 1  # fixture
	lone.trough = 50
	for i in 4:
		_to_dawn(host)
	_check(lone.animals == 1, "a lone chicken doesn't breed")
	# Cows: 2 milk each, drink 2 each.
	var pasture := _debug_place(host, &"cow_pasture")
	pasture.trough = 8
	_to_dawn(host)
	_check(pasture.trough == 4 and pasture.produce == 4, "2 cows drink 4, give 4 milk (trough %d, milk %d)" % [pasture.trough, pasture.produce])
	_check(w.first_town().amount(&"egg") == 0, "eggs in the nest aren't town stock")
	host.free()


func _test_neglect() -> void:
	var host := _host(3)
	var coop := _debug_place(host, &"chicken_coop")
	var thirsty := _count(host, &"PenThirsty")
	var lost := _count(host, &"AnimalLost")
	coop.trough = 1  # fixture: short by one
	_to_dawn(host)
	_check(thirsty.size() == 1 and coop.produce == 0 and coop.dry_days == 1 and lost.is_empty(), "a short trough: thirsty, no eggs, nobody lost yet")
	_check(coop.trough == 1, "a short trough isn't drunk")
	_to_dawn(host)
	_check(lost.size() == 1 and coop.animals == 1, "second dry dawn: one chicken lost (%d left)" % coop.animals)
	coop.trough = 5
	_to_dawn(host)
	_check(coop.dry_days == 0 and coop.produce == 1, "refilled: dry days reset, laying again")
	coop.trough = 0
	for i in 4:
		_to_dawn(host)
	_check(coop.animals == 0, "neglect empties the pen")
	var produced := _count(host, &"PenProduced")
	coop.trough = 10
	_to_dawn(host)
	_check(produced.is_empty() and thirsty.size() == 4, "an empty pen does nothing at dawn (%d thirsty dawns in all)" % thirsty.size())
	host.free()


func _test_tending() -> void:
	var host := _host(4)
	var w := host.world
	var town := w.first_town()
	_set_stock(host, &"water", 30)
	var coop := _debug_place(host, &"chicken_coop")
	_cmd(host, {type = &"AssignWorker", building_id = coop.id})
	var rancher: Worker = w.workers[coop.workers[0]]
	var filled := _count(host, &"TroughFilled")
	host.advance_ticks(120)
	var water_total := town.amount(&"water") + coop.trough + _carried(w, &"water") + _piled(w, &"water")
	_check(filled.size() >= 1 and coop.trough > 0, "the rancher fills the trough (%d fills, trough %d)" % [filled.size(), coop.trough])
	_check(coop.trough <= 12, "never past the trough's capacity (%d)" % coop.trough)
	# Villagers drink at dawn, so conservation is checked before one.
	_check(water_total == 30, "water conserved: stock + trough + carried = 30 (%d)" % water_total)

	coop.produce = 7  # fixture
	var collected := _count(host, &"ProduceCollected")
	var stored_eggs := _count(host, &"ItemsStored")
	host.advance_ticks(150)
	var eggs := town.amount(&"egg") + coop.produce + _carried(w, &"egg") + _piled(w, &"egg")
	_check(collected.size() >= 1 and town.amount(&"egg") > 0, "the rancher collects eggs and stores them (%d stored)" % town.amount(&"egg"))
	_check(eggs == 7, "eggs conserved: stored + nest + carried = 7 (%d)" % eggs)
	_check(stored_eggs.any(func(ev: Dictionary) -> bool: return ev.item == &"egg"), "eggs go to storage")
	# Nothing to do: full trough, empty nest -> the rancher idles, no job loop.
	coop.trough = 12
	coop.produce = 0
	host.advance_ticks(1)
	var tends := _count(host, &"JobTaken")
	host.advance_ticks(60)
	var tend_jobs := tends.filter(func(ev: Dictionary) -> bool: return ev.worker_id == rancher.id and ev.kind == Job.Kind.TEND)
	_check(tend_jobs.is_empty(), "nothing to tend: no TEND jobs (%d)" % tend_jobs.size())
	_check(not JobSystem.has_work(w, coop), "has_work false with a full trough and empty nest")
	coop.trough = 3
	_check(JobSystem.has_work(w, coop), "has_work true when the trough can't cover tomorrow")
	# No water anywhere: the rancher can't fill, has_work is false (nothing it can do).
	_set_stock(host, &"water", 0)
	_check(not JobSystem.has_work(w, coop), "no water in storage: nothing to do")
	# Storage almost full: eggs wait in the nest so the last room stays free for water.
	_set_stock(host, &"water", 20)
	coop.trough = 12
	coop.produce = 6
	_set_stock(host, &"wood", town.capacity - town.used() + town.amount(&"wood") - 6)  # 6 free < 5 villagers + 2 chickens
	_check(not RanchSystem.room_to_collect(w, coop) and not JobSystem.has_work(w, coop), "no collecting into the last free room")
	_check(RanchSystem.status(w, coop).begins_with("Storage full"), "status explains it (%s)" % RanchSystem.status(w, coop))
	var before_eggs := town.amount(&"egg")
	var window := mini(40, w.ticks_per_day - w.time_of_day() - 2)  # stay before dawn: eating frees room
	_check(window >= 15, "fixture: time before dawn (%d)" % window)
	host.advance_ticks(window)
	_check(town.amount(&"egg") == before_eggs and coop.produce == 6, "eggs stayed in the nest (stock %d -> %d, nest %d, free %d, rancher job %s)" % [before_eggs,
		town.amount(&"egg"), coop.produce, town.capacity - town.used(), rancher.job.kind if rancher.job else -1])
	host.free()


func _test_eggs_are_food() -> void:
	var host := _host(5)
	var w := host.world
	var town := w.first_town()
	_set_stock(host, &"berries", 0)
	_set_stock(host, &"egg", 20)
	var ate := _count(host, &"WorkerAte")
	_to_dawn(host)
	_check(ate.size() == 5 and ate.all(func(ev: Dictionary) -> bool: return ev.item == &"egg"), "villagers eat eggs (%d meals)" % ate.size())
	_check(town.food() == 15, "food counts eggs (%d)" % town.food())
	host.free()


func _test_well_reserve() -> void:
	var host := _host(6)
	var w := host.world
	var town := w.first_town()
	var well := _debug_place(host, &"well")
	var recipe := well.def().get_component(RecipeComponent) as RecipeComponent
	var before := ProductionSystem.reserve(w, town, recipe)
	var coop := _debug_place(host, &"chicken_coop")
	coop.animals = 6  # fixture
	var after := ProductionSystem.reserve(w, town, recipe)
	_check(after == before + 6, "a full coop adds its 6 daily water to the well's reserve (%d -> %d)" % [before, after])
	var pasture := _debug_place(host, &"cow_pasture")
	_check(ProductionSystem.reserve(w, town, recipe) == after + 4, "2 cows add 4")
	pasture.animals = 0
	host.free()


# --- UI ---

func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _test_ui() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(3)
	var host: LocalHost = main.get_node("LocalHost")
	var w := host.world
	w.speed = 0
	var ui := main.get_node("UI")
	var tools: ToolController = main.get_node("Tools")
	var menu: BlueprintMenu = ui.get_node("BlueprintMenu")
	var toasts: Toasts = ui.get_node("Toasts")

	# Blueprint menu: a Ranching tab with both pens.
	menu.open()
	menu.select_tab(&"ranching")
	await _frames(2)
	_check(menu.row_button(&"chicken_coop").is_visible_in_tree() and menu.row_button(&"cow_pasture").is_visible_in_tree(), "Ranching tab lists both pens")
	_check((menu.get_node("%Facts") as Label).text == "5x4, 1 worker, up to 6 chickens", "coop facts (%s)" % (menu.get_node("%Facts") as Label).text)
	menu.close()

	# Building panel lines for a coop.
	var coop := _debug_place(host, &"chicken_coop")
	tools.select(coop.id)
	await _frames(2)
	var panel: Control = ui.get_node("BuildingPanel")
	var goods: Label = panel.get_node("%Goods")
	_check(goods.text == "Chickens 2/6 (next in 2 days)\nTrough 0/12 water (2 a day)\nEggs waiting 0/12", "pen lines (%s)" % goods.text)
	_check(goods.theme_type_variation == &"LabelWarn", "an empty trough warns")
	_check((panel.get_node("%Status") as Label).text == "No rancher", "status: no rancher (%s)" % (panel.get_node("%Status") as Label).text)

	# Animals drawn inside the fence; the trough shows water once filled.
	var view: AnimalsView = main.get_node("WorldView/Animals")
	_check(view.animal_count(coop.id) == 2, "2 chicken sprites (%d)" % view.animal_count(coop.id))
	var inside := AnimalsView.interior(coop)
	var sprites := view.get_children().filter(func(s: Node) -> bool: return s is Sprite2D and (s as Sprite2D).region_rect.position == Vector2(2 * 16, 10 * 16))
	_check(sprites.size() == 2 and sprites.all(func(s: Sprite2D) -> bool: return inside.has_point(s.position)), "chickens stand inside the fence")
	_check(not view.trough_full(coop.id), "empty trough art")

	# A rancher fills the trough: job text, art, warning clears.
	_cmd(host, {type = &"AssignWorker", building_id = coop.id})
	var rancher: Worker = w.workers[coop.workers[0]]
	tools.select_worker(rancher.id)
	w.speed = 1
	var seen_fill := false
	for i in 120:
		host.advance_ticks(1)
		if rancher.job != null and rancher.job.kind == Job.Kind.TEND:
			seen_fill = seen_fill or WorkerPanel.job_text(w, rancher) == "Filling the trough"
		if coop.trough >= 5:
			break
	w.speed = 0
	await _frames(2)
	_check(seen_fill, "worker panel: Filling the trough")
	_check(view.trough_full(coop.id), "trough art shows water")
	tools.select(coop.id)
	await _frames(2)
	_check(goods.theme_type_variation == &"Label", "warning clears once the trough covers tomorrow")

	# Birth and loss: sprites follow, toasts say so.
	coop.trough = 12
	coop.breed_days = 1
	_to_dawn(host)
	await _frames(2)
	_check(view.animal_count(coop.id) == 3, "a hatched chick appears (%d)" % view.animal_count(coop.id))
	var texts := func() -> Array: return toasts._toasts.map(func(t: Dictionary) -> String: return t.text)
	_check(texts.call().has("A chick hatched"), "toast: A chick hatched (%s)" % [texts.call()])
	_cmd(host, {type = &"UnassignWorker", building_id = coop.id})
	coop.trough = 0
	coop.dry_days = 1
	_to_dawn(host)
	await _frames(2)
	_check(view.animal_count(coop.id) == 2, "a lost chicken disappears (%d)" % view.animal_count(coop.id))
	_check(texts.call().has("A chicken died of thirst") and texts.call().has("The chickens are thirsty"), "toasts: thirst and loss (%s)" % [texts.call()])

	# Top bar: animals' water counts toward the warning.
	var stock: Label = ui.get_node("TopBar").get_node("%Stock")
	_set_stock(host, &"water", w.first_town().worker_ids.size())  # enough for villagers only
	coop.trough = 0
	host.advance_ticks(0)
	_cmd(host, {type = &"DebugGrant", items = {&"wood": 1}})
	await _frames(2)
	_check(stock.theme_type_variation == &"HudWarn", "top bar warns when troughs + storage can't water everyone")
	_check(stock.tooltip_text.contains("Animals drink 2 a day"), "tooltip lists the animals' water")

	# Demolish: sprites go.
	_cmd(host, {type = &"Demolish", building_id = coop.id})
	await _frames(2)
	_check(view.animal_count(coop.id) == 0, "demolished pen: no sprites")
	main.queue_free()
	await _frames(1)


func _test_save() -> void:
	var host := _host(7)
	var coop := _debug_place(host, &"chicken_coop")
	coop.animals = 5
	coop.trough = 9
	coop.produce = 3
	coop.dry_days = 1
	coop.breed_days = 1
	var data := host.save_state()
	_check(int(data.version) >= 3, "saves are version 3+")
	var back := LocalHost.new()
	_check(back.load_state(JSON.parse_string(JSON.stringify(data))), "v3 loads through JSON")
	var b: Building = back.world.buildings[coop.id]
	_check([b.animals, b.trough, b.produce, b.dry_days, b.breed_days] == [5, 9, 3, 1, 1], "pen state restored (%s)" % [[b.animals, b.trough, b.produce, b.dry_days, b.breed_days]])
	data.version = 2
	for d: Dictionary in data.buildings:
		for k in ["animals", "trough", "produce", "dry_days", "breed_days"]:
			d.erase(k)
	var old := LocalHost.new()
	_check(old.load_state(data), "a version 2 save loads")
	_check((old.world.buildings[coop.id] as Building).animals == 0, "v2 pens load empty")
	host.free()
	back.free()
	old.free()
