extends SceneTree
## M21 checks: storage buildings. Defs (Storage Shed 2x2 / 6 stacks, Storehouse 3x3 / 20, costs,
## Storage tab, not movable); a finished one adds empty stacks under off-map keys (a blueprint
## none) and the ledger counts them; carriers store at the door front; construction supply and
## dawn eating take from building stacks; demolish piles the goods, erases the stacks, and a
## carrier on its way copes; map code never sees the keys; saves keep the stacks, drop stray
## ones and restore missing ones; goal step 7 counts stacks. UI: real clicks Build -> Storage tab
## -> Storage Shed -> map; the panel lists goods, no worker circles; nothing drawn on the map.
## Run: godot --headless --path . -s tests/test_m21.gd

var _failures: Array[String] = []


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame
	_test_defs()
	_test_lifecycle()
	_test_carry()
	_test_supply_and_eat()
	_test_demolish()
	_test_map_keys()
	_test_saves()
	_test_goal()
	await _test_ui()
	for f in _failures:
		printerr("FAIL: " + f)
	print("M21 tests: %s" % ("PASS" if _failures.is_empty() else "%d failed" % _failures.size()))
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


func _place(host: LocalHost, def_id: StringName, reserved := {}) -> Building:
	var spot: Variant = SitePicker.best_spot(host.world, def_id, reserved)
	var id := _cmd(host, {type = &"DebugPlaceBuilding", def_id = def_id, cell = spot})
	var b: Building = host.world.buildings.get(id)
	if b != null:
		for c in b.cells():
			reserved[c] = true
	return b


## Fills every yard square so nothing more fits there (wood topped up, the rest stone).
func _fill_yard(w: WorldState) -> void:
	var town := w.first_town()
	w.fixture_set_stock(&"wood", (town.amount(&"wood") + 9) / 10 * 10)
	w.fixture_set_stock(&"stone", town.amount(&"stone") + town.empty_squares * StorageSquare.CAP)


func _put(w: WorldState, b: Building, i: int, item: StringName, qty: int) -> void:
	w._square_add(Storage.stack_key(b.id, i), item, qty)
	w.first_town().recompute(w)


# --- defs ---

func _test_defs() -> void:
	var shed := Defs.building(&"storage_shed")
	var big := Defs.building(&"storehouse")
	_check(shed.footprint == Vector2i(2, 2) and shed.door == Vector2i(1, 1), "shed 2x2, door bottom-right")
	_check(big.footprint == Vector2i(3, 3) and big.door == Vector2i(1, 2), "storehouse 3x3, door bottom-middle")
	_check(shed.cost == {&"wood": 8} and shed.build_work == 25, "shed costs 8 wood, 25 work (%s)" % [shed.cost])
	_check(big.cost == {&"wood": 20, &"stone": 10} and big.build_work == 60, "storehouse 20 wood + 10 stone, 60 work")
	_check(Storage.stack_count(&"storage_shed") == 6 and Storage.stack_count(&"storehouse") == 20, "6 and 20 stacks")
	_check(Storage.stack_count(&"house") == 0 and Storage.stack_count(&"woodcutter") == 0, "other buildings: none")
	_check(shed.category == &"storage" and big.category == &"storage" and shed.buildable and big.buildable, "both in the Storage tab")
	_check(not shed.movable and not big.movable, "neither moves (D8)")
	_check(shed.stamp_source == 1 and big.stamp_source == 0, "shed from Tiny Farm, storehouse from Tiny Town (D1/D2)")
	_check(BlueprintMenu.facts(shed) == "2x2, holds 6 stacks of 10", "shed facts (%s)" % BlueprintMenu.facts(shed))
	_check(BlueprintMenu.facts(big) == "3x3, holds 20 stacks of 10", "storehouse facts")


# --- lifecycle ---

func _test_lifecycle() -> void:
	var host := _host(2)
	var w := host.world
	var town := w.first_town()
	var cap := town.capacity
	var shed := _place(host, &"storage_shed")
	var stacks := Storage.stacks_of(w, shed)
	_check(stacks.size() == 6 and stacks.all(func(sq: StorageSquare) -> bool: return sq.is_empty() and sq.building_id == shed.id), "a finished shed adds 6 empty stacks")
	_check(stacks[0].cell == Storage.stack_key(shed.id, 0) and stacks[0].cell.x <= -2, "under off-map keys (%s)" % stacks[0].cell)
	_check(Storage.stand(w, stacks[0]) == shed.door_front(), "used from the door front")
	_check(town.capacity == cap + 60 and town.stacks == 22 and town.squares == 16, "capacity +60, 22 stacks, still 16 squares (%d, %d)" % [town.capacity, town.stacks])
	_check(town.empty_stacks == town.empty_squares + 6, "empty stacks count the shed's")
	# Order: yard first, then building stacks; the start stock never moved.
	var order := Storage.squares(w, town.id)
	_check(order[0].building_id < 0 and order[-1].building_id == shed.id, "yard squares first in stack order")
	# A blueprint has none until it's built.
	w.fixture_set_stock(&"wood", 40)
	w.fixture_set_stock(&"stone", 20)
	var spot: Variant = SitePicker.best_spot(w, &"storehouse", {})
	var bp_id := _cmd(host, {type = &"PlaceBuilding", def_id = &"storehouse", cell = spot})
	var bp: Building = w.buildings.get(bp_id)
	_check(bp != null and Storage.stacks_of(w, bp).is_empty(), "a storehouse blueprint has no stacks")
	if bp != null:
		var done := _count(host, &"BuildingCompleted")
		for i in 100:
			host.advance_ticks(30)
			if done.any(func(ev: Dictionary) -> bool: return ev.building_id == bp_id):
				break
		_check(bp.is_complete() and Storage.stacks_of(w, bp).size() == 20, "built: 20 stacks (%s)" % Storage.stacks_of(w, bp).size())
		_check(town.stacks == 42, "42 stacks (%d)" % town.stacks)
	host.free()


# --- carrying ---

func _test_carry() -> void:
	var host := _host(3)
	var w := host.world
	_fill_yard(w)
	var shed := _place(host, &"storage_shed")
	var wk: Worker = w.workers.values()[0]
	wk.carry_item = &"berries"
	wk.carry_qty = 4
	var stored := []
	var last_step := [wk.cell]  # signals arrive after the tick, so track where it walked
	host.event_emitted.connect(func(ev: Dictionary) -> void:
		if ev.type == &"WorkerMoved" and ev.worker_id == wk.id:
			last_step[0] = ev.to
		elif ev.type == &"ItemsStored" and ev.worker_id == wk.id:
			stored.append([ev.cell, last_step[0]]))
	var dropped := _count(host, &"ItemsDropped")
	for i in 200:
		host.advance_ticks(1)
		if wk.carry_qty == 0:
			break
	_check(stored.size() == 1 and stored[0][0] == Storage.stack_key(shed.id, 0), "a carrier stores berries in the shed's first stack (%s)" % [stored])
	_check(not stored.is_empty() and stored[0][1] == shed.door_front(), "standing at its door front (%s vs %s)" % [stored[0][1] if not stored.is_empty() else null, shed.door_front()])
	_check(dropped.is_empty(), "nothing dropped")
	var town := w.first_town()
	_check(town.amount(&"berries") >= 4 and Storage.stacks_of(w, shed)[0].qty == 4, "the ledger counts it")
	# Overflow: a second good goes into the next stack, never mixed.
	wk.carry_item = &"carrot"
	wk.carry_qty = 3
	for i in 200:
		host.advance_ticks(1)
		if wk.carry_qty == 0:
			break
	var s := Storage.stacks_of(w, shed)
	_check(s[0].item == &"berries" and s[1].item == &"carrot" and s[1].qty == 3, "one good per stack (%s/%s)" % [s[0].item, s[1].item])
	host.free()


# --- taking ---

func _test_supply_and_eat() -> void:
	var host := _host(4)
	var w := host.world
	var town := w.first_town()
	var shed := _place(host, &"storage_shed")
	w.fixture_set_stock(&"wood", 0)
	_put(w, shed, 0, &"wood", 10)
	var withdrawn := _count(host, &"ItemsWithdrawn")
	var spot: Variant = SitePicker.best_spot(w, &"house", {})
	var house_id := _cmd(host, {type = &"PlaceBuilding", def_id = &"house", cell = spot})
	for i in 60:
		host.advance_ticks(10)
		if (w.buildings[house_id] as Building).is_complete():
			break
	var from_shed := withdrawn.filter(func(ev: Dictionary) -> bool: return ev.cell == Storage.stack_key(shed.id, 0))
	_check(not from_shed.is_empty() and (w.buildings[house_id] as Building).is_complete(), "builders fetch the house's wood from the shed (%d trips)" % from_shed.size())
	_check(Storage.stacks_of(w, shed)[0].qty == 0, "its stack emptied")
	# Dawn: the only food sits in the shed.
	for food: StringName in [&"berries", &"carrot", &"turnip", &"corn", &"cabbage", &"egg", &"milk"]:
		w.fixture_set_stock(food, 0)
	for b: Building in w.buildings.values():
		b.pantry.clear()
	_put(w, shed, 1, &"berries", 10)
	var ate := _count(host, &"WorkerAte")
	var day := w.day
	for i in 2 * w.ticks_per_day:
		host.advance_ticks(1)
		if w.day > day:
			break
	var from_stack := ate.filter(func(ev: Dictionary) -> bool: return ev.get("cell", Vector2i.ZERO) == Storage.stack_key(shed.id, 1))
	# (the house's residents may also stock their pantry from it at nightfall)
	_check(not from_stack.is_empty() and Storage.stacks_of(w, shed)[1].qty <= 10 - from_stack.size(), "villagers eat from the shed at dawn (%d meals)" % from_stack.size())
	_check(town.amount(&"berries") == Storage.stacks_of(w, shed)[1].qty, "ledger follows")
	host.free()


# --- demolish ---

func _test_demolish() -> void:
	var host := _host(5)
	var w := host.world
	var town := w.first_town()
	_fill_yard(w)
	var shed := _place(host, &"storage_shed")
	_put(w, shed, 0, &"wood", 10)
	_put(w, shed, 1, &"stone", 7)
	var cap := town.capacity
	# A carrier on its way to the shed when it goes.
	var wk: Worker = w.workers.values()[1]
	wk.carry_item = &"berries"
	wk.carry_qty = 5
	host.advance_ticks(1)
	_check(wk.job != null and wk.job.store_cell.x <= -2, "a carrier heads for the shed")
	var door := shed.door_cell()
	_cmd(host, {type = &"Demolish", building_id = shed.id})
	_check(not w.buildings.has(shed.id), "demolished")
	_check(not w.storage.has(Storage.stack_key(shed.id, 0)) and not w.storage.has(Storage.stack_key(shed.id, 5)), "its stacks are gone")
	var pile: Pile = w.piles.get(door)
	_check(pile != null and pile.items.get(&"wood", 0) == 10 and pile.items.get(&"stone", 0) == 7, "its goods lie at the door (%s)" % [pile.items if pile else null])
	_check(town.capacity == cap - 60 and town.stacks == 16, "capacity back to the yard (%d)" % town.capacity)
	for i in 120:
		host.advance_ticks(1)
		if wk.carry_qty == 0:
			break
	_check(wk.carry_qty == 0, "the carrier dropped its berries instead of hanging on (no room anywhere)")
	host.free()


# --- keys never reach map code ---

func _test_map_keys() -> void:
	var host := _host(6)
	var w := host.world
	var town := w.first_town()
	var shed := _place(host, &"storage_shed")
	_put(w, shed, 0, &"wood", 10)
	var yard_cell: Vector2i = Storage.squares(w, town.id)[0].cell
	var yard := Storage.yard_of(w, yard_cell)
	_check(yard.size() == 16 and yard.all(func(c: Vector2i) -> bool: return c.x >= 0), "the yard is just the 16 squares")
	_check(not Storage.can_paint(w, Storage.stack_key(shed.id, 0)), "a key isn't paintable ground")
	var rejected := []
	host.command_rejected.connect(func(_a: int, _c: Dictionary, reason: StringName) -> void: rejected.append(reason))
	_cmd(host, {type = &"EraseStorage", cells = [Storage.stack_key(shed.id, 0)]})
	_check(rejected == [&"no_storage"] and (w.storage[Storage.stack_key(shed.id, 0)] as StorageSquare).qty == 10, "EraseStorage can't erase a shed's stack (%s)" % [rejected])
	var ring := SaveGame._ring_around_yard(w, town.id, 1)
	_check(not ring.is_empty() and ring.all(func(c: Vector2i) -> bool: return c.x >= 0 and w.map.in_bounds(c)), "growing the yard rings the yard, not the keys")
	# Painting and a new building still work with a stocked shed.
	var before := town.squares
	_cmd(host, {type = &"PaintStorage", cells = [ring[0]]})
	_check(town.squares == before + 1, "paint still works")
	_check(_place(host, &"woodcutter") != null, "placing still works")
	host.free()


# --- saves ---

func _test_saves() -> void:
	var host := _host(7)
	var w := host.world
	var reserved := {}
	var shed := _place(host, &"storage_shed", reserved)
	var big := _place(host, &"storehouse", reserved)
	var house := _place(host, &"house", reserved)
	_put(w, shed, 2, &"egg", 6)
	_put(w, big, 19, &"stone", 10)
	var data := JSON.parse_string(JSON.stringify(host.save_state())) as Dictionary
	var back := LocalHost.new()
	_check(back.load_state(data.duplicate(true)), "loads")
	var bw := back.world
	_check(Storage.stacks_of(bw, bw.buildings[shed.id]).size() == 6 and Storage.stacks_of(bw, bw.buildings[big.id]).size() == 20, "stacks come back")
	var e: StorageSquare = bw.storage[Storage.stack_key(shed.id, 2)]
	_check(e.item == &"egg" and e.qty == 6 and e.building_id == shed.id, "with their goods")
	_check((bw.storage[Storage.stack_key(big.id, 19)] as StorageSquare).qty == 10, "the 20th stack too")
	_check(bw.first_town().stacks == w.first_town().stacks and bw.first_town().capacity == w.first_town().capacity, "same ledger")
	back.free()
	# Hand-edited: a stack on a house (dropped, goods piled at the camp door) and a missing one.
	var bad := data.duplicate(true)
	(bad.storage as Array).append([Storage.stack_key(house.id, 0).x, 0, w.first_town().id, "wood", 9])
	var key := Storage.stack_key(shed.id, 5)
	bad.storage = (bad.storage as Array).filter(func(a: Array) -> bool: return not (int(a[0]) == key.x and int(a[1]) == key.y))
	var odd := LocalHost.new()
	_check(odd.load_state(bad), "an odd save loads")
	var ow := odd.world
	_check(not ow.storage.has(Storage.stack_key(house.id, 0)), "a house has no stacks")
	var camp: Building = ow.buildings[ow.first_town().hub_id]
	var pile: Pile = ow.piles.get(camp.door_front())
	_check(pile != null and pile.items.get(&"wood", 0) == 9, "its goods lie at the camp")
	_check(ow.storage.has(key) and (ow.storage[key] as StorageSquare).is_empty(), "a missing shed stack is back, empty")
	odd.free()
	host.free()


# --- goal ---

func _test_goal() -> void:
	var host := _host(8)
	var w := host.world
	var town := w.first_town()
	town.goal_step = GoalSystem.index_of(&"S_storage")
	var step := GoalSystem.current(town)
	_check(step.kind == &"storage_stacks" and step.title == "Grow storage", "step 7: Grow storage")
	_check(GoalSystem.progress(w, town, step) == 16, "the start yard counts 16")
	var big := _place(host, &"storehouse")
	_check(GoalSystem.progress(w, town, step) == 36, "a storehouse adds 20 (%d)" % GoalSystem.progress(w, town, step))
	host.advance_ticks(1)
	_check(town.goal_step == GoalSystem.index_of(&"S_storage") + 1, "and finishes the step")
	_check(big != null, "placed")
	host.free()


# --- UI ---

func _press(control: Control) -> void:
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = control.get_global_rect().get_center()
	root.push_input(press)
	var release := press.duplicate() as InputEventMouseButton
	release.pressed = false
	root.push_input(release)
	await _frames(2)


func _press_at(pos: Vector2) -> void:
	var move := InputEventMouseMotion.new()
	move.position = pos
	root.push_input(move)
	await _frames(1)
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = pos
	root.push_input(press)
	var release := press.duplicate() as InputEventMouseButton
	release.pressed = false
	root.push_input(release)
	await _frames(2)


func _test_ui() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	(main.get_node("Settings") as GameSettings).path = "user://settings_headless.cfg"
	root.add_child(main)
	await _frames(3)
	var host: LocalHost = main.get_node("LocalHost")
	var w := host.world
	w.speed = 0
	var tools: ToolController = main.get_node("Tools")
	var menu: BlueprintMenu = main.get_node("UI/BlueprintMenu")
	var panel: BuildingPanel = main.get_node("UI/BuildingPanel")
	var view: StorageView = main.get_node("WorldView/Storage")
	# Build -> Storage tab -> Storage Shed -> the map.
	menu.open()
	await _frames(2)
	await _press(menu.tab_button(&"storage"))
	_check(menu.current_tab == &"storage", "Storage tab open")
	var shed_row := menu.row_button(&"storage_shed")
	var big_row := menu.row_button(&"storehouse")
	_check(shed_row != null and shed_row.is_visible_in_tree() and big_row != null and big_row.is_visible_in_tree(), "both rows under the yard row")
	await _press(shed_row)
	_check(tools.mode == ToolController.Mode.PLACE and tools.def_id == &"storage_shed", "picking the row arms the shed")
	var spot: Vector2i = SitePicker.best_spot(w, &"storage_shed", {})
	var hover := spot + Defs.building(&"storage_shed").footprint / 2
	var before := w.buildings.size()
	await _press_at(tools.get_canvas_transform() * (Vector2(hover * 16) + Vector2(8, 8)))
	host.advance_ticks(0)
	var placed: Building = null
	for b: Building in w.buildings.values():
		if b.def_id == &"storage_shed":
			placed = b
	_check(w.buildings.size() == before + 1 and placed != null and placed.cell == spot and not placed.is_complete(), "a shed blueprint where clicked")
	tools.set_mode(ToolController.Mode.SELECT)
	await _frames(1)
	# A finished storehouse with goods: its panel.
	var big := _place(host, &"storehouse")
	_put(w, big, 0, &"wood", 10)
	_put(w, big, 1, &"egg", 4)
	view.refresh()
	tools.select(big.id)
	await _frames(3)
	_check((panel.get_node("%Title") as Label).text == "Storehouse", "panel title")
	_check((panel.get_node("%Status") as Label).text == "Stacks used 2/20", "stacks line (%s)" % (panel.get_node("%Status") as Label).text)
	var list: StorageList = panel.get_node("%StorageList")
	_check(list.visible and (list.get_node("%CapLabel") as Label).text == "14/200", "goods list with 14/200 (%s)" % (list.get_node("%CapLabel") as Label).text)
	_check(not (panel.get_node("%Slots") as Control).visible, "no worker circles")
	var stocked_yard := w.storage.values().filter(func(sq: StorageSquare) -> bool: return sq.qty > 0 and sq.building_id < 0).size()
	_check((view.get_node("Stacks") as TileMapLayer).get_used_cells().size() == stocked_yard, "the map draws yard stacks only")
	var cap: Label = main.get_node("UI/TopBar").get_node("%Cap")
	await _frames(2)
	_check(cap.tooltip_text.ends_with("16 yard squares, 20 in storage buildings"), "top bar tooltip (%s)" % cap.tooltip_text)
	var goals: Node = main.get_node("UI/GoalsPanel")
	var town := w.first_town()
	_check(GoalsPanel.yard_where_text() == "Press B, Storage tab: Storage yard or Storage Shed.", "goal text names both")
	# The demolish tool (X) removes a yard square with a click; its goods drop as a pile there.
	var town_sq: StorageSquare = null
	for sq: StorageSquare in Storage.squares(w, w.first_town().id):
		if sq.building_id < 0 and sq.qty > 0 and town_sq == null:
			town_sq = sq
	var sq_cell := town_sq.cell
	var sq_item := town_sq.item
	var sq_qty := town_sq.qty
	var squares_before := town.squares
	tools.set_mode(ToolController.Mode.DEMOLISH)
	await _frames(1)
	var cam: Camera2D = main.get_node("Camera")
	cam.position = Vector2(sq_cell * 16) + Vector2(8, 8)  # the square in the middle of the screen, clear of panels
	await _frames(2)
	await _press_at(tools.get_canvas_transform() * (Vector2(sq_cell * 16) + Vector2(8, 8)))
	host.advance_ticks(0)
	await _frames(1)
	_check(not w.storage.has(sq_cell) and town.squares == squares_before - 1, "X + click removes the square (%d -> %d)" % [squares_before, town.squares])
	var left: Pile = w.piles.get(sq_cell)
	_check(left != null and left.items.get(sq_item, 0) == sq_qty, "its %d %s lie there as a pile" % [sq_qty, sq_item])
	_check(tools.hint.contains("storage square"), "the hint says so (%s)" % tools.hint)
	_check(w.buildings.has(big.id) and Storage.stacks_of(w, big).size() == 20, "the storehouse is untouched")
	tools.set_mode(ToolController.Mode.SELECT)
	tools.select(-1)
	_check(goals != null and town != null, "scene ok")
	main.queue_free()
	await _frames(1)
