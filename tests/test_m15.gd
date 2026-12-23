extends SceneTree
## M15 checks: the title screen. The main scene is the title; the demo hamlet builds its layout,
## villagers move, it is never saved and stays alive for 12 days; the menu (Continue only with
## a save, Load lists both slots and disables empty ones, New game hands a tested map to main,
## Load hands a slot, Quit hidden on web, Support hidden without a URL and opening it with one,
## version, Esc); main with nothing pending still starts map 1; GameStart; the pause menu's
## Main menu (asks when unsaved).
## Run: godot --headless --path . -s tests/test_m15.gd

const SAVES := "user://test_m15_saves"

var _failures: Array[String] = []


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame
	SaveGame.dir_override = SAVES
	DirAccess.make_dir_recursive_absolute(SAVES)
	_wipe()
	_test_setup()
	await _test_demo()
	await _test_menu()
	await _test_handoff()
	await _test_pause_menu()
	_wipe()
	for f in _failures:
		printerr("FAIL: " + f)
	print("M15 tests: %s" % ("PASS" if _failures.is_empty() else "%d failed" % _failures.size()))
	quit(0 if _failures.is_empty() else 1)


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures.append(what)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _wipe() -> void:
	var dir := DirAccess.open(SAVES)
	if dir == null:
		return
	for f in dir.get_files():
		dir.remove(f)


func _write_save(slot: String, map_seed: int, days: int) -> void:
	var host := LocalHost.new()
	host.new_game(map_seed)
	host.advance_ticks(host.world.ticks_per_day * days)
	DirAccess.make_dir_recursive_absolute(SAVES)
	SaveGame.write(slot, host.save_state())
	host.free()


func _title() -> Node:
	var title: Node = load("res://scenes/title.tscn").instantiate()
	root.add_child(title)
	return title


# --- setup ---

func _test_setup() -> void:
	_check(ProjectSettings.get_setting("application/run/main_scene") == "res://scenes/title.tscn", "the title is the main scene")
	_check(SaveGame.saves_dir() == SAVES, "tests write to their own saves folder")
	SaveGame.dir_override = ""
	_check(SaveGame.saves_dir() == "user://saves_headless", "headless runs never touch the player's saves")
	SaveGame.dir_override = SAVES
	for i in 20:
		_check(GameStart.TESTED_SEEDS.has(GameStart.random_seed()), "new games use tested maps")
	GameStart.new_game(5)
	_check(GameStart.take() == {mode = &"new", seed = 5} and GameStart.pending.is_empty(), "take() hands over once")
	_check_export_refs()


## Shipped scripts must not use classes the Web preset excludes (the demo once used DevSpawner,
## from scripts/dev/, and the web title screen failed to compile).
func _check_export_refs() -> void:
	var cfg := ConfigFile.new()
	cfg.load("res://export_presets.cfg")
	var patterns: Array = Array(String(cfg.get_value("preset.0", "exclude_filter", "")).split(",")).map(
		func(p: String) -> String: return "res://" + p.strip_edges())
	var excluded := func(path: String) -> bool:
		return patterns.any(func(p: String) -> bool: return path.match(p))
	var all: Array[String] = []
	_collect("res://", all)
	var hidden := {}  # class_name -> path
	for path in all:
		if excluded.call(path):
			var m := RegEx.create_from_string("(?m)^class_name (\\w+)").search(FileAccess.get_file_as_string(path))
			if m:
				hidden[m.get_string(1)] = path
	_check(hidden.has("DevSpawner"), "export filter parsed (DevSpawner excluded)")
	var bad := []
	for path in all:
		if excluded.call(path):
			continue
		var text := FileAccess.get_file_as_string(path)
		for cls: String in hidden:
			if RegEx.create_from_string("\\b%s\\b" % cls).search(text):
				bad.append("%s uses %s" % [path, cls])
	_check(bad.is_empty(), "shipped scripts use no excluded classes (%s)" % [bad])


func _collect(dir_path: String, out: Array[String]) -> void:
	for d in DirAccess.get_directories_at(dir_path):
		if not d.begins_with(".") and d != "addons":
			_collect(dir_path.path_join(d), out)
	for f in DirAccess.get_files_at(dir_path):
		if f.ends_with(".gd") or f.ends_with(".tscn"):
			out.append(dir_path.path_join(f))


# --- demo ---

func _test_demo() -> void:
	var title := _title()
	await _frames(3)
	var host: LocalHost = title.get_node("LocalHost")
	var director: DemoDirector = title.get_node("DemoDirector")
	var w := host.world
	_check(director.placed.size() == DemoDirector.LAYOUT.size(), "the demo placed its whole layout (%s)" % [director.placed])
	_check(w.first_town().worker_ids.size() == DemoDirector.VILLAGERS, "12 villagers (%d)" % w.first_town().worker_ids.size())
	_check(w.fields.size() == DemoDirector.FIELDS, "8 fields (%d)" % w.fields.size())
	_check(w.speed == 2 and w.first_town().auto_fill, "2x with auto-fill")
	var before := {}
	for wk: Worker in w.workers.values():
		before[wk.id] = wk.cell
	host.advance_ticks(60)
	var moved := 0
	for wk: Worker in w.workers.values():
		if before.get(wk.id) != wk.cell:
			moved += 1
	_check(moved >= 6, "villagers walk about (%d moved)" % moved)
	_check(title.find_children("*", "SaveService", true, false).is_empty() and title.find_children("*", "RuleTips", true, false).is_empty(), "no saves or tips in the title")
	# 12 days: restarts after 10, stays populated, never saved.
	for d in 12:
		host.advance_ticks(w.ticks_per_day)
		await _frames(1)
		w = host.world
		_check(w.first_town().worker_ids.size() >= 10, "demo day %d: still lived in (%d)" % [d, w.first_town().worker_ids.size()])
	_check(host.world.day <= DemoDirector.RESTART_DAYS + 1, "the demo restarted (day %d)" % host.world.day)
	_check(DirAccess.get_files_at(SAVES).is_empty(), "nothing saved during the demo")
	var cam: TitleCamera = title.get_node("Camera")
	var p0 := cam.position
	await create_timer(0.5).timeout
	_check(cam.position != p0, "the camera drifts")
	title.queue_free()
	await _frames(1)


# --- menu ---

func _test_menu() -> void:
	_wipe()
	var title := _title()
	await _frames(3)
	var menu: TitleMenu = title.get_node("UI/TitleMenu")
	var calls := []
	menu.change_scene = func(path: String) -> void: calls.append(path)
	menu.open_url = func(url: String) -> void: calls.append(url)
	var cont: Button = menu.get_node("%Continue")
	var quick: Button = menu.get_node("%Quick")
	var auto: Button = menu.get_node("%Auto")
	_check(not cont.visible, "no saves: no Continue")
	_check((menu.get_node("%VersionLabel") as Label).text == "v%s" % ProjectSettings.get_setting("application/config/version"), "version label")
	_check(not (menu.get_node("%Support") as Button).visible, "no support URL: no button")
	menu.support_url = "https://example.org/support"
	menu.refresh()
	(menu.get_node("%Support") as Button).pressed.emit()
	_check((menu.get_node("%Support") as Button).visible and calls == ["https://example.org/support"], "support opens its link (%s)" % [calls])
	calls.clear()
	_check((menu.get_node("%Quit") as Button).visible, "desktop: Quit shown")
	menu.is_web = true
	menu.refresh()
	_check(not (menu.get_node("%Quit") as Button).visible, "web: no Quit")
	menu.is_web = false

	# New game hands a tested map to main.
	(menu.get_node("%NewGame") as Button).pressed.emit()
	_check(calls == [TitleMenu.GAME_SCENE] and GameStart.pending.mode == &"new" and GameStart.TESTED_SEEDS.has(GameStart.pending.seed), "New game: a tested map, then main (%s %s)" % [calls, GameStart.pending])
	GameStart.take()
	calls.clear()

	# A save: Continue appears with its description; Load lists both slots.
	_write_save(SaveService.QUICK, 3, 2)
	menu.show_main()
	_check(cont.visible and cont.text.begins_with("Continue (day 3"), "Continue shows the save (%s)" % cont.text)
	(menu.get_node("%LoadGame") as Button).pressed.emit()
	await _frames(1)
	_check((menu.get_node("%Slots") as Control).visible and not (menu.get_node("%Main") as Control).visible, "Load shows the slot list")
	_check(not quick.disabled and auto.disabled and auto.text.ends_with("empty"), "quick save listed, empty autosave disabled (%s / %s)" % [quick.text, auto.text])
	var esc := InputEventAction.new()
	esc.action = &"ui_cancel"
	esc.pressed = true
	root.push_input(esc)
	await _frames(1)
	_check((menu.get_node("%Main") as Control).visible, "Esc closes the slot list")
	_write_save(SaveService.AUTOSAVE, 3, 4)
	OS.delay_msec(1100)  # modified times have 1 s resolution
	_write_save(SaveService.QUICK, 3, 1)
	menu.refresh()
	_check(GameStart.newest_slot() == SaveService.QUICK and cont.text.begins_with("Continue (day 2"), "Continue picks the newest save (%s)" % cont.text)
	cont.pressed.emit()
	_check(calls == [TitleMenu.GAME_SCENE] and GameStart.pending == {mode = &"load", slot = SaveService.QUICK}, "Continue hands the slot to main (%s)" % [GameStart.pending])
	GameStart.take()
	# Settings opens and comes back.
	var settings: SettingsPanel = title.get_node("UI/SettingsPanel")
	(menu.get_node("%Settings") as Button).pressed.emit()
	await _frames(1)
	_check(settings.visible and not menu.visible, "Settings opens over the title")
	settings.close()
	await _frames(1)
	_check(menu.visible and not settings.visible, "and closes back to it")
	title.queue_free()
	await _frames(1)


# --- main.tscn handoff ---

func _main() -> Node:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	return main


func _test_handoff() -> void:
	GameStart.pending = {}
	var main := _main()
	await _frames(3)
	_check((main.get_node("LocalHost") as LocalHost).world.map_seed == 1, "nothing pending: map 1 as before")
	main.queue_free()
	await _frames(1)
	GameStart.new_game(6)
	main = _main()
	await _frames(3)
	_check((main.get_node("LocalHost") as LocalHost).world.map_seed == 6, "new game: the chosen map")
	main.queue_free()
	await _frames(1)
	_write_save(SaveService.QUICK, 11, 3)
	GameStart.load_slot(SaveService.QUICK)
	main = _main()
	await _frames(3)
	var w := (main.get_node("LocalHost") as LocalHost).world
	_check(w.map_seed == 11 and w.day == 4, "load: the save's map and day (%d, day %d)" % [w.map_seed, w.day])
	main.queue_free()
	await _frames(1)
	_wipe()
	GameStart.load_slot(SaveService.QUICK)
	main = _main()
	await _frames(3)
	_check((main.get_node("LocalHost") as LocalHost).world != null, "a failed load falls back to a new game")
	main.queue_free()
	await _frames(1)


func _test_pause_menu() -> void:
	_wipe()
	_write_save(SaveService.AUTOSAVE, 2, 6)  # another game's newer save must not count
	GameStart.pending = {}
	var main := _main()
	await _frames(3)
	var host: LocalHost = main.get_node("LocalHost")
	var menu: GameMenu = main.get_node("UI/GameMenu")
	var left := []
	menu.to_title = func() -> void: left.append(true)
	menu.open()
	await _frames(1)
	var main_menu: Button = menu.get_node("%MainMenu")
	var confirm: Control = menu.get_node("%Confirm")
	_check(main_menu.visible, "pause menu has Main menu")
	main_menu.pressed.emit()
	_check(confirm.visible and left.is_empty(), "not saved in this game (another game's save is newer): asks first")
	(menu.get_node("%Stay") as Button).pressed.emit()
	_check(not confirm.visible and left.is_empty(), "Stay keeps playing")
	main_menu.pressed.emit()
	(menu.get_node("%Leave") as Button).pressed.emit()
	_check(left.size() == 1, "Leave goes to the title")
	(main.get_node("Saves") as SaveService).quick_save()
	main_menu.pressed.emit()
	_check(left.size() == 2 and not confirm.visible, "saved today: leaves straight away")
	_check((menu.get_node("%Version") as Label).text.ends_with("map 1"), "pause menu shows the map (%s)" % (menu.get_node("%Version") as Label).text)
	host.world.speed = 0
	main.queue_free()
	await _frames(1)
