extends SceneTree
## M19 checks: small movable gathering huts. The three huts are 2x2 with the door bottom-right
## and movable, other buildings aren't; MoveBuilding rules (not movable, same cell, blocked,
## a built hut needs clear ground, its own cells never block a one-tile nudge); the move updates
## building_at and nav; workers stay assigned and only work inside the new circle; a blueprint
## keeps its materials and work and may land on trees; save v9 and the v8 shrink (door kept);
## UI: Move button only on huts, real clicks move a hut, M starts move mode, Esc / RMB cancel,
## a red ghost click sends nothing.
## Run: godot --headless --path . -s tests/test_m19.gd

const HUTS: Array[StringName] = [&"woodcutter", &"forager", &"quarry"]

var _failures: Array[String] = []


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame
	_test_defs()
	_test_rules()
	_test_workers_follow()
	_test_blueprint()
	_test_saves()
	_test_evict()
	await _test_ui()
	for f in _failures:
		printerr("FAIL: " + f)
	print("M19 tests: %s" % ("PASS" if _failures.is_empty() else "%d failed" % _failures.size()))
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


func _place(host: LocalHost, def_id: StringName) -> Building:
	var spot: Variant = SitePicker.best_spot(host.world, def_id, {})
	var id := _cmd(host, {type = &"DebugPlaceBuilding", def_id = def_id, cell = spot})
	return host.world.buildings.get(id)


## A clear spot for a 2x2 hut where the cell one to the right is clear too (for the nudge test).
func _nudge_spot(w: WorldState, def: BuildingDef) -> Variant:
	for y in range(4, w.map.height - 4):
		for x in range(4, w.map.width - 4):
			var c := Vector2i(x, y)
			if BuildingCommands.placement_error(w, def, c) == &"" and BuildingCommands.placement_error(w, def, c + Vector2i.RIGHT) == &"" \
					and not BuildingCommands.seals_door(w, def, c, w.first_town()):
				return c
	return null


## Mature trees within `radius` of a 2x2 hut at `cell`.
func _trees_near(w: WorldState, cell: Vector2i, radius: int) -> int:
	var center := Vector2(cell) + Vector2(0.5, 0.5)
	var n := 0
	for node: ResourceNode in w.nodes.values():
		if node.def().tag == &"tree" and node.is_harvestable() and center.distance_to(node.cell) <= radius + 0.5:
			n += 1
	return n


# --- data ---

func _test_defs() -> void:
	for id in HUTS:
		var d := Defs.building(id)
		_check(d.footprint == Vector2i(2, 2) and d.door == Vector2i(1, 1), "%s is 2x2, door bottom-right" % id)
		_check(d.movable, "%s is movable" % id)
		_check(d.stamp.size() == 4, "%s has a 4-tile stamp" % id)
	for id: StringName in [&"house", &"farmhouse", &"well", &"camp", &"chicken_coop"]:
		_check(not Defs.building(id).movable, "%s stays put" % id)


# --- command rules ---

func _test_rules() -> void:
	var host := _host(3)
	var w := host.world
	var town := w.first_town()
	var def := Defs.building(&"woodcutter")
	var spot: Variant = _nudge_spot(w, def)
	_check(spot != null, "found a clear spot with room to nudge")
	if spot == null:
		host.free()
		return
	var id := _cmd(host, {type = &"DebugPlaceBuilding", def_id = &"woodcutter", cell = spot})
	var b: Building = w.buildings[id]
	var house := _place(host, &"house")
	var camp: Building = w.buildings[town.hub_id]
	var move := func(bid: int, cell: Variant) -> Dictionary:
		return BuildingCommands.move(w, 0, {building_id = bid, cell = cell})
	_check(move.call(house.id, house.cell + Vector2i(0, 6)).get("reason") == &"not_movable", "a house can't move")
	_check(move.call(camp.id, camp.cell + Vector2i(0, 6)).get("reason") == &"not_movable", "the camp can't move")
	_check(move.call(id, b.cell).get("reason") == &"same_cell", "same cell: nothing to do")
	_check(move.call(id, camp.cell).get("reason") == &"blocked", "onto the camp: blocked")
	_check(move.call(-5, b.cell).get("reason") == &"no_building", "unknown building")
	_check(move.call(id, null).get("reason") == &"bad_cell", "bad cell")
	# Its own cells don't block: a one-tile nudge. (Without ignoring itself it would be blocked.)
	var nudge: Vector2i = b.cell + Vector2i.RIGHT
	_check(BuildingCommands._shape_error(w, def, nudge, true) == &"blocked", "fixture: the nudge overlaps the hut")
	_check(BuildingCommands.move_error(w, b, nudge) == &"", "a one-tile nudge is allowed (%s)" % BuildingCommands.move_error(w, b, nudge))
	# A built hut needs clear ground: a tree on the footprint says so.
	var tree_spot: Variant = null
	for n: ResourceNode in w.nodes.values():
		var c := n.cell
		if BuildingCommands._shape_error(w, def, c, false, b.id) == &"" and BuildingCommands._shape_error(w, def, c, true, b.id) != &"" \
				and not BuildingCommands.seals_door(w, def, c, town, b.id):
			tree_spot = c
			break
	_check(tree_spot != null and BuildingCommands.move_error(w, b, tree_spot) == &"needs_clear", "nodes in the way: needs clear ground (%s)" % [BuildingCommands.move_error(w, b, tree_spot) if tree_spot != null else &"no spot"])
	# Apply: building_at and nav follow it.
	var old_cells := b.cells()
	var moved := _count(host, &"BuildingMoved")
	_cmd(host, {type = &"MoveBuilding", building_id = id, cell = nudge})
	_check(moved.size() == 1 and b.cell == nudge, "the hut moved one tile")
	var left: Vector2i = old_cells[0]  # top-left column is free now
	var left_low: Vector2i = old_cells[2]
	_check(not w.building_at.has(left) and not w.building_at.has(left_low), "old cells are free")
	for c in b.cells():
		_check(w.building_at.get(c, -1) == id, "new cell %s is the hut's" % c)
	_check(w.nav.is_walkable(left) and w.nav.is_walkable(left_low), "freed cells are walkable")
	_check(not w.nav.is_walkable(b.cell + Vector2i.RIGHT), "the hut's new non-door cell is solid")
	_check(b.door_cell() == nudge + Vector2i(1, 1), "door moved with it")
	host.free()


# --- workers ---

func _test_workers_follow() -> void:
	var host := _host(5)
	var w := host.world
	var b := _place(host, &"woodcutter")
	_cmd(host, {type = &"AssignWorker", building_id = b.id})
	_cmd(host, {type = &"AssignWorker", building_id = b.id})
	var crew := b.workers.duplicate()
	_check(crew.size() == 2, "two woodcutters")
	host.advance_ticks(40)  # under way: walking to or chopping trees
	var gather := b.def().get_component(GatherComponent) as GatherComponent
	# Far spot with trees around it.
	var target: Variant = null
	var best := 0
	for y in range(2, w.map.height - 2):
		for x in range(2, w.map.width - 2):
			var c := Vector2i(x, y)
			if Vector2(c).distance_to(Vector2(b.cell)) < 12 or BuildingCommands.move_error(w, b, c) != &"":
				continue
			var trees := _trees_near(w, c, gather.radius)
			if trees > best:
				best = trees
				target = c
	_check(target != null and best >= 3, "found a far spot with trees (%d)" % best)
	if target == null:
		host.free()
		return
	var ended := _count(host, &"JobEnded")
	_cmd(host, {type = &"MoveBuilding", building_id = b.id, cell = target})
	var moved_jobs := ended.filter(func(ev: Dictionary) -> bool: return ev.reason == &"building_moved")
	_check(moved_jobs.size() >= 1, "jobs serving the hut end (%d)" % moved_jobs.size())
	_check(b.workers == crew, "both stay assigned")
	for wid in crew:
		var wk: Worker = w.workers[wid]
		_check(wk.assignment == b.id, "worker %d still works there" % wid)
	for n: ResourceNode in w.nodes.values():
		_check(not crew.has(n.reserved_by), "no stale tree reservation (node %d)" % n.id)
	var harvested := _count(host, &"NodeHarvested")
	var stored := _count(host, &"ItemsStored")
	host.advance_ticks(300)
	var mine := harvested.filter(func(ev: Dictionary) -> bool: return crew.has(ev.worker_id))
	_check(mine.size() >= 2, "they chop at the new spot (%d)" % mine.size())
	var center := b.center()
	var outside := mine.filter(func(ev: Dictionary) -> bool:
		return center.distance_to((w.nodes[ev.node_id] as ResourceNode).cell) > gather.radius + 0.5 if w.nodes.has(ev.node_id) else false)
	_check(outside.is_empty(), "every chop is inside the new circle (%d outside)" % outside.size())
	var wood := stored.filter(func(ev: Dictionary) -> bool: return crew.has(ev.worker_id) and ev.item == &"wood")
	_check(not wood.is_empty(), "their wood reaches storage")
	host.free()


# --- blueprints ---

func _test_blueprint() -> void:
	var host := _host(7)
	var w := host.world
	var town := w.first_town()
	_cmd(host, {type = &"DebugGrant", items = {&"wood": 30}})
	var spot: Variant = SitePicker.best_spot(w, &"forager", {})
	var id := _cmd(host, {type = &"PlaceBuilding", def_id = &"forager", cell = spot})
	var b: Building = w.buildings.get(id)
	_check(b != null and not b.is_complete(), "a forager blueprint")
	if b == null:
		host.free()
		return
	b.delivered = {&"wood": 4}  # fixture: half supplied, some work done
	b.work_done = 10
	var def := b.def()
	var target: Variant = null
	for n: ResourceNode in w.nodes.values():
		var c := n.cell
		if Vector2(c).distance_to(Vector2(b.cell)) > 4 and BuildingCommands.move_error(w, b, c) == &"" \
				and BuildingCommands._shape_error(w, def, c, true, b.id) != &"":
			target = c  # a node on the new footprint: fine for a blueprint
			break
	_check(target != null, "a blueprint may move onto a bush or tree")
	if target == null:
		host.free()
		return
	_cmd(host, {type = &"MoveBuilding", building_id = id, cell = target})
	_check(b.cell == target and b.delivered == {&"wood": 4} and b.work_done == 10, "materials and work travel with it (%s, %d)" % [b.delivered, b.work_done])
	_check(not b.is_complete() and w.building_at.get(target, -1) == id, "still a blueprint, at the new spot")
	var done := _count(host, &"BuildingCompleted")
	for i in 30:
		host.advance_ticks(60)
		if not done.is_empty():
			break
	_check(not done.is_empty() and b.is_complete(), "builders finish it at the new spot")
	for c in b.cells():
		_check(not w.node_at.has(c), "the spot was cleared (%s)" % c)
	_check(town.building_ids.has(id), "still the town's")
	host.free()


# --- workers under a new footprint ---

## A building finished (or a hut moved) over a villager: they step out to its doorstep and
## re-plan, instead of standing inside a solid footprint (seed 5 trapped two farmers in a house
## built between a pen and another house until they starved).
func _test_evict() -> void:
	var host := _host(13)
	var w := host.world
	var def := Defs.building(&"house")
	var spot: Variant = SitePicker.best_spot(w, &"house", {})
	var wk: Worker = w.workers.values()[0]
	wk.cell = spot  # fixture: standing on the top-left cell
	var id := _cmd(host, {type = &"DebugPlaceBuilding", def_id = &"house", cell = spot})
	var house: Building = w.buildings[id]
	_check(wk.cell == house.door_front() and wk.job == null and wk.path.is_empty(), "built over: steps out to the doorstep (%s)" % wk.cell)
	_check(w.nav.is_walkable(wk.cell), "and can walk from there")
	# Moving a finished hut onto a villager does the same.
	var hut := _place(host, &"forager")
	var target: Variant = null
	for d: Vector2i in [Vector2i(3, 0), Vector2i(-3, 0), Vector2i(0, 3), Vector2i(0, -3), Vector2i(4, 4), Vector2i(-4, 4)]:
		if BuildingCommands.move_error(w, hut, hut.cell + d) == &"":
			target = hut.cell + d
			break
	_check(target != null, "a free spot for the forager")
	if target != null:
		var other: Worker = w.workers.values()[1]
		other.cell = target
		_cmd(host, {type = &"MoveBuilding", building_id = hut.id, cell = target})
		_check(other.cell == hut.door_front(), "moved over: steps out too (%s)" % other.cell)
	_check(def.footprint == Vector2i(3, 3), "fixture: houses are still 3x3")
	host.free()


# --- saves ---

func _test_saves() -> void:
	var host := _host(9)
	var w := host.world
	var wood := _place(host, &"woodcutter")
	var forager := _place(host, &"forager")
	var data := JSON.parse_string(JSON.stringify(host.save_state())) as Dictionary
	_check(int(data.version) >= 9, "saves are version 9+ (%d)" % int(data.version))
	var back := LocalHost.new()
	_check(back.load_state(data.duplicate(true)), "v9 loads")
	_check((back.world.buildings[wood.id] as Building).cell == wood.cell, "v9 keeps the hut's cell")
	back.free()
	# A v8 save stored the old 3x3 / 2x3 top-left: one row up from today's 2x2 (same door).
	data.version = 8
	for d: Dictionary in data.buildings:
		if int(d.id) == wood.id or int(d.id) == forager.id:
			d.cell = [int(d.cell[0]), int(d.cell[1]) - 1]
	var old := LocalHost.new()
	_check(old.load_state(data), "a v8 save loads")
	var ow: Building = old.world.buildings[wood.id]
	var of: Building = old.world.buildings[forager.id]
	_check(ow.door_cell() == wood.door_cell() and of.door_cell() == forager.door_cell(), "v8 huts keep their doors (%s, %s)" % [ow.door_cell(), of.door_cell()])
	_check(ow.cell == wood.cell and of.cell == forager.cell, "and shrink inside the old footprint")
	var freed := wood.cell + Vector2i.UP  # the old top row
	_check(not old.world.building_at.has(freed) and old.world.nav.is_walkable(freed) == w.nav.is_walkable(freed), "the old top row is open ground")
	old.free()
	host.free()


# --- UI ---

func _screen(tools: ToolController, cell: Vector2i) -> Vector2:
	return tools.get_canvas_transform() * (Vector2(cell * 16) + Vector2(8, 8))


func _hover(tools: ToolController, cell: Vector2i) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = _screen(tools, cell)
	root.push_input(motion)
	await _frames(1)


func _click(pos: Vector2, button := MOUSE_BUTTON_LEFT) -> void:
	var press := InputEventMouseButton.new()
	press.button_index = button
	press.pressed = true
	press.position = pos
	root.push_input(press)
	var release := press.duplicate() as InputEventMouseButton
	release.pressed = false
	root.push_input(release)
	await _frames(1)


func _key(keycode: Key) -> void:
	var down := InputEventKey.new()
	down.physical_keycode = keycode
	down.keycode = keycode
	down.pressed = true
	root.push_input(down)
	var up := down.duplicate() as InputEventKey
	up.pressed = false
	root.push_input(up)
	await _frames(1)


func _test_ui() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	(main.get_node("Settings") as GameSettings).path = "user://settings_headless.cfg"
	root.add_child(main)
	await _frames(3)
	var host: LocalHost = main.get_node("LocalHost")
	var w := host.world
	w.speed = 0
	var tools: ToolController = main.get_node("Tools")
	var panel: BuildingPanel = main.get_node("UI/BuildingPanel")
	var move_btn: Button = panel.get_node("%Move")
	var b := _place(host, &"woodcutter")
	var house := _place(host, &"house")
	var cam: Camera2D = main.get_node("Camera")
	cam.position = Vector2(b.cell * 16)
	await _frames(2)
	tools.select(house.id)
	await _frames(2)
	_check(not move_btn.visible, "no Move on a house")
	tools.select(b.id)
	await _frames(2)
	_check(panel.visible and move_btn.visible, "Move on the woodcutter's panel")
	_check(move_btn.tooltip_text.contains("(M)"), "the button names its key")
	var goals: Control = main.get_node("UI/GoalsPanel")
	_check(not goals.visible or not panel.get_global_rect().intersects(goals.get_global_rect()), "hut panel clear of the goals")
	# Real click on Move, hover a free spot, click: it moves.
	var target: Variant = null
	for d: Vector2i in [Vector2i(4, 0), Vector2i(-4, 0), Vector2i(0, 4), Vector2i(0, -4), Vector2i(5, 3), Vector2i(-5, 3), Vector2i(3, -5)]:
		if BuildingCommands.move_error(w, b, b.cell + d) == &"":
			target = b.cell + d
			break
	_check(target != null, "a free spot near the hut")
	if target == null:
		main.queue_free()
		await _frames(1)
		return
	var moved := _count(host, &"BuildingMoved")
	await _click(move_btn.get_global_rect().get_center())
	_check(tools.mode == ToolController.Mode.MOVE and tools.move_id == b.id, "the Move button starts move mode")
	var hover_cell: Vector2i = target + Vector2i.ONE  # the ghost centres on the mouse
	await _hover(tools, hover_cell)
	_check(tools.hint.begins_with("Click to move the Woodcutter's Lodge"), "hint says what a click does (%s)" % tools.hint)
	await _click(_screen(tools, hover_cell))
	host.advance_ticks(0)
	_check(moved.size() == 1 and b.cell == target, "a real click moved the hut (%s)" % b.cell)
	_check(tools.mode == ToolController.Mode.SELECT and tools.selected_id == b.id, "back to select, hut still selected")
	# M starts move mode, a red spot sends nothing, Esc and RMB cancel.
	await _key(KEY_M)
	_check(tools.mode == ToolController.Mode.MOVE, "M starts move mode")
	var camp: Building = w.buildings[w.first_town().hub_id]
	cam.position = Vector2(camp.cell * 16)
	await _frames(2)
	await _hover(tools, camp.cell + Vector2i.ONE)
	_check(tools.hint == "Blocked", "red ghost names the problem (%s)" % tools.hint)
	await _click(_screen(tools, camp.cell + Vector2i.ONE))
	host.advance_ticks(0)
	_check(moved.size() == 1 and tools.mode == ToolController.Mode.MOVE, "a red spot sends nothing and stays in move mode")
	await _key(KEY_ESCAPE)
	_check(tools.mode == ToolController.Mode.SELECT and moved.size() == 1, "Esc cancels")
	await _key(KEY_M)
	await _click(_screen(tools, camp.cell + Vector2i(4, 4)), MOUSE_BUTTON_RIGHT)
	_check(tools.mode == ToolController.Mode.SELECT and moved.size() == 1, "RMB cancels")
	tools.select(house.id)
	await _frames(1)
	await _key(KEY_M)
	_check(tools.mode == ToolController.Mode.SELECT, "M on a house does nothing")
	main.queue_free()
	await _frames(1)
