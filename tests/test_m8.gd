extends SceneTree
## M8 checks: every buildable def carries blueprint-menu data (category, order, description), and
## the blueprint menu lists them, starts placement, greys out what the town can't afford, fits
## the 640x360 layout without covering the panels, scrolls with the wheel and previews stamps.
## Panels close with a × button, and pop-up menus close on a click outside. Jobs and Goals
## collapse to their title row instead ("Jobs (J)", "Goals (G) n/12"): - / + button, J / G, or a
## click on the collapsed panel; each keeps its corner.
## Run: godot --headless --path . -s tests/test_m8.gd

const MENU_ORDER: Array[StringName] = [&"house", &"well", &"woodcutter", &"forager", &"quarry", &"farmhouse",
	&"storage_shed", &"storehouse", &"chicken_coop", &"cow_pasture"]

var _failures: Array[String] = []


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame  # nodes added from here on get _ready() right away
	_test_defs()
	await _test_menu()
	await _test_close()
	for f in _failures:
		printerr("FAIL: " + f)
	print("M8 tests: %s" % ("PASS" if _failures.is_empty() else "%d failed" % _failures.size()))
	quit(0 if _failures.is_empty() else 1)


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures.append(what)


func _test_defs() -> void:
	Defs.ensure_loaded()
	var orders := {}
	for d: BuildingDef in Defs.buildings.values():
		if not d.buildable:
			continue
		_check(d.category != &"", "%s has a menu category" % d.id)
		_check(d.menu_order > 0, "%s has a menu order" % d.id)
		_check(d.description != "", "%s has a description" % d.id)
		_check(not orders.has(d.menu_order), "%s menu order %d is unique" % [d.id, d.menu_order])
		orders[d.menu_order] = d.id
	_check(not Defs.building(&"camp").buildable, "camp is not buildable")
	var ids: Array[StringName] = []
	for d in Defs.buildable_buildings():
		ids.append(d.id)
	_check(ids == MENU_ORDER, "buildable_buildings() in menu order (got %s)" % [ids])


func _test_menu() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(3)
	var host: LocalHost = main.get_node("LocalHost")
	var tools: ToolController = main.get_node("Tools")
	var ui := main.get_node("UI")
	var bar: BuildMenu = ui.get_node("BuildMenu")
	var menu: BlueprintMenu = ui.get_node("BlueprintMenu")
	var list: VBoxContainer = menu.get_node("%List")
	var scroll: ScrollContainer = menu.get_node("%Scroll")

	# The bar keeps only the tools; buildings live in the menu.
	var bar_texts := []
	for b: Button in bar.get_node("%Row").get_children():
		bar_texts.append(b.text)
	_check(bar_texts == ["Build", "Field", "Demolish"], "bottom bar is Build, Field, Demolish (got %s)" % [bar_texts])
	_check(not menu.visible, "blueprint menu starts hidden")
	bar.build_button().pressed.emit()
	await _frames(2)
	_check(menu.visible and bar.build_button().button_pressed, "Build opens the menu and stays pressed")

	# Rows: one per buildable def in menu order, one section (and tab) per used category.
	var rows: Array[StringName] = []
	for section in list.get_children():
		for row in section.get_children():
			var b := row.get_child(0) as Button
			for id in MENU_ORDER:
				if menu.row_button(id) == b:
					rows.append(id)
	_check(rows == MENU_ORDER, "menu rows follow menu_order (got %s)" % [rows])
	var tabs: Array = menu.tab_ids()
	_check(tabs == [&"housing", &"water", &"gathering", &"farming", &"storage", &"ranching", &"paths"],
		"one tab per category, plus Paths (got %s)" % [tabs])
	var tab_texts := tabs.map(func(t: StringName) -> String: return menu.tab_button(t).text)
	_check(tab_texts == ["Housing", "Water", "Gathering", "Farming", "Storage", "Ranching", "Paths"], "tab labels (%s)" % [tab_texts])

	# Tabs: only the selected category's rows show; the preview follows; Tab cycles.
	_check(menu.current_tab == &"housing" and menu.tab_button(&"housing").button_pressed, "Housing tab selected first")
	_check(menu.row_button(&"house").is_visible_in_tree() and not menu.row_button(&"quarry").is_visible_in_tree(),
		"only Housing rows visible")
	menu.tab_button(&"gathering").pressed.emit()
	await _frames(1)
	var visible_rows := MENU_ORDER.filter(func(id: StringName) -> bool: return menu.row_button(id).is_visible_in_tree())
	_check(visible_rows == [&"woodcutter", &"forager", &"quarry"], "Gathering tab shows its 3 rows (%s)" % [visible_rows])
	_check(menu.tab_button(&"gathering").button_pressed and not menu.tab_button(&"housing").button_pressed, "tab buttons toggle")
	_check((menu.get_node("%Name") as Label).text == "Woodcutter's Lodge", "preview shows the tab's first entry")
	var tab_key := InputEventKey.new()
	tab_key.keycode = KEY_TAB
	tab_key.pressed = true
	root.push_input(tab_key)
	await _frames(1)
	_check(menu.current_tab == &"farming", "Tab moves to the next category (%s)" % menu.current_tab)
	var back := tab_key.duplicate() as InputEventKey
	back.shift_pressed = true
	root.push_input(back)
	root.push_input(back)
	root.push_input(back)
	root.push_input(back)
	await _frames(1)
	_check(menu.current_tab == &"paths", "Shift+Tab goes back and wraps around (%s)" % menu.current_tab)
	_check(menu.row_button(&"stone_road").is_visible_in_tree(), "Paths tab shows walkway rows")
	var tabs_rect: Rect2 = menu.get_node("%Tabs").get_global_rect()
	_check(menu.get_global_rect().encloses(tabs_rect), "tabs fit inside the menu (%s in %s)" % [tabs_rect, menu.get_global_rect()])
	# Opening while placing jumps to that blueprint's tab; while painting storage, to Storage.
	menu.close()
	main.get_node("Tools").set_mode(ToolController.Mode.PLACE, &"farmhouse")
	menu.open()
	await _frames(1)
	_check(menu.current_tab == &"farming", "opening while placing a farmhouse shows Farming (%s)" % menu.current_tab)
	menu.close()
	main.get_node("Tools").set_mode(ToolController.Mode.STORAGE)
	menu.open()
	await _frames(1)
	_check(menu.current_tab == &"storage", "opening while painting storage shows Storage (%s)" % menu.current_tab)
	main.get_node("Tools").set_mode(ToolController.Mode.SELECT)
	menu.select_tab(&"housing")
	await _frames(1)

	# Affordability: a fresh town can't pay for a farmhouse (12 wood 4 stone).
	_check(menu.row_button(&"farmhouse").disabled, "farmhouse row disabled when unaffordable")
	_check(not menu.row_button(&"house").disabled, "house row enabled with starting wood")

	# Layout: centred on screen, between the bars, clear of the building/worker/goals panels.
	# (The Jobs panel grows up from the bottom-left corner; the menu draws over it while open.)
	var r := menu.get_global_rect()
	_check(r.get_center().distance_to(Vector2(320, 180)) <= 1.0, "menu centred on screen (%s)" % r.get_center())
	_check(r.position.y >= 22 and r.end.y <= bar.global_position.y, "menu between the top and bottom bars (%s)" % r)
	for panel_name in ["BuildingPanel", "WorkerPanel", "GoalsPanel"]:
		var p: Control = ui.get_node(panel_name)
		p.visible = true
		await _frames(1)
		_check(not r.intersects(p.get_global_rect()), "menu clear of %s (%s vs %s)" % [panel_name, r, p.get_global_rect()])
		p.visible = false

	# Scroll: a tab's rows fit the box today, so add filler rows like a crowded future tab would; then the wheel scrolls the list without zooming the camera.
	for i in 24:
		var filler := Label.new()
		filler.text = "Filler %d" % i
		filler.name = "Filler%d" % i
		list.add_child(filler)
	await _frames(2)
	var bar_max := scroll.get_v_scroll_bar().max_value
	_check(bar_max > scroll.size.y, "list overflows the scroll box (%s > %s)" % [bar_max, scroll.size.y])
	_check(scroll.get_v_scroll_bar().visible, "scrollbar shows once the list overflows")
	var camera: Camera2D = main.get_node("Camera")
	var zoom := camera.zoom
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN
	wheel.pressed = true
	wheel.factor = 1.0
	wheel.position = scroll.get_global_rect().get_center()
	wheel.global_position = wheel.position
	root.push_input(wheel)
	var up := wheel.duplicate() as InputEventMouseButton
	up.pressed = false
	root.push_input(up)
	await _frames(3)
	_check(scroll.scroll_vertical > 0, "wheel over the list scrolls it (%d)" % scroll.scroll_vertical)
	# Zoom checks use wheel UP: the camera sits at min_zoom 1, so wheel down could never show a leak.
	var scrolled := scroll.scroll_vertical
	var wheel_up := wheel.duplicate() as InputEventMouseButton
	wheel_up.button_index = MOUSE_BUTTON_WHEEL_UP
	root.push_input(wheel_up)
	var wheel_up_release := wheel_up.duplicate() as InputEventMouseButton
	wheel_up_release.pressed = false
	root.push_input(wheel_up_release)
	await _frames(3)
	_check(scroll.scroll_vertical < scrolled, "wheel up over the list scrolls back (%d -> %d)" % [scrolled, scroll.scroll_vertical])
	_check(camera.zoom == zoom, "wheel over the list leaves camera zoom alone (%s -> %s)" % [zoom, camera.zoom])
	# The list's scroll limits and the preview column let the wheel through to the camera
	# unless it checks for a hovered control. Start mid-zoom so both directions can show a leak.
	camera.zoom = Vector2(2, 2)
	var leaks := []
	var probes := {"list at top, wheel up": [scroll, MOUSE_BUTTON_WHEEL_UP, 0],
		"list at bottom, wheel down": [scroll, MOUSE_BUTTON_WHEEL_DOWN, 100000],
		"preview, wheel up": [menu.get_node("Box/Columns/Preview"), MOUSE_BUTTON_WHEEL_UP, -1],
		"preview, wheel down": [menu.get_node("Box/Columns/Preview"), MOUSE_BUTTON_WHEEL_DOWN, -1]}
	for what: String in probes:
		var p: Array = probes[what]
		if p[2] >= 0:
			scroll.scroll_vertical = p[2]
			await _frames(1)
		var e := wheel.duplicate() as InputEventMouseButton
		e.button_index = p[1]
		e.position = (p[0] as Control).get_global_rect().get_center()
		e.global_position = e.position
		var e_up := e.duplicate() as InputEventMouseButton
		e_up.pressed = false
		for i in 3:  # real wheels send press + release; a stuck press crashes a later click
			root.push_input(e)
			root.push_input(e_up)
		await _frames(2)
		if camera.zoom != Vector2(2, 2):
			leaks.append("%s -> %s" % [what, camera.zoom])
			camera.zoom = Vector2(2, 2)
	_check(leaks.is_empty(), "wheel anywhere over the open menu never zooms (%s)" % [leaks])
	camera.zoom = zoom
	# Control: the same wheel up over open map does zoom, so the check above isn't vacuous.
	var map_wheel := wheel_up.duplicate() as InputEventMouseButton
	map_wheel.position = Vector2(40, 60)
	map_wheel.global_position = map_wheel.position
	root.push_input(map_wheel)
	var map_wheel_up := map_wheel.duplicate() as InputEventMouseButton
	map_wheel_up.pressed = false
	root.push_input(map_wheel_up)
	await _frames(2)
	_check(camera.zoom != zoom, "wheel over the map still zooms (%s -> %s)" % [zoom, camera.zoom])
	camera.zoom = zoom

	# Preview: the farmhouse paints its 9 cells; the storage yard row shows 3 stocked squares.
	menu._show(Defs.building(&"farmhouse"))
	var base: TileMapLayer = menu.get_node("%StampBase")
	_check(base.get_used_cells().size() == 9, "farmhouse preview cells (%d)" % base.get_used_cells().size())
	_check((menu.get_node("%Missing") as Label).text.begins_with("Need"), "preview lists missing materials for the farmhouse")
	menu._show_yard()
	_check(base.get_used_cells().size() == 3 and base.get_cell_atlas_coords(Vector2i(1, 0)) == Defs.item(&"carrot").stack_atlas,
		"storage yard preview: 3 stocked squares")
	_check((menu.get_node("%Missing") as Label).text == "", "the yard is free: no missing line")
	await _frames(2)
	# Constant size: hovering any blueprint or walkway, in any tab, never resizes or moves it.
	var size_store := menu.size
	var pos_store := menu.position
	var drift := []
	for tab: StringName in menu.tab_ids():
		menu.select_tab(tab)
		await _frames(2)
		for d in Defs.buildable_buildings():
			menu._show(d)
			await _frames(2)
			if menu.size != size_store or menu.position != pos_store:
				drift.append("%s/%s %s" % [tab, d.id, menu.size])
		for d in Defs.walkway_list():
			menu._show_path(d)
			await _frames(2)
			if menu.size != size_store or menu.position != pos_store:
				drift.append("%s/%s %s" % [tab, d.id, menu.size])
		menu._show_yard()
		await _frames(2)
		if menu.size != size_store or menu.position != pos_store:
			drift.append("%s/yard %s" % [tab, menu.size])
	_check(drift.is_empty(), "menu keeps size %s for every entry and tab (%s)" % [size_store, drift])
	menu._show(Defs.building(&"house"))
	await _frames(2)
	_check((menu.get_node("%Missing") as Label).text == "", "no missing line for an affordable house")
	var widths := {}
	for tab: StringName in menu.tab_ids():  # hidden rows aren't laid out: measure tab by tab
		menu.select_tab(tab)
		await _frames(2)
		for id in MENU_ORDER + [BlueprintMenu.YARD_ID]:
			if menu.row_button(id).is_visible_in_tree():
				widths[menu.row_button(id).size.x] = true
	_check(widths.size() == 1, "every row button has the same width (%s)" % [widths.keys()])
	_check(BlueprintMenu.short_cost(Defs.building(&"farmhouse")) == "12 wood 4 stone", "costs list the largest amount first")

	# Picking a row starts placement and closes the menu.
	host.submit({type = &"DebugGrant", items = {&"wood": 60, &"stone": 20}})
	host.advance_ticks(0)
	await _frames(2)
	_check(not menu.row_button(&"farmhouse").disabled, "farmhouse row enabled after the grant")
	menu.row_button(&"woodcutter").pressed.emit()
	await _frames(1)
	_check(tools.mode == ToolController.Mode.PLACE and tools.def_id == &"woodcutter", "picking a row starts placing it")
	_check(not menu.visible and not bar.build_button().button_pressed, "picking closes the menu and releases Build")

	# Esc closes the menu without dropping the active tool.
	menu.open()
	var esc := InputEventAction.new()
	esc.action = &"tool_cancel"
	esc.pressed = true
	root.push_input(esc)
	await _frames(2)
	_check(not menu.visible, "Esc closes the menu")
	_check(tools.mode == ToolController.Mode.PLACE, "Esc on the menu keeps the placement tool")

	# B (tool_build) toggles it.
	var b_key := InputEventAction.new()
	b_key.action = &"tool_build"
	b_key.pressed = true
	root.push_input(b_key)
	await _frames(1)
	_check(menu.visible, "B opens the menu")
	root.push_input(b_key.duplicate())
	await _frames(1)
	_check(not menu.visible, "B closes the menu")
	main.queue_free()
	await _frames(1)


# --- closing panels: × buttons and click outside ---

func _click(pos: Vector2, button := MOUSE_BUTTON_LEFT) -> void:
	var m := InputEventMouseMotion.new()
	m.position = pos
	m.global_position = pos
	root.push_input(m)
	for pressed in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = button
		e.pressed = pressed
		e.position = pos
		e.global_position = pos
		root.push_input(e)
	await _frames(2)


func _center(c: Control) -> Vector2:
	return c.get_global_rect().get_center()


func _test_close() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(3)
	var host: LocalHost = main.get_node("LocalHost")
	var tools: ToolController = main.get_node("Tools")
	var ui := main.get_node("UI")
	var menu: BlueprintMenu = ui.get_node("BlueprintMenu")
	var bar: BuildMenu = ui.get_node("BuildMenu")
	var game: GameMenu = ui.get_node("GameMenu")
	var settings: SettingsPanel = ui.get_node("SettingsPanel")
	var map_spot := Vector2(40, 60)

	# Every closable panel has a × in its title row.
	for p: Control in [menu, game, settings, ui.get_node("BuildingPanel"), ui.get_node("WorkerPanel")]:
		var x := p.find_child("Close", true, false) as Button
		_check(x != null and x.text == "×", "%s has a × button" % p.name)
	for p: Control in [ui.get_node("JobsPanel"), ui.get_node("GoalsPanel")]:
		var c := p.find_child("Collapse", true, false) as Button
		_check(c != null and c.text == "-" and p.find_child("Close", true, false) == null, "%s collapses (-) instead of closing" % p.name)

	# Blueprints: × closes.
	menu.open()
	await _frames(2)
	await _click(_center(menu.find_child("Close", true, false)))
	_check(not menu.visible, "× closes the blueprint menu")
	# A click on the map closes it and does nothing else (no selection).
	menu.open()
	await _frames(2)
	var camp: Building = host.world.buildings[host.world.first_town().hub_id]
	var camera: Camera2D = main.get_node("Camera")
	var camp_world := Vector2(camp.cell * 16) + Vector2(8, 8)
	var camp_pos: Vector2 = tools.get_canvas_transform() * camp_world
	camera.position += (camp_pos - Vector2(120, 60)) / camera.zoom  # camp clear of the menu
	await _frames(2)
	camp_pos = tools.get_canvas_transform() * camp_world
	_check(not menu.get_global_rect().has_point(camp_pos), "fixture: camp visible outside the menu (%s)" % camp_pos)
	await _click(camp_pos)
	_check(not menu.visible, "a click on the map closes the blueprint menu")
	_check(tools.selected_id == -1, "that click only dismissed: nothing got selected (%d)" % tools.selected_id)
	await _click(camp_pos)
	_check(tools.selected_id == camp.id, "control: the same click with no menu open selects the camp")
	tools.select(-1)
	await _frames(1)
	# A click inside (preview column) keeps it open.
	menu.open()
	await _frames(2)
	await _click(_center(menu.get_node("Box/Columns/Preview")))
	_check(menu.visible, "a click inside the menu keeps it open")
	# The Build button toggles it: one click closes, the next opens (no close-and-reopen).
	await _click(_center(bar.build_button()))
	_check(not menu.visible and not bar.build_button().button_pressed, "Build closes the open menu")
	await _click(_center(bar.build_button()))
	_check(menu.visible, "Build opens it again")
	menu.close()

	# Pause menu: a click outside resumes; the top-bar menu button still toggles it.
	host.world.speed = 2
	game.open()
	host.advance_ticks(0)
	await _frames(1)
	_check(game.visible and host.world.speed == 0, "pause menu opens paused")
	_check(game.get_global_rect().get_center().distance_to(Vector2(320, 180)) <= 1.0, "pause menu centred (%s)" % game.get_global_rect())
	await _click(map_spot)
	host.advance_ticks(0)
	_check(not game.visible and host.world.speed == 2, "a click outside closes the pause menu and resumes (speed %d)" % host.world.speed)
	var menu_button: Button = ui.get_node("TopBar").find_child("Menu", true, false)
	await _click(_center(menu_button))
	_check(game.visible, "top-bar menu button opens the pause menu")
	await _click(_center(menu_button))
	_check(not game.visible, "and closes it again (toggle, not dismiss + reopen)")
	game.open()
	await _frames(1)
	await _click(_center(game.find_child("Close", true, false)))
	host.advance_ticks(0)
	_check(not game.visible and host.world.speed == 2, "× closes the pause menu and resumes")

	# Settings: a click outside goes back to the pause menu, like Back.
	game.open()
	await _frames(1)
	(game.get_node("%Settings") as Button).pressed.emit()
	await _frames(1)
	_check(settings.visible and not game.visible, "settings open from the pause menu")
	_check(settings.get_global_rect().get_center().distance_to(Vector2(320, 180)) <= 1.0, "settings centred (%s)" % settings.get_global_rect())
	await _click(map_spot)
	_check(not settings.visible and game.visible, "a click outside settings returns to the pause menu")
	game.close()
	await _frames(1)

	# Info panels: × clears the selection; Jobs × hides it.
	tools.select(camp.id)
	await _frames(2)
	var bp: Control = ui.get_node("BuildingPanel")
	_check(bp.visible, "building panel shows the selection")
	await _click(_center(bp.find_child("Close", true, false)))
	_check(not bp.visible and tools.selected_id == -1, "× closes the building panel and deselects")
	var wid: int = host.world.workers.keys()[0]
	tools.select_worker(wid)
	await _frames(2)
	var wp: Control = ui.get_node("WorkerPanel")
	await _click(_center(wp.find_child("Close", true, false)))
	_check(not wp.visible and tools.selected_worker_id == -1, "× closes the worker panel and deselects")
	await _test_collapse(host, ui)
	main.queue_free()
	await _frames(1)


func _action(action: StringName) -> void:
	for pressed in [true, false]:
		var e := InputEventAction.new()
		e.action = action
		e.pressed = pressed
		root.push_input(e)
	await _frames(2)


## Jobs (bottom left) and Goals (top right) collapse to their title row and keep their corner.
func _test_collapse(host: LocalHost, ui: Node) -> void:
	var jobs: JobsPanel = ui.get_node("JobsPanel")
	var goals: GoalsPanel = ui.get_node("GoalsPanel")
	for pair: Array in [[jobs, &"toggle_jobs", "Jobs (J)"], [goals, &"toggle_goals", "Goals (G)"]]:
		var p: Control = pair[0]
		p.visible = true
		await _frames(2)
		var open_rect := p.get_global_rect()
		var button := p.find_child("Collapse", true, false) as Button
		await _click(_center(button))
		await _frames(1)
		var small := p.get_global_rect()
		_check(p.visible and p.get("collapsed") == true, "%s: - collapses it (still shown)" % p.name)
		_check(small.size.y <= 32.0 and small.size.y <= open_rect.size.y and small.size.x < open_rect.size.x, "%s: just the title row (%s, was %s)" % [p.name, small.size, open_rect.size])
		_check(button.text == "+" and button.tooltip_text.contains(pair[2].right(3)), "%s: + with its key in the tooltip (%s)" % [p.name, button.tooltip_text])
		var title := p.find_child("Title", true, false) as Label
		_check(title.is_visible_in_tree() and title.text.begins_with(pair[2]), "%s: the title shows its key (%s)" % [p.name, title.text])
		if p == jobs:
			_check(is_equal_approx(small.end.y, open_rect.end.y) and is_equal_approx(small.position.x, open_rect.position.x), "Jobs keeps its bottom-left corner (%s vs %s)" % [small, open_rect])
			_check((p.get_node("%Idle") as Label).is_visible_in_tree() and not (p.get_node("%Rows") as Control).is_visible_in_tree(), "collapsed Jobs: idle count shown, rows hidden")
		else:
			_check(is_equal_approx(small.position.y, open_rect.position.y) and is_equal_approx(small.end.x, open_rect.end.x), "Goals keeps its top-right corner (%s vs %s)" % [small, open_rect])
			var town := host.world.first_town()
			_check(title.text == "Goals (G) %d/%d" % [town.goal_step + 1, GoalSystem.STEPS.size()], "collapsed Goals shows the step (%s)" % title.text)
		await _action(pair[1])
		await _frames(1)
		_check(p.get("collapsed") == false and p.get_global_rect().is_equal_approx(open_rect), "%s: its key expands it to where it was (%s vs %s)" % [p.name, p.get_global_rect(), open_rect])
		if p == goals:
			_check(title.text == "Goals (G)", "expanded Goals title (%s)" % title.text)
		await _action(pair[1])
		await _frames(1)
		_check(p.get("collapsed") == true, "%s: its key collapses it" % p.name)
		await _click(p.get_global_rect().position + Vector2(6, 6))
		await _frames(1)
		_check(p.get("collapsed") == false, "%s: a click on the collapsed panel expands it" % p.name)


func _frames(n: int) -> void:
	for i in n:
		await process_frame
