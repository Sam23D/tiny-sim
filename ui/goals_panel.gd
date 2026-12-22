class_name GoalsPanel
extends PanelContainer
## The four MVP goals with progress. G toggles. Read-only.

## Short row labels, same order as GoalSystem.GOALS.
const LABELS := ["Houses", "Fields harvested", "Villagers", "Food at dawn"]
const DONE := Color(0.55, 0.95, 0.5)

@export var host: LocalHost

var _rows: Array[Label] = []
var _dirty := true

@onready var _list: VBoxContainer = %Rows


func _ready() -> void:
	for i in GoalSystem.GOALS.size():
		var label := Label.new()
		label.mouse_filter = Control.MOUSE_FILTER_PASS
		label.tooltip_text = "%s: %s" % [GoalSystem.GOALS[i].title, GoalSystem.GOALS[i].hint]
		_list.add_child(label)
		_rows.append(label)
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
	for i in _rows.size():
		var goal: Dictionary = GoalSystem.GOALS[i]
		var done := town.goals.has(goal.id)
		var target: int = goal.target
		var value: int = target if done else mini(GoalSystem.progress(world, town, goal), target)
		_rows[i].text = "%s %d/%d" % [LABELS[i], value, target]
		_rows[i].modulate = DONE if done else Color.WHITE
