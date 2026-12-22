class_name TopBar
extends PanelContainer
## Day, day-progress bar, speed buttons and town stock. Reads events; sends SetSpeed commands.

signal menu_pressed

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
	%Menu.add_to_group(&"opens_game_menu")  # clicking it toggles, not click-outside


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
	var pop := town.worker_ids.size()
	var water := town.amount(&"water")
	_stock.text = "Pop %d  Wood %d  Stone %d  Food %d  Water %d  %d/%d" % [pop,
		town.amount(&"wood"), town.amount(&"stone"), town.food(), water, town.used(), town.capacity]
	var homeless := town.homeless_count(world)
	var hungry := 0
	var thirsty := 0
	for wid in town.worker_ids:
		var w: Worker = world.workers[wid]
		if w.hunger_days > 0:
			hungry += 1
		if w.thirst_days > 0:
			thirsty += 1
	var idle := town.idle_count(world)
	var animals_drink := RanchSystem.daily_water(world, town)
	var troughs := 0
	for bid in town.building_ids:
		troughs += (world.buildings[bid] as Building).trough
	var animals_line := "\nAnimals drink %d a day (troughs hold %d)" % [animals_drink, troughs] if animals_drink > 0 else ""
	_stock.tooltip_text = "Villagers: %d assigned, %d idle, %d homeless, %d hungry, %d thirsty\nFood: berries %d, carrots %d, eggs %d, milk %d\nWater: %d (%d drink at dawn)%s\nFree beds: %d%s" % [
		pop - idle, idle, homeless, hungry, thirsty, town.amount(&"berries"), town.amount(&"carrot"), town.amount(&"egg"),
		town.amount(&"milk"), water, pop, animals_line, town.free_beds(world), "\nNight: workers sleep" if world.is_night() else ""]
	# Gold when someone already suffers, or when tomorrow's dawn won't have water for everyone
	# (villagers from storage; animals from troughs, refilled from storage).
	var warn := homeless > 0 or hungry > 0 or thirsty > 0 or water < pop or water + troughs < pop + animals_drink
	_stock.theme_type_variation = &"HudWarn" if warn else &"HudLabel"
