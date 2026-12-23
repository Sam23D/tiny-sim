extends SceneTree
## M4 checks: save/load round trip through JSON, play continues after loading, version guard,
## debug commands, command validation, settings persistence, sound cues, worker panel text and
## paced departures. Run: godot --headless --path . -s tests/test_m4.gd

const DAY := 360

var _failures: Array[String] = []


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame  # nodes added from here on get _ready() right away
	_test_round_trip()
	_test_continue_after_load()
	_test_version_guard()
	_test_file_slots()
	_test_debug_commands()
	_test_command_validation()
	_test_settings()
	_test_sfx_cues()
	_test_job_text()
	_test_paced_departures()
	for f in _failures:
		printerr("FAIL: " + f)
	print("M4 tests: %s" % ("PASS" if _failures.is_empty() else "%d failed" % _failures.size()))
	quit(0 if _failures.is_empty() else 1)


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures.append(what)


## A town mid-game: workplaces, a blueprint with materials on site, fields, a pile, auto-fill.
func _busy_host(map_seed: int) -> LocalHost:
	var host := LocalHost.new()
	host.new_game(map_seed)
	var w := host.world
	var reserved := {}
	host.submit({type = &"DebugGrant", items = {&"wood": 60, &"stone": 10}})
	host.advance_ticks(0)
	for def_id: StringName in [&"woodcutter", &"forager", &"farmhouse", &"house"]:
		host.submit({type = &"DebugPlaceBuilding", def_id = def_id, cell = DevSpawner.best_spot(w, def_id, reserved)})
		host.advance_ticks(0)
	for b: Building in w.buildings.values():
		if b.def_id == &"farmhouse":
			var cells: Array[Vector2i] = []
			for dx in range(-3, 4):
				cells.append(b.door_front() + Vector2i(dx, 2))
			host.submit({type = &"PaintField", cells = cells})
	host.submit({type = &"SetAutoFill", on = true})
	host.submit({type = &"PlaceBuilding", def_id = &"house", cell = DevSpawner.best_spot(w, &"house", reserved)})
	host.advance_ticks(DAY + 150)
	var camp: Building = w.buildings[w.first_town().hub_id]
	host.world.piles[camp.door_front() + Vector2i(3, 1)] = Pile.new(camp.door_front() + Vector2i(3, 1))  # fixture
	host.world.piles[camp.door_front() + Vector2i(3, 1)].items = {&"stone": 4}
	return host


func _snapshot_json(host: LocalHost) -> String:
	var data := host.save_state()
	data.erase("last_event_id")  # loading emits WorldLoaded
	return JSON.stringify(data)


func _test_round_trip() -> void:
	var a := _busy_host(1)
	var parsed: Variant = JSON.parse_string(JSON.stringify(a.save_state()))
	var b := LocalHost.new()
	_check(b.load_state(parsed), "snapshot parsed from JSON loads")
	_check(_snapshot_json(a) == _snapshot_json(b), "save -> JSON -> load -> save is identical")
	var wa := a.world
	var wb := b.world
	_check(wb.tick == wa.tick and wb.day == wa.day and wb.rng.get_state() == wa.rng.get_state(), "clock and rng restored")
	_check(wb.fields.size() == wa.fields.size() and wb.piles.size() == wa.piles.size(), "fields and piles restored")
	var blocked_a := 0
	var blocked_b := 0
	for y in wa.map.height:
		for x in wa.map.width:
			blocked_a += 0 if wa.is_walkable(Vector2i(x, y)) else 1
			blocked_b += 0 if wb.is_walkable(Vector2i(x, y)) else 1
	_check(blocked_a == blocked_b, "nav rebuilt the same (%d vs %d blocked)" % [blocked_a, blocked_b])
	var town := wb.first_town()
	_check(town.stock == wa.first_town().stock and town.capacity == wa.first_town().capacity, "town ledger recomputed")
	var jobs := wb.workers.values().filter(func(x: Worker) -> bool: return x.job != null).size()
	var reserved := wb.nodes.values().filter(func(n: ResourceNode) -> bool: return n.reserved_by >= 0).size()
	_check(jobs == 0 and reserved == 0, "jobs and reservations are not saved")
	var site: Building = wb.buildings.values().filter(func(x: Building) -> bool: return not x.is_complete())[0] \
		if wb.buildings.values().any(func(x: Building) -> bool: return not x.is_complete()) else null
	if site != null:
		_check(site.incoming.is_empty() and site.labor_reserved == 0, "blueprint pledges reset on load")
	a.free()
	b.free()


func _test_continue_after_load() -> void:
	var a := _busy_host(2)
	var data := a.save_state()
	var logs: Array[String] = []
	for i in 2:
		var host := LocalHost.new()
		host.load_state(JSON.parse_string(JSON.stringify(data)))
		host.bus.record = true
		var w := host.world
		var before := w.first_town().stock.duplicate()
		var wood_before: int = before.get(&"wood", 0)
		host.advance_ticks(DAY)
		_check(w.first_town().amount(&"wood") != wood_before or w.first_town().stock != before, "stock moves after loading")
		var working := w.workers.values().filter(func(x: Worker) -> bool: return x.job != null).size()
		_check(working > 0, "workers pick up jobs after loading")
		logs.append(var_to_str(host.bus.history))
		host.free()
	_check(logs[0] == logs[1], "two loads of one save play out identically")
	a.free()


func _test_version_guard() -> void:
	var host := _busy_host(3)
	var data := host.save_state()
	var day := host.world.day
	data.version = 999
	_check(not host.load_state(data), "a save from another version is refused")
	_check(host.world.day == day and host.world.workers.size() > 0, "refused load leaves the world untouched")
	host.free()


func _test_file_slots() -> void:
	var host := _busy_host(4)
	var slot := "test_m4"
	_check(SaveGame.write(slot, host.save_state()) == OK, "slot written")
	var back := SaveGame.read(slot)
	_check(not back.is_empty() and int(back.day) == host.world.day, "slot read back")
	_check(SaveService.describe(slot).begins_with("day %d" % host.world.day), "slot description: %s" % SaveService.describe(slot))
	_check(SaveGame.read("missing_slot").is_empty() and SaveService.describe("missing_slot") == "empty", "missing slot is empty")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SaveGame.path_for(slot)))
	host.free()


func _test_debug_commands() -> void:
	var host := LocalHost.new()
	host.new_game(5)
	var reasons: Array[StringName] = []
	host.command_rejected.connect(func(_a: int, _c: Dictionary, r: StringName) -> void: reasons.append(r))
	var town := host.world.first_town()
	host.submit({type = &"DebugGrant", items = {&"stone": 500}})
	host.submit({type = &"DebugGrant", items = {&"gold": 5}})
	host.submit({type = &"DebugSpawnWorkers", count = 3})
	host.advance_ticks(0)
	_check(town.empty_squares == 0 and town.amount(&"stone") == 80, "grant fills every empty square, 10 a square (%d stone, %d empty)" % [town.amount(&"stone"), town.empty_squares])
	_check(reasons == [&"unknown_item"], "unknown item rejected: %s" % [reasons])
	var ids := {}
	for wid in town.worker_ids:
		ids[wid] = true
	_check(town.worker_ids.size() == 8 and ids.size() == 8, "3 extra workers with distinct ids")
	host.free()


func _test_command_validation() -> void:
	var host := LocalHost.new()
	host.new_game(6)
	var reasons: Array[StringName] = []
	host.command_rejected.connect(func(_a: int, _c: Dictionary, r: StringName) -> void: reasons.append(r))
	host.submit({type = &"PlaceBuilding", def_id = &"house"})
	host.submit({type = &"DebugPlaceBuilding", def_id = &"house", cell = "3,4"})
	host.advance_ticks(0)
	_check(reasons == [&"bad_cell", &"bad_cell"], "missing or malformed cell is rejected, not a crash: %s" % [reasons])
	host.free()


func _test_settings() -> void:
	var path := "user://test_settings.cfg"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var s := GameSettings.new()
	s.path = path
	root.add_child(s)
	var default_label := s.key_label(&"tool_field")
	s.rebind(&"tool_field", KEY_K)
	s.set_volume(0.4)
	s.set_window_scale(3)
	_check(s.key_label(&"tool_field") == "K", "rebind applies to InputMap (%s)" % s.key_label(&"tool_field"))
	var k := InputEventKey.new()
	k.physical_keycode = KEY_K
	k.pressed = true
	_check(InputMap.event_is_action(k, &"tool_field"), "the new key triggers the action")
	var cam_before := s.key_label(&"cam_left")
	var cam_events := InputMap.action_get_events(&"cam_left").size()
	s.rebind(&"cam_left", KEY_J)
	_check(InputMap.action_get_events(&"cam_left").size() == cam_events, "rebinding keeps the other keys of an action")
	_check(s.key_label(&"cam_left") == "J", "rebound pan key is the first key")
	var again := GameSettings.new()
	again.path = path
	again.load_file()
	_check(again.keys.get(&"tool_field") == KEY_K and is_equal_approx(again.volume, 0.4) and again.window_scale == 3,
		"settings persist to %s" % path)
	again.free()
	s.reset_keys()
	_check(s.key_label(&"tool_field") == default_label, "reset restores %s (%s)" % [default_label, s.key_label(&"tool_field")])
	_check(s.key_label(&"cam_left") == cam_before, "reset restores the pan key in place (%s)" % s.key_label(&"cam_left"))
	s.queue_free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func _test_sfx_cues() -> void:
	var host := LocalHost.new()
	root.add_child(host)
	var sfx := Sfx.new()
	sfx.host = host
	root.add_child(sfx)
	host.new_game(7)
	_check(sfx.recent.is_empty(), "no cue for the starting villagers")
	host.submit({type = &"DebugPlaceBuilding", def_id = &"house", cell = DevSpawner.best_spot(host.world, &"house", {})})
	host.advance_ticks(DAY)
	_check(sfx.recent.has(&"dawn"), "dawn cue at the rollover: %s" % [sfx.recent])
	sfx.queue_free()
	host.queue_free()


func _test_job_text() -> void:
	var host := _busy_host(8)
	var w := host.world
	var texts := {}
	for worker: Worker in w.workers.values():
		texts[WorkerPanel.job_text(w, worker)] = true
	_check(not texts.is_empty() and not texts.has(""), "every worker has a job description: %s" % [texts.keys()])
	host.free()


func _test_paced_departures() -> void:
	var host := LocalHost.new()
	host.new_game(9)
	host.submit({type = &"DebugSpawnWorkers", count = 7})
	host.advance_ticks(0)
	for item: StringName in [&"berries", &"water", &"wood"]:
		host.world.fixture_set_stock(item, 0)  # fixture: no food at all
	var per_tick := {}
	host.event_emitted.connect(func(ev: Dictionary) -> void:
		if ev.type == &"JobTaken" and ev.kind == Job.Kind.LEAVE:
			per_tick[ev.tick] = per_tick.get(ev.tick, 0) + 1)
	host.advance_ticks(DAY * 3 + 20)  # M18: unhappy (hungry, thirsty, homeless) for 3 dawns
	var total := 0
	var peak := 0
	for n: int in per_tick.values():
		total += n
		peak = maxi(peak, n)
	_check(total == 12 and peak <= DaySystem.DEPARTURES_PER_TICK, "12 leavers paced %d per tick at most (got %d, peak %d)" % [
		DaySystem.DEPARTURES_PER_TICK, total, peak])
	host.free()
