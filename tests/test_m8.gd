extends SceneTree
## M8 checks: every buildable def carries blueprint-menu data (category, order, description), and
## the blueprint menu lists them, starts placement, greys out what the town can't afford, fits
## the 640x360 layout without covering the panels, scrolls with the wheel and previews stamps.
## Run: godot --headless --path . -s tests/test_m8.gd

const MENU_ORDER: Array[StringName] = [&"house", &"well", &"woodcutter", &"forager", &"quarry", &"farmhouse", &"storehouse"]

var _failures: Array[String] = []


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame  # nodes added from here on get _ready() right away
	_test_defs()
	await _test_menu()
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

	# Rows: one per buildable def in menu order, one header per used category.
	var rows: Array[StringName] = []
	var headers := 0
	for child in list.get_children():
		if child is Label:
			headers += 1
		else:
			var b := child.get_child(0) as Button
			for id in MENU_ORDER:
				if menu.row_button(id) == b:
					rows.append(id)
	_check(rows == MENU_ORDER, "menu rows follow menu_order (got %s)" % [rows])
	_check(headers == 6, "one header per category, plus Paths (got %d)" % headers)

	# Affordability: a fresh town can't pay for a storehouse (20 wood 10 stone).
	_check(menu.row_button(&"storehouse").disabled, "storehouse row disabled when unaffordable")
	_check(not menu.row_button(&"house").disabled, "house row enabled with starting wood")

	# Layout: inside the view, above the bar, clear of the jobs and building panels.
	var r := menu.get_global_rect()
	_check(Rect2(0, 0, 640, 360).encloses(r), "menu inside 640x360 (%s)" % r)
	_check(r.end.y <= bar.global_position.y, "menu ends above the bottom bar (%s)" % r)
	for panel_name in ["JobsPanel", "BuildingPanel", "WorkerPanel"]:
		var p: Control = ui.get_node(panel_name)
		p.visible = true
		await _frames(1)
		_check(not r.intersects(p.get_global_rect()), "menu clear of %s (%s vs %s)" % [panel_name, r, p.get_global_rect()])
		p.visible = false

	# Scroll: today's 6 buildings fit the box (it stretches to the preview's height), so add filler
	# rows like future buildings would; then the wheel scrolls the list without zooming the camera.
	for i in 6:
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
		for i in 3:
			root.push_input(e)
		await _frames(2)
		if camera.zoom != Vector2(2, 2):
			leaks.append("%s -> %s" % [what, camera.zoom])
			camera.zoom = Vector2(2, 2)
	_check(leaks.is_empty(), "wheel anywhere over the open menu never zooms (%s)" % [leaks])
	camera.zoom = zoom
	# Control: the same wheel up over open map does zoom, so the check above isn't vacuous.
	var map_wheel := wheel_up.duplicate() as InputEventMouseButton
	map_wheel.position = Vector2(320, 60)
	map_wheel.global_position = map_wheel.position
	root.push_input(map_wheel)
	await _frames(2)
	_check(camera.zoom != zoom, "wheel over the map still zooms (%s -> %s)" % [zoom, camera.zoom])
	camera.zoom = zoom

	# Preview: storehouse paints its 16 base cells and 2 overlay cells.
	menu._show(Defs.building(&"storehouse"))
	var base: TileMapLayer = menu.get_node("%StampBase")
	var top: TileMapLayer = menu.get_node("%StampTop")
	_check(base.get_used_cells().size() == 16 and top.get_used_cells().size() == 2,
		"storehouse preview cells (%d base, %d top)" % [base.get_used_cells().size(), top.get_used_cells().size()])
	_check((menu.get_node("%Missing") as Label).text.begins_with("Need"), "preview lists missing materials for the storehouse")
	await _frames(2)
	var height_store := menu.size.y
	menu._show(Defs.building(&"house"))
	await _frames(2)
	_check(menu.size.y == height_store, "hovering another building keeps the panel height (%s vs %s)" % [height_store, menu.size.y])
	_check((menu.get_node("%Missing") as Label).text == "", "no missing line for an affordable house")
	var widths := {}
	for id in MENU_ORDER:
		widths[menu.row_button(id).size.x] = true
	_check(widths.size() == 1, "every row button has the same width (%s)" % [widths.keys()])
	_check(BlueprintMenu.short_cost(Defs.building(&"farmhouse")) == "12 wood 4 stone", "costs list the largest amount first")

	# Picking a row starts placement and closes the menu.
	host.submit({type = &"DebugGrant", items = {&"wood": 60, &"stone": 20}})
	host.advance_ticks(0)
	await _frames(2)
	_check(not menu.row_button(&"storehouse").disabled, "storehouse row enabled after the grant")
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


func _frames(n: int) -> void:
	for i in n:
		await process_frame
