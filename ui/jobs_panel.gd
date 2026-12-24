class_name JobsPanel
extends PanelContainer
## Workplaces in fill priority with [^] and their worker slot circles (M20: click one to open or
## close it; open slots take idle villagers in this order), the idle count and a warning when
## blueprints wait with nobody free to build. J (or the -/+ button, or a click on the collapsed
## panel) collapses it to its title row "Jobs (J)" and the idle count, and expands it again.
## Sends commands. A workplace with nothing to do shows (!); its workers help build and haul (M25).

const NOTHING_TO_DO := "Nothing to do here right now: its workers help build, lay paths and haul, and come back when there's work"

@export var host: LocalHost

var _structure_dirty := true
var _text_dirty := true
var _order: Array[int] = []
var _rows: Dictionary = {}  # building id -> {name, slots: SlotRow}
var collapsed := false
var _collapse: Button

@onready var _list: VBoxContainer = %Rows
@onready var _idle: Label = %Idle
@onready var _warning: Label = %Warning


func _ready() -> void:
	host.event_emitted.connect(_on_event)
	_collapse = MenuChrome.add_collapse_button($Box/Header/Title, func() -> void: set_collapsed(not collapsed))
	gui_input.connect(func(event: InputEvent) -> void:
		var mb := event as InputEventMouseButton
		if collapsed and mb != null and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			set_collapsed(false)
			accept_event())


## Shrinks to the title row (bottom left stays put) or shows the rows again.
func set_collapsed(on: bool) -> void:
	collapsed = on
	_list.visible = not on
	_collapse.text = "+" if on else "-"
	_collapse.tooltip_text = "Show jobs (J)" if on else "Collapse (J)"
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if on else Control.CURSOR_ARROW
	MenuChrome.fit_collapsible.call_deferred(self, on, false, true)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"toggle_jobs"):
		visible = true
		set_collapsed(not collapsed)
		get_viewport().set_input_as_handled()


func _on_event(ev: Dictionary) -> void:
	match ev.type:
		&"WorldCreated", &"WorldLoaded", &"BuildingPlaced", &"BuildingCompleted", &"BuildingDemolished", &"JobsReordered":
			_structure_dirty = true
		&"ClockTicked":
			pass
		_:
			_text_dirty = true


func _process(_delta: float) -> void:
	if host.world == null:
		return
	if _structure_dirty:
		_structure_dirty = false
		_rebuild()
		_text_dirty = true
	if _text_dirty:
		_text_dirty = false
		_update_texts()


func _rebuild() -> void:
	var world := host.world
	var town := world.first_town()
	_order = town.job_order.duplicate()
	_rows.clear()
	for child in _list.get_children():
		child.queue_free()
	for i in _order.size():
		var b: Building = world.buildings[_order[i]]
		var row := HBoxContainer.new()
		var up := _button("^", i == 0)
		up.pressed.connect(_move_up.bind(i))
		row.add_child(up)
		var name_label := Label.new()
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_label.clip_text = true
		name_label.mouse_filter = Control.MOUSE_FILTER_PASS  # (!) tooltip
		row.add_child(name_label)
		var slots := SlotRow.new()
		slots.name = "Slots"
		slots.host = host
		row.add_child(slots)
		_list.add_child(row)
		_rows[b.id] = {name = name_label, slots = slots}


func _update_texts() -> void:
	var world := host.world
	var town := world.first_town()
	var idle := town.idle_count(world)
	_idle.text = "Idle %d" % idle
	var warn := idle == 0 and town.blueprint_count(world) > 0
	if warn != _warning.visible:
		_warning.visible = warn
		if collapsed:  # the warning shows on the collapsed panel too; refit around it
			MenuChrome.fit_collapsible.call_deferred(self, true, false, true)
	for bid: int in _rows:
		var b: Building = world.buildings.get(bid)
		if b == null:
			continue
		var row: Dictionary = _rows[bid]
		var busy := JobSystem.has_work(world, b)
		(row.name as Label).text = b.def().display_name + ("" if busy else " (!)")
		(row.name as Label).tooltip_text = "" if busy else NOTHING_TO_DO
		(row.slots as SlotRow).show_building(world, b)


func _move_up(index: int) -> void:
	var ids := _order.duplicate()
	var moved: int = ids[index]
	ids.remove_at(index)
	ids.insert(index - 1, moved)
	host.submit({type = &"ReorderJobs", ids = ids})


func _button(text: String, disabled: bool) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.disabled = disabled
	button.theme_type_variation = &"SmallButton"
	return button
