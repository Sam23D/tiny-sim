extends SceneTree
## M7 checks: the Pixel UI theme is complete (every button state, every variation and its base,
## regions inside their sheets), the HUD fits its 22 px budget with panels clear of the bars, no
## colour modulate is left in ui/, and toasts pick a style by kind.
## Run: godot --headless --path . -s tests/test_m7.gd

const THEME_PATH := "res://ui/theme/game_theme.tres"
const BUTTON_STATES := ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]
const VARIATIONS := {
	&"HudBar": &"PanelContainer", &"SmallButton": &"Button", &"ButtonClose": &"Button",
	&"HudLabel": &"Label", &"HudWarn": &"Label", &"LabelWarn": &"Label", &"LabelGood": &"Label",
	&"LabelMuted": &"Label", &"TitleBanner": &"Label", &"ToastPanel": &"PanelContainer",
	&"ToastWarn": &"PanelContainer", &"ToastGood": &"PanelContainer",
}
const BAR_MAX := 22.0
const VIEW := Rect2(0, 0, 640, 360)

var _failures: Array[String] = []


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame  # nodes added from here on get _ready() right away
	_test_theme()
	await _test_layout()
	_test_no_colour_modulate()
	await _test_toast_kinds()
	for f in _failures:
		printerr("FAIL: " + f)
	print("M7 tests: %s" % ("PASS" if _failures.is_empty() else "%d failed" % _failures.size()))
	quit(0 if _failures.is_empty() else 1)


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures.append(what)


func _test_theme() -> void:
	var theme: Theme = load(THEME_PATH)
	_check(theme == ThemeDB.get_project_theme(), "game_theme.tres is the project theme")
	for type: StringName in [&"Button", &"SmallButton", &"ButtonClose"]:
		for state: String in BUTTON_STATES:
			_check(theme.has_stylebox(state, type), "%s has a %s stylebox" % [type, state])
	for v: StringName in VARIATIONS:
		_check(theme.is_type_variation(v, VARIATIONS[v]), "%s is a variation of %s" % [v, VARIATIONS[v]])
	for type: StringName in theme.get_stylebox_type_list():
		for name: StringName in theme.get_stylebox_list(type):
			var sb := theme.get_stylebox(name, type) as StyleBoxTexture
			if sb == null:
				continue
			var where := "%s/%s" % [type, name]
			_check(sb.texture != null, "%s has a texture" % where)
			if sb.texture == null:
				continue
			var tex := Rect2(Vector2.ZERO, sb.texture.get_size())
			_check(tex.encloses(sb.region_rect), "%s region %s inside %s" % [where, sb.region_rect, tex.size])
			_check(sb.texture_margin_left + sb.texture_margin_right <= sb.region_rect.size.x
				and sb.texture_margin_top + sb.texture_margin_bottom <= sb.region_rect.size.y, "%s margins fit the region" % where)
	_check(theme.default_font != null and theme.default_font.resource_path.ends_with("kenney_mini.ttf"), "default font is Kenney Mini")
	_check(theme.default_font_size == 8, "default font size is 8")
	_check(theme.get_stylebox("fill", &"ProgressBar") is StyleBoxFlat, "ProgressBar fill is flat (a pill fill distorts near 0 %)")
	_check(theme.get_stylebox("normal", &"TitleBanner") is StyleBoxTexture, "TitleBanner has the ribbon")
	for v: StringName in [&"HudLabel", &"HudWarn", &"LabelWarn", &"LabelGood", &"LabelMuted"]:
		_check(theme.has_color("font_color", v), "%s sets font_color" % v)
	var brown := theme.get_color("font_color", &"Label")
	_check(theme.get_color("font_color", &"LabelWarn") != brown and theme.get_color("font_color", &"LabelGood") != brown,
		"warn/good labels differ from plain text")


func _test_layout() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 6:
		await process_frame
	var ui := main.get_node("UI")
	var top: Control = ui.get_node("TopBar")
	var bottom: Control = ui.get_node("BuildMenu")
	var jobs: Control = ui.get_node("JobsPanel")
	var goals: Control = ui.get_node("GoalsPanel")
	var building: Control = ui.get_node("BuildingPanel")
	var worker: Control = ui.get_node("WorkerPanel")
	var toasts: Control = ui.get_node("Toasts")
	for c: Control in [jobs, goals, building, worker]:
		c.visible = true
	(toasts as Toasts).show_toast("Layout check")
	for i in 4:
		await process_frame
	_check(top.theme_type_variation == &"HudBar" and bottom.theme_type_variation == &"HudBar", "both bars use HudBar")
	_check(top.size.y <= BAR_MAX, "top bar is <= 22 px (%d)" % top.size.y)
	_check(bottom.size.y <= BAR_MAX, "build bar is <= 22 px (%d)" % bottom.size.y)
	var bar_top := bottom.global_position.y
	var top_end := top.global_position.y + top.size.y
	for c: Control in [jobs, building, worker]:
		var r := c.get_global_rect()
		_check(r.end.y <= bar_top + 0.5, "%s ends above the build bar (%.0f > %.0f)" % [c.name, r.end.y, bar_top])
	_check(goals.global_position.y >= top_end - 0.5, "goals start below the top bar (%.0f < %.0f)" % [goals.global_position.y, top_end])
	_check(toasts.global_position.y >= top_end - 0.5, "toasts start below the top bar (%.0f < %.0f)" % [toasts.global_position.y, top_end])
	for c: Control in [top, bottom, jobs, goals, building, worker, toasts]:
		_check(VIEW.encloses(c.get_global_rect()), "%s %s lies inside 640x360" % [c.name, c.get_global_rect()])
	var overlay: CanvasLayer = main.get_node("DebugOverlay")
	_check(overlay.transform.origin == Vector2(0, 24), "debug overlay sits under the 22 px bar (%s)" % overlay.transform.origin)
	main.queue_free()
	await process_frame


## Colour modulate can't recolour dark text on cream panels, so warnings would vanish.
## Only the alpha fade (`.modulate.a`) and plain white are allowed in ui/, plus icon tints on a
## TextureRect marked `# icon tint` (M18 house needs row; its labels keep theme colours).
func _test_no_colour_modulate() -> void:
	var gd := RegEx.create_from_string("\\.?\\b(self_)?modulate\\s*=")
	var tscn := RegEx.create_from_string("^modulate = Color\\((?!1, 1, 1,)")
	var hits: Array[String] = []
	for file in _files("res://ui"):
		var lines := FileAccess.get_file_as_string(file).split("\n")
		for i in lines.size():
			var line := lines[i]
			if file.ends_with(".gd") and gd.search(line) != null and not line.contains(".modulate.a") \
					and not (line.contains("TextureRect") and line.contains("# icon tint")):
				hits.append("%s:%d" % [file, i + 1])
			elif file.ends_with(".tscn") and tscn.search(line) != null:
				hits.append("%s:%d" % [file, i + 1])
	_check(hits.is_empty(), "no colour modulate in ui/: %s" % [hits])


func _files(dir: String) -> Array[String]:
	var out: Array[String] = []
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".gd") or f.ends_with(".tscn"):
			out.append(dir.path_join(f))
	for d in DirAccess.get_directories_at(dir):
		out.append_array(_files(dir.path_join(d)))
	return out


func _test_toast_kinds() -> void:
	var host := LocalHost.new()
	root.add_child(host)
	var toasts: Toasts = load("res://ui/toasts.tscn").instantiate()
	toasts.host = host
	root.add_child(toasts)
	host.new_game(3)
	toasts.show_toast("x", Toasts.Kind.WARN)
	toasts.show_toast("y", Toasts.Kind.GOOD)
	toasts.show_toast("z")
	var panels := toasts.get_children()
	_check(panels.size() == 3, "three toasts (%d)" % panels.size())
	if panels.size() == 3:
		_check((panels[0] as Control).theme_type_variation == &"ToastWarn", "WARN uses ToastWarn")
		_check((panels[1] as Control).theme_type_variation == &"ToastGood", "GOOD uses ToastGood")
		_check((panels[2] as Control).theme_type_variation == &"ToastPanel", "INFO uses ToastPanel")
		var warn_label := panels[0].get_child(0) as Label
		var good_label := panels[1].get_child(0) as Label
		_check(warn_label.theme_type_variation == &"HudLabel", "light text on the red pill")
		_check(good_label.theme_type_variation == &"Label" or good_label.theme_type_variation == &"",
			"dark text on the cream pill")
	toasts.show_toast("x", Toasts.Kind.WARN)
	_check(toasts.get_child_count() == 3 and (toasts.get_child(0).get_child(0) as Label).text == "x (x2)",
		"a repeated toast becomes (x2)")
	toasts.queue_free()
	host.queue_free()
	await process_frame
