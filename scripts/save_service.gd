class_name SaveService
extends Node
## Writes and reads save slots (SaveGame.saves_dir()/<slot>.json). Autosaves at every dawn;
## F5 quick-saves, F9 quick-loads. Talks to the host only through save_state/load_state.

const AUTOSAVE := "autosave"
const QUICK := "quick"

@export var host: LocalHost
@export var toasts: Toasts
@export var autosave_enabled := true

## Day of the last save written or loaded in this game (-1: none yet). The pause menu's Main
## menu asks before leaving when this is older than today.
var last_saved_day := -1


func _ready() -> void:
	host.event_emitted.connect(_on_event)
	if OS.has_feature("web") and not OS.is_userfs_persistent():
		_toast.call_deferred("Saves won't persist in this browser mode")


func _on_event(ev: Dictionary) -> void:
	if ev.type == &"WorldCreated":
		last_saved_day = -1
	if ev.type == &"DayStarted" and autosave_enabled and not host.world.first_town().lost:
		if save(AUTOSAVE):
			_toast("Autosaved")


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"quick_save"):
		quick_save()
	elif event.is_action_pressed(&"quick_load"):
		load_slot(QUICK)
	else:
		return
	get_viewport().set_input_as_handled()


func quick_save() -> bool:
	var ok := save(QUICK)
	if ok:
		_toast("Saved (day %d)" % host.world.day)
	return ok


func save(slot: String) -> bool:
	var err := SaveGame.write(slot, host.save_state())
	if err != OK:
		_toast("Save failed (%s)" % error_string(err))
	else:
		last_saved_day = host.world.day
	return err == OK


func load_slot(slot: String) -> bool:
	var data := SaveGame.read(slot)
	if data.is_empty():
		_toast("No save in that slot")
		return false
	if not host.load_state(data):
		_toast("Save is from another version")
		return false
	_toast("Loaded day %d" % host.world.day)
	last_saved_day = host.world.day
	return true


## "Day 5, 8 villagers" or "empty", for menus.
static func describe(slot: String) -> String:
	var data := SaveGame.read(slot)
	if data.is_empty():
		return "empty"
	var pop := 0
	for t: Dictionary in data.get("towns", []):
		pop += (t.get("worker_ids", []) as Array).size()
	return "day %d, %d villagers" % [int(data.get("day", 0)), pop]


func _toast(text: String) -> void:
	if toasts:
		toasts.show_toast(text)
