extends SceneTree
## M6 checks: 640x360 viewport, web-only fractional scaling, window scales 1x-4x, migration of
## window scales saved against the old 320x180 base, and the camera framing the camp at zoom 1.
## Run: godot --headless --path . -s tests/test_m6.gd

const CFG := "user://test_m6_settings.cfg"

var _failures: Array[String] = []


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame  # nodes added from here on get _ready() right away
	_test_project_settings()
	_test_settings_constants()
	_test_scale_migration()
	await _test_main_framing()
	for f in _failures:
		printerr("FAIL: " + f)
	print("M6 tests: %s" % ("PASS" if _failures.is_empty() else "%d failed" % _failures.size()))
	quit(0 if _failures.is_empty() else 1)


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures.append(what)


func _test_project_settings() -> void:
	var w: int = ProjectSettings.get_setting("display/window/size/viewport_width")
	var h: int = ProjectSettings.get_setting("display/window/size/viewport_height")
	_check(w == 640 and h == 360, "viewport is 640x360 (got %dx%d)" % [w, h])
	var mode: String = ProjectSettings.get_setting("display/window/stretch/scale_mode")
	_check(mode == "integer", "desktop keeps integer scaling (got %s)" % mode)
	var text := FileAccess.get_file_as_string("res://project.godot")
	_check(text.contains("window/stretch/scale_mode.web=\"fractional\""), "web build uses fractional scaling")


func _test_settings_constants() -> void:
	_check(GameSettings.BASE_SIZE == Vector2i(640, 360), "BASE_SIZE is 640x360 (%s)" % GameSettings.BASE_SIZE)
	_check(GameSettings.SCALES == [1, 2, 3, 4], "window scales are 1x-4x (%s)" % [GameSettings.SCALES])
	var s := GameSettings.new()
	_check(s.window_scale == 2, "default window scale is 2x = 1280x720 (got %d)" % s.window_scale)
	s.free()


## Writes a settings file the way an older build would, then loads it.
func _load_scale(scale: int, base_width: int = 0) -> int:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(CFG))
	var cfg := ConfigFile.new()
	cfg.set_value("display", "window_scale", scale)
	if base_width > 0:
		cfg.set_value("display", "base_width", base_width)
	cfg.save(CFG)
	var s := GameSettings.new()
	s.path = CFG
	s.load_file()
	var got := s.window_scale
	s.free()
	return got


func _test_scale_migration() -> void:
	for pair in [[2, 1], [3, 2], [4, 2], [5, 3], [6, 3]]:
		var got := _load_scale(pair[0])
		_check(got == pair[1], "old %dx (320x180 base) migrates to %dx (got %d)" % [pair[0], pair[1], got])
	_check(_load_scale(3, 640) == 3, "a scale saved against the 640 base is not migrated again")
	_check(_load_scale(9, 640) == 4, "an out-of-range scale is clamped to 4x")
	var s := GameSettings.new()
	s.path = CFG
	s.window_scale = 3
	s.save_file()
	s.free()
	var cfg := ConfigFile.new()
	cfg.load(CFG)
	_check(int(cfg.get_value("display", "base_width", 0)) == 640, "save_file writes base_width = 640")
	_check(_load_scale_from_saved() == 3, "a saved 3x loads back as 3x")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(CFG))


func _load_scale_from_saved() -> int:
	var s := GameSettings.new()
	s.path = CFG
	s.load_file()
	var got := s.window_scale
	s.free()
	return got


func _test_main_framing() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 5:
		await process_frame
	var cam: Camera2D = main.get_node("Camera")
	_check(cam.zoom == Vector2.ONE, "default camera zoom is 1 (%s)" % cam.zoom)
	var view := cam.get_viewport_rect().size
	_check(view == Vector2(640, 360), "viewport rect is 640x360 (%s)" % view)
	cam.force_update_scroll()
	var visible := Rect2(cam.get_screen_center_position() - view / cam.zoom / 2.0, view / cam.zoom)
	var host: LocalHost = main.get_node("LocalHost")
	var world := host.world
	var camp: Building = world.buildings[world.first_town().hub_id]
	var camp_rect := Rect2(Vector2(camp.cell) * 16.0, Vector2(camp.def().footprint) * 16.0)
	_check(visible.encloses(camp_rect), "the camp %s is on screen %s" % [camp_rect, visible])
	var limits := Rect2(0, 0, world.map.width * 16, world.map.height * 16)
	_check(limits.encloses(visible), "the view %s stays inside the map %s" % [visible, limits])
	var overlay: CanvasLayer = main.get_node("DebugOverlay")
	_check(overlay.offset == Vector2(0, 13) and overlay.transform.origin == Vector2(0, 13),
		"debug overlay sits under the 13 px top bar (offset %s, transform %s)" % [overlay.offset, overlay.transform.origin])
	main.queue_free()
	await process_frame
