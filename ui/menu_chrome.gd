class_name MenuChrome
## Shared close behaviour for panels: a small × button beside the title (or - / + for panels
## that collapse to their title row), and click-outside
## detection. The button that opens a menu joins `opener_group` so clicking it toggles the
## menu instead of dismissing and reopening it.


## Puts `title` in a row with a × button at its right; the button calls `on_close`.
## When `title` already sits in an HBoxContainer header, the button goes at the end of it.
static func add_close_button(title: Control, on_close: Callable) -> Button:
	var x := _title_button(title, "×", "Close", on_close)
	x.name = "Close"
	return x


## Same place, a "-" / "+" button for panels that collapse to their title row instead of
## closing (Jobs, Goals). The panel sets the text and tooltip as it collapses or expands.
static func add_collapse_button(title: Control, on_toggle: Callable) -> Button:
	var b := _title_button(title, "-", "Collapse", on_toggle)
	b.name = "Collapse"
	return b


## Resizes a collapsible panel to its content and keeps the corner it's anchored to (call it
## deferred, once the hidden children no longer count): collapsed = its minimum size; expanded =
## the width it had open and the height its content needs.
static func fit_collapsible(panel: Control, collapsed: bool, keep_right: bool, keep_bottom: bool) -> void:
	if not panel.has_meta(&"open_width"):
		panel.set_meta(&"open_width", panel.size.x)
	var end := panel.position + panel.size
	var min_size := panel.get_combined_minimum_size()
	var want := min_size if collapsed else Vector2(maxf(float(panel.get_meta(&"open_width")), min_size.x), min_size.y)
	panel.size = want
	if keep_right:
		panel.position.x = end.x - panel.size.x
	if keep_bottom:
		panel.position.y = end.y - panel.size.y


static func _title_button(title: Control, text: String, tip: String, on_press: Callable) -> Button:
	var parent := title.get_parent()
	var row: HBoxContainer = parent as HBoxContainer
	if row == null:
		row = HBoxContainer.new()
		row.name = "TitleRow"
		parent.add_child(row)
		parent.move_child(row, title.get_index())
		title.reparent(row, false)
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var x := Button.new()
	x.text = text
	x.tooltip_text = tip
	x.focus_mode = Control.FOCUS_NONE
	x.theme_type_variation = &"SmallButton"
	x.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	x.pressed.connect(on_press)
	row.add_child(x)
	return x


## True for a mouse press (left or right) outside `panel` while it's shown, unless the press
## lands on a control in `opener_group` (that button toggles the menu itself).
static func is_outside_press(panel: Control, event: InputEvent, opener_group: StringName = &"") -> bool:
	var mb := event as InputEventMouseButton
	if mb == null or not mb.pressed or not panel.is_visible_in_tree():
		return false
	if mb.button_index != MOUSE_BUTTON_LEFT and mb.button_index != MOUSE_BUTTON_RIGHT:
		return false
	if panel.get_global_rect().has_point(mb.position):
		return false
	if opener_group != &"":
		for c: Control in panel.get_tree().get_nodes_in_group(opener_group):
			if c.is_visible_in_tree() and c.get_global_rect().has_point(mb.position):
				return false
	return true
