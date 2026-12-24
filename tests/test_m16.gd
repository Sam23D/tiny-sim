extends SceneTree
## M16 checks: storage yards. Stack art for every good; the start yard (4x4 beside the camp,
## same per seed, start stock poured in); paint/erase rules (grass only, erase drops a pile);
## buildings, fields and walkways stay off squares; one good per square, 10 at most; carriers
## top up stacks before empty squares, split a load across squares and re-route when a square
## filled up on the way; goods are dropped only when no square has room for *that* good;
## withdrawals use the nearest square, eating and drinking the smallest stack; the well stops
## only without room for water; conservation over 3 days; save v6 and the v5 migration
## (goods kept, storehouse refunded); UI: Y tool drag paints, Ctrl+drag erases, the view's
## sprites and pips, the goal step.
## Run: godot --headless --path . -s tests/test_m16.gd

const DAY := 360

var _failures: Array[String] = []


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame
	_test_data()
	_test_start_yard()
	_test_paint_rules()
	_test_unload_rules()
	_test_reroute()
	_test_drop_only_without_room()
	_test_withdrawals()
	_test_well_room()
	_test_conservation()
	_test_saves()
	await _test_ui()
	for f in _failures:
		printerr("FAIL: " + f)
	print("M16 tests: %s" % ("PASS" if _failures.is_empty() else "%d failed" % _failures.size()))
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


func _rejections(host: LocalHost) -> Array[StringName]:
	var out: Array[StringName] = []
	host.command_rejected.connect(func(_a: int, _c: Dictionary, r: StringName) -> void: out.append(r))
	return out


## A paintable cell with no square beside it (a lone square).
func _lone_cell(w: WorldState) -> Vector2i:
	var camp: Building = w.buildings[w.first_town().hub_id]
	for r in range(2, 12):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var c := camp.cell + Vector2i(dx, dy)
				if Storage.can_paint(w, c) and [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN].all(
						func(d: Vector2i) -> bool: return not w.storage.has(c + d)):
					return c
	return Storage.NO_CELL


## A carrier with `qty` of `item`, standing on `cell`, delivering (fixture).
func _carrier(host: LocalHost, item: StringName, qty: int) -> Worker:
	var w := host.world
	var wk: Worker = w.workers[w.first_town().worker_ids[0]]
	wk.carry_item = item
	wk.carry_qty = qty
	return wk


func _goods_total(w: WorldState, item: StringName) -> int:
	var n := w.first_town().amount(item)
	for wk: Worker in w.workers.values():
		if wk.carry_item == item:
			n += wk.carry_qty
	for p: Pile in w.piles.values():
		n += int(p.items.get(item, 0))
	return n


# --- data ---

func _test_data() -> void:
	Defs.ensure_loaded()
	var seen := {}
	for id: StringName in Defs.items:
		var d := Defs.item(id)
		_check(d.stack_atlas != Vector2i.ZERO or d.stack_source != 0, "%s has stack art" % id)
		seen[[d.stack_source, d.stack_atlas]] = true
	_check(seen.size() == Defs.items.size(), "every good has its own stack sprite")
	_check(Defs.building(&"storehouse").footprint == Vector2i(3, 3), "the 3x6 storehouse is retired (P1); the id is the 3x3 M21 Storehouse now")
	_check(Defs.building(&"camp").components.is_empty(), "the camp stores nothing itself (P2)")


# --- start yard ---

func _test_start_yard() -> void:
	var a := _host(3)
	var b := _host(3)
	var w := a.world
	var town := w.first_town()
	var cells: Array = w.storage.keys()
	cells.sort()
	var other: Array = b.world.storage.keys()
	other.sort()
	_check(cells.size() == 16 and cells == other, "start yard: 16 squares, the same for a seed")
	var lo: Vector2i = cells[0]
	var hi: Vector2i = cells[0]
	for c: Vector2i in cells:
		lo = Vector2i(mini(lo.x, c.x), mini(lo.y, c.y))
		hi = Vector2i(maxi(hi.x, c.x), maxi(hi.y, c.y))
	_check(hi - lo == Vector2i(3, 3), "the start yard is a 4x4 block (%s..%s)" % [lo, hi])
	var camp: Building = w.buildings[town.hub_id]
	_check(Vector2(lo).distance_to(camp.center()) < 8.0, "the start yard sits by the camp")
	_check(town.amount(&"berries") == 30 and town.amount(&"wood") == 25 and town.amount(&"water") == 20, "start stock in the yard")
	_check(town.squares == 16 and town.empty_squares == 8, "3 berry, 3 wood, 2 water squares; 8 empty (%d)" % town.empty_squares)
	for sq: StorageSquare in w.storage.values():
		_check(sq.qty <= StorageSquare.CAP and (sq.qty == 0) == (sq.item == &""), "square %s holds one good, at most 10" % sq.cell)
	for s in [1, 2, 5, 11, 21]:
		var h := _host(s)
		_check(h.world.first_town().squares == 16, "seed %d: a full start yard" % s)
		h.free()
	a.free()
	b.free()


# --- paint / erase ---

func _test_paint_rules() -> void:
	var host := _host(5)
	var w := host.world
	var reasons := _rejections(host)
	var camp: Building = w.buildings[w.first_town().hub_id]
	var c := _lone_cell(w)
	_cmd(host, {type = &"PaintStorage", cells = [c, Vector2i(0, 0), camp.cell, camp.door_front()]})
	_check(w.storage.has(c) and not w.storage.has(Vector2i(0, 0)) and not w.storage.has(camp.cell) and not w.storage.has(camp.door_front()),
		"only open grass is painted (not forest, buildings or door fronts)")
	_check(w.first_town().squares == 17, "17 squares")
	_cmd(host, {type = &"PaintStorage", cells = [Vector2i(0, 0)]})
	_check(reasons == [&"no_valid_cells"], "painting the forest is rejected (%s)" % [reasons])
	# Fields, walkways and buildings stay off squares.
	_check(not FieldCommands.can_paint(w, c), "no field on a square")
	_check(WalkwayCommands.plan_error(w, &"dirt_path", c) == &"on_storage", "no walkway on a square")
	_check(BuildingCommands.placement_error(w, Defs.building(&"well"), c + Vector2i(0, -1)) != &""
		or BuildingCommands.placement_error(w, Defs.building(&"well"), c) == &"on_storage", "no building on a square")
	_check(BuildingCommands.placement_error(w, Defs.building(&"well"), c) == &"on_storage", "placing on a square says why")
	# Erasing a stocked square drops its goods as a pile (P7).
	var sq: StorageSquare = w.storage[c]
	sq.item = &"stone"  # fixture
	sq.qty = 7
	w.first_town().recompute(w)
	_cmd(host, {type = &"EraseStorage", cells = [c]})
	_check(not w.storage.has(c) and w.piles.has(c) and (w.piles[c] as Pile).items.get(&"stone", 0) == 7, "erasing drops a pile of 7 stone")
	_check(w.first_town().squares == 16 and w.first_town().amount(&"stone") == 0, "the ledger follows")
	host.advance_ticks(DAY / 2)
	_check(w.piles.is_empty() and w.first_town().amount(&"stone") == 7, "haulers move the pile into the yard")
	host.free()


# --- unload ---

func _test_unload_rules() -> void:
	var host := _host(2)
	var w := host.world
	var town := w.first_town()
	w.fixture_set_stock(&"wood", 7)  # one wood square with room 3
	var stack := Storage.nearest_with(w, town.id, &"wood", Vector2i.ZERO)
	var wk := _carrier(host, &"wood", 5)
	var route := Storage.drop_target(w, wk)
	_check(route.get("cell") == stack, "a carrier tops up the wood stack before an empty square (P5)")
	# On arrival: 3 fit, the other 2 go on to an empty square.
	wk.cell = stack
	host.submit({type = &"SetSpeed", multiplier = 1})
	host.advance_ticks(0)
	var stored := []
	host.event_emitted.connect(func(ev: Dictionary) -> void:
		if ev.type == &"ItemsStored":
			stored.append([ev.cell, ev.qty]))
	HaulSystem.deliver_or_drop(w, wk, func(t: StringName, p: Dictionary) -> void: host._emit(t, p))
	for i in 30:
		host.advance_ticks(1)
		if wk.carry_qty == 0:
			break
	_check(stored.size() == 2 and stored[0] == [stack, 3] and stored[1][1] == 2, "splits 3 + 2 across squares (%s)" % [stored])
	_check((w.storage[stack] as StorageSquare).qty == 10 and town.amount(&"wood") == 12, "stack full, nothing lost")
	host.free()


func _test_reroute() -> void:
	# Three carriers head for the yard's last free square: the first fills it, the others go on
	# to stacks with room or drop only when nothing has room.
	var host := _host(4)
	var w := host.world
	var town := w.first_town()
	w.fixture_set_stock(&"stone", (town.empty_squares - 1) * StorageSquare.CAP)  # one empty square left
	_check(town.empty_squares == 1, "fixture: one empty square")
	var before := _goods_total(w, &"egg")
	var carriers: Array[Worker] = []
	for i in 3:
		var wk: Worker = w.workers[town.worker_ids[i]]
		wk.carry_item = &"egg"
		wk.carry_qty = 5
		carriers.append(wk)
	for wk in carriers:
		HaulSystem.deliver_or_drop(w, wk, func(t: StringName, p: Dictionary) -> void: host._emit(t, p))
	host.advance_ticks(60)
	_check(town.amount(&"egg") == 10, "the free square took 10 eggs (%d)" % town.amount(&"egg"))
	_check(carriers.all(func(wk: Worker) -> bool: return wk.carry_qty == 0), "nobody keeps carrying")
	_check(_goods_total(w, &"egg") == before + 15 and w.piles.size() == 1, "the last 5 eggs are dropped, none lost")
	host.free()


func _test_drop_only_without_room() -> void:
	# Plenty of room overall, but none for this good: dropped. Room for it: stored.
	var host := _host(6)
	var w := host.world
	var town := w.first_town()
	w.fixture_set_stock(&"stone", town.empty_squares * StorageSquare.CAP)  # every empty square has stone
	w.fixture_set_stock(&"wood", 30)
	var wk := _carrier(host, &"wood", 4)
	_check(not Storage.has_room(w, town.id, &"wood") and Storage.has_room(w, town.id, &"stone") == false, "fixture: no room for wood")
	w.fixture_set_stock(&"stone", town.amount(&"stone") - 5)  # room for 5 stone, still none for wood
	_check(Storage.has_room(w, town.id, &"stone") and not Storage.has_room(w, town.id, &"wood"), "room for stone only")
	HaulSystem.deliver_or_drop(w, wk, func(t: StringName, p: Dictionary) -> void: host._emit(t, p))
	_check(wk.carry_qty == 0 and w.piles.has(wk.cell), "wood with no wood room is dropped, even with stone room")
	var wk2: Worker = w.workers[town.worker_ids[1]]
	wk2.carry_item = &"stone"
	wk2.carry_qty = 4
	HaulSystem.deliver_or_drop(w, wk2, func(t: StringName, p: Dictionary) -> void: host._emit(t, p))
	_check(wk2.job != null and wk2.job.kind == Job.Kind.DELIVER, "stone with room is delivered")
	host.free()


# --- withdrawals ---

func _test_withdrawals() -> void:
	var host := _host(7)
	var w := host.world
	var town := w.first_town()
	# Dawn: everyone eats the most plentiful food from its smallest stack.
	w.fixture_set_stock(&"berries", 23)  # stacks 10, 10, 3
	var smallest := Storage.smallest_stack(w, town.id, &"berries")
	_check((w.storage[smallest] as StorageSquare).qty == 3, "smallest berry stack is the 3")
	var ate := []
	host.event_emitted.connect(func(ev: Dictionary) -> void:
		if ev.type == &"WorkerAte":
			ate.append(ev.cell))
	host.advance_ticks(DAY - w.time_of_day())
	_check(ate.size() == 5 and ate[0] == smallest and ate[2] == smallest, "eating empties the small stack first (%s)" % [ate])
	_check((w.storage[smallest] as StorageSquare).is_empty() or (w.storage[smallest] as StorageSquare).item == &"berries", "a drained square is empty again")
	# Builders fetch from the nearest square holding the material.
	w.fixture_set_stock(&"wood", 25)
	var site_id := _cmd(host, {type = &"PlaceBuilding", def_id = &"house", cell = DevSpawner.best_spot(w, &"house", {})})
	var took := []
	host.event_emitted.connect(func(ev: Dictionary) -> void:
		if ev.type == &"ItemsWithdrawn":
			took.append(ev))
	host.advance_ticks(40)
	_check(not took.is_empty() and took.all(func(ev: Dictionary) -> bool:
		return w.storage.has(ev.cell) and ev.item == &"wood"), "builders take wood from squares (%d trips)" % took.size())
	_check(w.buildings.has(site_id), "the site exists")
	host.free()


func _test_well_room() -> void:
	var host := _host(8)
	var w := host.world
	var town := w.first_town()
	var well_id := _cmd(host, {type = &"DebugPlaceBuilding", def_id = &"well", cell = DevSpawner.best_spot(w, &"well", {})})
	var well: Building = w.buildings[well_id]
	w.fixture_set_stock(&"water", 0)
	w.fixture_set_stock(&"stone", town.empty_squares * StorageSquare.CAP - 5)  # room left, but only for stone
	_check(not Storage.has_room(w, town.id, &"water") and town.used() < town.capacity, "fixture: room, none for water")
	_check(ProductionSystem.status(w, well) == "Storage full", "the well stops without room for water (%s)" % ProductionSystem.status(w, well))
	w.fixture_set_stock(&"stone", town.amount(&"stone") - 10)
	_check(ProductionSystem.status(w, well) != "Storage full", "a free square restarts it (%s)" % ProductionSystem.status(w, well))
	host.free()


# --- conservation ---

func _test_conservation() -> void:
	var host := _host(11)
	var w := host.world
	for def_id: StringName in [&"woodcutter", &"forager", &"well"]:
		host.submit({type = &"DebugPlaceBuilding", def_id = def_id, cell = DevSpawner.best_spot(w, def_id, {})})
	host.advance_ticks(0)
	var made := {}
	var used := {}
	var tally := func(ev: Dictionary) -> void:
		if ev.type in [&"NodeHarvested", &"CraftCompleted", &"FieldWorked", &"ProduceCollected"] and ev.has("item"):
			made[ev.item] = int(made.get(ev.item, 0)) + int(ev.get("qty", 0))
		elif ev.type == &"WorkerAte" or ev.type == &"WorkerDrank":
			used[ev.item] = int(used.get(ev.item, 0)) + 1
		elif ev.type == &"MaterialsDelivered":
			used[ev.item] = int(used.get(ev.item, 0)) + int(ev.qty)
		elif ev.type == &"TroughFilled":
			used[&"water"] = int(used.get(&"water", 0)) + int(ev.qty)
	host.event_emitted.connect(tally)
	var start := {}
	for item: StringName in [&"wood", &"berries", &"water"]:
		start[item] = _goods_total(w, item)
	host.advance_ticks(DAY * 3)
	for item: StringName in [&"wood", &"berries", &"water"]:
		var now := _goods_total(w, item)
		var want: int = int(start[item]) + int(made.get(item, 0)) - int(used.get(item, 0))
		_check(now == want, "%s conserved over 3 days (%d = %d + %d made - %d used)" % [item, now, start[item], made.get(item, 0), used.get(item, 0)])
	for sq: StorageSquare in w.storage.values():
		_check(sq.qty >= 0 and sq.qty <= StorageSquare.CAP, "square %s within 0..10 (%d)" % [sq.cell, sq.qty])
	host.free()


# --- saves ---

func _test_saves() -> void:
	var host := _host(5)
	var w := host.world
	_cmd(host, {type = &"PaintStorage", cells = [_lone_cell(w)]})
	w.fixture_set_stock(&"carrot", 14)
	var data := JSON.parse_string(JSON.stringify(host.save_state())) as Dictionary
	_check(int(data.version) >= 6 and (data.storage as Array).size() == 17, "saves are version 6+ with 17 squares")
	var back := LocalHost.new()
	_check(back.load_state(data), "a v6 save loads")
	var keys_a: Array = w.storage.keys()
	keys_a.sort()
	var keys_b: Array = back.world.storage.keys()
	keys_b.sort()
	_check(keys_a == keys_b and back.world.first_town().stock == w.first_town().stock, "squares and stock round-trip")
	for c: Vector2i in w.storage:
		var a: StorageSquare = w.storage[c]
		var b: StorageSquare = back.world.storage[c]
		_check(a.item == b.item and a.qty == b.qty and a.town_id == b.town_id, "square %s round-trips" % c)
	back.free()

	# A v5 save: goods in the camp and a storehouse, which is retired and refunded.
	var old := data.duplicate(true)
	old.version = 5
	old.erase("storage")
	var camp_d: Dictionary = (old.buildings as Array).filter(func(d: Dictionary) -> bool: return d.def == "camp")[0]
	camp_d.storage = {"wood": 120, "berries": 45, "water": 33, "stone": 9}
	var store_cell := [int(camp_d.cell[0]) + 9, int(camp_d.cell[1]) - 8]
	(old.buildings as Array).append({id = 900, def = "storehouse", town_id = camp_d.town_id, cell = store_cell, complete = true,
		storage = {"carrot": 60}, workers = [], residents = [], delivered = {}, work_done = 70})
	(old.towns[0].building_ids as Array).append(900)
	old.next_id = maxi(int(old.next_id), 901)
	var mig := LocalHost.new()
	_check(mig.load_state(old), "a v5 save loads")
	var mw := mig.world
	var t := mw.first_town()
	_check(not mw.buildings.has(900) and not t.building_ids.has(900), "the storehouse is gone")
	var keep := {&"wood": 120, &"berries": 45, &"water": 33, &"stone": 9, &"carrot": 60}
	for item: StringName in keep:
		var n := t.amount(item)
		for p: Pile in mw.piles.values():
			n += int(p.items.get(item, 0))
		var refund := 0
		if item == &"wood":
			refund = 20
		elif item == &"stone":
			refund = 10
		_check(n == keep[item] + refund, "%s kept through the migration (%d, want %d)" % [item, n, keep[item] + refund])
	_check(t.squares >= 16 and t.used() == 267, "the yard grew to hold the goods (%d squares, %d stored)" % [t.squares, t.used()])
	var refund_pile: Pile = mw.piles.get(Vector2i(store_cell[0], store_cell[1]) + SaveGame.STOREHOUSE_DOOR)
	_check(refund_pile != null and refund_pile.items.get(&"wood", 0) == 20 and refund_pile.items.get(&"stone", 0) == 10, "the storehouse is refunded at its door")
	mig.free()
	host.free()


# --- UI ---

func _test_ui() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(3)
	var host: LocalHost = main.get_node("LocalHost")
	var w := host.world
	w.speed = 0
	var tools: ToolController = main.get_node("Tools")
	var view: StorageView = main.get_node("WorldView/Storage")
	var stacks: TileMapLayer = view.get_node("Stacks")
	var town := w.first_town()
	# The view draws the good's stack on every stocked square.
	var stocked := w.storage.values().filter(func(sq: StorageSquare) -> bool: return sq.qty > 0)
	_check(stacks.get_used_cells().size() == stocked.size() and stocked.size() == 8, "a stack sprite per stocked square (%d)" % stacks.get_used_cells().size())
	for sq: StorageSquare in stocked:
		var d := Defs.item(sq.item)
		_check(stacks.get_cell_source_id(sq.cell) == d.stack_source and stacks.get_cell_atlas_coords(sq.cell) == d.stack_atlas, "%s shows %s's stack" % [sq.cell, sq.item])
	_check(StorageView.pip_count(10) == 5 and StorageView.pip_count(5) == 3 and StorageView.pip_count(1) == 1 and StorageView.pip_count(0) == 0, "pips: one per 2 goods")

	# Y picks the storage tool; a drag paints a rectangle; Ctrl+drag erases it.
	var y := InputEventAction.new()
	y.action = &"tool_storage"
	y.pressed = true
	root.push_input(y)
	await _frames(1)
	_check(tools.mode == ToolController.Mode.STORAGE, "Y picks the storage tool")
	var a := _lone_cell(w)
	var b := a
	for dx in range(1, 4):
		if Storage.can_paint(w, a + Vector2i(dx, 0)):
			b = a + Vector2i(dx, 0)
		else:
			break
	var before := town.squares
	await _drag(tools, a, b, false)
	host.advance_ticks(0)
	_check(town.squares == before + (b.x - a.x + 1), "a drag paints the row (%d -> %d)" % [before, town.squares])
	await _drag(tools, a, b, true)
	host.advance_ticks(0)
	_check(town.squares == before, "Ctrl+drag erases it (%d)" % town.squares)
	_check(ToolController.storage_hint(w, [a], false) == "Storage yard: 1 new square, holds 10", "hint (%s)" % ToolController.storage_hint(w, [a], false))
	tools.set_mode(ToolController.Mode.SELECT)

	# Clicking a square selects it (the panel shows its yard; test_m12 covers the panel).
	var sq_cell: Vector2i = stocked[0].cell
	await _click(tools, sq_cell)
	_check(tools.selected_square == sq_cell and tools.selected_id == -1, "a click selects the square")

	# The storage step: grow the yard to 22 squares; the panel says where the tool is.
	town.goal_step = GoalSystem.index_of(&"S_storage")
	var goals: Node = main.get_node("UI/GoalsPanel")
	host.submit({type = &"DebugGrant", items = {&"wood": 1}})
	host.advance_ticks(0)
	await _frames(2)
	_check((goals.get_node("%Where") as Label).text == "Press B, Storage tab: Storage yard or Storage Shed.", "goal says where (%s)" % (goals.get_node("%Where") as Label).text)
	_check((goals.get_node("%Built") as Label).text == "Stacks 16/22", "goal counts stacks (M21) (%s)" % (goals.get_node("%Built") as Label).text)
	var more: Array[Vector2i] = []
	for c in SaveGame._ring_around_yard(w, town.id, 1) + SaveGame._ring_around_yard(w, town.id, 2):
		if more.size() < 6 and not more.has(c):
			more.append(c)
	_cmd(host, {type = &"PaintStorage", cells = more.slice(0, 5)})
	host.advance_ticks(1)
	_check(town.stacks == 21 and town.goal_step == GoalSystem.index_of(&"S_storage"), "21 squares: not yet (%d)" % town.stacks)
	_cmd(host, {type = &"PaintStorage", cells = more.slice(5)})
	host.advance_ticks(1)
	_check(town.goal_step == GoalSystem.index_of(&"S_storage") + 1, "22 squares complete the step")
	main.queue_free()
	await _frames(1)


func _screen(tools: ToolController, cell: Vector2i) -> Vector2:
	return tools.get_canvas_transform() * (Vector2(cell * 16) + Vector2(8, 8))


func _drag(tools: ToolController, a: Vector2i, b: Vector2i, erase: bool) -> void:
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.ctrl_pressed = erase
	press.position = _screen(tools, a)
	root.push_input(press)
	var move := InputEventMouseMotion.new()
	move.position = _screen(tools, b)
	root.push_input(move)
	var release := press.duplicate() as InputEventMouseButton
	release.pressed = false
	release.position = _screen(tools, b)
	root.push_input(release)
	await _frames(1)


func _click(tools: ToolController, cell: Vector2i) -> void:
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = _screen(tools, cell)
	root.push_input(press)
	var release := press.duplicate() as InputEventMouseButton
	release.pressed = false
	root.push_input(release)
	await _frames(1)
