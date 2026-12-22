class_name MenuChrome
## Shared close behaviour for panels: a small × button beside the title, and click-outside
## detection. The button that opens a menu joins `opener_group` so clicking it toggles the
## menu instead of dismissing and reopening it.


## Puts `title` in a row with a × button at its right; the button calls `on_close`.
## When `title` already sits in an HBoxContainer header, the button goes at the end of it.
static func add_close_button(title: Control, on_close: Callable) -> Button:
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
	x.name = "Close"
	x.text = "×"
	x.tooltip_text = "Close"
	x.focus_mode = Control.FOCUS_NONE
	x.theme_type_variation = &"SmallButton"
	x.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	x.pressed.connect(on_close)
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
