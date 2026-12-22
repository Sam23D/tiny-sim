extends Control
## Dev gallery for the Pixel UI theme at 640x360: every theme type and button state on one
## screen (hover/pressed drawn as fixed swatches, since a still frame can't hover), a clock bar
## at 0/3/50/100 %, HudBar texture margin 4 vs 5, a scroll list, toasts and the title ribbon.
## Open scenes/dev/ui_gallery_dev.tscn, or snapshot it with tools/ui_snapshot.gd.

const BUTTON_STATES := ["normal", "hover", "pressed", "disabled"]


func _ready() -> void:
	var grass := ColorRect.new()
	grass.color = Color(0.49, 0.75, 0.37)
	grass.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(grass)
	var root := VBoxContainer.new()
	root.position = Vector2(6, 6)
	root.add_theme_constant_override("separation", 4)
	add_child(root)

	# HUD bars: theme margin 4 (in use) vs 5 (plan check)
	for margin in [4, 5]:
		var bar := PanelContainer.new()
		bar.theme_type_variation = &"HudBar"
		bar.custom_minimum_size.x = 300
		if margin != 4:
			var sb := get_theme_stylebox("panel", &"HudBar").duplicate() as StyleBoxTexture
			sb.set_texture_margin_all(margin)
			bar.add_theme_stylebox_override("panel", sb)
		var row := HBoxContainer.new()
		bar.add_child(row)
		_label(row, "HudBar tex %d" % margin, &"HudLabel")
		_label(row, "Pop 5 Wood 25", &"HudWarn" if margin == 5 else &"HudLabel")
		var b := Button.new()
		b.text = "1x"
		row.add_child(b)
		root.add_child(bar)

	# Button and SmallButton states as fixed swatches
	for type: StringName in [&"Button", &"SmallButton"]:
		var row := HBoxContainer.new()
		_label(row, String(type), &"HudLabel")
		for state: String in BUTTON_STATES:
			var swatch := PanelContainer.new()
			swatch.add_theme_stylebox_override("panel", get_theme_stylebox(state, type))
			var text := Label.new()
			text.text = state if type == &"Button" else "+"
			var color_name := "font_color"
			if state == "pressed":
				color_name = "font_pressed_color"
			elif state == "disabled":
				color_name = "font_disabled_color"
			text.add_theme_color_override("font_color", get_theme_color(color_name, &"Button"))
			swatch.add_child(text)
			row.add_child(swatch)
		var live := Button.new()
		live.text = "live (hover me)"
		live.theme_type_variation = type
		row.add_child(live)
		root.add_child(row)

	# Clock bar fills
	var bars := HBoxContainer.new()
	for v in [0.0, 0.03, 0.5, 1.0]:
		var p := ProgressBar.new()
		p.custom_minimum_size = Vector2(60, 12)
		p.max_value = 1.0
		p.step = 0.0
		p.value = v
		p.show_percentage = false
		bars.add_child(p)
		_label(bars, "%d%%" % roundi(v * 100), &"HudLabel")
	root.add_child(bars)

	# Panels with every label variation, a scroll list and toasts
	var row2 := HBoxContainer.new()
	row2.add_theme_constant_override("separation", 6)
	root.add_child(row2)
	var panel := PanelContainer.new()
	var box := VBoxContainer.new()
	panel.add_child(box)
	for pair in [["Label", &"Label"], ["LabelMuted", &"LabelMuted"], ["LabelWarn: Homeless", &"LabelWarn"],
			["LabelGood: Houses 3/3", &"LabelGood"]]:
		_label(box, pair[0], pair[1])
	var minus := Button.new()
	minus.text = "-"
	minus.theme_type_variation = &"SmallButton"
	var close := Button.new()
	close.theme_type_variation = &"ButtonClose"
	var line := HBoxContainer.new()
	line.add_child(minus)
	_label(line, "2/2")
	line.add_child(close)
	box.add_child(line)
	row2.add_child(panel)

	var scroll_panel := PanelContainer.new()
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(110, 70)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for i in 12:
		_label(list, "Row %d" % (i + 1))
	scroll.add_child(list)
	scroll_panel.add_child(scroll)
	row2.add_child(scroll_panel)

	var toasts := VBoxContainer.new()
	for pair in [["Cora arrived", &"ToastPanel", &"HudLabel"], ["Storage full", &"ToastWarn", &"HudLabel"],
			["Goal: Shelter", &"ToastGood", &"Label"]]:
		var t := PanelContainer.new()
		t.theme_type_variation = pair[1]
		t.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		_label(t, pair[0], pair[2])
		toasts.add_child(t)
	row2.add_child(toasts)

	var title := Label.new()
	title.text = "Hamlet founded!"
	title.theme_type_variation = &"TitleBanner"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.custom_minimum_size.x = 180
	root.add_child(title)


func _label(parent: Node, text: String, variation: StringName = &"") -> Label:
	var l := Label.new()
	l.text = text
	l.theme_type_variation = variation
	parent.add_child(l)
	return l
