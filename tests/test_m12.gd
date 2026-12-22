extends SceneTree
## M12 checks: the storage panel. ItemIcons (cached AtlasTextures), StorageList order, and the
## building panel listing the camp's / a storehouse's goods with icon, name and amount, a
## capacity bar (warn at 90 %), "Empty", row tooltips, reused rows, the camp's shelter line,
## and the panel staying on screen with every good stored.
## Run: godot --headless --path . -s tests/test_m12.gd

var _failures: Array[String] = []


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame
	_test_icons()
	_test_order()
	await _test_panel()
	await _test_chips()
	for f in _failures:
		printerr("FAIL: " + f)
	print("M12 tests: %s" % ("PASS" if _failures.is_empty() else "%d failed" % _failures.size()))
	quit(0 if _failures.is_empty() else 1)


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures.append(what)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _cmd(host: LocalHost, cmd: Dictionary) -> int:
	var id := host.world.peek_id()
	host.submit(cmd)
	host.advance_ticks(0)
	return id


func _set_stock(host: LocalHost, b: Building, item: StringName, qty: int) -> void:
	b.storage[item] = qty  # fixture
	if qty == 0:
		b.storage.erase(item)
	host.world.towns[b.town_id].recompute(host.world)
	var tools: ToolController = root.get_node("Main/Tools") if root.has_node("Main/Tools") else null
	if tools != null:
		tools.selection_changed.emit(tools.selected_id)  # marks the panel dirty


# --- icons ---

func _test_icons() -> void:
	Defs.ensure_loaded()
	for id: StringName in Defs.items:
		var d := Defs.item(id)
		var t := ItemIcons.texture(id)
		_check(t is AtlasTexture and t.atlas == ItemIcons.SHEETS[d.icon_source], "%s icon on the right sheet" % id)
		_check(t.region == Rect2(Vector2(d.icon_atlas * 16), Vector2(16, 16)), "%s icon region" % id)
		_check(ItemIcons.texture(id) == t, "%s icon cached" % id)


# --- order ---

func _test_order() -> void:
	var got := StorageList.sorted_items({&"berries": 30, &"wood": 25, &"water": 20, &"stone": 3, &"carrot": 40, &"egg": 30})
	var want: Array[StringName] = [&"wood", &"stone", &"carrot", &"berries", &"egg", &"water"]
	_check(got == want,
		"materials, then food by amount (ties by id), then drink (%s)" % [got])
	_check(StorageList.sorted_items({}).is_empty(), "nothing stored: no rows")


# --- panel ---

func _test_chips() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(3)
	var host: LocalHost = main.get_node("LocalHost")
	var w := host.world
	w.speed = 0
	var ui := main.get_node("UI")
	var town := w.first_town()
	var camp: Building = w.buildings[town.hub_id]

	# Top bar: Pop, then wood/stone/food/water chips with the storage icons, then used/capacity.
	var bar: Control = ui.get_node("TopBar")
	var chips: HBoxContainer = bar.get_node("%Chips")
	var got := ItemIcons.chips_of(chips)
	_check(got == [[&"wood", "25"], [&"stone", "0"], [&"berries", "30"], [&"water", "20"]], "top bar chips (%s)" % [got])
	for c in chips.get_children():
		_check((c.get_node("Icon") as TextureRect).texture == ItemIcons.texture(c.get_meta(&"item")), "%s chip uses the storage icon" % c.name)
	_check((bar.get_node("%Stock") as Label).text == "Pop 5", "Pop stays text (%s)" % (bar.get_node("%Stock") as Label).text)
	_check((bar.get_node("%Cap") as Label).text == "75/150", "used/capacity (%s)" % (bar.get_node("%Cap") as Label).text)
	_check((bar.get_node("%CapIcon") as TextureRect).texture == ItemIcons.crate(), "capacity has the crate icon")
	var water_chip: Control = bar.get_node("%Chips/Chip_water")
	_check(bar.get_node("%CapIcon").get_global_rect().position.x - water_chip.get_global_rect().end.x >= 4, "gap between water and capacity")
	_check(bar.size.y <= 22, "top bar still <= 22 px (%d)" % bar.size.y)
	var food_chip: Control = bar.get_node("%Chips/Chip_food")
	_check(food_chip.tooltip_text.begins_with("Food 30: berries 30, carrots 0, eggs 0, milk 0"), "food tooltip (%s)" % food_chip.tooltip_text)
	camp.storage[&"egg"] = 7  # fixture
	camp.storage[&"water"] = 2
	town.recompute(w)
	host.submit({type = &"DebugGrant", items = {&"wood": 1}})
	host.advance_ticks(0)
	await _frames(2)
	_check(ItemIcons.chips_of(chips)[2][1] == "37" and ItemIcons.chips_of(chips)[0][1] == "26", "food counts eggs, chips update (%s)" % [ItemIcons.chips_of(chips)])
	var water_amount: Label = bar.get_node("%Chips/Chip_water/Amount")
	_check(water_amount.theme_type_variation == &"HudWarn", "water chip warns when short for dawn")
	var stone_amount: Label = bar.get_node("%Chips/Chip_stone/Amount")
	_check(stone_amount.theme_type_variation == &"HudLabel", "other chips stay cream")

	# Blueprint menu: cost columns and the preview use the same chips; missing goods turn gold.
	var menu: BlueprintMenu = ui.get_node("BlueprintMenu")
	menu.open()
	menu.select_tab(&"farming")
	await _frames(2)
	var row_cost: HBoxContainer = menu.row_button(&"farmhouse").get_parent().get_node("Cost")
	_check(ItemIcons.chips_of(row_cost) == [[&"wood", "12"], [&"stone", "4"]], "farmhouse row cost chips (%s)" % [ItemIcons.chips_of(row_cost)])
	_check(row_cost.tooltip_text == "12 wood 4 stone", "row cost tooltip keeps the words")
	_check((row_cost.get_node("Chip_wood/Amount") as Label).theme_type_variation == &"", "wood covered: plain")
	_check((row_cost.get_node("Chip_stone/Amount") as Label).theme_type_variation == &"LabelWarn", "no stone: stone chip gold")
	_check(row_cost.size.x <= BlueprintMenu.COST_WIDTH, "two chips fit the cost column (%s)" % row_cost.size.x)
	menu.row_button(&"farmhouse").mouse_entered.emit()
	await _frames(2)
	var preview: HBoxContainer = menu.get_node("%Cost")
	_check(ItemIcons.chips_of(preview) == [[&"wood", "12"], [&"stone", "4"]] and (preview.get_child(0) as Label).text == "Cost", "preview cost chips")
	_check((preview.get_node("Chip_stone/Amount") as Label).theme_type_variation == &"LabelWarn", "preview: missing stone is gold")
	menu.select_tab(&"housing")
	await _frames(2)
	var house_cost: HBoxContainer = menu.row_button(&"house").get_parent().get_node("Cost")
	_check(ItemIcons.chips_of(house_cost).size() == 1 and ItemIcons.chips_of(house_cost)[0][0] == &"wood", "house costs wood (%s)" % [ItemIcons.chips_of(house_cost)])
	menu.select_tab(&"paths")
	await _frames(2)
	var path_costs := []
	for row in menu.find_children("Cost", "HBoxContainer", true, false):
		if row.is_visible_in_tree() and row != preview:
			path_costs.append([ItemIcons.chips_of(row), (row.get_child(row.get_child_count() - 1) as Label).text if row.get_child_count() > 0 and row.get_child(row.get_child_count() - 1) is Label else ""])
	_check(path_costs.has([[], "free"]) and path_costs.has([[[&"stone", "1"]], "a tile"]), "path costs: free / [stone]1 a tile (%s)" % [path_costs])
	menu.close()
	main.queue_free()
	await _frames(1)


func _row_texts(list: StorageList) -> Array:
	var out := []
	for row: Control in list.rows():
		out.append([row.get_meta(&"item"), (row.get_node("Name") as Label).text, (row.get_node("Amount") as Label).text,
			(row.get_node("Icon") as TextureRect).texture])
	return out


func _test_panel() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(3)
	var host: LocalHost = main.get_node("LocalHost")
	var w := host.world
	w.speed = 0
	var ui := main.get_node("UI")
	var tools: ToolController = main.get_node("Tools")
	var panel: BuildingPanel = ui.get_node("BuildingPanel")
	var town := w.first_town()
	var camp: Building = w.buildings[town.hub_id]

	tools.select(camp.id)
	await _frames(2)
	var list: StorageList = panel.get_node("%StorageList")
	var goods: Label = panel.get_node("%Goods")
	_check(list.visible and not goods.visible, "the camp shows the storage list, not the goods line")
	var rows := _row_texts(list)
	_check(rows.map(func(r: Array) -> StringName: return r[0]) == [&"wood", &"berries", &"water"], "camp rows in order (%s)" % [rows])
	_check(rows.size() == 3 and rows[0][1] == "Wood" and rows[0][2] == "25" and rows[1][2] == "30" and rows[2][2] == "20", "names and amounts (%s)" % [rows])
	_check(rows.all(func(r: Array) -> bool: return r[3] == ItemIcons.texture(r[0])), "each row has its item's icon")
	var bar: ProgressBar = list.get_node("%Bar")
	var cap: Label = list.get_node("%CapLabel")
	_check(bar.max_value == 150 and bar.value == 75 and cap.text == "75/150", "capacity bar 75/150 (%s)" % cap.text)
	_check(cap.theme_type_variation != &"LabelWarn", "half full: no warning")
	var status: Label = panel.get_node("%Status")
	_check(status.visible and status.text.begins_with("Night shelter for the homeless"), "camp shelter line (%s)" % status.text)
	var tip: String = list.rows()[1].tooltip_text
	_check(tip == "Berries: food. 30 here, 30 in town", "row tooltip (%s)" % tip)

	# Updates reuse rows; new goods slot in by order.
	var wood_row: Control = list.rows()[0]
	_set_stock(host, camp, &"wood", 40)
	_set_stock(host, camp, &"stone", 5)
	await _frames(2)
	rows = _row_texts(list)
	_check(rows.map(func(r: Array) -> StringName: return r[0]) == [&"wood", &"stone", &"berries", &"water"], "stone slots in after wood (%s)" % [rows])
	_check(list.rows()[0] == wood_row and rows[0][2] == "40", "the wood row is reused and updated")
	_check(cap.text == "95/150", "bar follows (%s)" % cap.text)

	# Nearly full warns; empty says so.
	_set_stock(host, camp, &"wood", 100)
	await _frames(2)
	_check(cap.theme_type_variation == &"LabelWarn", "90 %% full warns (%s)" % cap.text)
	for item: StringName in camp.storage.keys():
		_set_stock(host, camp, item, 0)
	await _frames(2)
	_check(list.rows().is_empty() and (list.get_node("%Empty") as Label).visible, "empty storage says Empty")

	# Every good stored: panel stays on screen and clear of the goals panel.
	for item: StringName in Defs.items:
		_set_stock(host, camp, item, 10)
	await _frames(3)
	_check(list.rows().size() == Defs.items.size(), "a row per good (%d)" % list.rows().size())
	var r := panel.get_global_rect()
	var goals: Control = ui.get_node("GoalsPanel")
	_check(Rect2(Vector2.ZERO, Vector2(640, 360)).encloses(r), "panel on screen (%s)" % r)
	_check(not goals.visible or not r.intersects(goals.get_global_rect()), "panel clear of the goals (%s vs %s)" % [r, goals.get_global_rect()])
	_check(r.size.x <= 142, "panel keeps its width (%s)" % r.size.x)

	# A storehouse shows its own stock only; its blueprint and other buildings show no list.
	var spot: Variant = DevSpawner.best_spot(w, &"storehouse", {})
	var store: Building = w.buildings[_cmd(host, {type = &"DebugPlaceBuilding", def_id = &"storehouse", cell = spot})]
	_set_stock(host, store, &"carrot", 12)
	tools.select(store.id)
	await _frames(2)
	rows = _row_texts(list)
	_check(rows.size() == 1 and rows[0][0] == &"carrot" and rows[0][2] == "12", "storehouse lists its own goods (%s)" % [rows])
	_check(cap.text == "12/300", "storehouse capacity (%s)" % cap.text)
	_check(list.rows()[0].tooltip_text == "Carrot: food. 12 here, 22 in town", "tooltip counts the town (%s)" % list.rows()[0].tooltip_text)
	_check(not status.text.begins_with("Night shelter"), "no shelter line on a storehouse")
	_set_stock(host, camp, &"wood", 60)
	_set_stock(host, camp, &"stone", 20)
	var bp_cell: Variant = DevSpawner.best_spot(w, &"storehouse", {})
	var bp := _cmd(host, {type = &"PlaceBuilding", def_id = &"storehouse", cell = bp_cell})
	_check(w.buildings.has(bp), "fixture: storehouse blueprint placed (%s: %s)" % [bp_cell,
		BuildingCommands.blueprint_error(w, Defs.building(&"storehouse"), bp_cell, town) if bp_cell != null else &"no spot"])
	if w.buildings.has(bp):
		tools.select(bp)
		await _frames(2)
		_check(not list.visible, "a storehouse blueprint shows no list")
	var house: Building = w.buildings[_cmd(host, {type = &"DebugPlaceBuilding", def_id = &"house", cell = DevSpawner.best_spot(w, &"house", {})})]
	tools.select(house.id)
	await _frames(2)
	_check(not list.visible, "a house shows no list")
	main.queue_free()
	await _frames(1)
