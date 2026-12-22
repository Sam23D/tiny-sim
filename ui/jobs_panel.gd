class_name JobsPanel
extends PanelContainer
## Workplaces in fill priority with [^] [-] filled/slots [+], idle count, auto-fill toggle and
## a warning when blueprints wait with nobody free to build. J toggles. Sends commands.

@export var host: LocalHost

var _structure_dirty := true
var _text_dirty := true
var _order: Array[int] = []
var _rows: Dictionary = {}  # building id -> {name, count, minus, plus}

@onready var _list: VBoxContainer = %Rows
@onready var _idle: Label = %Idle
@onready var _auto: Button = %Auto
@onready var _warning: Label = %Warning


func _ready() -> void:
	host.event_emitted.connect(_on_event)
	_auto.toggled.connect(func(on: bool) -> void: host.submit({type = &"SetAutoFill", on = on}))
	MenuChrome.add_close_button($Box/Header/Title, func() -> void: visible = false)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"toggle_jobs"):
		visible = not visible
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
		row.add_child(name_label)
		var minus := _button("-", false)
		minus.pressed.connect(host.submit.bind({type = &"UnassignWorker", building_id = b.id}))
		row.add_child(minus)
		var count := Label.new()
		row.add_child(count)
		var plus := _button("+", false)
		plus.pressed.connect(host.submit.bind({type = &"AssignWorker", building_id = b.id}))
		row.add_child(plus)
		_list.add_child(row)
		_rows[b.id] = {name = name_label, count = count, minus = minus, plus = plus}


func _update_texts() -> void:
	var world := host.world
	var town := world.first_town()
	var idle := town.idle_count(world)
	_idle.text = "Idle %d" % idle
	_auto.set_pressed_no_signal(town.auto_fill)
	_warning.visible = idle == 0 and town.blueprint_count(world) > 0
	for bid: int in _rows:
		var b: Building = world.buildings.get(bid)
		if b == null:
			continue
		var row: Dictionary = _rows[bid]
		var slots := (b.def().get_component(WorkplaceComponent) as WorkplaceComponent).slots
		(row.name as Label).text = b.def().display_name + ("" if JobSystem.has_work(world, b) else " (!)")
		(row.count as Label).text = "%d/%d" % [b.workers.size(), slots]
		(row.minus as Button).disabled = b.workers.is_empty()
		(row.plus as Button).disabled = b.workers.size() >= slots or idle == 0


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
