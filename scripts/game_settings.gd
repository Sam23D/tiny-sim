class_name GameSettings
extends Node
## Player settings in user://settings.cfg: window scale, fullscreen, volume, key bindings, and
## rule tips (on/off and which first-time tips were seen, M14) and villager emotes (M22). Headless runs (tests) use
## user://settings_headless.cfg so they never mark the player's tips as seen.
## Rebinding replaces an action's first key and keeps any others (e.g. arrows next to WASD).

signal changed

## [action, label] pairs the settings panel lists.
const REMAPPABLE := [
	[&"speed_toggle_pause", "Pause"], [&"speed_1", "Speed 1x"], [&"speed_2", "Speed 2x"], [&"speed_3", "Speed 4x"],
	[&"tool_build", "Build menu"], [&"tool_field", "Field tool"], [&"tool_storage", "Storage tool"], [&"tool_demolish", "Demolish"], [&"tool_move", "Move hut"],
	[&"toggle_jobs", "Jobs panel"], [&"toggle_goals", "Goals panel"], [&"toggle_menu", "Menu"],
	[&"quick_save", "Quick save"], [&"quick_load", "Quick load"],
	[&"cam_up", "Pan up"], [&"cam_down", "Pan down"], [&"cam_left", "Pan left"], [&"cam_right", "Pan right"],
]
const SCALES := [1, 2, 3, 4]
## Villager emotes (M22): every bubble, only problems, or none.
const EMOTE_MODES: Array[StringName] = [&"all", &"problems", &"off"]
const BASE_SIZE := Vector2i(640, 360)
## Window scales saved before this width (320x180 base) are halved on load.
const OLD_BASE_WIDTH := 320

@export var path := "user://settings.cfg"

var window_scale := 2
var fullscreen := false
var volume := 0.8
var keys: Dictionary = {}  # action -> physical keycode overriding the project default
var tips_on := true
var seen_tips: Dictionary = {}  # rule id (String) -> true
var emotes: StringName = &"all"
var _defaults: Dictionary = {}  # action -> project default physical keycode


func _ready() -> void:
	if DisplayServer.get_name() == "headless" and path == "user://settings.cfg":
		path = "user://settings_headless.cfg"
	for pair in REMAPPABLE:
		_defaults[pair[0]] = _first_key(pair[0])
	load_file()
	apply()


func set_window_scale(value: int) -> void:
	window_scale = clampi(value, SCALES[0], SCALES.back())
	_commit()


func set_fullscreen(on: bool) -> void:
	fullscreen = on
	if OS.has_feature("web"):
		# Browsers only allow fullscreen from a click, so it is applied here, never at startup.
		get_window().mode = Window.MODE_FULLSCREEN if on else Window.MODE_WINDOWED
	_commit()


func set_volume(value: float) -> void:
	volume = clampf(value, 0.0, 1.0)
	_commit()


func rebind(action: StringName, physical_keycode: Key) -> void:
	keys[action] = physical_keycode
	_commit()


func reset_keys() -> void:
	keys.clear()
	for action: StringName in _defaults:
		_set_first_key(action, _defaults[action])
	_commit()


## Tips change no display state, so they save without apply() (which would re-centre the window).
func set_tips(on: bool) -> void:
	tips_on = on
	save_file()
	changed.emit()


## Next emote mode (All -> Problems -> Off -> All). No display state: saves without apply().
func cycle_emotes() -> void:
	emotes = EMOTE_MODES[(EMOTE_MODES.find(emotes) + 1) % EMOTE_MODES.size()]
	save_file()
	changed.emit()


func mark_tip_seen(id: StringName) -> void:
	seen_tips[String(id)] = true
	save_file()


func tip_seen(id: StringName) -> bool:
	return seen_tips.has(String(id))


func reset_tips() -> void:
	seen_tips.clear()
	save_file()
	changed.emit()


func key_label(action: StringName) -> String:
	var key: int = _first_key(action)
	return OS.get_keycode_string(key) if key != KEY_NONE else "-"


func apply() -> void:
	for action: StringName in keys:
		_set_first_key(action, keys[action])
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(volume, 0.0001)))
	# Headless runs, the editor's embedded game view and the browser canvas size themselves.
	if DisplayServer.get_name() == "headless" or Engine.is_embedded_in_editor() or OS.has_feature("web"):
		return
	var window := get_window()
	if window == null:
		return
	if fullscreen:
		window.mode = Window.MODE_FULLSCREEN
	else:
		window.mode = Window.MODE_WINDOWED
		window.size = BASE_SIZE * window_scale
		window.move_to_center()


func load_file() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(path) != OK:
		return
	var scale: int = int(cfg.get_value("display", "window_scale", window_scale))
	var base_width: int = int(cfg.get_value("display", "base_width", OLD_BASE_WIDTH))
	if base_width == OLD_BASE_WIDTH and cfg.has_section_key("display", "window_scale"):
		scale = maxi(1, ceili(scale / 2.0))  # saved against the old 320x180 base
	window_scale = clampi(scale, SCALES[0], SCALES.back())
	fullscreen = cfg.get_value("display", "fullscreen", fullscreen)
	volume = cfg.get_value("audio", "volume", volume)
	tips_on = bool(cfg.get_value("tips", "on", true))
	var mode := StringName(str(cfg.get_value("emotes", "mode", "all")))
	emotes = mode if EMOTE_MODES.has(mode) else &"all"
	seen_tips.clear()
	for id in cfg.get_value("tips", "seen", []):
		seen_tips[String(id)] = true
	keys.clear()
	if cfg.has_section("keys"):
		for action in cfg.get_section_keys("keys"):
			keys[StringName(action)] = int(cfg.get_value("keys", action))


func save_file() -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var cfg := ConfigFile.new()
	cfg.set_value("display", "base_width", BASE_SIZE.x)
	cfg.set_value("display", "window_scale", window_scale)
	cfg.set_value("display", "fullscreen", fullscreen)
	cfg.set_value("audio", "volume", volume)
	for action: StringName in keys:
		cfg.set_value("keys", String(action), keys[action])
	cfg.set_value("tips", "on", tips_on)
	cfg.set_value("tips", "seen", seen_tips.keys())
	cfg.set_value("emotes", "mode", String(emotes))
	cfg.save(path)


func _commit() -> void:
	apply()
	save_file()
	changed.emit()


func _first_key(action: StringName) -> int:
	if not InputMap.has_action(action):
		return KEY_NONE
	for ev in InputMap.action_get_events(action):
		if ev is InputEventKey:
			var key := ev as InputEventKey
			return key.physical_keycode if key.physical_keycode != KEY_NONE else key.keycode
	return KEY_NONE


## Replaces the first key event in place, so the action's other events keep their order.
func _set_first_key(action: StringName, physical_keycode: int) -> void:
	if not InputMap.has_action(action):
		return
	var events := InputMap.action_get_events(action)
	var replacement := InputEventKey.new()
	replacement.physical_keycode = physical_keycode as Key
	var index := events.find_custom(func(ev: InputEvent) -> bool: return ev is InputEventKey)
	if index < 0:
		events.append(replacement)
	else:
		events[index] = replacement
	InputMap.action_erase_events(action)
	for ev in events:
		InputMap.action_add_event(action, ev)
