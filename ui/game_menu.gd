class_name GameMenu
extends PanelContainer
## Pause menu (F10 or the = button): resume, save, load, settings, restart, main menu, quit.
## ×, Esc or a click outside resumes. Main menu asks first when the newest save is older than
## today in this game (progress would be lost), then calls `to_title` (main.gd's by default).
## Opening pauses the sim with SetSpeed and closing restores the previous speed.

@export var host: LocalHost
@export var saves: SaveService
@export var settings_panel: SettingsPanel

var _resume_speed := 1

@onready var _resume: Button = %Resume
@onready var _save: Button = %Save
@onready var _load: Button = %Load
@onready var _load_auto: Button = %LoadAuto
@onready var _settings: Button = %Settings
@onready var _restart: Button = %Restart
@onready var _quit: Button = %Quit
@onready var _main_menu: Button = %MainMenu
@onready var _confirm: Control = %Confirm

## Called to leave for the title screen. Tests replace it.
var to_title: Callable = func() -> void:
	var main := get_tree().current_scene
	if main != null and main.has_method(&"to_title"):
		main.to_title()


func _ready() -> void:
	visible = false
	_quit.visible = not OS.has_feature("web")
	%Version.text = "Tiny Hamlet v%s" % ProjectSettings.get_setting("application/config/version", "dev")
	_resume.pressed.connect(close)
	_save.pressed.connect(func() -> void:
		saves.quick_save()
		_refresh())
	_load.pressed.connect(func() -> void:
		if saves.load_slot(SaveService.QUICK):
			_close_keep_speed())
	_load_auto.pressed.connect(func() -> void:
		if saves.load_slot(SaveService.AUTOSAVE):
			_close_keep_speed())
	_settings.pressed.connect(func() -> void:
		hide()
		settings_panel.open(self))
	_restart.pressed.connect(func() -> void:
		host.new_game(host.world.map_seed)
		_close_keep_speed())
	_quit.pressed.connect(func() -> void: get_tree().quit())
	_main_menu.pressed.connect(func() -> void:
		if unsaved():
			_confirm.visible = true
		else:
			_leave())
	(%Leave as Button).pressed.connect(_leave)
	(%Stay as Button).pressed.connect(func() -> void: _confirm.visible = false)
	MenuChrome.add_close_button($Box/Title, close)


## True when this game hasn't been saved (or loaded) today. Saves from other games don't count.
func unsaved() -> bool:
	return saves.last_saved_day < host.world.day


func _leave() -> void:
	_confirm.visible = false
	to_title.call()


func toggle() -> void:
	if visible:
		close()
	else:
		open()


func open() -> void:
	if not visible and not settings_panel.visible:
		_resume_speed = host.world.speed if host.world.speed > 0 else _resume_speed
		host.submit({type = &"SetSpeed", multiplier = 0})
	_confirm.visible = false
	_refresh()
	visible = true


func close() -> void:
	visible = false
	host.submit({type = &"SetSpeed", multiplier = _resume_speed})


## After load/restart the new world's own speed applies.
func _close_keep_speed() -> void:
	visible = false


func _refresh() -> void:
	%Version.text = "Tiny Hamlet v%s, map %d" % [ProjectSettings.get_setting("application/config/version", "dev"), host.world.map_seed]
	_load.text = "Load save (%s)" % SaveService.describe(SaveService.QUICK)
	_load_auto.text = "Load autosave (%s)" % SaveService.describe(SaveService.AUTOSAVE)
	_load.disabled = _load.text.ends_with("(empty)")
	_load_auto.disabled = _load_auto.text.ends_with("(empty)")


func _input(event: InputEvent) -> void:
	# Modal: a press outside resumes, and never reaches the map or the bars.
	if MenuChrome.is_outside_press(self, event, &"opens_game_menu"):
		close()
		get_viewport().set_input_as_handled()
	elif visible and event.is_action_pressed(&"tool_cancel"):
		close()
		get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"toggle_menu"):
		toggle()
		get_viewport().set_input_as_handled()
