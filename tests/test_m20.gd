extends SceneTree
## M20 checks: worker slots as circles, open or closed per building. Every workplace starts with
## all slots open and open slots fill from idle villagers (Jobs order); SetSlotOpen rules and
## rejections; closing a filled slot sends the worker shown in it idle (its job ends) and they
## take another building's open slot; a reopened slot fills; a blueprint's closed slot stays
## closed once built; a slot opened while every spare villager is busy fills once one is free;
## save v10 round trip and the v9 migration (every slot opens, even with auto-fill off). UI: circles in the building panel (blueprints too, not houses) and the Jobs panel,
## real clicks toggle them, icons and tooltips follow the state, no Auto button.
## Run: godot --headless --path . -s tests/test_m20.gd

var _failures: Array[String] = []


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame
	_test_defaults()
	_test_rules()
	_test_close_and_reopen()
	_test_blueprint()
	_test_saves()
	_test_busy_villagers()
	await _test_ui()
	for f in _failures:
		printerr("FAIL: " + f)
	print("M20 tests: %s" % ("PASS" if _failures.is_empty() else "%d failed" % _failures.size()))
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


func _rejections(host: LocalHost) -> Array:
	var reasons := []
	host.command_rejected.connect(func(_a: int, _c: Dictionary, reason: StringName) -> void: reasons.append(reason))
	return reasons


func _count(host: LocalHost, type: StringName) -> Array:
	var seen := []
	host.event_emitted.connect(func(ev: Dictionary) -> void:
		if ev.type == type:
			seen.append(ev))
	return seen


func _place(host: LocalHost, def_id: StringName, reserved := {}) -> Building:
	var spot: Variant = SitePicker.best_spot(host.world, def_id, reserved)
	var id := _cmd(host, {type = &"DebugPlaceBuilding", def_id = def_id, cell = spot})
	return host.world.buildings.get(id)


func _states(b: Building) -> Array:
	return b.slot_view().map(func(s: Dictionary) -> StringName: return s.state)


# --- defaults ---

func _test_defaults() -> void:
	var host := _host(2)
	var w := host.world
	var town := w.first_town()
	_check(not ("auto_fill" in town), "the town-wide auto-fill switch is gone")
	var wood := _place(host, &"woodcutter")
	var house := _place(host, &"house")
	var well := _place(host, &"well")
	_check(wood.slot_open == [true, true], "a woodcutter starts with 2 open slots (%s)" % [wood.slot_open])
	_check(well.slot_open == [true], "a well starts with 1 open slot")
	_check(house.slot_open.is_empty(), "a house has no slots")
	_check(_states(wood) == [&"open", &"open"], "empty before anyone takes them")
	_check(RuleTips._will_staff(w, town, well), "5 idle, 2 open slots ahead: the well will be staffed")
	var q1 := _place(host, &"quarry")
	var q2 := _place(host, &"quarry")
	_check(not RuleTips._will_staff(w, town, q2), "5 idle, 5 open slots ahead: the last quarry gets nobody (needs_worker tip)")
	host.advance_ticks(1)
	_check(q1.workers.size() == 2 and q2.workers.is_empty(), "as predicted (%d, %d)" % [q1.workers.size(), q2.workers.size()])
	_check(wood.workers.size() == 2 and well.workers.size() == 1, "open slots take idle villagers on their own (%d, %d)" % [wood.workers.size(), well.workers.size()])
	_check(_states(wood) == [&"filled", &"filled"], "filled circles")
	_check(wood.slot_view()[0].worker_id == wood.workers[0], "the view names who works each slot")
	host.free()


# --- rules ---

func _test_rules() -> void:
	var host := _host(3)
	var w := host.world
	var reasons := _rejections(host)
	var wood := _place(host, &"woodcutter")
	var house := _place(host, &"house")
	_cmd(host, {type = &"SetSlotOpen", building_id = -4, slot = 0, open = false})
	_cmd(host, {type = &"SetSlotOpen", building_id = house.id, slot = 0, open = false})
	_cmd(host, {type = &"SetSlotOpen", building_id = wood.id, slot = 2, open = false})
	_cmd(host, {type = &"SetSlotOpen", building_id = wood.id, slot = -1, open = false})
	_cmd(host, {type = &"SetSlotOpen", building_id = wood.id, slot = 0, open = true})
	_check(reasons == [&"no_building", &"not_workplace", &"bad_slot", &"bad_slot", &"same_state"], "rejections: %s" % [reasons])
	# Closing an empty slot: nobody takes it.
	var changed := _count(host, &"SlotChanged")
	_cmd(host, {type = &"SetSlotOpen", building_id = wood.id, slot = 1, open = false})
	_check(changed.size() == 1 and wood.slot_open == [true, false], "slot 1 closed")
	host.advance_ticks(2)
	_check(wood.workers.size() == 1 and _states(wood) == [&"filled", &"closed"], "a closed slot stays empty (%s)" % [_states(wood)])
	_check(w.first_town().idle_count(w) == 4, "the rest stay idle (%d)" % w.first_town().idle_count(w))
	# AssignWorker / UnassignWorker (dev tools, tests): the old [+]/[-], opening / closing a slot.
	_cmd(host, {type = &"AssignWorker", building_id = wood.id})
	_check(wood.workers.size() == 2 and wood.slot_open == [true, true], "AssignWorker opens a closed slot for its worker")
	reasons.clear()
	_cmd(host, {type = &"AssignWorker", building_id = wood.id})
	_check(reasons == [&"no_free_slot"], "every slot taken: no_free_slot (%s)" % [reasons])
	_cmd(host, {type = &"UnassignWorker", building_id = wood.id})
	host.advance_ticks(2)
	_check(wood.workers.size() == 1 and wood.slot_open == [true, false], "UnassignWorker closes the slot, nobody refills it (%s)" % [wood.slot_open])
	host.free()


func _test_close_and_reopen() -> void:
	var host := _host(4)
	var w := host.world
	var town := w.first_town()
	var reserved := {}
	var wood := _place(host, &"woodcutter", reserved)
	var forager := _place(host, &"forager", reserved)
	host.advance_ticks(60)  # everyone at work
	_check(wood.workers.size() == 2 and forager.workers.size() == 2 and town.idle_count(w) == 1, "4 at work, 1 idle")
	var x: int = forager.slot_view()[0].worker_id
	var y: int = forager.slot_view()[1].worker_id
	var ended := _count(host, &"JobEnded")
	_cmd(host, {type = &"SetSlotOpen", building_id = forager.id, slot = 0, open = false})
	var worker_x: Worker = w.workers[x]
	_check(worker_x.assignment == -1 and not forager.workers.has(x), "closing a filled slot sends its worker idle")
	_check(forager.workers == [y] and _states(forager) == [&"closed", &"filled"], "the other forager stays in slot 2 (%s)" % [_states(forager)])
	var mine := ended.filter(func(ev: Dictionary) -> bool: return ev.worker_id == x)
	_check(mine.size() <= 1 and (mine.is_empty() or mine[0].reason == &"slot_closed"), "their job ends as slot_closed (%s)" % [mine])
	for n: ResourceNode in w.nodes.values():
		_check(n.reserved_by != x, "no stale reservation (node %d)" % n.id)
	# The freed villager takes the next open slot in Jobs order.
	var quarry := _place(host, &"quarry", reserved)
	host.advance_ticks(1)
	_check(quarry.workers.size() == 2 and quarry.workers.has(x) and town.idle_count(w) == 0, "freed villager takes the quarry's open slot (quarry %s, idle %d)" % [quarry.workers, town.idle_count(w)])
	_check(not RuleTips._will_staff(w, town, quarry), "nobody idle: a new workplace wouldn't be staffed (the needs_worker tip)")
	# Reopen with nobody idle: open, empty. Then free a quarry worker: they fill it.
	_cmd(host, {type = &"SetSlotOpen", building_id = forager.id, slot = 0, open = true})
	host.advance_ticks(1)
	_check(_states(forager) == [&"filled", &"open"], "reopened, waiting for someone idle (%s)" % [_states(forager)])
	_cmd(host, {type = &"SetSlotOpen", building_id = quarry.id, slot = 1, open = false})
	host.advance_ticks(1)
	_check(forager.workers.size() == 2 and quarry.workers.size() == 1 and town.idle_count(w) == 0, "a reopened slot fills when someone's free (forager %d, quarry %d)" % [forager.workers.size(), quarry.workers.size()])
	host.free()


# --- blueprints ---

func _test_blueprint() -> void:
	var host := _host(5)
	var w := host.world
	var spot: Variant = SitePicker.best_spot(w, &"woodcutter", {})
	var id := _cmd(host, {type = &"PlaceBuilding", def_id = &"woodcutter", cell = spot})
	var b: Building = w.buildings.get(id)
	_check(b != null and not b.is_complete() and b.slot_open == [true, true], "a woodcutter blueprint has open slots")
	if b == null:
		host.free()
		return
	_cmd(host, {type = &"SetSlotOpen", building_id = id, slot = 1, open = false})
	_check(b.slot_open == [true, false], "a blueprint's slot can be closed")
	var done := _count(host, &"BuildingCompleted")
	for i in 40:
		host.advance_ticks(30)
		if not done.is_empty():
			break
	host.advance_ticks(2)
	_check(b.is_complete(), "built")
	_check(b.workers.size() == 1 and _states(b) == [&"filled", &"closed"], "built with 1 worker, the closed slot stays closed (%s)" % [_states(b)])
	host.free()


# --- busy villagers (playtest: slots opened at night stayed empty) ---

func _test_busy_villagers() -> void:
	var host := _host(9)
	var w := host.world
	var town := w.first_town()
	var id := _cmd(host, {type = &"DebugPlaceBuilding", def_id = &"woodcutter", cell = SitePicker.best_spot(w, &"woodcutter", {}), closed = true})
	var wood: Building = w.buildings[id]
	# Night: every idle villager is busy (sleeping, stocking) and none is between jobs.
	var busy := func() -> bool:
		for wid in town.worker_ids:
			var wk: Worker = w.workers[wid]
			if wk.assignment < 0 and (wk.job == null or wk.job.kind == Job.Kind.WANDER):
				return false
		return true
	for i in 3 * w.ticks_per_day:
		host.advance_ticks(1)
		if w.is_night() and busy.call():
			break
	_check(w.is_night() and busy.call(), "fixture: night, every idle villager busy")
	_cmd(host, {type = &"SetSlotOpen", building_id = id, slot = 0, open = true})
	host.advance_ticks(1)
	_check(wood.workers.is_empty() and town.autofill_dirty, "nobody free yet: the slot waits and the town stays dirty")
	for i in w.ticks_per_day:
		host.advance_ticks(1)
		if not wood.workers.is_empty():
			break
	_check(wood.workers.size() == 1, "the first villager to come free takes the open slot (%d)" % wood.workers.size())
	host.advance_ticks(1)
	_check(not town.autofill_dirty, "then the pass settles")
	host.free()


# --- saves ---

func _test_saves() -> void:
	var host := _host(6)
	var w := host.world
	var reserved := {}
	var wood := _place(host, &"woodcutter", reserved)
	var quarry := _place(host, &"quarry", reserved)
	_cmd(host, {type = &"SetSlotOpen", building_id = quarry.id, slot = 0, open = false})
	host.advance_ticks(1)  # wood 2, quarry 1 (slot 2)
	var data := JSON.parse_string(JSON.stringify(host.save_state())) as Dictionary
	_check(int(data.version) == SaveGame.VERSION and SaveGame.VERSION >= 10, "saves are version 10+ (%d)" % int(data.version))
	_check(not (data.towns[0] as Dictionary).has("auto_fill"), "towns no longer save auto_fill")
	var back := LocalHost.new()
	_check(back.load_state(data.duplicate(true)), "v10 loads")
	_check((back.world.buildings[quarry.id] as Building).slot_open == [false, true], "v10 keeps closed slots")
	_check((back.world.buildings[wood.id] as Building).slot_open == [true, true], "and open ones")
	back.free()
	# A v9 save: no slot_open. Every slot opens, even where auto-fill was off (it started off, so
	# closing empty slots left old towns with idle villagers beside slashed circles).
	var v9 := data.duplicate(true)
	v9.version = 9
	for d: Dictionary in v9.buildings:
		d.erase("slot_open")
		if int(d.id) == quarry.id:
			d.workers = d.workers.slice(0, 1)  # one worker, in the first slot
	for t: Dictionary in v9.towns:
		t.auto_fill = false
	var off := LocalHost.new()
	_check(off.load_state(v9.duplicate(true)), "a v9 save loads")
	var oq: Building = off.world.buildings[quarry.id]
	_check(oq.slot_open == [true, true], "auto-fill was off: every slot still opens (%s)" % [oq.slot_open])
	_check((off.world.buildings[wood.id] as Building).slot_open == [true, true], "filled slots stay open")
	off.free()
	for t: Dictionary in v9.towns:
		t.auto_fill = true
	var on := LocalHost.new()
	_check(on.load_state(v9), "a v9 save with auto-fill on loads")
	_check((on.world.buildings[quarry.id] as Building).slot_open == [true, true], "auto-fill was on: every slot opens")
	on.free()
	host.free()


# --- UI ---

func _click(control: Control) -> void:
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = control.get_global_rect().get_center()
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
	var panel: BuildingPanel = main.get_node("UI/BuildingPanel")
	var jobs: JobsPanel = main.get_node("UI/JobsPanel")
	var row: SlotRow = panel.get_node("%SlotCircles")
	var slots_box: Control = panel.get_node("%Slots")
	var reserved := {}
	var wood := _place(host, &"woodcutter", reserved)
	var house := _place(host, &"house", reserved)
	host.advance_ticks(1)
	tools.select(house.id)
	await _frames(2)
	_check(not slots_box.visible, "no slot circles on a house")
	tools.select(wood.id)
	await _frames(2)
	_check(slots_box.visible and row.get_child_count() == 2, "two circles on the woodcutter")
	var c0 := row.get_child(0) as TextureButton
	var c1 := row.get_child(1) as TextureButton
	var face0 := SlotIcons.worker_texture(w.workers[wood.workers[0]])
	_check(c0.texture_normal == face0, "a filled slot shows its villager's face")
	# The face, in that villager's tint, sits inside the ring: not the plain disc, not the open ring.
	var fimg := face0.get_image()
	var oimg := SlotIcons.texture(&"open").get_image()
	var changed := 0
	for y in SlotIcons.SIZE:
		for x in SlotIcons.SIZE:
			if fimg.get_pixel(x, y) != oimg.get_pixel(x, y):
				changed += 1
				_check(Vector2(x, y).distance_to(Vector2(7.5, 7.5)) <= SlotIcons.FACE_RADIUS, "face pixel %d,%d inside the ring" % [x, y])
	_check(changed > 30 and fimg.get_pixel(0, 7) == oimg.get_pixel(0, 7), "the face fills the ring's centre, the outline stays (%d px)" % changed)
	var other: Worker = null
	for wid in w.workers:
		var o: Worker = w.workers[wid]
		if o.tint != (w.workers[wood.workers[0]] as Worker).tint and other == null:
			other = o
	_check(other == null or SlotIcons.worker_texture(other) != face0, "another villager's face differs (tint)")
	var name0: String = (w.workers[wood.workers[0]] as Worker).name
	_check(c0.tooltip_text.begins_with(name0 + " works here"), "tooltip names the worker (%s)" % c0.tooltip_text)
	_check(not panel.find_child("Minus", true, false) and not panel.find_child("Plus", true, false), "no [-]/[+] buttons")
	# Real click: close slot 2, then open it again.
	var leaving: int = wood.slot_view()[1].worker_id
	await _click(c1)
	host.advance_ticks(0)
	await _frames(2)
	_check(wood.slot_open == [true, false] and (w.workers[leaving] as Worker).assignment == -1, "click closes a filled slot; its worker goes idle")
	_check(c1.texture_normal == SlotIcons.texture(&"closed") and c1.tooltip_text.begins_with("Closed"), "slashed circle + tooltip")
	await _click(c1)
	host.advance_ticks(0)
	await _frames(2)
	_check(wood.slot_open == [true, true] and c1.texture_normal == SlotIcons.texture(&"open"), "click opens it: empty ring")
	_check(c1.tooltip_text.begins_with("Open"), "open tooltip")
	host.advance_ticks(1)
	await _frames(2)
	_check(wood.workers.size() == 2 and c1.texture_normal == SlotIcons.worker_texture(w.workers[wood.slot_view()[1].worker_id]), "an idle villager takes it: their face")
	# Blueprints show circles too.
	var spot: Variant = SitePicker.best_spot(w, &"forager", reserved)
	var bp_id := _cmd(host, {type = &"PlaceBuilding", def_id = &"forager", cell = spot})
	tools.select(bp_id)
	await _frames(2)
	_check(slots_box.visible and row.get_child_count() == 2 and row.building_id == bp_id, "circles on a blueprint")
	await _click(row.get_child(0) as Control)
	host.advance_ticks(0)
	_check((w.buildings[bp_id] as Building).slot_open == [false, true], "a blueprint's slot closes with a click")
	tools.select(-1)
	# Jobs panel: same circles per row, no Auto toggle.
	jobs.visible = true
	await _frames(3)
	_check(jobs.find_child("Auto", true, false) == null, "no Auto button in Jobs")
	var job_row: SlotRow = null
	for r: SlotRow in jobs.find_children("Slots", "SlotRow", true, false):
		if r.building_id == wood.id:
			job_row = r
	_check(job_row != null and job_row.get_child_count() == 2, "the woodcutter's Jobs row has its circles")
	if job_row != null:
		await _click(job_row.get_child(0) as Control)
		host.advance_ticks(0)
		await _frames(2)
		_check(wood.slot_open == [false, true], "a Jobs-panel circle closes the slot")
		_check((job_row.get_child(0) as TextureButton).texture_normal == SlotIcons.texture(&"closed"), "and turns slashed")
	var goals: Control = main.get_node("UI/GoalsPanel")
	_check(not goals.visible or not jobs.get_global_rect().intersects(goals.get_global_rect()), "Jobs panel clear of the goals")
	# The closed icon really carries the slash.
	var img := SlotIcons.texture(&"closed").get_image()
	_check(img.get_pixel(7, 8).is_equal_approx(SlotIcons.SLASH_LIGHT), "slash pixels on the closed ring")
	_check(SlotIcons.texture(&"open").get_image().get_pixel(7, 8) != SlotIcons.SLASH_LIGHT, "the open ring has none")
	var wood_px := 0
	var red_px := 0
	for y in SlotIcons.SIZE:
		for x in SlotIcons.SIZE:
			var c := img.get_pixel(x, y)
			if c.a > 0.0:
				wood_px += int(SlotIcons.RED_RING.has(c.to_rgba32()))
				red_px += int(c.r > c.g + 0.2)
	_check(wood_px == 0 and red_px > 60, "the closed ring is red, no wood left (wood %d, red %d)" % [wood_px, red_px])
	main.queue_free()
	await _frames(1)
