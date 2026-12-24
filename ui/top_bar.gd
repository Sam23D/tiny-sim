class_name TopBar
extends PanelContainer
## Day and season (M24), day-progress bar, speed buttons and town stock (Pop, then icon chips for wood, stone,
## food and water, then storage used/capacity). Reads events; sends SetSpeed commands.

signal menu_pressed

@export var host: LocalHost

var _dirty := true

@onready var _day: Label = %Day
@onready var _clock: ProgressBar = %Clock
@onready var _stock: Label = %Stock
@onready var _chips_box: HBoxContainer = %Chips
@onready var _cap: Label = %Cap
## Chip per shown good; food uses the berries icon and shows every food tagged good.
var _chips: Dictionary = {}  # &"wood", &"stone", &"food", &"water" -> HBoxContainer
@onready var _speed_buttons: Dictionary = {0: %Pause, 1: %Speed1, 2: %Speed2, 4: %Speed4}


func _ready() -> void:
	host.event_emitted.connect(_on_event)
	for multiplier: int in _speed_buttons:
		var button: Button = _speed_buttons[multiplier]
		button.pressed.connect(host.submit.bind({type = &"SetSpeed", multiplier = multiplier}))
	%Menu.pressed.connect(menu_pressed.emit)
	%Menu.add_to_group(&"opens_game_menu")  # clicking it toggles, not click-outside
	for key: StringName in [&"wood", &"stone", &"food", &"water"]:
		var chip := ItemIcons.chip(&"berries" if key == &"food" else key, 0, &"HudLabel")
		chip.name = "Chip_%s" % key
		_chips_box.add_child(chip)
		_chips[key] = chip
	(%CapIcon as TextureRect).texture = ItemIcons.crate()
	_day.mouse_filter = Control.MOUSE_FILTER_PASS  # season tooltip


func _on_event(_ev: Dictionary) -> void:
	_dirty = true


## Pop tooltip (M14): what a newcomer at dawn needs, checked against now. Nobody comes in winter.
static func arrival_line(world: WorldState, town: Town) -> String:
	if Calendar.is_winter(world.day + 1):
		var n := Calendar.days_until(world.day, &"spring")
		return "No newcomers in winter: spring in %d day%s" % [n, "" if n == 1 else "s"]
	var pop := town.worker_ids.size()
	var food_need := DaySystem.FOOD_PER_HEAD * pop
	var water_need := DaySystem.WATER_PER_HEAD * pop
	var beds := town.free_beds(world)
	var mark := func(ok: bool) -> String: return "ok" if ok else "short"
	var food := town.food() + HouseNeeds.pantry_food(world, town)
	var water := HouseNeeds.town_water(world, town)
	return "Newcomer at dawn needs: free bed %d (%s), food %d/%d (%s), water %d/%d (%s)" % [
		beds, mark.call(beds > 0), food, food_need, mark.call(food >= food_need),
		water, water_need, mark.call(water >= water_need)]


## "Mood 64: 2 newcomers a day (3 at mood 75), 1 unhappy" (M18).
static func mood_line(world: WorldState, town: Town) -> String:
	var mood := HouseNeeds.town_mood(world, town)
	var n := HouseNeeds.arrivals_for(mood)
	var line := "Mood %d: %d newcomer%s a day" % [roundi(mood), n, "" if n == 1 else "s"]
	var next := HouseNeeds.next_band(mood)
	if next >= 0:
		line += " (%d at mood %d)" % [n + 1, next]
	var unhappy := 0
	for wid in town.worker_ids:
		if (world.workers[wid] as Worker).mood < HouseNeeds.LEAVE_BELOW:
			unhappy += 1
	if unhappy > 0:
		line += ", %d unhappy" % unhappy
	return line


## "Day 23, Winter 2/7" (M24); just "Day 23" with the calendar off.
static func day_text(day: int) -> String:
	if not Calendar.enabled:
		return "Day %d" % day
	return "Day %d, %s %d/%d" % [day, Calendar.season_name(day), Calendar.day_of_season(day), Calendar.DAYS_PER_MONTH]


## Day label tooltip: the year, the season's day and how far off winter (or spring) is.
static func season_line(day: int) -> String:
	if not Calendar.enabled:
		return ""
	var line := "Year %d, %s: day %d of %d" % [Calendar.year(day), Calendar.season_name(day), Calendar.day_of_season(day),
		Calendar.DAYS_PER_MONTH]
	if Calendar.is_winter(day):
		var n := Calendar.days_until(day, &"spring")
		line += "\nSnow covers the land. Spring in %d day%s" % [n, "" if n == 1 else "s"]
	else:
		var n := Calendar.days_until(day, &"winter")
		line += "\nWinter in %d day%s" % [n, "" if n == 1 else "s"]
	return line + "\nA year: spring, summer, autumn and winter, %d days each" % Calendar.DAYS_PER_MONTH


## Autumn and winter (M26): what the rest of winter takes against what the town holds, e.g.
## "Winter needs: food 70/52 (1 a villager a day), firewood 28/30 (1 a house a night)". "" otherwise.
static func winter_line(world: WorldState, town: Town) -> String:
	var season := Calendar.season(world.day)
	if season != &"autumn" and season != &"winter":
		return ""
	var nights := Calendar.DAYS_PER_MONTH
	if season == &"winter":
		nights = Calendar.days_until(world.day, &"spring")
	var pop := town.worker_ids.size()
	var houses := 0
	var wood := town.amount(&"wood")
	for bid in town.building_ids:
		var b: Building = world.buildings[bid]
		if HouseNeeds.is_house(b) and not b.residents.is_empty():
			houses += 1
			wood += int(b.pantry.get(HouseNeeds.FUEL, 0))
	var food := town.food() + HouseNeeds.pantry_food(world, town)
	return "Winter needs: food %d/%d (1 a villager a day), firewood %d/%d (1 a house a night)" % [
		food, pop * nights, wood, houses * nights]


func _process(_delta: float) -> void:
	if _dirty and host.world != null:
		_dirty = false
		_refresh()


func _refresh() -> void:
	var world := host.world
	_day.text = day_text(world.day)
	_day.tooltip_text = season_line(world.day)
	_clock.value = float(world.time_of_day()) / world.ticks_per_day
	for multiplier: int in _speed_buttons:
		(_speed_buttons[multiplier] as Button).set_pressed_no_signal(multiplier == world.speed)
	var town := world.first_town()
	var pop := town.worker_ids.size()
	var water := town.amount(&"water")
	_stock.text = "Pop %d, mood %d" % [pop, roundi(HouseNeeds.town_mood(world, town))]
	var values := {&"wood": town.amount(&"wood"), &"stone": town.amount(&"stone"), &"food": town.food(), &"water": water}
	for key: StringName in _chips:
		(_chips[key].get_node("Amount") as Label).text = str(values[key])
	_cap.text = "%d/%d" % [town.used(), town.capacity]
	var full := town.empty_stacks == 0 or town.used() >= town.capacity * StorageList.WARN_AT
	_cap.theme_type_variation = &"HudWarn" if full else &"HudLabel"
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
	_stock.tooltip_text += "\n" + mood_line(world, town) + "\n" + arrival_line(world, town)
	var winter := winter_line(world, town)
	if winter != "":
		_stock.tooltip_text += "\n" + winter
	# Gold when someone already suffers, or when tomorrow's dawn won't have water for everyone
	# (villagers from storage; animals from troughs, refilled from storage).
	var warn := homeless > 0 or hungry > 0 or thirsty > 0 or water < pop or water + troughs < pop + animals_drink
	_stock.theme_type_variation = &"HudWarn" if warn else &"HudLabel"
	var water_short := water < pop or water + troughs < pop + animals_drink
	(_chips[&"water"].get_node("Amount") as Label).theme_type_variation = &"HudWarn" if water_short else &"HudLabel"
	(_chips[&"food"].get_node("Amount") as Label).theme_type_variation = &"HudWarn" if hungry > 0 or town.food() < pop else &"HudLabel"
	_chips[&"wood"].tooltip_text = "Wood %d" % values[&"wood"]
	_chips[&"stone"].tooltip_text = "Stone %d" % values[&"stone"]
	_chips[&"food"].tooltip_text = "Food %d: berries %d, carrots %d, eggs %d, milk %d (%d eaten at dawn)" % [town.food(),
		town.amount(&"berries"), town.amount(&"carrot"), town.amount(&"egg"), town.amount(&"milk"), pop]
	_chips[&"water"].tooltip_text = "Water %d (%d drink at dawn)%s" % [water, pop, animals_line]
	_cap.tooltip_text = "Storage %d/%d: %d stacks, %d empty (10 of one good each)\n%d yard squares, %d in storage buildings" % [
		town.used(), town.capacity, town.stacks, town.empty_stacks, town.squares, town.stacks - town.squares]
