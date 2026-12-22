class_name Toasts
extends VBoxContainer
## Short notices from events (arrivals, departures, completions, goals, warnings).
## The same notice repeated while visible becomes "(x2)". Read-only.
## Kind picks the pill: INFO slate, WARN red (both with light text), GOOD cream (dark text).

enum Kind { INFO, WARN, GOOD }

const LIFETIME := 4.0
const MAX_TOASTS := 4
const PANEL_STYLE := {Kind.INFO: &"ToastPanel", Kind.WARN: &"ToastWarn", Kind.GOOD: &"ToastGood"}
const LABEL_STYLE := {Kind.INFO: &"HudLabel", Kind.WARN: &"HudLabel", Kind.GOOD: &"Label"}
const LEAVE_REASON := {&"hungry": "hungry", &"thirsty": "thirsty", &"homeless": "no home"}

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
			show_toast("%s left (%s)" % [ev.name, LEAVE_REASON.get(ev.reason, String(ev.reason))], Kind.WARN)
		&"WorkerHungry":
			show_toast("Villagers went hungry", Kind.WARN)
		&"WorkerThirsty":
			show_toast("Villagers went thirsty", Kind.WARN)
		&"BuildingCompleted":
			var b: Building = world.buildings.get(ev.building_id)
			if b != null:
				show_toast("%s built" % b.def().display_name)
		&"AnimalBorn":
			var pen := _pen_animal(world, ev.building_id)
			if pen != null:
				show_toast(pen.birth_text, Kind.GOOD)
		&"PenThirsty":
			var pen := _pen_animal(world, ev.building_id)
			if pen != null:
				show_toast("The %s are thirsty" % pen.plural.to_lower(), Kind.WARN)
		&"AnimalLost":
			var pen := _pen_animal(world, ev.building_id)
			if pen != null:
				show_toast("A %s died of thirst" % pen.display_name.to_lower(), Kind.WARN)
		&"GoalCompleted":
			var i := GoalSystem.index_of(ev.step)
			if i >= 0:
				show_toast("Goal done: %s" % GoalSystem.STEPS[i].title, Kind.GOOD)
		&"ItemsDropped":
			if world.day != _storage_full_day:
				_storage_full_day = world.day
				show_toast("Storage full", Kind.WARN)
		&"BlueprintPlaced", &"DayStarted":
			var town := world.first_town()
			if town.blueprint_count(world) > 0 and town.idle_count(world) == 0:
				show_toast("No builders free", Kind.WARN)


static func _pen_animal(world: WorldState, building_id: int) -> AnimalDef:
	var b: Building = world.buildings.get(building_id)
	var pen := b.def().get_component(AnimalPenComponent) as AnimalPenComponent if b != null else null
	return Defs.animal(pen.animal) if pen != null else null


func show_toast(text: String, kind: Kind = Kind.INFO) -> void:
	for t in _toasts:
		if t.text == text:
			t.count += 1
			t.ttl = LIFETIME
			(t.label as Label).text = "%s (x%d)" % [text, t.count]
			return
	if _toasts.size() >= MAX_TOASTS:
		(_toasts.pop_front().panel as Node).queue_free()
	var panel := PanelContainer.new()
	panel.theme_type_variation = PANEL_STYLE[kind]
	panel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var label := Label.new()
	label.text = text
	label.theme_type_variation = LABEL_STYLE[kind]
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
