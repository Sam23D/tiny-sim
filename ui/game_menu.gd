class_name GameMenu
extends PanelContainer
## Pause menu (F10 or the = button): resume, save, load, settings, restart, quit. ×, Esc or a
## click outside resumes.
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
	MenuChrome.add_close_button($Box/Title, close)


func toggle() -> void:
	if visible:
		close()
	else:
		open()


func open() -> void:
	if not visible and not settings_panel.visible:
		_resume_speed = host.world.speed if host.world.speed > 0 else _resume_speed
		host.submit({type = &"SetSpeed", multiplier = 0})
	_refresh()
	visible = true


func close() -> void:
	visible = false
	host.submit({type = &"SetSpeed", multiplier = _resume_speed})


## After load/restart the new world's own speed applies.
func _close_keep_speed() -> void:
	visible = false


func _refresh() -> void:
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
