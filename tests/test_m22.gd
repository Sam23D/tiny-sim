extends SceneTree
## M22 checks: villager emotes. Icons (need bubbles composed from the bubble + an item), rules
## (dawn cause then face, every event and ongoing state, priority, the Problems filter), and the
## layer in the real scene: a hungry dawn pops the carrot bubble over the villager and then a face,
## a leaver's broken heart re-pops every 8 s while they walk off, a higher pop replaces a lower
## one, villagers asleep in a house keep pops waiting (dropped after 20 s), settings All /
## Problems / Off with a real click in the settings panel, and emotes never touch the game.
## Run: godot --headless --path . -s tests/test_m22.gd

const SETTINGS_PATH := "user://settings_test_m22.cfg"

var _failures: Array[String] = []


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame
	_test_icons()
	_test_rules()
	await _test_layer()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SETTINGS_PATH))
	for f in _failures:
		printerr("FAIL: " + f)
	print("M22 tests: %s" % ("PASS" if _failures.is_empty() else "%d failed" % _failures.size()))
	quit(0 if _failures.is_empty() else 1)


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures.append(what)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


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


func _job(kind: Job.Kind, phase: Job.Phase, building_id := -1) -> Job:
	var j := Job.new()
	j.kind = kind
	j.phase = phase
	j.building_id = building_id
	return j


# --- icons ---

func _test_icons() -> void:
	for id in EmoteRules.PRIORITY:
		_check(EmoteIcons.has(id) and EmoteIcons.texture(id) != null, "icon for %s" % id)
		_check(EmoteIcons.texture(id).get_size() == Vector2(16, 16), "%s is 16x16" % id)
	var bubble := EmoteIcons.SHEET.get_image().get_region(Rect2i(0, 0, 16, 16))
	bubble.convert(Image.FORMAT_RGBA8)
	var carrot := EmoteIcons.texture(&"hungry").get_image()
	var changed := 0
	for y in 16:
		for x in 16:
			if carrot.get_pixel(x, y) != bubble.get_pixel(x, y):
				changed += 1
				_check(Rect2i(EmoteIcons.INSET, Vector2i(8, 8)).has_point(Vector2i(x, y)), "need icon pixel %d,%d stays inside its inset" % [x, y])
	_check(changed > 8, "the carrot is drawn into the empty bubble (%d px)" % changed)
	_check(EmoteIcons.texture(&"cold").get_image().get_data() != carrot.get_data(), "the log bubble differs from the carrot")
	_check(EmoteIcons.texture(&"hungry") == EmoteIcons.texture(&"hungry"), "need bubbles are cached")


# --- rules ---

func _test_rules() -> void:
	var low := HouseNeeds.LEAVE_BELOW - 5
	_check(EmoteRules.dawn([[&"fed", 10], [&"warm", 10]], 60, 0) == [], "a neutral villager says nothing")
	_check(EmoteRules.dawn([[&"hungry", -40], [&"thirsty", -50]], low, 0) == [&"thirsty", &"sad"], "thirst is the worse cause, then a sad face")
	_check(EmoteRules.dawn([[&"hungry", -40]], low, HouseNeeds.LEAVE_DAYS - 1) == [&"hungry", &"angry"], "angry on the last unhappy dawn")
	_check(EmoteRules.dawn([[&"cold", -10]], 55, 0) == [&"cold"], "a cold house without a mood face")
	_check(EmoteRules.dawn([[&"hungry", -40]], low, HouseNeeds.LEAVE_DAYS) == [], "leaving this dawn: no dawn pops (the heart says it)")
	_check(EmoteRules.dawn([[&"homeless", -20]], 55, 0) == [], "no bed shows at night (zz), not at dawn")
	_check(EmoteRules.dawn([[&"fed", 10], [&"variety", 30]], HouseNeeds.BONUS_AT, 0) == [&"happy"], "happy at the work bonus")
	_check(EmoteRules.rank(&"leaving") < EmoteRules.rank(&"thirsty") and EmoteRules.rank(&"dropped") < EmoteRules.rank(&"home"), "priority order")
	for id in EmoteRules.PRIORITY:
		_check(EmoteRules.PROBLEMS.has(id) == not (id in [&"home", &"happy", &"goal"]), "problems filter: %s" % id)

	var host := LocalHost.new()
	host.new_game(9)
	var world := host.world
	var town := world.first_town()
	var w: Worker = world.workers[town.worker_ids[0]]
	var other: Worker = world.workers[town.worker_ids[1]]
	_check(EmoteRules.for_event(world, {type = &"WorkerMood", worker_id = w.id, mood = low, parts = [[&"hungry", -40]], low_days = 0}) == [[w.id, [&"hungry", &"sad"]]], "WorkerMood -> dawn pops")
	_check(EmoteRules.for_event(world, {type = &"WorkerLeaving", worker_id = w.id, name = "x", reason = &"hungry"}) == [[w.id, [&"leaving"]]], "WorkerLeaving -> broken heart")
	_check(EmoteRules.for_event(world, {type = &"ItemsDropped", worker_id = w.id, cell = w.cell, item = &"wood", qty = 1}) == [[w.id, [&"dropped"]]], "ItemsDropped -> cross")
	_check(EmoteRules.for_event(world, {type = &"HomeAssigned", worker_id = w.id, building_id = 1}) == [[w.id, [&"home"]]], "HomeAssigned -> hearts")
	_check(EmoteRules.for_event(world, {type = &"GoalCompleted", town_id = town.id, step = &"x", index = 0}).size() == town.worker_ids.size(), "GoalCompleted -> everyone")
	_check(EmoteRules.for_event(world, {type = &"ClockTicked"}) == [], "other events: nothing")
	var hut_id := world.peek_id()
	host.submit({type = &"DebugPlaceBuilding", def_id = &"forager", cell = SitePicker.best_spot(world, &"forager", {})})
	host.advance_ticks(1)
	var hut: Building = world.buildings[hut_id]
	_check(EmoteRules.for_event(world, {type = &"WorkplaceIdle", building_id = hut.id}).size() == hut.workers.size() and hut.workers.size() > 0, "WorkplaceIdle -> its workers")

	# Ongoing states.
	other.job = _job(Job.Kind.SLEEP, Job.Phase.WORKING)
	other.home = -1
	_check(EmoteRules.for_state(world, other) == &"camp", "asleep in the camp -> zz")
	other.job = _job(Job.Kind.GATHER, Job.Phase.TO_TARGET)
	_check(EmoteRules.for_state(world, other) == &"", "working -> nothing")
	var hutter: Worker = world.workers[hut.workers[0]]
	hutter.job = _job(Job.Kind.WANDER, Job.Phase.WORKING, hut.id)
	_check(EmoteRules.for_state(world, hutter) == &"", "a hut with bushes in reach: no question")
	world.nodes.clear()
	_check(not JobSystem.has_work(world, hut) and EmoteRules.for_state(world, hutter) == &"nothing", "nothing left in reach -> question")
	var idle: Worker = null
	for wid in town.worker_ids:
		if (world.workers[wid] as Worker).assignment < 0 and idle == null:
			idle = world.workers[wid]
	idle.job = _job(Job.Kind.WANDER, Job.Phase.WORKING)
	for bid in town.job_order:
		var b: Building = world.buildings[bid]
		b.slot_open.fill(false)
		b.workers.clear()
	world.piles.clear()
	_check(town.blueprint_count(world) == 0 and EmoteRules.for_state(world, idle) == &"idle", "no slot, nothing to build or haul -> dots")
	(world.buildings[hut.id] as Building).slot_open[0] = true
	_check(EmoteRules.for_state(world, idle) == &"", "an open slot somewhere: no dots")
	idle.leaving = true
	_check(EmoteRules.for_state(world, idle) == &"leaving", "leaving beats everything")
	host.free()


# --- layer in the real scene ---

func _test_layer() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	var settings := main.get_node("Settings") as GameSettings
	settings.path = SETTINGS_PATH
	root.add_child(main)
	await _frames(3)
	settings.emotes = &"all"
	var host: LocalHost = main.get_node("LocalHost")
	var world := host.world
	world.speed = 0
	var layer: EmoteLayer = main.get_node("WorldView/Emotes")
	var workers: WorkersView = main.get_node("WorldView/Workers")
	_check(layer.get_index() > main.get_node("WorldView/Canopy").get_index() and layer.get_index() > main.get_node("WorldView/Houses").get_index(), "bubbles draw above the canopy and eaves")
	var town := world.first_town()
	# A hungry, thirst-free dawn with one villager on the last unhappy day.
	for item: StringName in [&"berries", &"carrot", &"turnip", &"corn", &"cabbage", &"egg", &"milk"]:
		world.fixture_set_stock(item, 0)
	world.fixture_set_stock(&"water", 30)
	var leaver: Worker = world.workers[town.worker_ids[0]]
	leaver.low_mood_days = HouseNeeds.LEAVE_DAYS - 1
	var before_rng := world.rng.get_state()
	host.advance_ticks(world.ticks_per_day - world.time_of_day())
	_check(world.rng.get_state() != before_rng, "fixture: the sim ran")
	var hungry: Worker = null
	for wid in town.worker_ids:
		var w: Worker = world.workers[wid]
		if not w.leaving and w.hunger_days > 0 and hungry == null:
			hungry = w
	_check(hungry != null and leaver.leaving, "fixture: a hungry villager and a leaver at dawn")
	if hungry == null:
		return
	host.advance_ticks(SleepSystem.WAKE_SPREAD + 1)  # everyone is up (no zz left to queue)
	var rng_after_dawn := world.rng.get_state()
	layer.advance(EmoteLayer.DAWN_SPREAD_S + 0.05)
	_check(layer.showing(hungry.id) == &"hungry", "hungry dawn: carrot bubble (%s)" % layer.showing(hungry.id))
	var sprite := layer.sprite_of(hungry.id)
	_check(sprite != null and sprite.texture == EmoteIcons.texture(&"hungry"), "its sprite shows the carrot bubble")
	_check(sprite != null and sprite.position.is_equal_approx(workers.view_of(hungry.id).position + EmoteLayer.OFFSET), "above the villager's head")
	_check(layer.showing(leaver.id) == &"leaving", "the leaver shows a broken heart, not the hunger (%s)" % layer.showing(leaver.id))
	layer.advance(EmoteLayer.SHOW_S - EmoteLayer.FADE_S / 2.0)
	_check(sprite != null and sprite.modulate.a < 1.0 and sprite.modulate.a > 0.0, "fades out at the end")
	layer.advance(EmoteLayer.FADE_S)
	var face := layer.showing(hungry.id)
	_check(face in [&"sad", &"angry"], "then its mood face (%s, mood %d)" % [face, hungry.mood])
	layer.advance(EmoteLayer.SHOW_S + 0.1)
	var after := layer.showing(hungry.id)
	_check(after == &"" or (after == &"idle" and EmoteRules.no_work_anywhere(world, town)), "then nothing, or dots when there's nothing to do (%s, queued %s, job %s)" % [layer.showing(hungry.id), layer.queued(hungry.id), Job.Kind.keys()[hungry.job.kind] if hungry.job else "-"])
	# Ongoing: the leaver's heart re-pops while they walk off, not every frame.
	_check(layer.showing(leaver.id) == &"", "the heart has gone after its pop (%s)" % layer.showing(leaver.id))
	_check(world.workers.has(leaver.id), "fixture: the leaver is still walking off (sim paused)")
	if world.workers.has(leaver.id):
		layer.clear()
		var pops := 0
		var was := &""
		for i in 40:  # 20 s
			layer.advance(0.5)
			var now := layer.showing(leaver.id)
			if now == &"leaving" and was != &"leaving":
				pops += 1
			was = now
		_check(pops == 3, "while leaving the heart re-pops every 8 s: 3 pops in 20 s (%d)" % pops)
	_check(world.rng.get_state() == rng_after_dawn, "emotes never touch world.rng")

	# Priority: a higher pop replaces a lower one; a lower one waits.
	var v: Worker = hungry
	layer.clear()
	layer.push(v.id, &"home")
	layer.advance(0.01)
	layer.push(v.id, &"dropped")
	layer.advance(0.01)
	_check(layer.showing(v.id) == &"dropped", "cross replaces hearts")
	layer.push(v.id, &"goal")
	layer.advance(0.01)
	_check(layer.showing(v.id) == &"dropped" and layer.queued(v.id) == [&"goal"], "stars wait behind the cross")
	host.event_emitted.emit({type = &"ItemsDropped", worker_id = v.id, cell = v.cell, item = &"wood", qty = 2, id = 0, tick = world.tick})
	layer.advance(0.01)
	_check(layer.showing(v.id) == &"dropped", "an event reaches the layer")

	# Villagers asleep in a house keep their pops until they come out (20 s at most).
	layer.clear()
	var house_id := world.peek_id()
	host.submit({type = &"DebugPlaceBuilding", def_id = &"house", cell = SitePicker.best_spot(world, &"house", {})})
	host.advance_ticks(0)
	v.home = house_id
	var real_job := v.job
	v.job = _job(Job.Kind.SLEEP, Job.Phase.WORKING, house_id)
	_check(not EmoteRules.visible(v), "fixture: asleep indoors")
	layer.push(v.id, &"goal")
	layer.advance(5.0)
	_check(layer.showing(v.id) == &"", "no bubble over a hidden villager")
	v.job = real_job
	layer.advance(0.01)
	_check(layer.showing(v.id) == &"goal", "it shows when they step outside")
	layer.clear()
	v.job = _job(Job.Kind.SLEEP, Job.Phase.WORKING, house_id)
	layer.push(v.id, &"goal")
	layer.advance(EmoteLayer.MAX_WAIT_S + 1.0)
	v.job = real_job
	layer.advance(0.01)
	_check(layer.showing(v.id) == &"" and layer.queued(v.id).is_empty(), "dropped after waiting too long")

	# Settings: a real click cycles All -> Problems -> Off.
	var panel: SettingsPanel = main.get_node("UI/SettingsPanel")
	panel.open(null)
	await _frames(2)
	var button: Button = panel.get_node("%Emotes")
	_check(button.text == "Villager emotes: All", "settings button (%s)" % button.text)
	await _click(button)
	_check(settings.emotes == &"problems" and button.text == "Villager emotes: Problems", "click -> Problems (%s)" % button.text)
	layer.clear()
	layer.push(v.id, &"happy")
	layer.push(v.id, &"home")
	layer.advance(0.01)
	_check(layer.showing(v.id) == &"", "Problems hides good news")
	layer.push(v.id, &"hungry")
	layer.advance(0.01)
	_check(layer.showing(v.id) == &"hungry", "Problems still shows needs")
	await _click(button)
	_check(settings.emotes == &"off" and layer.showing(v.id) == &"", "click -> Off clears bubbles")
	layer.push(v.id, &"leaving")
	layer.advance(1.0)
	_check(layer.get_child_count() == 0, "Off shows nothing")
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	_check(cfg.get_value("emotes", "mode", "") == "off", "the mode is saved")
	await _click(button)
	_check(settings.emotes == &"all", "click -> All again")
	panel.close()

	# Emote scripts stay view-only.
	for path in ["res://view/emote_layer.gd", "res://view/emote_rules.gd", "res://view/emote_icons.gd"]:
		var src := FileAccess.get_file_as_string(path)
		_check(not src.contains("world.rng.") and not src.contains(".submit("), "%s never uses world.rng or submits" % path)
	main.queue_free()
	await _frames(2)
