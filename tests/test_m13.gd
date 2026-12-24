extends SceneTree
## M13 checks: goal steps. GoalSystem.STEPS (12 ordered steps, last = 20 villagers), one step
## at a time, buildings built early count (one step per tick), blueprints don't, harvest and
## population steps, TownFounded once after the last, saves v4 (goal_step) and v3 mapping,
## and the Goals panel (one step, stamp, progress, ticked history, Build, flash, founded).
## Run: godot --headless --path . -s tests/test_m13.gd

var _failures: Array[String] = []


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame
	_test_steps_data()
	_test_progression()
	_test_harvest_and_population()
	_test_save()
	_test_sealed_doors()
	await _test_panel()
	for f in _failures:
		printerr("FAIL: " + f)
	print("M13 tests: %s" % ("PASS" if _failures.is_empty() else "%d failed" % _failures.size()))
	quit(0 if _failures.is_empty() else 1)


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures.append(what)


# --- helpers ---

func _host(map_seed: int) -> LocalHost:
	var host := LocalHost.new()
	host.new_game(map_seed)
	return host


func _cmd(host: LocalHost, cmd: Dictionary) -> int:
	var id := host.world.peek_id()
	host.submit(cmd)
	host.advance_ticks(0)
	return id


func _place(host: LocalHost, def_id: StringName, reserved: Dictionary) -> Building:
	var spot: Variant = DevSpawner.best_spot(host.world, def_id, reserved)
	if spot == null:
		spot = DevSpawner.best_spot(host.world, def_id, {})
	if spot == null:
		_check(false, "no spot for %s" % def_id)
		return null
	return host.world.buildings.get(_cmd(host, {type = &"DebugPlaceBuilding", def_id = def_id, cell = spot, closed = true}))


func _count(host: LocalHost, type: StringName) -> Array:
	var seen := []
	host.event_emitted.connect(func(ev: Dictionary) -> void:
		if ev.type == type: seen.append(ev))
	return seen


func _step_id(town: Town) -> StringName:
	var s := GoalSystem.current(town)
	return s.id if not s.is_empty() else &""


# --- data ---

func _test_steps_data() -> void:
	Defs.ensure_loaded()
	var steps: Array = GoalSystem.STEPS
	_check(steps.size() == 16, "16 steps since M27 (%d)" % steps.size())
	var ids := {}
	for s: Dictionary in steps:
		ids[s.id] = true
		_check(s.title != "" and s.hint != "" and int(s.target) > 0, "%s has title, hint, target" % s.id)
		if s.kind == &"building":
			_check(Defs.buildings.has(s.def) and Defs.building(s.def).buildable, "%s builds a real def (%s)" % [s.id, s.def])
	_check(ids.size() == steps.size(), "step ids unique")
	var order: Array = steps.map(func(s: Dictionary) -> StringName: return s.get("def", s.kind))
	_check(order == [&"woodcutter", &"well", &"house", &"forager", &"house", &"quarry", &"storage_stacks", &"farmhouse",
		&"house_mood", &"harvested", &"chicken_coop", &"food_kinds", &"house", &"population", &"winter_stock", &"survive_winter"],
		"step order (M27: food kinds, stash, survive) (%s)" % [order])
	var last: Dictionary = steps.back()
	_check(last.kind == &"survive_winter" and last.target == 15, "last step: survive the winter with 15 (M27)")
	_check(steps[GoalSystem.index_of(&"S_pop20")].target == 20, "20 villagers before the winter steps")
	_check(steps[GoalSystem.index_of(&"S_houses3")].target == 3 and steps[GoalSystem.index_of(&"S_houses6")].target == 6, "house steps count 3 then 6 houses in total")


# --- sim ---

func _test_progression() -> void:
	var host := _host(1)
	var w := host.world
	var town := w.first_town()
	var reserved := {}
	var done := _count(host, &"GoalCompleted")
	_check(town.goal_step == 0 and _step_id(town) == &"S_woodcutter", "a new town starts at step 1")
	host.advance_ticks(5)
	_check(done.is_empty(), "nothing completes on its own")
	var wood := _place(host, &"woodcutter", reserved)
	host.advance_ticks(2)
	_check(done.is_empty() and town.goal_step == 0, "a built woodcutter without a worker isn't done")
	_check(GoalSystem.needs_worker(GoalSystem.current(town)) and GoalSystem.staffed(w, town, GoalSystem.current(town)) == 0, "step 1 needs a worker, has none")
	_cmd(host, {type = &"AssignWorker", building_id = wood.id})
	host.advance_ticks(1)
	_check(done.size() == 1 and done[0].step == &"S_woodcutter" and done[0].index == 0 and town.goal_step == 1, "woodcutter + worker: step 1 done (%s)" % [done])
	# Built early: house and a staffed forager before the well count once their steps come up.
	_place(host, &"house", reserved)
	var forager := _place(host, &"forager", reserved)
	_cmd(host, {type = &"AssignWorker", building_id = forager.id})
	host.advance_ticks(3)
	_check(town.goal_step == 1, "later steps wait for the well (step %d)" % town.goal_step)
	# Blueprints don't count.
	var spot: Variant = DevSpawner.best_spot(w, &"well", reserved)
	var bp := _cmd(host, {type = &"PlaceBuilding", def_id = &"well", cell = spot})
	host.advance_ticks(2)
	_check(w.buildings.has(bp) and not (w.buildings[bp] as Building).is_complete() and town.goal_step == 1, "a well blueprint doesn't count")
	_cmd(host, {type = &"CancelBuilding", building_id = bp})
	var well := _place(host, &"well", reserved)
	_cmd(host, {type = &"AssignWorker", building_id = well.id})
	host.advance_ticks(1)
	_check(town.goal_step == 2, "well + worker done (step %d)" % town.goal_step)
	host.advance_ticks(1)
	_check(town.goal_step == 3, "a house needs no worker: next tick (step %d)" % town.goal_step)
	host.advance_ticks(1)
	_check(town.goal_step == 4 and _step_id(town) == &"S_houses3", "staffed forager already built: one step per tick (%s)" % _step_id(town))
	var ids: Array = done.map(func(ev: Dictionary) -> StringName: return ev.step)
	_check(ids == [&"S_woodcutter", &"S_well", &"S_house1", &"S_forager"], "each step its own event, in order (%s)" % [ids])
	_check(GoalSystem.progress(w, town, GoalSystem.current(town)) == 1, "3 houses step shows 1/3")
	_check(not GoalSystem.needs_worker(GoalSystem.current(town)), "houses need no worker")
	host.free()


func _test_harvest_and_population() -> void:
	var host := _host(2)
	var w := host.world
	var town := w.first_town()
	var founded := _count(host, &"TownFounded")
	town.goal_step = GoalSystem.index_of(&"S_harvest")  # fixture: at "Harvest 6 fields"
	_check(_step_id(town) == &"S_harvest", "the harvest step")
	for i in 6:
		town.harvested_cells[Vector2i(i, 0)] = true  # fixture
	host.advance_ticks(1)
	_check(town.goal_step == GoalSystem.index_of(&"S_harvest") + 1, "6 harvested fields complete it")
	town.goal_step = GoalSystem.index_of(&"S_pop20")  # fixture: final step
	_check(GoalSystem.progress(w, town, GoalSystem.current(town)) == 5, "population progress 5/20")
	_cmd(host, {type = &"DebugSpawnWorkers", count = 14})
	host.advance_ticks(1)
	_check(not town.founded and founded.is_empty(), "19 villagers: not yet")
	_cmd(host, {type = &"DebugSpawnWorkers", count = 1})
	host.advance_ticks(1)
	_check(not town.founded and founded.is_empty() and _step_id(town) == &"S_stash", "20 villagers: on to the stash step, not founded yet (M27)")
	town.goal_step = GoalSystem.STEPS.size()  # fixture: founded (test_m27 plays the winter)
	town.founded = true
	_check(GoalSystem.current(town).is_empty(), "no current step once founded")
	host.advance_ticks(5)
	_check(founded.is_empty() and town.founded, "no step to check once founded")
	host.free()


## Found by the 20-villager scripted player: a farmhouse placed beside a house walled its
## doorstep into a pocket; a villager walked in and never got out, and a blueprint never got cleared.
func _test_sealed_doors() -> void:
	var host := _host(4)
	var w := host.world
	var town := w.first_town()
	host.submit({type = &"DebugGrant", items = {&"wood": 100, &"stone": 40}})
	host.advance_ticks(0)
	var house: Building = _place(host, &"house", {})
	var front := house.door_front()
	# Wall the doorstep in on three sides with real buildings' footprints is map-dependent, so test
	# with a synthetic ring: every cell around the doorstep except one gap is made solid.
	var ring: Array[Vector2i] = [front + Vector2i.LEFT, front + Vector2i.RIGHT, front + Vector2i(-1, 1), front + Vector2i(1, 1)]
	for c in ring:
		w.building_at[c] = -99  # fixture: pretend-solid cells
	var house_def := Defs.building(&"house")
	# A house whose top-middle footprint cell lands on the gap below the doorstep would seal it.
	var sealing := front + Vector2i(0, 1) - Vector2i(house_def.door.x, 0)
	var err := BuildingCommands.blueprint_error(w, house_def, sealing, town)
	_check(err == &"seals_door" or err == &"blocked", "a house walling in a doorstep is refused (%s)" % err)
	_check(BuildingCommands.seals_door(w, house_def, sealing, town), "seals_door detects it")
	for c in ring:
		w.building_at.erase(c)
	# Far from anything: allowed.
	var free: Variant = DevSpawner.best_spot(w, &"house", {})
	_check(free != null and not BuildingCommands.seals_door(w, house_def, free, town), "an open spot doesn't seal anything")
	host.free()


# --- UI ---

func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _test_panel() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(3)
	var host: LocalHost = main.get_node("LocalHost")
	var w := host.world
	w.speed = 0
	var town := w.first_town()
	var ui := main.get_node("UI")
	var tools: ToolController = main.get_node("Tools")
	var panel: GoalsPanel = ui.get_node("GoalsPanel")
	var title: Label = panel.get_node("%StepTitle")
	var count: Label = panel.get_node("%StepCount")
	var where: Label = panel.get_node("%Where")
	var built: Label = panel.get_node("%Built")
	var worker: Label = panel.get_node("%Worker")
	var base: TileMapLayer = panel.get_node("%PreviewBase")
	var buttons := panel.find_children("*", "Button", true, false)
	_check(buttons.size() == 1 and buttons[0].name == "Collapse", "no Build button (only the collapse -/+)")
	_check(title.text == "Build a Woodcutter" and count.text == "Step 1 of %d" % GoalSystem.STEPS.size(), "step 1 shown (%s, %s)" % [title.text, count.text])
	_check(where.text == "Press B, Gathering tab, Woodcutter's Lodge.", "says where to find it (%s)" % where.text)
	_check(built.text == "Built 0/1" and worker.text == "Worker 0/1", "checklist (%s / %s)" % [built.text, worker.text])
	var wc_def := Defs.building(&"woodcutter")
	_check(base.get_used_cells().size() == wc_def.footprint.x * wc_def.footprint.y, "the woodcutter's stamp is drawn (%d cells)" % base.get_used_cells().size())
	var history: Array = panel.get_node("%History").get_children().filter(func(l: Label) -> bool: return l.text != "")
	_check(history.is_empty(), "no finished steps yet")

	# A blueprint: being built.
	var spot: Variant = DevSpawner.best_spot(w, &"woodcutter", {})
	var bp := _cmd(host, {type = &"PlaceBuilding", def_id = &"woodcutter", cell = spot})
	await _frames(2)
	_check(where.text.begins_with("Villagers are building it"), "blueprint: being built (%s)" % where.text)
	_cmd(host, {type = &"CancelBuilding", building_id = bp})

	# Built with every slot closed (fixture), no worker: how to open one; Built goes green.
	var wood := _place(host, &"woodcutter", {})
	host.advance_ticks(1)
	await _frames(2)
	_check(where.text.begins_with("Click it and open a slot"), "built, slots closed: how to open one (%s)" % where.text)
	_check(built.text == "Built 1/1" and built.theme_type_variation == &"LabelGood" and worker.theme_type_variation == &"Label", "Built ticked, Worker not")
	_check(town.goal_step == 0, "not done without a worker")

	# Assign: flash, next step, history.
	_cmd(host, {type = &"AssignWorker", building_id = wood.id})
	host.advance_ticks(1)
	await _frames(2)
	_check(panel.flashing() and title.theme_type_variation == &"LabelGood", "a finished step flashes green")
	_check(title.text == "Dig a Well" and count.text == "Step 2 of %d" % GoalSystem.STEPS.size(), "step 2 slides in (%s)" % title.text)
	_check(where.text == "Press B, Water tab, Well.", "well: Water tab (%s)" % where.text)
	history = panel.get_node("%History").get_children().filter(func(l: Label) -> bool: return l.text != "")
	_check(history.size() == 1 and (history[0] as Label).text == "Build a Woodcutter", "step 1 ticked above")
	await create_timer(1.2).timeout
	_check(not panel.flashing() and title.theme_type_variation == &"Label", "the flash ends")

	# Houses: no worker line. Harvest and population: their own lines.
	town.goal_step = GoalSystem.index_of(&"S_houses3")
	host.submit({type = &"DebugGrant", items = {&"berries": 1}})
	host.advance_ticks(0)
	await _frames(2)
	_check(worker.text == "" and where.text == "Press B, Housing tab, House.", "houses: no worker line (%s)" % where.text)
	town.goal_step = GoalSystem.index_of(&"S_harvest")
	host.submit({type = &"DebugGrant", items = {&"berries": 1}})
	host.advance_ticks(0)
	await _frames(2)
	_check(built.text.begins_with("Harvested") and where.text.begins_with("Press F"), "harvest lines (%s / %s)" % [built.text, where.text])

	# Same size and place for every step; clear of the screen edge.
	var size0 := panel.size
	var pos0 := panel.global_position
	var drift := []
	for i in GoalSystem.STEPS.size() + 1:
		town.goal_step = i
		if i == GoalSystem.STEPS.size():
			town.founded = true
		host.submit({type = &"DebugGrant", items = {&"berries": 1}})
		host.advance_ticks(0)
		await _frames(2)
		if panel.size != size0 or panel.global_position != pos0:
			drift.append("%d %s" % [i, panel.size])
		if not Rect2(Vector2.ZERO, Vector2(640, 360)).encloses(panel.get_global_rect()):
			drift.append("%d off screen" % i)
		if base.get_used_cells().is_empty():
			drift.append("%d no picture" % i)
	# 138 since the title row holds the -/+ button; test_m12 checks the fullest storage panel clears it.
	_check(panel.size.y <= 138, "short enough to clear the storage list (%d)" % panel.size.y)
	_check(drift.is_empty(), "panel keeps its size and place through all steps (%s, %s)" % [size0, drift])
	_check(title.text == "Hamlet founded" and count.text == "All %d steps done" % GoalSystem.STEPS.size(), "founded state (%s)" % title.text)
	var bpanel: Control = ui.get_node("BuildingPanel")
	tools.select(town.hub_id)
	await _frames(3)
	_check(not panel.get_global_rect().intersects(bpanel.get_global_rect()), "clear of the building panel (%s vs %s)" % [panel.get_global_rect(), bpanel.get_global_rect()])
	main.queue_free()
	await _frames(1)


func _test_save() -> void:
	var host := _host(3)
	var town := host.world.first_town()
	town.goal_step = 7  # fixture
	var data := host.save_state()
	_check(int(data.version) >= 4, "saves are version 4+")
	var back := LocalHost.new()
	_check(back.load_state(JSON.parse_string(JSON.stringify(data))), "v4 loads")
	_check(back.world.first_town().goal_step == 7, "goal_step restored")
	# A v3 save: old goal set, with a woodcutter, well and 3 houses built -> first unmet step.
	var reserved := {}
	for def_id: StringName in [&"woodcutter", &"well", &"house", &"house", &"house"]:
		var b := _place(host, def_id, reserved)
		if def_id != &"house":
			_cmd(host, {type = &"AssignWorker", building_id = b.id})
	var old := host.save_state()
	old.version = 3
	for t: Dictionary in old.towns:
		t.erase("goal_step")
		t.goals = ["G1", "G2"]
	var v3 := LocalHost.new()
	_check(v3.load_state(JSON.parse_string(JSON.stringify(old))), "v3 loads")
	_check(_step_id(v3.world.first_town()) == &"S_forager", "v3 maps to the first unmet step (%s)" % _step_id(v3.world.first_town()))
	for t: Dictionary in old.towns:
		t.founded = true
	var won := LocalHost.new()
	won.load_state(JSON.parse_string(JSON.stringify(old)))
	_check(won.world.first_town().founded and won.world.first_town().goal_step == GoalSystem.STEPS.size(), "a founded v3 save stays founded")
	host.free()
	back.free()
	v3.free()
	won.free()
