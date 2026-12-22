class_name TopBar
extends PanelContainer
## Day, day-progress bar, speed buttons and town stock. Reads events; sends SetSpeed commands.

signal menu_pressed

const WARN := Color(1, 0.7, 0.45)

@export var host: LocalHost

var _dirty := true

@onready var _day: Label = %Day
@onready var _clock: ProgressBar = %Clock
@onready var _stock: Label = %Stock
@onready var _speed_buttons: Dictionary = {0: %Pause, 1: %Speed1, 2: %Speed2, 4: %Speed4}


func _ready() -> void:
	host.event_emitted.connect(_on_event)
	for multiplier: int in _speed_buttons:
		var button: Button = _speed_buttons[multiplier]
		button.pressed.connect(host.submit.bind({type = &"SetSpeed", multiplier = multiplier}))
	%Menu.pressed.connect(menu_pressed.emit)


func _on_event(_ev: Dictionary) -> void:
	_dirty = true


func _process(_delta: float) -> void:
	if _dirty and host.world != null:
		_dirty = false
		_refresh()


func _refresh() -> void:
	var world := host.world
	_day.text = "Day %d" % world.day
	_clock.value = float(world.time_of_day()) / world.ticks_per_day
	for multiplier: int in _speed_buttons:
		(_speed_buttons[multiplier] as Button).set_pressed_no_signal(multiplier == world.speed)
	var town := world.first_town()
	_stock.text = "Pop %d  Wood %d  Stone %d  Food %d  %d/%d" % [town.worker_ids.size(),
		town.amount(&"wood"), town.amount(&"stone"), town.food(), town.used(), town.capacity]
	var homeless := town.homeless_count(world)
	var hungry := 0
	for wid in town.worker_ids:
		if (world.workers[wid] as Worker).hunger_days > 0:
			hungry += 1
	var pop := town.worker_ids.size()
	var idle := town.idle_count(world)
	_stock.tooltip_text = "Villagers: %d assigned, %d idle, %d homeless, %d hungry\nFood: berries %d, carrots %d\nFree beds: %d%s" % [
		pop - idle, idle, homeless, hungry, town.amount(&"berries"), town.amount(&"carrot"), town.free_beds(world),
		"\nNight: workers sleep" if world.is_night() else ""]
	_stock.modulate = WARN if homeless > 0 or hungry > 0 else Color.WHITE
