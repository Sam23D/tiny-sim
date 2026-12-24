extends SceneTree
## M27 checks: the goals rework. 16 steps (food kinds, stash, survive added); food kinds count the
## best house; the stash step and the Pop tooltip share
## HouseNeeds.winter_needs; the survive step is judged only at a spring dawn it was current before,
## founds the hamlet with 15+ villagers and otherwise waits a year (with a toast); save v11 keeps the
## step by id and old saves map their index; the panel, banner and toast texts.
## Run: godot --headless --path . -s tests/test_m27.gd

const SETTINGS_PATH := "user://settings_test_m27.cfg"

var _failures: Array[String] = []


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame
	_test_steps()
	_test_food_kinds()
	_test_stash()
	_test_survive()
	_test_survive_late_and_short()
	_test_calendar_off()
	_test_saves()
	await _test_ui()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SETTINGS_PATH))
	for f in _failures:
		printerr("FAIL: " + f)
	print("M27 tests: %s" % ("PASS" if _failures.is_empty() else "%d failed" % _failures.size()))
	quit(0 if _failures.is_empty() else 1)


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures.append(what)


func _cmd(host: LocalHost, cmd: Dictionary) -> int:
	var id := host.world.peek_id()
	host.submit(cmd)
	host.advance_ticks(0)
	return id


func _host(map_seed := 3) -> LocalHost:
	var host := LocalHost.new()
	host.new_game(map_seed)
	return host


func _at(town: Town, step_id: StringName, since := 1) -> void:
	town.goal_step = GoalSystem.index_of(step_id)
	town.goal_since = since


func _step_id(town: Town) -> StringName:
	return GoalSystem.current(town).get("id", &"")


## Moves the clock to late at night on `day`, then plays through the next dawn. Villagers here
## sleep at the camp (homeless, cold): their low-mood count is reset so jumping days doesn't make
## them leave (only the founding rule is under test).
func _dawn_after(host: LocalHost, day: int) -> void:
	var w := host.world
	for wk: Worker in w.workers.values():
		wk.low_mood_days = 0
	w.day = day
	w.tick = day * w.ticks_per_day - 10
	host.advance_ticks(11)


func _count(host: LocalHost, type: StringName) -> Array:
	var out := []
	host.event_emitted.connect(func(ev: Dictionary) -> void:
		if ev.type == type:
			out.append(ev))
	return out


func _place(host: LocalHost, def_id: StringName, complete := true) -> Building:
	var w := host.world
	var spot: Variant = SitePicker.best_spot(w, def_id, {})
	var id: int
	if complete:
		id = _cmd(host, {type = &"DebugPlaceBuilding", def_id = def_id, cell = spot, closed = true})
	else:
		_cmd(host, {type = &"DebugGrant", items = {&"wood": 40, &"stone": 20}})
		id = _cmd(host, {type = &"PlaceBuilding", def_id = def_id, cell = spot})
	return w.buildings[id]


# --- data ---

func _test_steps() -> void:
	var ids: Array = GoalSystem.STEPS.map(func(s: Dictionary) -> StringName: return s.id)
	_check(ids.size() == 16, "16 steps (%d)" % ids.size())
	_check(not ids.has(&"S_path"), "no path step (dropped after playtesting)")
	_check(ids.find(&"S_variety") == ids.find(&"S_coop") + 1, "the food-kinds step follows the Coop")
	_check(ids.slice(-3) == [&"S_pop20", &"S_stash", &"S_winter"], "the last steps: 20 villagers, stash, survive (%s)" % [ids.slice(-3)])
	var survive: Dictionary = GoalSystem.STEPS.back()
	_check(survive.target == 15, "survive with 15")
	_check(GoalSystem.OLD_V10_IDS.size() == 13 and GoalSystem.OLD_V10_IDS.all(func(i: StringName) -> bool: return ids.has(i)), "every old step id still exists")
	for s: Dictionary in GoalSystem.STEPS:
		_check(String(s.hint).length() <= 60, "%s hint fits (%d)" % [s.id, String(s.hint).length()])


# --- food kinds ---

func _test_food_kinds() -> void:
	var host := _host()
	var w := host.world
	var town := w.first_town()
	var house := _place(host, &"house")
	var step: Dictionary = GoalSystem.STEPS[GoalSystem.index_of(&"S_variety")]
	HouseNeeds.enabled = false  # keep the fixture pantry
	house.pantry = {&"carrot": 2, &"berries": 1, &"wood": 3, &"water": 2}
	_check(GoalSystem.progress(w, town, step) == 2, "two food kinds (wood and water aren't food)")
	_at(town, &"S_variety")
	host.advance_ticks(1)
	_check(_step_id(town) == &"S_variety", "two kinds: not yet")
	house.pantry[&"egg"] = 1
	_check(GoalSystem.progress(w, town, step) == 3, "three kinds")
	host.advance_ticks(1)
	_check(_step_id(town) == &"S_houses6", "three kinds in one house complete the step")
	HouseNeeds.enabled = true
	host.free()


# --- stash ---

func _test_stash() -> void:
	var host := _host()
	var w := host.world
	var town := w.first_town()
	var house := _place(host, &"house")
	host.advance_ticks(2)
	_check(not house.residents.is_empty(), "fixture: an occupied house")
	HouseNeeds.enabled = false
	house.pantry = {&"carrot": 3, &"wood": 2}
	var pop := town.worker_ids.size()
	w.day = 10
	var n := HouseNeeds.winter_needs(w, town)
	_check(n.days == 7 and n.food_need == pop * 7 and n.wood_need == 7, "summer: a whole winter (%s)" % [n])
	_check(n.food == town.food() + 3 and n.wood == town.amount(&"wood") + 2, "counts the yard and the pantries (%s)" % [n])
	w.day = 25
	n = HouseNeeds.winter_needs(w, town)
	_check(n.days == 4 and n.food_need == pop * 4 and n.wood_need == 4, "winter day 25: the rest of winter (%s)" % [n])
	_check(TopBar.winter_line(w, town) == "Winter needs: food %d/%d (1 a villager a day), firewood %d/%d (1 a house a night)" % [n.food, n.food_need, n.wood, n.wood_need], "the Pop tooltip shows the same numbers")
	w.day = 15
	_at(town, &"S_stash")
	n = HouseNeeds.winter_needs(w, town)
	# Short of food, enough wood.
	w.fixture_set_stock(&"wood", n.wood_need)
	host.advance_ticks(1)
	_check(_step_id(town) == &"S_stash", "short of food: not yet")
	_cmd(host, {type = &"DebugGrant", items = {&"carrot": 40, &"turnip": 40}})
	w.fixture_set_stock(&"wood", 0)
	house.pantry.erase(&"wood")
	host.advance_ticks(1)
	_check(_step_id(town) == &"S_stash", "short of firewood: not yet")
	w.fixture_set_stock(&"wood", 7)
	host.advance_ticks(1)
	_check(_step_id(town) == &"S_winter", "food and firewood for winter complete the step (%s)" % _step_id(town))
	_check(town.goal_since == w.day, "the survive step remembers its start day")
	HouseNeeds.enabled = true
	host.free()


# --- survive ---

func _test_survive() -> void:
	var host := _host()
	var w := host.world
	var town := w.first_town()
	_cmd(host, {type = &"DebugSpawnWorkers", count = 15})
	_cmd(host, {type = &"DebugGrant", items = {&"carrot": 200, &"water": 200}})
	_at(town, &"S_winter", 20)
	var founded := _count(host, &"TownFounded")
	var failed := _count(host, &"WinterSurvivalFailed")
	host.advance_ticks(5)
	_check(founded.is_empty() and _step_id(town) == &"S_winter", "the survive step never completes on a tick")
	_dawn_after(host, 21)
	_check(founded.is_empty(), "not at the winter dawn")
	_dawn_after(host, 27)
	_check(founded.is_empty() and failed.is_empty(), "nor the last winter dawn")
	var pop := town.worker_ids.size()
	_dawn_after(host, 28)
	_check(w.day == 29 and founded.size() == 1 and town.founded, "the first spring dawn founds the hamlet (%d villagers)" % pop)
	_check(town.goal_step == GoalSystem.STEPS.size() and GoalSystem.current(town).is_empty(), "every step done")
	host.advance_ticks(20)
	_dawn_after(host, 56)
	_check(founded.size() == 1, "founded only once")
	host.free()


func _test_survive_late_and_short() -> void:
	# Current from day 29 itself (a late stash): this spring dawn already passed, so it waits for
	# day 57.
	var host := _host()
	var w := host.world
	var town := w.first_town()
	_cmd(host, {type = &"DebugSpawnWorkers", count = 15})
	_cmd(host, {type = &"DebugGrant", items = {&"carrot": 200, &"water": 200}})
	var founded := _count(host, &"TownFounded")
	_dawn_after(host, 28)
	_at(town, &"S_winter", w.day)
	_check(not GoalSystem.spring_check_due(w, town), "not due on the day the step started")
	_dawn_after(host, 29)
	_check(founded.is_empty(), "day 30 is no spring dawn")
	_dawn_after(host, 56)
	_check(founded.size() == 1 and w.day == 57, "founded at the next spring dawn (day %d)" % w.day)
	host.free()

	# Too few at the spring dawn: a toast-worthy report, the step waits a year.
	host = _host()
	w = host.world
	town = w.first_town()
	_cmd(host, {type = &"DebugSpawnWorkers", count = 5})
	_cmd(host, {type = &"DebugGrant", items = {&"carrot": 200, &"water": 200}})
	_at(town, &"S_winter", 20)
	founded = _count(host, &"TownFounded")
	var failed := _count(host, &"WinterSurvivalFailed")
	var have := town.worker_ids.size()
	_dawn_after(host, 28)
	_check(founded.is_empty() and failed.size() == 1 and int(failed[0].have) == have and int(failed[0].need) == 15,
		"too few at spring: WinterSurvivalFailed %s" % [failed])
	_check(not town.founded and _step_id(town) == &"S_winter", "the step stays")
	_cmd(host, {type = &"DebugSpawnWorkers", count = 15 - have})
	_dawn_after(host, 40)
	_check(founded.is_empty(), "not in summer")
	_dawn_after(host, 56)
	_check(founded.size() == 1, "15 at the next spring dawn: founded")
	host.free()


func _test_calendar_off() -> void:
	Calendar.enabled = false
	var host := _host()
	var town := host.world.first_town()
	_cmd(host, {type = &"DebugSpawnWorkers", count = 15})
	_cmd(host, {type = &"DebugGrant", items = {&"carrot": 200, &"water": 200}})
	_at(town, &"S_winter", 20)
	var founded := _count(host, &"TownFounded")
	_dawn_after(host, 28)
	_check(founded.is_empty() and not town.founded, "calendar off: no spring, no founding")
	Calendar.enabled = true
	host.free()


# --- saves ---

func _test_saves() -> void:
	var host := _host()
	var w := host.world
	var town := w.first_town()
	_at(town, &"S_stash", 12)
	var data := JSON.parse_string(JSON.stringify(host.save_state())) as Dictionary
	var t0: Dictionary = data.towns[0]
	_check(int(data.version) == 11 and t0.goal_id == "S_stash" and int(t0.goal_since) == 12 and not t0.has("goal_step"), "v11 saves the step id and start day (%s)" % [t0])
	var back := LocalHost.new()
	back.load_state(data.duplicate(true))
	_check(_step_id(back.world.first_town()) == &"S_stash" and back.world.first_town().goal_since == 12, "v11 loads by id")
	back.free()
	# An unknown id: the first unmet step.
	var odd := data.duplicate(true)
	(odd.towns[0] as Dictionary).goal_id = "S_gone"
	back = LocalHost.new()
	back.load_state(odd)
	_check(back.world.first_town().goal_step == GoalSystem.first_unmet(back.world, back.world.first_town()), "an unknown id falls back to the first unmet step")
	back.free()
	# v10 saves at every old index keep their step.
	var wrong := []
	for i in GoalSystem.OLD_V10_IDS.size():
		var old := data.duplicate(true)
		old.version = 10
		var t: Dictionary = old.towns[0]
		t.erase("goal_id")
		t.erase("goal_since")
		t.goal_step = i
		back = LocalHost.new()
		back.load_state(old)
		if _step_id(back.world.first_town()) != GoalSystem.OLD_V10_IDS[i]:
			wrong.append("%d -> %s" % [i, _step_id(back.world.first_town())])
		back.free()
	_check(wrong.is_empty(), "v10 indexes map to the same step (%s)" % [wrong])
	# Founded old saves stay founded.
	var won := data.duplicate(true)
	won.version = 10
	(won.towns[0] as Dictionary).erase("goal_id")
	(won.towns[0] as Dictionary).goal_step = 13
	(won.towns[0] as Dictionary).founded = true
	back = LocalHost.new()
	back.load_state(won)
	_check(back.world.first_town().founded and GoalSystem.current(back.world.first_town()).is_empty(), "a founded v10 save stays founded")
	back.free()
	# A founded v11 save.
	town.founded = true
	town.goal_step = GoalSystem.STEPS.size()
	data = JSON.parse_string(JSON.stringify(host.save_state())) as Dictionary
	_check((data.towns[0] as Dictionary).goal_id == "", "founded: no step id")
	back = LocalHost.new()
	back.load_state(data)
	_check(back.world.first_town().founded and back.world.first_town().goal_step == GoalSystem.STEPS.size(), "a founded v11 save stays founded")
	back.free()
	host.free()


# --- the real scene ---

func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _test_ui() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	(main.get_node("Settings") as GameSettings).path = SETTINGS_PATH
	root.add_child(main)
	await _frames(3)
	var host: LocalHost = main.get_node("LocalHost")
	var w := host.world
	w.speed = 0
	var town := w.first_town()
	var panel: GoalsPanel = main.get_node("UI/GoalsPanel")
	var title: Label = panel.get_node("%StepTitle")
	var where: Label = panel.get_node("%Where")
	var built: Label = panel.get_node("%Built")
	var worker: Label = panel.get_node("%Worker")
	var base: TileMapLayer = panel.get_node("%PreviewBase")
	var top: TileMapLayer = panel.get_node("%PreviewTop")
	var nudge := func() -> void:
		host.submit({type = &"DebugGrant", items = {&"berries": 1}})
		host.advance_ticks(0)

	# Food kinds.
	_at(town, &"S_variety")
	nudge.call()
	await _frames(2)
	_check(built.text == "Food kinds 0/3" and where.text.begins_with("Click a house"), "food kinds checklist (%s / %s)" % [built.text, where.text])
	_check(base.get_cell_atlas_coords(Vector2i(1, 0)) == Defs.item(&"egg").icon_atlas, "food kinds picture shows an egg")
	# Population in winter.
	_at(town, &"S_pop20")
	w.day = 23
	nudge.call()
	await _frames(2)
	_check(where.text == "Nobody comes in winter: spring in 6 days.", "the population step in winter (%s)" % where.text)
	# Stash.
	w.day = 16
	_at(town, &"S_stash")
	nudge.call()
	await _frames(2)
	var n := HouseNeeds.winter_needs(w, town)
	_check(built.text == "Food %d/%d" % [n.food, n.food_need] and worker.text == "Firewood %d/%d" % [n.wood, n.wood_need], "stash checklist (%s / %s)" % [built.text, worker.text])
	_check(base.get_cell_source_id(Vector2i.ZERO) == GoalsPanel.SRC_SKI and top.get_cell_atlas_coords(Vector2i.ZERO) == Defs.item(&"wood").stack_atlas, "stash picture: logs on snow")
	# Survive.
	_at(town, &"S_winter", 16)
	nudge.call()
	await _frames(2)
	_check(built.text == "Winter in 6 days" and worker.text == "Villagers %d/15" % town.worker_ids.size(), "survive checklist (%s / %s)" % [built.text, worker.text])
	_check(where.text == "Keep houses stocked. Spring comes on day 29.", "survive where (%s)" % where.text)
	_check(top.get_cell_atlas_coords(Vector2i(1, 2)) == Vector2i(9, 5) and top.get_cell_source_id(Vector2i(1, 2)) == GoalsPanel.SRC_SKI, "survive picture: a snowman")
	w.day = 24
	nudge.call()
	await _frames(2)
	_check(built.text == "Winter day 3/7", "winter clock (%s)" % built.text)
	_check(GoalsPanel.winter_clock(28) == "Spring at the next dawn" and GoalsPanel.winter_clock(21) == "Winter in 1 day", "clock edges")
	# Too few at spring: the toast.
	var toasts: Toasts = main.get_node("UI/Toasts")
	toasts.clear()
	_dawn_after(host, 28)
	await _frames(2)
	var want := RuleTips.text_of(&"winter_failed", {have = town.worker_ids.size(), need = 15})
	_check(toasts.texts().has(want), "too few at spring: toast (%s)" % [toasts.texts()])
	# Founding: banner and panel.
	_cmd(host, {type = &"DebugSpawnWorkers", count = 15})
	_cmd(host, {type = &"DebugGrant", items = {&"carrot": 200, &"water": 200}})
	_dawn_after(host, 56)
	await _frames(2)
	var banner: Banner = main.get_node("UI/Banner")
	var body: Label = banner.get_node("%Body")
	_check(town.founded and banner.visible and body.text == "%d villagers made it through the winter (day 57)." % town.worker_ids.size(), "banner (%s)" % body.text)
	_check(title.text == "Hamlet founded" and where.text.ends_with("made it through the winter. Keep growing!"), "panel once founded (%s)" % where.text)
	main.queue_free()
	await _frames(1)
