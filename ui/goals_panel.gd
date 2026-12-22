class_name GoalsPanel
extends PanelContainer
## The current goal step with progress. G toggles. Read-only.

@export var host: LocalHost

var _row: Label
var _dirty := true

@onready var _list: VBoxContainer = %Rows


func _ready() -> void:
	_row = Label.new()
	_row.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_list.add_child(_row)
	host.event_emitted.connect(func(_ev: Dictionary) -> void: _dirty = true)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"toggle_goals"):
		visible = not visible
		get_viewport().set_input_as_handled()


func _process(_delta: float) -> void:
	if not _dirty or host.world == null:
		return
	_dirty = false
	var world := host.world
	var town := world.first_town()
	var step := GoalSystem.current(town)
	if step.is_empty():
		_row.text = "Hamlet founded"
		return
	_row.text = "%s %d/%d" % [step.title, mini(GoalSystem.progress(world, town, step), step.target), step.target]
	_row.tooltip_text = step.hint
