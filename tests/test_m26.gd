extends SceneTree
## M26 checks: winter rules. Root crops survive winter in the ground (growth and withering pause)
## while the first winter dawn's frost kills corn and cabbage; nobody sows in winter but ripe roots
## are dug up; stumps, saplings and picked bushes wait for spring; houses burn a log every night and
## the cold (and the camp) costs -20; no newcomers in winter; the top bar's winter needs line and
## arrivals line, the farm panel's winter line and the frost toast; and with the calendar off
## nothing of it happens.
## Run: godot --headless --path . -s tests/test_m26.gd

const SETTINGS_PATH := "user://settings_test_m26.cfg"
const S := FieldTile.State

var _failures: Array[String] = []


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame
	_test_crops_data()
	_test_frost_and_roots()
	_test_no_sowing()
	_test_nodes_wait()
	_test_heat_and_cold()
	_test_no_newcomers()
	_test_texts()
	_test_calendar_off()
	await _test_scene()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SETTINGS_PATH))
	for f in _failures:
		printerr("FAIL: " + f)
	print("M26 tests: %s" % ("PASS" if _failures.is_empty() else "%d failed" % _failures.size()))
	quit(0 if _failures.is_empty() else 1)


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures.append(what)


func _cmd(host: LocalHost, cmd: Dictionary) -> int:
	var id := host.world.peek_id()
	host.submit(cmd)
	host.advance_ticks(0)
	return id


func _host(map_seed := 3) -> LocalHost:
	var host := LocalHost.new()
	host.new_game(map_seed)
	return host


## Moves the clock to late at night on `day` (the next advance_ticks(11) crosses its dawn).
func _late_on(host: LocalHost, day: int) -> void:
	var w := host.world
	w.day = day
	w.tick = day * w.ticks_per_day - 10


## Plays from late on `day` through the next dawn.
func _dawn_after(host: LocalHost, day: int) -> void:
	_late_on(host, day)
	host.advance_ticks(11)


func _farm(host: LocalHost, closed := true) -> Building:
	var spot: Variant = SitePicker.best_spot(host.world, &"farmhouse", {})
	var id := _cmd(host, {type = &"DebugPlaceBuilding", def_id = &"farmhouse", cell = spot, closed = closed})
	return host.world.buildings.get(id)


func _field_cells(w: WorldState, farm: Building, n: int) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for dy in range(-4, 5):
		for dx in range(-4, 5):
			var c := farm.door_front() + Vector2i(dx, dy + 2)
			if cells.size() < n and FieldCommands.can_paint(w, c) and farm.center().distance_to(c) <= 5.5 and c != farm.door_front():
				cells.append(c)
	return cells


## Fields set to `plan` [[crop, state, stage_day], ...]; returns their cells in order.
func _fields(host: LocalHost, farm: Building, plan: Array) -> Array[Vector2i]:
	var w := host.world
	var cells := _field_cells(w, farm, plan.size())
	_cmd(host, {type = &"PaintField", cells = cells})
	for i in plan.size():
		var f: FieldTile = w.fields[cells[i]]
		f.crop = plan[i][0]
		f.state = plan[i][1]
		f.stage_day = plan[i][2]
	return cells


func _state(w: WorldState, c: Vector2i) -> int:
	return (w.fields[c] as FieldTile).state


# --- data ---

func _test_crops_data() -> void:
	_check(Defs.crop(&"carrot").underground and Defs.crop(&"turnip").underground, "carrots and turnips are root crops")
	_check(not Defs.crop(&"corn").underground and not Defs.crop(&"cabbage").underground, "corn and cabbage grow above ground")


# --- fields ---

func _test_frost_and_roots() -> void:
	var host := _host()
	var w := host.world
	var farm := _farm(host)
	var cells := _fields(host, farm, [[&"corn", S.SEEDED, 21], [&"cabbage", S.RIPE, 21], [&"carrot", S.SPROUT, 21],
		[&"turnip", S.RIPE, 20], [&"corn", S.TILLED, 20], [&"cabbage", S.WITHERED, 20]])
	var frost := []
	host.event_emitted.connect(func(ev: Dictionary) -> void:
		if ev.type == &"FieldStageChanged" and ev.get("frost", false):
			frost.append([w.day, ev.cell]))
	_dawn_after(host, 21)
	_check(w.day == 22 and Calendar.is_winter(w.day), "fixture: the first winter dawn")
	_check(_state(w, cells[0]) == S.WITHERED and _state(w, cells[1]) == S.WITHERED, "frost kills sown corn and ripe cabbage")
	_check(frost.size() == 2 and frost.all(func(x: Array) -> bool: return x[0] == 22), "two frost events, at the first winter dawn (%s)" % [frost])
	_check(_state(w, cells[2]) == S.SPROUT and _state(w, cells[3]) == S.RIPE, "carrot sprout and ripe turnip survive the frost")
	_check(_state(w, cells[4]) == S.TILLED and _state(w, cells[5]) == S.WITHERED, "tilled soil and already withered fields stay as they are")
	for d in range(22, 28):
		_dawn_after(host, d)
	_check(w.day == 28 and _state(w, cells[2]) == S.SPROUT, "the carrot doesn't grow in winter")
	_check(_state(w, cells[3]) == S.RIPE, "the ripe turnip doesn't wither in winter (keeps 4 days, winter is 7)")
	_check(frost.size() == 2, "no frost after the first winter dawn")
	_dawn_after(host, 28)
	_check(w.day == 29 and _state(w, cells[2]) == S.RIPE, "spring: the carrot grows on (sprout -> ripe after 1 growing dawn)")
	# The turnip ripened on day 20: dawns 21, 29, 30, 31 make its 4 days.
	_dawn_after(host, 29)
	_check(_state(w, cells[3]) == S.RIPE, "the turnip still keeps on day 30 (3 growing dawns)")
	_dawn_after(host, 30)
	_check(_state(w, cells[3]) == S.WITHERED, "and withers on day 31 (4 growing dawns: 21, 29, 30, 31)")
	host.free()


func _test_no_sowing() -> void:
	var host := _host()
	var w := host.world
	var farm := _farm(host, false)
	host.advance_ticks(2)
	_check(not farm.workers.is_empty(), "fixture: a farmer")
	var cells := _fields(host, farm, [[&"carrot", S.TILLED, 20], [&"carrot", S.TILLED, 20], [&"turnip", S.RIPE, 21]])
	_late_on(host, 22)
	w.tick = 22 * w.ticks_per_day + 40 - w.ticks_per_day  # morning of day 22
	w.day = 22
	_check(not FarmSystem.workable(w, w.fields[cells[0]]) and FarmSystem.workable(w, w.fields[cells[2]]), "in winter tilled soil waits; a ripe root can be dug")
	var n := {sown = 0, dug = 0}  # lambdas capture locals by value: count in a dictionary
	host.event_emitted.connect(func(ev: Dictionary) -> void:
		if ev.type == &"FieldWorked":
			if ev.state == S.SEEDED:
				n.sown += 1
			elif ev.get("qty", 0) > 0:
				n.dug += 1)
	host.advance_ticks(200)
	_check(n.sown == 0 and n.dug == 1, "a winter day: nothing sown, the turnip dug up (%s)" % [n])
	_check(not JobSystem.has_work(w, farm), "then the farm has nothing to do in winter (its farmer pitches in)")
	w.day = 29
	_check(FarmSystem.workable(w, w.fields[cells[0]]) and JobSystem.has_work(w, farm), "in spring sowing starts again")
	host.free()


func _test_nodes_wait() -> void:
	var host := _host()
	var w := host.world
	var stump: ResourceNode = null
	var picked: ResourceNode = null
	for n: ResourceNode in w.nodes.values():
		if stump == null and n.def_id == &"tree":
			stump = n
		if picked == null and n.def_id == &"berry_bush":
			picked = n
	stump.stage = Defs.node(&"tree").stages.map(func(s: NodeStage) -> StringName: return s.name).find(&"stump")
	stump.stage_day = 21
	picked.stage = 1  # picked
	picked.stage_day = 21
	_check(stump.stage_def().name == &"stump" and picked.stage_def().name == &"picked", "fixture: a stump and a picked bush")
	for d in range(21, 28):
		_dawn_after(host, d)
	_check(stump.stage_def().name == &"stump" and picked.stage_def().name == &"picked", "in winter stumps and picked bushes wait (%s, %s)" % [stump.stage_def().name, picked.stage_def().name])
	_dawn_after(host, 28)
	_check(stump.stage_def().name == &"sapling" and picked.stage_def().name == &"ripe", "the first spring dawn: a sapling and berries (%s, %s)" % [stump.stage_def().name, picked.stage_def().name])
	host.free()


# --- houses ---

func _test_heat_and_cold() -> void:
	var host := _host()
	var w := host.world
	# The camp: homeless villagers' cold part.
	var parts := {}
	host.event_emitted.connect(func(ev: Dictionary) -> void:
		if ev.type == &"WorkerMood":
			for p: Array in ev.parts:
				if p[0] == &"cold":
					parts[w.day] = int(p[1]))
	_dawn_after(host, 20)
	_check(parts.get(21, 0) == -10, "the camp in autumn: cold -10 (%s)" % parts.get(21, "none"))
	_dawn_after(host, 21)
	_check(parts.get(22, 0) == -20, "the camp in winter: freezing, -20 (%s)" % parts.get(22, "none"))
	host.free()

	host = _host()
	w = host.world
	host.advance_ticks(40)
	var house_id := _cmd(host, {type = &"DebugPlaceBuilding", def_id = &"house", cell = SitePicker.best_spot(w, &"house", {})})
	var house: Building = w.buildings[house_id]
	host.advance_ticks(5)
	_check(not house.residents.is_empty(), "fixture: residents moved in")
	HouseNeeds.enabled = true
	var heated: Array = []
	var cold_days: Array = []
	host.event_emitted.connect(func(ev: Dictionary) -> void:
		if ev.type == &"HouseHeated" and ev.building_id == house_id:
			heated.append([w.day, ev.burned, ev.get("nights", HouseNeeds.NIGHTS_PER_WOOD)])
		elif ev.type == &"HouseCold" and ev.building_id == house_id:
			cold_days.append(w.day))
	# Two logs at home on the first winter evening and none in the yard: they last two nights,
	# then it's cold.
	w.fixture_set_stock(&"wood", 0)
	house.pantry = {&"wood": 2}
	house.heat_nights = 0
	for d in [21, 22, 23]:
		house.pantry[&"water"] = 4
		_late_on(host, d)
		host.advance_ticks(11)
	_check(heated.size() == 2 and heated[0][2] == 1 and heated[1][1] == 1 and heated[0][0] == 22, "winter: a log a night (%s)" % [heated])
	_check(cold_days == [24], "the third winter night is cold (%s)" % [cold_days])
	var w0: Worker = w.workers[house.residents[0]]
	_check(w0.mood_parts.any(func(p: Array) -> bool: return p[0] == &"cold" and int(p[1]) == HouseNeeds.WINTER_COLD), "a cold house in winter costs -20 (%s)" % [w0.mood_parts])
	# Outside winter a log lasts two nights.
	heated.clear()
	house.pantry = {&"wood": 1}
	house.heat_nights = 0
	_dawn_after(host, 30)
	_check(heated.size() == 1 and heated[0][2] == 2 and house.heat_nights == 1, "spring: a log heats two nights (%s, bank %d)" % [heated, house.heat_nights])
	host.free()


func _test_no_newcomers() -> void:
	var host := _host()
	var w := host.world
	var town := w.first_town()
	host.advance_ticks(40)
	_cmd(host, {type = &"DebugGrant", items = {&"carrot": 60, &"water": 60}})
	for i in 4:
		_cmd(host, {type = &"DebugPlaceBuilding", def_id = &"house", cell = SitePicker.best_spot(w, &"house", {})})
	host.advance_ticks(5)
	var arrived: Array = []
	host.event_emitted.connect(func(ev: Dictionary) -> void:
		if ev.type == &"WorkerArrived":
			arrived.append(w.day))
	_check(HouseNeeds.arrivals_today(w, town) >= 1, "fixture: newcomers would come (mood %d)" % roundi(HouseNeeds.town_mood(w, town)))
	_dawn_after(host, 21)
	_check(arrived.is_empty(), "nobody comes at the first winter dawn (%s)" % [arrived])
	_dawn_after(host, 27)
	_check(arrived.is_empty(), "nor the last")
	_dawn_after(host, 28)
	_check(arrived.size() >= 1 and arrived[0] == 29, "the first spring dawn brings newcomers (%s)" % [arrived])
	host.free()


func _test_texts() -> void:
	var host := _host()
	var w := host.world
	var town := w.first_town()
	w.day = 10
	_check(TopBar.winter_line(w, town) == "", "no winter line in summer")
	w.day = 15
	var pop := town.worker_ids.size()
	var line := TopBar.winter_line(w, town)
	_check(line.begins_with("Winter needs: food %d/%d" % [town.food() + HouseNeeds.pantry_food(w, town), pop * 7]), "autumn: food for 7 winter days (%s)" % line)
	_check(line.contains("firewood %d/0" % town.amount(&"wood")), "no houses: no firewood needed (%s)" % line)
	w.day = 25
	_check(TopBar.winter_line(w, town).contains("/%d (1 a villager" % (pop * 4)), "winter: what the rest of it takes (%s)" % TopBar.winter_line(w, town))
	w.day = 21
	_check(TopBar.arrival_line(w, town) == "No newcomers in winter: spring in 8 days", "arrival line before winter: %s" % TopBar.arrival_line(w, town))
	w.day = 28
	_check(TopBar.arrival_line(w, town).begins_with("Newcomer at dawn needs"), "the last winter day: tomorrow's spring newcomer")
	_check(BuildingPanel.heat_tip(23).contains("1 night (warm +10, cold -20) in winter") and BuildingPanel.heat_tip(3).contains("2 nights (warm +10, cold -10)"), "house heat tip by season")
	host.free()


func _test_calendar_off() -> void:
	Calendar.enabled = false
	var host := _host()
	var w := host.world
	var farm := _farm(host)
	var cells := _fields(host, farm, [[&"corn", S.SEEDED, 21]])
	_dawn_after(host, 21)
	_check(_state(w, cells[0]) == S.SEEDED, "calendar off: no frost")
	_dawn_after(host, 22)
	_check(_state(w, cells[0]) == S.SPROUT, "calendar off: corn grows through day 23 (2 days a stage)")
	_check(HouseNeeds.nights_per_wood(23) == 2 and HouseNeeds.cold_points(23) == -10 and HouseNeeds.arrivals_today(w, w.first_town()) >= 1, "calendar off: summer heat and arrivals")
	Calendar.enabled = true
	host.free()


# --- the real scene ---

func _test_scene() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	(main.get_node("Settings") as GameSettings).path = SETTINGS_PATH
	root.add_child(main)
	await process_frame
	await process_frame
	var host: LocalHost = main.get_node("LocalHost")
	var w := host.world
	w.speed = 0
	var toasts: Toasts = main.get_node("UI/Toasts")
	var farm := _farm(host)
	_fields(host, farm, [[&"corn", S.SEEDED, 21], [&"cabbage", S.RIPE, 21], [&"carrot", S.RIPE, 21]])
	toasts.clear()
	_dawn_after(host, 21)
	await process_frame
	await process_frame
	_check(toasts.texts().has("Frost: 2 fields died"), "frost toast batches the dead fields (%s)" % [toasts.texts()])
	_check(toasts.texts().has(RuleTips.text_of(&"winter", {n = 7})), "winter toast")
	var tools: ToolController = main.get_node("Tools")
	tools.selected_id = farm.id
	var panel: BuildingPanel = main.get_node("UI/BuildingPanel")
	panel._refresh()
	await process_frame
	var goods: Label = panel.get_node("%Goods")
	_check(goods.text.contains("Winter: nobody sows until spring"), "the farm panel says nobody sows in winter (%s)" % goods.text)
	main.queue_free()
	await process_frame
