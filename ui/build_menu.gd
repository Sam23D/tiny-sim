class_name BuildMenu
extends PanelContainer
## Bottom bar: one button per buildable def plus Field and Demolish tools. B toggles it.
## Shows cost on hover and the active tool's hint. Talks to ToolController only.

## [def id, label] in menu order. Full names fit at 640x360.
const ENTRIES := [
	[&"house", "House"], [&"woodcutter", "Woodcutter"], [&"forager", "Forager"], [&"quarry", "Quarry"],
	[&"farmhouse", "Farmhouse"], [&"storehouse", "Storehouse"],
]

@export var host: LocalHost
@export var tools: ToolController

var _buttons: Dictionary = {}  # def id -> Button
var _hovered: StringName = &""
var _group := ButtonGroup.new()

@onready var _row: HBoxContainer = %Row
@onready var _hint: Label = %Hint


func _ready() -> void:
	_group.allow_unpress = true
	for entry in ENTRIES:
		var def_id: StringName = entry[0]
		var b := _make_button(entry[1])
		b.pressed.connect(func() -> void: tools.set_mode(ToolController.Mode.PLACE, def_id))
		b.mouse_entered.connect(func() -> void: _hovered = def_id)
		b.mouse_exited.connect(func() -> void: _hovered = &"")
		_buttons[def_id] = b
	var field := _make_button("Field")
	field.pressed.connect(func() -> void: tools.set_mode(ToolController.Mode.FIELD))
	_buttons[&"_field"] = field
	var demolish := _make_button("Demolish")
	demolish.pressed.connect(func() -> void: tools.set_mode(ToolController.Mode.DEMOLISH))
	_buttons[&"_demolish"] = demolish
	tools.mode_changed.connect(_on_mode_changed)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"tool_build"):
		visible = not visible
		get_viewport().set_input_as_handled()


func _process(_delta: float) -> void:
	if host.world == null:
		return
	var town := host.world.first_town()
	for entry in ENTRIES:
		var def_id: StringName = entry[0]
		(_buttons[def_id] as Button).disabled = not town.can_afford(Defs.building(def_id).cost)
	if _hovered != &"":
		_hint.text = _describe(Defs.building(_hovered))
	elif tools.mode == ToolController.Mode.PLACE:
		_hint.text = tools.hint if tools.hint != "" else _describe(Defs.building(tools.def_id))
	else:
		_hint.text = tools.hint


func _on_mode_changed(mode: ToolController.Mode, def_id: StringName) -> void:
	var key: StringName = def_id
	if mode == ToolController.Mode.FIELD:
		key = &"_field"
	elif mode == ToolController.Mode.DEMOLISH:
		key = &"_demolish"
	for k: StringName in _buttons:
		(_buttons[k] as Button).set_pressed_no_signal(k == key and mode != ToolController.Mode.SELECT)


func _make_button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.toggle_mode = true
	b.button_group = _group
	b.focus_mode = Control.FOCUS_NONE
	_row.add_child(b)
	return b


static func _describe(def: BuildingDef) -> String:
	var parts := PackedStringArray()
	for item: StringName in def.cost:
		parts.append("%d %s" % [def.cost[item], Defs.item(item).display_name.to_lower()])
	return "%s: %s" % [def.display_name, ", ".join(parts)]
