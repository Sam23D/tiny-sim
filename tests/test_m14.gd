extends SceneTree
## M14 checks: rule tips. Sim reports (ArrivalSkipped with the reason, NightFell, WorkplaceIdle
## and WorkplaceBusy, saves v5), and RuleTips through main.tscn: every message comes after its
## event (none before), one line per rule per dawn, a first-time tip per player, "nobody moved in"
## repeats only when the reason changes or every 2nd dawn, tips off, show tips again, at most 2
## tips at once, hover pauses, a click dismisses, the Pop tooltip's arrival checklist, the
## settings buttons, and a quiet idle game.
## Run: godot --headless --path . -s tests/test_m14.gd

const CFG := "user://test_m14_settings.cfg"

var _failures: Array[String] = []


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame
	_test_arrival_reports()
	_test_night_and_idle_reports()
	await _test_tips()
	await _test_toast_card()
	await _test_quiet_game()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(CFG))
	for f in _failures:
		printerr("FAIL: " + f)
	print("M14 tests: %s" % ("PASS" if _failures.is_empty() else "%d failed" % _failures.size()))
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


func _count(host: LocalHost, type: StringName) -> Array:
	var seen := []
	host.event_emitted.connect(func(ev: Dictionary) -> void:
		if ev.type == type: seen.append(ev))
	return seen


func _set_stock(host: LocalHost, item: StringName, qty: int) -> void:
	host.world.fixture_set_stock(item, qty)  # fixture: storage squares (M16)


## Advances to just after the next dawn rollover.
func _to_dawn(host: LocalHost) -> void:
	host.advance_ticks(host.world.ticks_per_day - host.world.time_of_day())


func _place(host: LocalHost, def_id: StringName) -> Building:
	var spot: Variant = DevSpawner.best_spot(host.world, def_id, {})
	return host.world.buildings.get(_cmd(host, {type = &"DebugPlaceBuilding", def_id = def_id, cell = spot, closed = true}))


## A real blueprint built by idle villagers (BuildingCompleted). With `toasts`, the toasts are
## cleared just before it completes, so only its own line remains.
## Open workplaces (wells) until every idle villager has a slot, then one tick to fill them.
func _occupy_everyone(host: LocalHost) -> void:
	var w := host.world
	var town := w.first_town()
	for i in 20:
		var free := 0
		for bid in town.job_order:
			var b: Building = w.buildings[bid]
			free += b.open_slots() - b.workers.size()
		if free >= town.idle_count(w):
			break
		_cmd(host, {type = &"DebugPlaceBuilding", def_id = &"woodcutter", cell = DevSpawner.best_spot(w, &"woodcutter", {})})
	host.advance_ticks(1)
	_check(town.idle_count(w) == 0, "fixture: everyone has a slot (%d idle)" % town.idle_count(w))


func _build(host: LocalHost, def_id: StringName, toasts: Toasts = null) -> void:
	var w := host.world
	var town := w.first_town()
	for ring in range(1, 4):  # room for the grant even when the fixtures filled the yard
		if Storage.room_for(w, town.id, &"wood") >= 40 and Storage.room_for(w, town.id, &"stone") >= 20:
			break
		_cmd(host, {type = &"PaintStorage", cells = SaveGame._ring_around_yard(w, town.id, ring)})
	host.submit({type = &"DebugGrant", items = {&"wood": 40, &"stone": 20}})
	var spot: Variant = DevSpawner.best_spot(w, def_id, {})
	var id := _cmd(host, {type = &"PlaceBuilding", def_id = def_id, cell = spot})
	if not w.buildings.has(id):
		_check(false, "%s blueprint placed at %s" % [def_id, spot])
		return
	var b: Building = w.buildings[id]
	for i in 2000:
		if b.is_complete():
			break
		if toasts != null:
			toasts.clear()
		host.advance_ticks(1)
	await _frames(2)
	_check(b.is_complete(), "%s got built" % def_id)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


# --- sim ---

func _test_arrival_reports() -> void:
	var host := _host(1)
	var w := host.world
	var town := w.first_town()
	var skipped := _count(host, &"ArrivalSkipped")
	var arrived := _count(host, &"WorkerArrived")
	_to_dawn(host)
	_check(arrived.is_empty() and skipped.size() == 1 and skipped[0].reason == &"no_bed", "no house: ArrivalSkipped no_bed (%s)" % [skipped])
	_place(host, &"house")
	_place(host, &"house")
	_place(host, &"house")
	var pop := town.worker_ids.size()
	_set_stock(host, &"berries", 3)
	_to_dawn(host)  # everyone eats 1 first, then the check
	_check(skipped.size() == 2 and skipped[1].reason == &"food" and skipped[1].need == 2 * pop, "short food: reason food, need 2 per head (%s)" % [skipped[1] if skipped.size() > 1 else null])
	_set_stock(host, &"berries", 100)
	_set_stock(host, &"water", 0)
	_to_dawn(host)
	_check(skipped.size() == 3 and skipped[2].reason == &"water" and skipped[2].have == 0, "no water: reason water (%s)" % [skipped[2] if skipped.size() > 2 else null])
	_set_stock(host, &"water", 100)
	_to_dawn(host)
	_check(arrived.size() >= 1 and skipped.size() == 3, "all met: newcomers (1-3 by mood, M18), no report")
	_check(DaySystem.arrival_block(w, town).is_empty() or DaySystem.arrival_block(w, town).reason == &"no_bed", "arrival_block matches the dawn check")
	host.free()


func _test_night_and_idle_reports() -> void:
	var host := _host(2)
	var w := host.world
	var nights := _count(host, &"NightFell")
	host.advance_ticks(w.ticks_per_day * 2)
	_check(nights.size() == 2, "NightFell once a day (%d)" % nights.size())
	_check(nights.is_empty() or nights[0].tick % w.ticks_per_day == w.night_start(), "NightFell at night_start")
	# A staffed quarry whose rocks are gone reports once.
	var idle := _count(host, &"WorkplaceIdle")
	var busy := _count(host, &"WorkplaceBusy")
	var quarry := _place(host, &"quarry")
	_cmd(host, {type = &"AssignWorker", building_id = quarry.id})
	host.advance_ticks(GatherSystem.WATCH_EVERY)
	_check(idle.is_empty(), "rocks in reach: no report")
	for n: ResourceNode in w.nodes.values().duplicate():
		if n.def().tag == &"rock":
			w.nodes.erase(n.id)  # fixture: the rocks in reach are gone
			w.node_at.erase(n.cell)
	host.advance_ticks(GatherSystem.WATCH_EVERY * 3)
	_check(idle.size() == 1 and idle[0].building_id == quarry.id and quarry.idle_reported, "no rocks: WorkplaceIdle once (%d)" % idle.size())
	var data := host.save_state()
	_check(int(data.version) >= 5, "saves are version 5+")
	var back := LocalHost.new()
	back.load_state(JSON.parse_string(JSON.stringify(data)))
	_check((back.world.buildings[quarry.id] as Building).idle_reported, "idle_reported survives a save")
	# Targets back -> WorkplaceBusy (fixture: a woodcutter flagged idle while trees stand).
	var wood := _place(host, &"woodcutter")
	wood.idle_reported = true  # fixture
	host.advance_ticks(GatherSystem.WATCH_EVERY)
	_check(busy.size() == 1 and not wood.idle_reported, "targets in reach again: WorkplaceBusy (%d)" % busy.size())
	# An unstaffed gatherer with nothing in reach stays quiet.
	_cmd(host, {type = &"UnassignWorker", building_id = quarry.id})
	quarry.idle_reported = false  # fixture
	host.advance_ticks(GatherSystem.WATCH_EVERY * 2)
	_check(idle.size() == 1, "no workers: no report")
	host.free()
	back.free()


# --- UI ---

func _main() -> Node:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	var settings: GameSettings = main.get_node("Settings")
	settings.path = CFG
	settings.tips_on = true
	settings.seen_tips.clear()
	return main


func _test_tips() -> void:
	var main := _main()
	await _frames(3)
	var host: LocalHost = main.get_node("LocalHost")
	var w := host.world
	w.speed = 0
	var town := w.first_town()
	var toasts: Toasts = main.get_node("UI/Toasts")
	var settings: GameSettings = main.get_node("Settings")
	var shown := []
	toasts.child_entered_tree.connect(func(_n: Node) -> void: shown.append(toasts.texts().back() if not toasts.texts().is_empty() else ""))
	var pop := town.worker_ids.size()

	# Night: a first-time tip, and only that.
	host.advance_ticks(w.night_start() - w.time_of_day())
	await _frames(2)
	_check(toasts.texts().has("Night: everyone went home"), "first night: the night tip (%s)" % [toasts.texts()])
	_check(toasts.tip_of("Night: everyone went home") == RuleTips.TIPS[&"night"], "with its tip")
	_check(settings.tip_seen(&"night"), "night tip marked seen")
	_check(FileAccess.file_exists(CFG), "seen tips saved to the player's settings")

	# Dawn 1: nobody arrives (no bed); everyone slept in the camp. One line each, with tips.
	_to_dawn(host)
	await _frames(2)
	_check(toasts.texts().has("Nobody moved in: no free bed"), "dawn: nobody moved in (%s)" % [toasts.texts()])
	var camp_line := "%d slept in the cold camp: no bed" % pop
	_check(toasts.texts().has(camp_line), "dawn: %s (%s)" % [camp_line, toasts.texts()])
	var tips := toasts.texts().filter(func(t: String) -> bool: return toasts.tip_of(t) != "")
	_check(tips.size() <= Toasts.MAX_TIPS, "at most %d tips at once (%s)" % [Toasts.MAX_TIPS, tips])
	_check(toasts.tip_of(camp_line) == RuleTips.TIPS[&"beds"], "the camp line explains beds")

	# Dawn 2: same reason the next day stays quiet; dawn 3 repeats, short (seen).
	toasts.clear()
	_to_dawn(host)
	await _frames(2)
	_check(not toasts.texts().has("Nobody moved in: no free bed"), "same reason next dawn: quiet (%s)" % [toasts.texts()])
	toasts.clear()
	# (Night 3 sends the homeless away; give them beds now so dawn 3 is only about arrivals.)
	_place(host, &"house")
	_place(host, &"house")
	_place(host, &"house")
	host.advance_ticks(1)
	for wid in town.worker_ids:
		(w.workers[wid] as Worker).low_mood_days = 0  # fixture: the camp nights are behind them (M18)
	_set_stock(host, &"water", 0)
	toasts.clear()
	_to_dawn(host)
	await _frames(2)
	_check(toasts.texts().has("%d went thirsty: no water left" % town.worker_ids.size()), "thirsty at dawn, after it happened (%s)" % [toasts.texts()])
	var water_line := RuleTips.text_of(&"arrival_water", {have = 0, need = 2 * town.worker_ids.size()})
	_check(toasts.texts().has(water_line), "reason changed: %s (%s)" % [water_line, toasts.texts()])
	_check(toasts.tip_of(water_line) == RuleTips.TIPS[&"arrival_water"], "water reason tip the first time")

	# No message before the event: no food all day, nothing until dawn.
	_set_stock(host, &"water", 200)
	_set_stock(host, &"berries", 0)
	for b: Building in w.buildings.values():
		b.pantry.clear()  # fixture: no food at home either (M18)
	toasts.clear()
	host.advance_ticks(w.ticks_per_day - w.time_of_day() - 1)
	await _frames(2)
	_check(not toasts.texts().any(func(t: String) -> bool: return t.contains("hungry")), "no food all day: nothing said before dawn (%s)" % [toasts.texts()])
	host.advance_ticks(1)
	await _frames(2)
	var hungry := "%d went hungry: no food left" % town.worker_ids.size()
	_check(toasts.texts().has(hungry) and toasts.tip_of(hungry) == RuleTips.TIPS[&"food"], "dawn: %s with the food tip (%s)" % [hungry, toasts.texts()])
	# Next dawn: the third unhappy one (thirsty, hungry, hungry): they leave; the food tip was seen, so short.
	toasts.clear()
	_to_dawn(host)
	await _frames(2)
	var left := toasts.texts().filter(func(t: String) -> bool: return t.ends_with("left: unhappy, hungry"))
	_check(left.size() == 1 and toasts.tip_of(left[0]) == "", "third unhappy dawn: they leave hungry, short line (%s)" % [toasts.texts()])

	# Buildings: a workplace that nobody idle can staff says so (M20: everyone already has a slot).
	_set_stock(host, &"berries", 200)
	_occupy_everyone(host)
	settings.reset_tips()  # newcomers meanwhile may have shown the jobs tip
	settings.mark_tip_seen(&"arrivals")
	settings.mark_tip_seen(&"night")
	await _build(host, &"forager", toasts)
	var forager_line := "%s built: no idle villager for it" % Defs.building(&"forager").display_name
	_check(toasts.texts().has(forager_line) and toasts.tip_of(forager_line) == RuleTips.TIPS[&"jobs"], "workplace built: needs a worker (%s)" % [toasts.texts()])
	toasts.clear()
	await _build(host, &"house", toasts)
	_check(toasts.texts().has("House built"), "a house: just built (%s)" % [toasts.texts()])

	# Tips off: short only; reset brings tips back.
	settings.set_tips(false)
	settings.reset_tips()
	toasts.clear()
	await _build(host, &"woodcutter", toasts)
	var wood_line := "%s built: no idle villager for it" % Defs.building(&"woodcutter").display_name
	_check(toasts.texts().has(wood_line) and toasts.tip_of(wood_line) == "", "tips off: short line only (%s)" % [toasts.texts()])
	_check(not settings.tip_seen(&"jobs"), "tips off: nothing marked seen")
	settings.set_tips(true)
	toasts.clear()
	host.advance_ticks(w.night_start() - w.time_of_day() if not w.is_night() else w.ticks_per_day - w.time_of_day() + w.night_start())
	await _frames(2)
	_check(toasts.texts().has("Night: everyone went home"), "show tips again: the night tip returns (%s)" % [toasts.texts()])

	# Pop tooltip: the arrival checklist.
	var stock: Label = main.get_node("UI/TopBar").get_node("%Stock")
	_cmd(host, {type = &"DebugGrant", items = {&"wood": 1}})
	await _frames(2)
	_check(stock.tooltip_text.contains("Newcomer at dawn needs: free bed"), "Pop tooltip lists the arrival needs")

	# Settings buttons.
	var panel: SettingsPanel = main.get_node("UI/SettingsPanel")
	var on: Button = panel.get_node("%TipsOn")
	var again: Button = panel.get_node("%TipsReset")
	on.pressed.emit()
	await _frames(1)
	_check(not settings.tips_on and on.text == "Rule tips: off", "settings: tips off (%s)" % on.text)
	on.pressed.emit()
	await _frames(1)
	_check(settings.tips_on and on.text == "Rule tips: on" and not again.disabled, "settings: tips on, reset enabled")
	again.pressed.emit()
	await _frames(1)
	_check(settings.seen_tips.is_empty() and again.disabled, "settings: show tips again clears them")
	main.queue_free()
	await _frames(1)


func _test_toast_card() -> void:
	var main := _main()
	await _frames(3)
	var host: LocalHost = main.get_node("LocalHost")
	host.world.speed = 0
	var toasts: Toasts = main.get_node("UI/Toasts")
	toasts.show_toast("Short one")
	toasts.show_toast("First rule", Toasts.Kind.WARN, RuleTips.TIPS[&"storage"])
	await _frames(2)
	var card: Control = toasts.get_child(toasts.get_child_count() - 1)
	_check(card.size.x <= 176.0 and card.size.y >= 40.0, "a tip card wraps inside the column (%s)" % card.size)
	_check(card.get_node("Box/Head/Badge") != null, "tip card has a ? badge")
	# Hover pauses the fade.
	var centre := card.get_global_rect().get_center()
	var motion := InputEventMouseMotion.new()
	motion.position = centre
	motion.global_position = centre
	root.push_input(motion)
	await create_timer(Toasts.TIP_LIFETIME + 0.5).timeout
	_check(toasts.texts().has("First rule") and not toasts.texts().has("Short one"), "hovered tip stays; the short one faded (%s)" % [toasts.texts()])
	# Click dismisses.
	for pressed in [true, false]:
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = pressed
		click.position = centre
		click.global_position = centre
		root.push_input(click)
	await _frames(2)
	_check(not toasts.texts().has("First rule"), "a click dismisses the tip (%s)" % [toasts.texts()])
	# Three tips: the oldest drops back to its short line.
	for i in 3:
		toasts.show_toast("Rule %d" % i, Toasts.Kind.INFO, RuleTips.TIPS[&"jobs"])
	await _frames(2)
	_check(toasts.tip_of("Rule 0") == "" and toasts.tip_of("Rule 2") != "", "third tip: the oldest is shortened")
	var bottom := 0.0
	for c: Control in toasts.get_children():
		bottom = maxf(bottom, c.get_global_rect().end.y)
	_check(bottom <= 220.0, "toast stack stays in the upper left (%d)" % bottom)
	main.queue_free()
	await _frames(1)


## An idle game for 8 days stays readable: few lines a dawn, and nothing at midday.
func _test_quiet_game() -> void:
	var main := _main()
	await _frames(3)
	var host: LocalHost = main.get_node("LocalHost")
	host.world.speed = 0
	var toasts: Toasts = main.get_node("UI/Toasts")
	var per_day := {}
	toasts.child_entered_tree.connect(func(_n: Node) -> void:
		var d := host.world.day
		per_day[d] = int(per_day.get(d, 0)) + 1)
	for i in 8:
		host.advance_ticks(host.world.ticks_per_day / 2)
		await _frames(2)
		host.advance_ticks(host.world.ticks_per_day / 2)
		await _frames(2)
	var worst := 0
	for d in per_day:
		worst = maxi(worst, per_day[d])
	_check(worst <= 5, "at most 5 lines a day in an idle game (%s)" % [per_day])
	main.queue_free()
	await _frames(1)
