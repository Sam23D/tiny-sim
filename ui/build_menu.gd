class_name BuildMenu
extends PanelContainer
## Bottom bar: Build (opens the blueprint menu), Field and Demolish, plus the active tool's hint.
## Buildings themselves live in BlueprintMenu. Talks to ToolController only.

@export var host: LocalHost
@export var tools: ToolController
@export var blueprints: BlueprintMenu

var _build: Button
var _tool_buttons: Dictionary = {}  # ToolController.Mode -> Button
var _group := ButtonGroup.new()

@onready var _row: HBoxContainer = %Row
@onready var _hint: Label = %Hint


func _ready() -> void:
	_group.allow_unpress = true
	_build = Button.new()
	_build.text = "Build"
	_build.toggle_mode = true
	_build.focus_mode = Control.FOCUS_NONE
	_build.pressed.connect(func() -> void: blueprints.toggle())
	_build.add_to_group(&"opens_blueprints")  # clicking it toggles, not click-outside
	_row.add_child(_build)
	blueprints.visibility_changed.connect(func() -> void: _build.set_pressed_no_signal(blueprints.visible))
	var field := _make_tool_button("Field")
	field.pressed.connect(func() -> void: tools.set_mode(ToolController.Mode.FIELD))
	_tool_buttons[ToolController.Mode.FIELD] = field
	var demolish := _make_tool_button("Demolish")
	demolish.pressed.connect(func() -> void: tools.set_mode(ToolController.Mode.DEMOLISH))
	_tool_buttons[ToolController.Mode.DEMOLISH] = demolish
	tools.mode_changed.connect(_on_mode_changed)


## The Build button, for tests and tools.
func build_button() -> Button:
	return _build


func _process(_delta: float) -> void:
	if tools.mode == ToolController.Mode.PLACE and Defs.buildings.has(tools.def_id):
		_hint.text = tools.hint if tools.hint != "" else BlueprintMenu.describe_cost(Defs.building(tools.def_id))
	else:
		_hint.text = tools.hint


func _on_mode_changed(mode: ToolController.Mode, _def_id: StringName) -> void:
	for m: ToolController.Mode in _tool_buttons:
		(_tool_buttons[m] as Button).set_pressed_no_signal(m == mode)


func _make_tool_button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.toggle_mode = true
	b.button_group = _group
	b.focus_mode = Control.FOCUS_NONE
	_row.add_child(b)
	return b
