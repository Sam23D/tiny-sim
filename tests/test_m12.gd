extends SceneTree
## M12 checks: the storage panel. ItemIcons (cached AtlasTextures), StorageList order, and the
## building panel listing a storage yard's goods (M16: click a square) with icon, name and
## amount, a capacity bar (warn at 90 %), "Empty", row tooltips, reused rows, the camp's shelter
## line, and the panel staying on screen with every good stored.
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


func _set_stock(host: LocalHost, item: StringName, qty: int) -> void:
	host.world.fixture_set_stock(item, qty)  # fixture: storage squares (M16)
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
	_check((bar.get_node("%Stock") as Label).text == "Pop 5, mood 50", "Pop stays text, with the town mood (M18) (%s)" % (bar.get_node("%Stock") as Label).text)
	_check((bar.get_node("%Cap") as Label).text == "75/160", "used/capacity (%s)" % (bar.get_node("%Cap") as Label).text)
	_check((bar.get_node("%Cap") as Label).tooltip_text == "Storage 75/160: 16 stacks, 8 empty (10 of one good each)\n16 yard squares, 0 in storage buildings",
		"capacity tooltip counts stacks (%s)" % (bar.get_node("%Cap") as Label).tooltip_text)
	_check((bar.get_node("%CapIcon") as TextureRect).texture == ItemIcons.crate(), "capacity has the crate icon")
	var water_chip: Control = bar.get_node("%Chips/Chip_water")
	_check(bar.get_node("%CapIcon").get_global_rect().position.x - water_chip.get_global_rect().end.x >= 4, "gap between water and capacity")
	_check(bar.size.y <= 22, "top bar still <= 22 px (%d)" % bar.size.y)
	var food_chip: Control = bar.get_node("%Chips/Chip_food")
	_check(food_chip.tooltip_text.begins_with("Food 30: berries 30, carrots 0, eggs 0, milk 0"), "food tooltip (%s)" % food_chip.tooltip_text)
	w.fixture_set_stock(&"egg", 7)
	w.fixture_set_stock(&"water", 2)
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
	var list: StorageList = panel.get_node("%StorageList")
	var goods: Label = panel.get_node("%Goods")
	var status: Label = panel.get_node("%Status")

	# The camp is a shelter now: no list.
	tools.select(camp.id)
	await _frames(2)
	_check(not list.visible, "the camp shows no storage list (M16)")
	_check(status.visible and status.text.begins_with("Night shelter for the homeless"), "camp shelter line (%s)" % status.text)

	# A square of the start yard: its line, then the whole yard's goods.
	var wood_sq: Vector2i = Storage.nearest_with(w, town.id, &"wood", camp.cell)
	tools.select_square(wood_sq)
	await _frames(2)
	_check(panel.visible and (panel.get_node("%Title") as Label).text == "Storage yard", "a square opens the yard panel")
	_check(status.text == "This square: Wood %d/10" % (w.storage[wood_sq] as StorageSquare).qty, "square line (%s)" % status.text)
	_check(list.visible and not goods.visible, "the yard shows the storage list, not the goods line")
	var rows := _row_texts(list)
	_check(rows.map(func(r: Array) -> StringName: return r[0]) == [&"wood", &"berries", &"water"], "yard rows in order (%s)" % [rows])
	_check(rows.size() == 3 and rows[0][1] == "Wood" and rows[0][2] == "25" and rows[1][2] == "30" and rows[2][2] == "20", "names and amounts (%s)" % [rows])
	_check(rows.all(func(r: Array) -> bool: return r[3] == ItemIcons.texture(r[0])), "each row has its item's icon")
	var bar: ProgressBar = list.get_node("%Bar")
	var cap: Label = list.get_node("%CapLabel")
	_check(bar.max_value == 160 and bar.value == 75 and cap.text == "75/160", "capacity bar 75/160 (%s)" % cap.text)
	_check(cap.theme_type_variation != &"LabelWarn", "half full: no warning")
	var tip: String = list.rows()[1].tooltip_text
	_check(tip == "Berries: food. 30 in this yard, 30 in town", "row tooltip (%s)" % tip)
	var remove: Button = panel.get_node("%Remove")
	_check(not remove.visible, "no Demolish button on a square (erase with the Y tool)")

	# Updates reuse rows; new goods slot in by order.
	var wood_row: Control = list.rows()[0]
	_set_stock(host, &"wood", 40)
	_set_stock(host, &"stone", 5)
	await _frames(2)
	rows = _row_texts(list)
	_check(rows.map(func(r: Array) -> StringName: return r[0]) == [&"wood", &"stone", &"berries", &"water"], "stone slots in after wood (%s)" % [rows])
	_check(list.rows()[0] == wood_row and rows[0][2] == "40", "the wood row is reused and updated")
	_check(cap.text == "95/160", "bar follows (%s)" % cap.text)

	# Nearly full warns; empty says so.
	_set_stock(host, &"wood", 100)
	await _frames(2)
	_check(cap.theme_type_variation == &"LabelWarn", "90 %% full warns (%s)" % cap.text)
	for item: StringName in town.stock.keys():
		_set_stock(host, item, 0)
	await _frames(2)
	_check(list.rows().is_empty() and (list.get_node("%Empty") as Label).visible, "empty storage says Empty")
	_check(status.text == "This square: empty", "empty square line (%s)" % status.text)

	# Every good stored: panel stays on screen and clear of the goals panel.
	for item: StringName in Defs.items:
		_set_stock(host, item, 10)
	await _frames(3)
	_check(list.rows().size() == Defs.items.size(), "a row per good (%d)" % list.rows().size())
	var r := panel.get_global_rect()
	var goals: Control = ui.get_node("GoalsPanel")
	_check(Rect2(Vector2.ZERO, Vector2(640, 360)).encloses(r), "panel on screen (%s)" % r)
	_check(not goals.visible or not r.intersects(goals.get_global_rect()), "panel clear of the goals (%s vs %s)" % [r, goals.get_global_rect()])
	_check(r.size.x <= 142, "panel keeps its width (%s)" % r.size.x)

	# A separate yard lists only its own goods; the tooltip counts the town.
	var far := Vector2i(-1, -1)
	for y in range(camp.cell.y - 9, camp.cell.y + 10):
		for x in range(camp.cell.x - 9, camp.cell.x + 10):
			var c := Vector2i(x, y)
			if far == Vector2i(-1, -1) and Storage.can_paint(w, c) and Storage.yard_of(w, c).is_empty() \
					and [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN].all(func(d: Vector2i) -> bool: return not w.storage.has(c + d)):
				far = c
	_cmd(host, {type = &"PaintStorage", cells = [far]})
	(w.storage[far] as StorageSquare).item = &"carrot"  # fixture
	(w.storage[far] as StorageSquare).qty = 3
	town.recompute(w)
	tools.select_square(far)
	await _frames(2)
	rows = _row_texts(list)
	_check(rows.size() == 1 and rows[0][0] == &"carrot" and rows[0][2] == "3", "a lone square lists its own goods (%s)" % [rows])
	_check(cap.text == "3/10", "lone square capacity (%s)" % cap.text)
	_check(list.rows()[0].tooltip_text == "Carrot: food. 3 in this yard, 13 in town", "tooltip counts the town (%s)" % list.rows()[0].tooltip_text)
	_cmd(host, {type = &"EraseStorage", cells = [far]})
	await _frames(2)
	_check(not w.storage.has(far) and w.piles.has(far) and not panel.visible, "erasing the square drops its goods as a pile and closes the panel")
	var house: Building = w.buildings[_cmd(host, {type = &"DebugPlaceBuilding", def_id = &"house", cell = DevSpawner.best_spot(w, &"house", {})})]
	tools.select(house.id)
	await _frames(2)
	_check(list.visible and list.rows().is_empty(), "a house lists its pantry (M18; empty when new)")
	main.queue_free()
	await _frames(1)
