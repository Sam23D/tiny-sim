class_name Toasts
extends VBoxContainer
## Short notices from events (arrivals, departures, completions, goals, warnings).
## The same notice repeated while visible becomes "(x2)". Read-only.

const LIFETIME := 4.0
const MAX_TOASTS := 4
const WARN := Color(1, 0.7, 0.45)
const LEAVE_REASON := {&"hungry": "hungry", &"homeless": "no home"}

@export var host: LocalHost

var _toasts: Array[Dictionary] = []  # {text, count, ttl, panel, label}
var _storage_full_day := -1


func _ready() -> void:
	host.event_emitted.connect(_on_event)


func _on_event(ev: Dictionary) -> void:
	var world := host.world
	match ev.type:
		&"WorldCreated", &"WorldLoaded":
			for t in _toasts:
				(t.panel as Node).queue_free()
			_toasts.clear()
			_storage_full_day = -1
		&"WorkerArrived":
			if ev.tick > 0:
				show_toast("%s arrived" % ev.name)
		&"WorkerLeaving":
			show_toast("%s left (%s)" % [ev.name, LEAVE_REASON.get(ev.reason, String(ev.reason))], WARN)
		&"WorkerHungry":
			show_toast("Villagers went hungry", WARN)
		&"BuildingCompleted":
			var b: Building = world.buildings.get(ev.building_id)
			if b != null:
				show_toast("%s built" % b.def().display_name)
		&"GoalCompleted":
			for goal: Dictionary in GoalSystem.GOALS:
				if goal.id == ev.goal:
					show_toast("Goal: %s" % goal.title, Color(0.55, 0.95, 0.5))
		&"ItemsDropped":
			if world.day != _storage_full_day:
				_storage_full_day = world.day
				show_toast("Storage full", WARN)
		&"BlueprintPlaced", &"DayStarted":
			var town := world.first_town()
			if town.blueprint_count(world) > 0 and town.idle_count(world) == 0:
				show_toast("No builders free", WARN)


func show_toast(text: String, color: Color = Color.WHITE) -> void:
	for t in _toasts:
		if t.text == text:
			t.count += 1
			t.ttl = LIFETIME
			(t.label as Label).text = "%s (x%d)" % [text, t.count]
			return
	if _toasts.size() >= MAX_TOASTS:
		(_toasts.pop_front().panel as Node).queue_free()
	var panel := PanelContainer.new()
	var label := Label.new()
	label.text = text
	label.modulate = color
	panel.add_child(label)
	add_child(panel)
	_toasts.append({text = text, count = 1, ttl = LIFETIME, panel = panel, label = label})


func _process(delta: float) -> void:
	for i in range(_toasts.size() - 1, -1, -1):
		var t: Dictionary = _toasts[i]
		t.ttl -= delta
		(t.panel as Control).modulate.a = clampf(t.ttl, 0.0, 1.0)
		if t.ttl <= 0.0:
			(t.panel as Node).queue_free()
			_toasts.remove_at(i)
