extends SceneTree
## M25 checks: pitching in. A villager whose workplace has nothing to do takes town jobs (build,
## supply, lay walkways, haul) and keeps their slot; they go back as soon as the workplace has work
## again; while it has work they never leave it; the switch off restores wandering; night still
## sends everyone to bed; and the villager panel and Jobs panel say what's going on.
## Run: godot --headless --path . -s tests/test_m25.gd

const SETTINGS_PATH := "user://settings_test_m25.cfg"

var _failures: Array[String] = []


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame
	_test_pitch_in()
	_test_back_to_work()
	_test_busy_stays()
	_test_switch_off()
	_test_night()
	await _test_ui()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SETTINGS_PATH))
	for f in _failures:
		printerr("FAIL: " + f)
	print("M25 tests: %s" % ("PASS" if _failures.is_empty() else "%d failed" % _failures.size()))
	quit(0 if _failures.is_empty() else 1)


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures.append(what)


func _cmd(host: LocalHost, cmd: Dictionary) -> int:
	var id := host.world.peek_id()
	host.submit(cmd)
	host.advance_ticks(0)
	return id


## A new game at mid-morning with a farmhouse (no fields, so its farmer has nothing to do), a
## staffed one, and a big blueprint whose materials are in the yard.
func _fixture(map_seed: int) -> Dictionary:
	var host := LocalHost.new()
	host.new_game(map_seed)
	var w := host.world
	host.advance_ticks(40)
	_cmd(host, {type = &"DebugGrant", items = {&"wood": 80, &"stone": 40}})
	var farm_id := _cmd(host, {type = &"DebugPlaceBuilding", def_id = &"farmhouse", cell = SitePicker.best_spot(w, &"farmhouse", {})})
	host.advance_ticks(2)  # AutoFill staffs it
	var farm: Building = w.buildings[farm_id]
	var reserved := {}
	var site_id := -1
	for i in 3:  # more work than the unassigned villagers finish in a morning
		var spot: Variant = SitePicker.best_spot(w, &"storehouse", reserved)
		site_id = _cmd(host, {type = &"PlaceBuilding", def_id = &"storehouse", cell = spot})
	return {host = host, farm = farm, site = w.buildings.get(site_id)}


func _test_pitch_in() -> void:
	var f := _fixture(3)
	var host: LocalHost = f.host
	var farm: Building = f.farm
	var w := host.world
	_check(f.site != null and not farm.workers.is_empty(), "fixture: a staffed farmhouse and a storehouse blueprint")
	if farm.workers.is_empty():
		host.free()
		return
	var farmer: Worker = w.workers[farm.workers[0]]
	_check(not JobSystem.has_work(w, farm), "fixture: the farm has no fields, so nothing to do")
	var kinds := {}
	var helped := false
	for i in 300:
		host.advance_ticks(1)
		if farmer.job != null:
			kinds[farmer.job.kind] = true
		if JobSystem.is_helping(farmer):
			helped = true
	_check(helped, "the farmer with nothing to do pitches in (jobs seen: %s)" % [kinds.keys().map(func(k: int) -> String: return Job.Kind.keys()[k])])
	_check(kinds.has(Job.Kind.SUPPLY) or kinds.has(Job.Kind.BUILD) or kinds.has(Job.Kind.CLEAR), "with the storehouse: supplying, building or clearing")
	_check(farmer.assignment == farm.id and farm.workers.has(farmer.id), "and keeps their slot")
	_check(not kinds.has(Job.Kind.WANDER) or kinds.size() > 1, "not just wandering")
	host.free()


func _test_back_to_work() -> void:
	var f := _fixture(3)
	var host: LocalHost = f.host
	var farm: Building = f.farm
	var w := host.world
	if farm.workers.is_empty():
		_check(false, "fixture: staffed farm (back to work)")
		host.free()
		return
	var farmer: Worker = w.workers[farm.workers[0]]
	for i in 300:
		host.advance_ticks(1)
		if JobSystem.is_helping(farmer):
			break
	_check(JobSystem.is_helping(farmer), "fixture: the farmer is helping")
	# Fields appear: the farm has work again.
	var cells: Array[Vector2i] = []
	for dy in range(-4, 5):
		for dx in range(-4, 5):
			var c := farm.door_front() + Vector2i(dx, dy + 2)
			if cells.size() < 4 and FieldCommands.can_paint(w, c) and farm.center().distance_to(c) <= 5.5 and c != farm.door_front():
				cells.append(c)
	_cmd(host, {type = &"PaintField", cells = cells})
	_check(JobSystem.has_work(w, farm), "fixture: fields to till")
	var taken: Array[int] = []
	host.event_emitted.connect(func(ev: Dictionary) -> void:
		if ev.type == &"JobTaken" and ev.worker_id == farmer.id:
			taken.append(ev.kind))
	var ticks := 0
	while ticks < 300 and not taken.has(Job.Kind.FARM):
		host.advance_ticks(1)
		ticks += 1
	_check(not taken.is_empty() and taken[0] == Job.Kind.FARM, "the next job the farmer takes is on the farm (%s)" % [taken.map(func(k: int) -> String: return Job.Kind.keys()[k])])
	_check(ticks < 120, "back within a short job (%d ticks)" % ticks)
	host.free()


## A woodcutter with trees in reach never leaves them for the storehouse.
func _test_busy_stays() -> void:
	var host := LocalHost.new()
	host.new_game(3)
	var w := host.world
	host.advance_ticks(40)
	_cmd(host, {type = &"DebugGrant", items = {&"wood": 40, &"stone": 20}})
	var hut_id := _cmd(host, {type = &"DebugPlaceBuilding", def_id = &"woodcutter", cell = SitePicker.best_spot(w, &"woodcutter", {}), closed = true})
	var hut: Building = w.buildings[hut_id]
	# One slot open: one woodcutter, plenty of trees.
	_cmd(host, {type = &"SetSlotOpen", building_id = hut_id, slot = 0, open = true})
	host.advance_ticks(2)
	_cmd(host, {type = &"PlaceBuilding", def_id = &"storehouse", cell = SitePicker.best_spot(w, &"storehouse", {})})
	_check(hut.workers.size() == 1 and JobSystem.has_work(w, hut), "fixture: a woodcutter with trees (%d workers)" % hut.workers.size())
	if hut.workers.is_empty():
		host.free()
		return
	var cutter: Worker = w.workers[hut.workers[0]]
	var helped := 0
	var gathered := 0
	for i in 200:
		host.advance_ticks(1)
		if JobSystem.is_helping(cutter):
			helped += 1
		if cutter.job != null and cutter.job.kind == Job.Kind.GATHER:
			gathered += 1
	_check(helped == 0 and gathered > 0, "a busy workplace keeps its worker (helped %d ticks, gathered %d)" % [helped, gathered])
	host.free()


func _test_switch_off() -> void:
	JobSystem.pitch_in = false
	var f := _fixture(3)
	var host: LocalHost = f.host
	var farm: Building = f.farm
	var helped := false
	var wandered := false
	if not farm.workers.is_empty():
		var farmer: Worker = host.world.workers[farm.workers[0]]
		for i in 200:
			host.advance_ticks(1)
			helped = helped or JobSystem.is_helping(farmer)
			wandered = wandered or (farmer.job != null and farmer.job.kind == Job.Kind.WANDER)
	JobSystem.pitch_in = true
	_check(not helped and wandered, "switch off: the farmer wanders as before")
	host.free()


func _test_night() -> void:
	var f := _fixture(3)
	var host: LocalHost = f.host
	var w := host.world
	host.advance_ticks(w.night_start() - w.time_of_day() + 5)
	var farm: Building = f.farm
	if farm.workers.is_empty():
		host.free()
		return
	var farmer: Worker = w.workers[farm.workers[0]]
	var started: Array[int] = []
	host.event_emitted.connect(func(ev: Dictionary) -> void:
		if ev.type == &"JobTaken" and ev.worker_id == farmer.id and JobSystem.TOWN_JOBS.has(ev.kind):
			started.append(ev.kind))
	for i in 20:
		host.advance_ticks(1)
	_check(w.is_night() and started.is_empty(), "at night nobody starts a town job (%s)" % [started])
	host.free()


func _test_ui() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	(main.get_node("Settings") as GameSettings).path = SETTINGS_PATH
	root.add_child(main)
	await process_frame
	await process_frame
	var host: LocalHost = main.get_node("LocalHost")
	var w := host.world
	w.speed = 0
	host.advance_ticks(40)
	_cmd(host, {type = &"DebugGrant", items = {&"wood": 40, &"stone": 20}})
	var farm_id := _cmd(host, {type = &"DebugPlaceBuilding", def_id = &"farmhouse", cell = SitePicker.best_spot(w, &"farmhouse", {})})
	host.advance_ticks(2)
	_cmd(host, {type = &"PlaceBuilding", def_id = &"storehouse", cell = SitePicker.best_spot(w, &"storehouse", {})})
	var farm: Building = w.buildings[farm_id]
	if farm.workers.is_empty():
		_check(false, "fixture: ui farm staffed")
	else:
		var farmer: Worker = w.workers[farm.workers[0]]
		for i in 300:
			host.advance_ticks(1)
			if JobSystem.is_helping(farmer):
				break
		_check(WorkerPanel.work_text(w, farmer) == "Works at Farmhouse: helping out, nothing to do there", "villager panel: %s" % WorkerPanel.work_text(w, farmer))
		var jobs: JobsPanel = main.get_node("UI/JobsPanel")
		jobs.visible = true
		await process_frame
		await process_frame
		var found := false
		for row: Dictionary in jobs._rows.values():
			var label: Label = row.name
			if label.text == "Farmhouse (!)":
				found = label.tooltip_text == JobsPanel.NOTHING_TO_DO and label.mouse_filter != Control.MOUSE_FILTER_IGNORE
		_check(found, "Jobs panel: the idle farm's (!) explains its workers help out")
	for path in ["res://ui/worker_panel.gd", "res://ui/jobs_panel.gd"]:
		_check(not FileAccess.get_file_as_string(path).contains("world.rng."), "%s is read-only" % path.get_file())
	main.queue_free()
	await process_frame
