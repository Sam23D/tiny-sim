class_name SettingsPanel
extends PanelContainer
## Window scale, fullscreen, volume, rule tips, villager emotes (M22) and key bindings. Click a key, then press the new one
## (Esc cancels). Back, ×, Esc or a click outside returns to the menu that opened it.

@export var settings: GameSettings

const EMOTE_LABELS := {&"all": "All", &"problems": "Problems", &"off": "Off"}

var _back_to: Control
var _listening: StringName = &""
var _key_buttons: Dictionary = {}  # action -> Button

@onready var _scale: Button = %Scale
@onready var _fullscreen: Button = %Fullscreen
@onready var _volume: Button = %Volume
@onready var _tips_on: Button = %TipsOn
@onready var _tips_reset: Button = %TipsReset
@onready var _emotes: Button = %Emotes
@onready var _keys: VBoxContainer = %Keys
@onready var _reset: Button = %Reset
@onready var _back: Button = %Back


func _ready() -> void:
	visible = false
	_scale.visible = not OS.has_feature("web")
	_scale.pressed.connect(func() -> void:
		var i := GameSettings.SCALES.find(settings.window_scale)
		settings.set_window_scale(GameSettings.SCALES[(i + 1) % GameSettings.SCALES.size()]))
	_fullscreen.pressed.connect(func() -> void: settings.set_fullscreen(not settings.fullscreen))
	_volume.pressed.connect(func() -> void:
		settings.set_volume(0.0 if settings.volume >= 0.99 else snappedf(settings.volume + 0.2, 0.2)))
	_reset.pressed.connect(settings.reset_keys)
	_tips_on.pressed.connect(func() -> void: settings.set_tips(not settings.tips_on))
	_tips_reset.pressed.connect(settings.reset_tips)
	_emotes.pressed.connect(settings.cycle_emotes)
	_back.pressed.connect(close)
	for pair in GameSettings.REMAPPABLE:
		var row := HBoxContainer.new()
		var label := Label.new()
		label.text = pair[1]
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(label)
		var button := Button.new()
		button.focus_mode = Control.FOCUS_NONE
		button.custom_minimum_size = Vector2(40, 0)
		button.pressed.connect(_listen.bind(pair[0]))
		row.add_child(button)
		_keys.add_child(row)
		_key_buttons[pair[0]] = button
	settings.changed.connect(_refresh)
	MenuChrome.add_close_button($Box/Title, close)


func open(back_to: Control) -> void:
	_back_to = back_to
	_refresh()
	visible = true


func close() -> void:
	_listening = &""
	visible = false
	if _back_to:
		_back_to.open()


func _listen(action: StringName) -> void:
	_listening = action
	_refresh()


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if _listening != &"" and event is InputEventKey and event.pressed and not event.echo:
		var key := event as InputEventKey
		if key.keycode != KEY_ESCAPE:
			settings.rebind(_listening, key.physical_keycode)
		_listening = &""
		_refresh()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed(&"tool_cancel") or MenuChrome.is_outside_press(self, event):
		close()  # back to the menu that opened it, like Back
		get_viewport().set_input_as_handled()


func _refresh() -> void:
	_scale.text = "Window %dx" % settings.window_scale
	_fullscreen.text = "Fullscreen: %s" % ("on" if settings.fullscreen else "off")
	_volume.text = "Volume %d%%" % roundi(settings.volume * 100)
	_tips_on.text = "Rule tips: %s" % ("on" if settings.tips_on else "off")
	_tips_reset.disabled = settings.seen_tips.is_empty()
	_emotes.text = "Villager emotes: %s" % EMOTE_LABELS[settings.emotes]
	for action: StringName in _key_buttons:
		(_key_buttons[action] as Button).text = "..." if action == _listening else settings.key_label(action)
