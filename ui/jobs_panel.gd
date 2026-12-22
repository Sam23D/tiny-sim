class_name JobsPanel
extends PanelContainer
## Workplaces with [-] filled/slots [+] and the idle count. J toggles. Sends Assign/Unassign.

@export var host: LocalHost

var _dirty := true

@onready var _rows: VBoxContainer = %Rows
@onready var _idle: Label = %Idle


func _ready() -> void:
	host.event_emitted.connect(_on_event)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"toggle_jobs"):
		visible = not visible
		get_viewport().set_input_as_handled()


func _on_event(ev: Dictionary) -> void:
	match ev.type:
		&"WorldCreated", &"BuildingPlaced", &"WorkerArrived", &"WorkerAssigned", &"WorkerUnassigned", \
				&"NodeHarvested", &"NodeStageChanged":
			_dirty = true


func _process(_delta: float) -> void:
	if _dirty and host.world != null:
		_dirty = false
		_rebuild()


func _rebuild() -> void:
	var world := host.world
	var town := world.first_town()
	_idle.text = "Idle %d" % town.idle_count(world)
	for child in _rows.get_children():
		child.queue_free()
	for bid in town.building_ids:
		var b: Building = world.buildings[bid]
		var workplace := b.def().get_component(WorkplaceComponent) as WorkplaceComponent
		if workplace == null or b.state != Building.State.COMPLETE:
			continue
		var row := HBoxContainer.new()
		var name_label := Label.new()
		name_label.text = b.def().display_name + ("" if GatherSystem.has_targets(world, b) else " (!)")
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(name_label)
		row.add_child(_button("-", {type = &"UnassignWorker", building_id = b.id}, b.workers.is_empty()))
		var count := Label.new()
		count.text = "%d/%d" % [b.workers.size(), workplace.slots]
		row.add_child(count)
		row.add_child(_button("+", {type = &"AssignWorker", building_id = b.id}, b.workers.size() >= workplace.slots))
		_rows.add_child(row)


func _button(text: String, cmd: Dictionary, disabled: bool) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.disabled = disabled
	button.custom_minimum_size = Vector2(9, 0)
	button.pressed.connect(host.submit.bind(cmd))
	return button
