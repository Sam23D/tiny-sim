extends SceneTree
## M17 checks: crops. Data for carrot, turnip, corn and cabbage (stages, icon, crate rows; menu
## order); SetFarmCrop validation; sowing takes the farm's crop while growing fields keep theirs;
## newly painted fields get the farm's crop; growth timing per crop (corn 2 days a stage); yields
## fit a carry; save v7 round trip and v6 saves default to the def's crop; UI: the Farmhouse
## panel's crop buttons set the crop and the panel stays clear of the goals.
## Run: godot --headless --path . -s tests/test_m17.gd

const DAY := 360

var _failures: Array[String] = []


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame
	_test_data()
	_test_command()
	_test_sowing()
	_test_paint_takes_crop()
	_test_growth()
	_test_saves()
	await _test_ui()
	for f in _failures:
		printerr("FAIL: " + f)
	print("M17 tests: %s" % ("PASS" if _failures.is_empty() else "%d failed" % _failures.size()))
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


func _events(host: LocalHost) -> Array:
	var out := []
	host.event_emitted.connect(func(ev: Dictionary) -> void: out.append(ev))
	return out


func _farm(host: LocalHost) -> Building:
	var spot: Variant = SitePicker.best_spot(host.world, &"farmhouse", {})
	var id := _cmd(host, {type = &"DebugPlaceBuilding", def_id = &"farmhouse", cell = spot, closed = true})
	return host.world.buildings.get(id)


## Up to `n` paintable cells near the farm.
func _field_cells(w: WorldState, farm: Building, n: int) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for dy in range(-4, 5):
		for dx in range(-4, 5):
			var c := farm.door_front() + Vector2i(dx, dy + 2)
			if cells.size() < n and FieldCommands.can_paint(w, c) and farm.center().distance_to(c) <= 5.5 and c != farm.door_front():
				cells.append(c)
	return cells


# --- data ---

func _test_data() -> void:
	Defs.ensure_loaded()
	var rows := {&"carrot": 0, &"turnip": 1, &"corn": 2, &"cabbage": 4}
	for id: StringName in rows:
		var r: int = rows[id]
		_check(Defs.crops.has(id), "%s crop exists" % id)
		if not Defs.crops.has(id):
			continue
		var crop := Defs.crop(id)
		var item := Defs.item(crop.yield_item)
		_check(item.has_tag(&"food"), "%s is food" % id)
		_check(crop.stage_atlas == [Vector2i(4, r), Vector2i(5, r), Vector2i(6, r), Vector2i(7, r)], "%s stages on Farm row %d" % [id, r])
		_check(item.icon_source == 1 and item.icon_atlas == Vector2i(8, r), "%s icon is the harvested tile" % id)
		_check(item.stack_source == 1 and item.stack_atlas == Vector2i(11, r), "%s stacks as its crate" % id)
		_check(crop.yield_qty <= Worker.CARRY_MAX, "%s yield fits one carry" % id)
	var order := FarmSystem.crops().map(func(c: CropDef) -> StringName: return c.id)
	_check(order == [&"carrot", &"turnip", &"corn", &"cabbage"], "panel order %s" % [order])
	var carrot := Defs.crop(&"carrot")
	_check(carrot.days_per_stage == 1 and carrot.yield_qty == 3 and carrot.wither_days == 2, "carrot unchanged")
	_check(Defs.crop(&"corn").days_per_stage == 2, "corn grows 2 days a stage")
	_check(FarmSystem.crop_line(Defs.crop(&"corn")) == "Corn: ripe in 4 days, 5 a field, withers 2 days after, dies at the first frost",
		"crop line (%s)" % FarmSystem.crop_line(Defs.crop(&"corn")))
	_check(FarmSystem.crop_line(Defs.crop(&"cabbage")).contains("withers 1 day after,"), "singular day")
	_check(FarmSystem.crop_line(Defs.crop(&"carrot")).ends_with("survives winter in the ground"), "root crops say they survive winter (M26)")


# --- command ---

func _test_command() -> void:
	var host := _host(7)
	var w := host.world
	var farm := _farm(host)
	_check(FarmSystem.crop_of(farm) == &"carrot", "a new farm sows carrots")
	var evs := _events(host)
	var reasons := _rejections(host)
	_cmd(host, {type = &"SetFarmCrop", building_id = farm.id, crop = &"corn"})
	_check(farm.crop == &"corn" and FarmSystem.crop_of(farm) == &"corn", "SetFarmCrop sets the crop")
	_check(evs.any(func(e: Dictionary) -> bool: return e.type == &"FarmCropSet" and e.crop == &"corn"), "FarmCropSet emitted")
	evs.clear()
	_cmd(host, {type = &"SetFarmCrop", building_id = farm.id, crop = "corn"})
	_check(evs.filter(func(e: Dictionary) -> bool: return e.type == &"FarmCropSet").is_empty(), "the same crop again is a no-op")
	_cmd(host, {type = &"SetFarmCrop", building_id = farm.id, crop = &"potato"})
	_cmd(host, {type = &"SetFarmCrop", building_id = farm.id, crop = 3})
	_cmd(host, {type = &"SetFarmCrop", building_id = w.first_town().hub_id, crop = &"corn"})
	_cmd(host, {type = &"SetFarmCrop", building_id = 99999, crop = &"corn"})
	_check(reasons == [&"unknown_crop", &"unknown_crop", &"not_a_farm", &"no_building"], "rejections %s" % [reasons])
	_check(farm.crop == &"corn", "rejected commands leave the crop")
	host.free()


# --- sowing ---

func _test_sowing() -> void:
	var host := _host(7)
	var w := host.world
	var farm := _farm(host)
	var reserved := {}
	for i in 3:  # beds, so nobody leaves homeless during the 11 days
		var spot: Variant = SitePicker.best_spot(w, &"house", reserved)
		_cmd(host, {type = &"DebugPlaceBuilding", def_id = &"house", cell = spot})
	var cells := _field_cells(w, farm, 6)
	_cmd(host, {type = &"PaintField", cells = cells})
	_check(w.fields.size() == 6, "6 fields painted (%d)" % w.fields.size())
	_cmd(host, {type = &"SetFarmCrop", building_id = farm.id, crop = &"corn"})
	_cmd(host, {type = &"AssignWorker", building_id = farm.id})
	_cmd(host, {type = &"AssignWorker", building_id = farm.id})
	var all_sown := func() -> bool:
		return w.fields.values().all(func(f: FieldTile) -> bool: return f.has_crop())
	for t in DAY * 3:
		if all_sown.call():
			break
		host.advance_ticks(1)
	_check(all_sown.call(), "all fields sown")
	_check(w.fields.values().all(func(f: FieldTile) -> bool: return f.crop == &"corn"), "sown with corn")
	# Switch to cabbage: growing corn stays corn until it is harvested; resown fields get cabbage.
	_cmd(host, {type = &"SetFarmCrop", building_id = farm.id, crop = &"cabbage"})
	var prev := {}
	var bad := 0
	var corn_harvested := 0
	var start_corn := w.first_town().amount(&"corn")
	for f: FieldTile in w.fields.values():
		prev[f.cell] = [f.state, f.crop]
	for t in DAY * 8:
		if t % DAY == 0:  # keep the town fed so the farmers stay
			_cmd(host, {type = &"DebugGrant", items = {&"berries": 6, &"water": 6}})
		host.advance_ticks(1)
		for f: FieldTile in w.fields.values():
			var p: Array = prev[f.cell]
			var was_growing: bool = p[0] >= FieldTile.State.SEEDED
			if was_growing and f.has_crop() and f.crop != p[1]:
				bad += 1
			prev[f.cell] = [f.state, f.crop]
	if w.fields.values().any(func(f: FieldTile) -> bool: return f.crop == &"cabbage" and f.has_crop()):
			corn_harvested = 1
	_check(bad == 0, "a growing field never changes crop (%d)" % bad)
	_check(corn_harvested == 1, "resown fields take cabbage")
	var corn_total := w.first_town().amount(&"corn") - start_corn
	for wk: Worker in w.workers.values():
		if wk.carry_item == &"corn":
			corn_total += wk.carry_qty
	_check(corn_total >= 5, "corn harvested (%d)" % corn_total)
	host.free()


func _test_paint_takes_crop() -> void:
	var host := _host(7)
	var w := host.world
	var farm := _farm(host)
	_cmd(host, {type = &"SetFarmCrop", building_id = farm.id, crop = &"turnip"})
	var cells := _field_cells(w, farm, 2)
	_cmd(host, {type = &"PaintField", cells = cells})
	_check(w.fields.size() == 2 and w.fields.values().all(func(f: FieldTile) -> bool: return f.crop == &"turnip"), "new fields take the farm's crop")
	host.free()


# --- growth ---

## A sown field of `crop` with nobody to tend it: count the days to each stage.
func _test_growth() -> void:
	for id: StringName in [&"carrot", &"corn", &"cabbage", &"turnip"]:
		var host := _host(7)
		var w := host.world
		var farm := _farm(host)
		var c: Vector2i = _field_cells(w, farm, 1)[0]
		_cmd(host, {type = &"PaintField", cells = [c]})
		var f: FieldTile = w.fields[c]
		f.state = FieldTile.State.SEEDED
		f.crop = id
		f.stage_day = w.day
		var crop := Defs.crop(id)
		var seen := {}
		for d in 12:
			host.advance_ticks(DAY)
			if not seen.has(f.state):
				seen[f.state] = d + 1
		var ripe: int = seen.get(FieldTile.State.RIPE, -1)
		var wither: int = seen.get(FieldTile.State.WITHERED, -1)
		_check(ripe == crop.days_per_stage * 2, "%s ripe after %d days (%d)" % [id, crop.days_per_stage * 2, ripe])
		_check(wither - ripe == crop.wither_days, "%s withers %d days after ripe (%d)" % [id, crop.wither_days, wither - ripe])
		host.free()


# --- saves ---

func _test_saves() -> void:
	var host := _host(7)
	var farm := _farm(host)
	_cmd(host, {type = &"SetFarmCrop", building_id = farm.id, crop = &"cabbage"})
	var data := JSON.parse_string(JSON.stringify(host.save_state())) as Dictionary
	_check(int(data.version) >= 7, "saves are version 7+")
	var back := LocalHost.new()
	_check(back.load_state(data.duplicate(true)), "v7 save loads")
	_check((back.world.buildings[farm.id] as Building).crop == &"cabbage", "the farm's crop survives a save")
	for b: Dictionary in data.buildings:
		b.erase("crop")
	data.version = 6
	var old := LocalHost.new()
	_check(old.load_state(data), "a v6 save loads")
	_check(FarmSystem.crop_of(old.world.buildings[farm.id]) == &"carrot", "v6 farms sow the default crop")
	old.free()
	back.free()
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
	var panel: BuildingPanel = main.get_node("UI/BuildingPanel")
	var farm := _farm(host)
	tools.select(farm.id)
	await _frames(2)
	var crops: HBoxContainer = panel.get_node("%Crops")
	_check(panel.visible and crops.visible and crops.get_child_count() == 4, "farm panel shows 4 crop buttons")
	var carrot_btn: Button = crops.get_node("Crop_carrot")
	var corn_btn: Button = crops.get_node("Crop_corn")
	_check(carrot_btn.button_pressed and not corn_btn.button_pressed, "carrot is picked by default")
	_check(corn_btn.icon != null and corn_btn.tooltip_text.begins_with("Corn: ripe in 4 days"), "buttons have icon and tooltip")
	var goals: Control = main.get_node("UI/GoalsPanel")
	var rect := corn_btn.get_global_rect()
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = rect.get_center()
	root.push_input(press)
	var release := press.duplicate() as InputEventMouseButton
	release.pressed = false
	root.push_input(release)
	await _frames(1)
	host.advance_ticks(0)
	await _frames(2)
	_check(farm.crop == &"corn", "clicking corn sets the farm's crop (%s)" % farm.crop)
	_check(corn_btn.button_pressed and not carrot_btn.button_pressed, "the corn button stays pressed")
	var goods: Label = panel.get_node("%Goods")
	_check(goods.text.contains("Sowing Corn: ripe in 4 days"), "panel says what is sown (%s)" % goods.text)
	_check(goods.text.begins_with("Fields 0"), "fields line kept (%s)" % goods.text)
	_check(panel.size.x <= 142.0, "panel keeps its width (%.0f)" % panel.size.x)
	_check(not goals.visible or not panel.get_global_rect().intersects(goals.get_global_rect()), "panel clear of the goals")
	# A house shows no crop buttons.
	var house_id := _cmd(host, {type = &"DebugPlaceBuilding", def_id = &"house", cell = SitePicker.best_spot(w, &"house", {})})
	tools.select(house_id)
	await _frames(2)
	_check(not crops.visible, "no crop buttons on a house")
	main.queue_free()
	await _frames(1)
