class_name TitleMenu
extends Control
## Title screen menu (M15): ribbon title with a gentle bob, then Continue (the newest save;
## hidden without one), New game (a tested map), Load game (quick save and autosave, empty
## ones disabled), Settings, Support the developer (hidden while SUPPORT_URL is empty), Quit
## (not on web). Version bottom-left, credits bottom-right. Up/Down + Enter work; Esc closes
## the Load list. Scene changes and the link go through callables so tests can catch them.

const GAME_SCENE := "res://scenes/main.tscn"
## Where "Support the developer" points. Empty hides the button (no page set up yet).
const SUPPORT_URL := ""
const BOB_PIXELS := 2.0
const BOB_SECONDS := 3.0
const FADE_SECONDS := 0.4

@export var settings_panel: SettingsPanel

var change_scene: Callable = func(path: String) -> void: get_tree().change_scene_to_file(path)
var open_url: Callable = func(url: String) -> void: OS.shell_open(url)
var support_url := SUPPORT_URL
var is_web := OS.has_feature("web")

var _t := 0.0

@onready var _column: VBoxContainer = %Column
@onready var _title: Label = %Title
@onready var _main: VBoxContainer = %Main
@onready var _slots: VBoxContainer = %Slots
@onready var _continue: Button = %Continue
@onready var _new: Button = %NewGame
@onready var _load: Button = %LoadGame
@onready var _settings: Button = %Settings
@onready var _support: Button = %Support
@onready var _quit: Button = %Quit
@onready var _quick: Button = %Quick
@onready var _auto: Button = %Auto
@onready var _back: Button = %Back


func _ready() -> void:
	(%VersionLabel as Label).text = "v%s" % ProjectSettings.get_setting("application/config/version", "dev")
	_continue.pressed.connect(func() -> void: start_load(GameStart.newest_slot()))
	_new.pressed.connect(func() -> void: start_new(GameStart.random_seed()))
	_load.pressed.connect(show_slots)
	_settings.pressed.connect(func() -> void:
		visible = false
		settings_panel.open(self))
	_support.pressed.connect(func() -> void: open_url.call(support_url))
	_quit.pressed.connect(func() -> void: get_tree().quit())
	_quick.pressed.connect(func() -> void: start_load(SaveService.QUICK))
	_auto.pressed.connect(func() -> void: start_load(SaveService.AUTOSAVE))
	_back.pressed.connect(show_main)
	_column.modulate.a = 0.0
	create_tween().tween_property(_column, "modulate:a", 1.0, FADE_SECONDS)
	open()


## Shown again (start, or back from Settings).
func open() -> void:
	visible = true
	show_main()


func refresh() -> void:
	var newest := GameStart.newest_slot()
	_continue.visible = newest != ""
	if newest != "":
		_continue.text = "Continue (%s)" % SaveService.describe(newest)
	_support.visible = support_url != ""
	_quit.visible = not is_web
	for pair: Array in [[_quick, SaveService.QUICK, "Quick save"], [_auto, SaveService.AUTOSAVE, "Autosave"]]:
		var b: Button = pair[0]
		b.text = "%s: %s" % [pair[2], SaveService.describe(pair[1])]
		b.disabled = SaveGame.read(pair[1]).is_empty()


func show_main() -> void:
	refresh()
	_slots.visible = false
	_main.visible = true
	_first_visible(_main).grab_focus.call_deferred()


func show_slots() -> void:
	refresh()
	_main.visible = false
	_slots.visible = true
	_first_visible(_slots, true).grab_focus.call_deferred()


func start_new(map_seed: int) -> void:
	GameStart.new_game(map_seed)
	change_scene.call(GAME_SCENE)


func start_load(slot: String) -> void:
	if slot == "":
		return
	GameStart.load_slot(slot)
	change_scene.call(GAME_SCENE)


func _first_visible(box: Container, enabled_only := false) -> Button:
	for c in box.get_children():
		if c is Button and (c as Button).visible and not (enabled_only and (c as Button).disabled):
			return c
	return _back if box == _slots else _new


func _unhandled_input(event: InputEvent) -> void:
	if visible and _slots.visible and event.is_action_pressed(&"ui_cancel"):
		show_main()
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	_t += delta
	_title.position.y = round(sin(_t * TAU / BOB_SECONDS) * BOB_PIXELS)
