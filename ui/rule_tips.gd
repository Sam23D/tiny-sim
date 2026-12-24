class_name RuleTips
extends Node
## Explains game rules after things happen (M14, spec §12). Every message comes from an event
## that already happened; nothing warns in advance. Each rule has a short line (a toast) and a
## tip: the rule behind it, shown under the toast the first time (per player, GameSettings).
## Several events of one rule in the same tick (a dawn) become one line ("3 went hungry").
## All wording lives in RULES and TIPS. Read-only.

const K := Toasts.Kind
## Rule id -> {kind, text (one), many (several, optional), tip (TIPS key, optional), once}.
## Placeholders: {name} {n} {have} {need} {building} {animals} {animal}.
const RULES := {
	&"arrival": {kind = K.INFO, text = "{name} moved in", tip = &"arrivals"},
	&"arrival_no_job": {kind = K.INFO, text = "{name} moved in: no open slot (J)", tip = &"jobs"},
	&"arrival_no_bed": {kind = K.INFO, text = "Nobody moved in: no free bed", tip = &"arrival_bed"},
	&"arrival_food": {kind = K.INFO, text = "Nobody moved in: food {have}/{need}", tip = &"arrival_food"},
	&"arrival_water": {kind = K.INFO, text = "Nobody moved in: water {have}/{need}", tip = &"arrival_water"},
	&"homeless_night": {kind = K.WARN, text = "{name} slept in the cold camp (night {n} of 3)",
		many = "{n} slept in the cold camp: no bed", tip = &"beds"},
	&"left_homeless": {kind = K.WARN, text = "{name} left: unhappy, no bed", many = "{n} left: unhappy, no bed", tip = &"beds"},
	&"left_cold": {kind = K.WARN, text = "{name} left: unhappy, cold house", many = "{n} left: unhappy, cold houses", tip = &"heat"},
	&"left_unhappy": {kind = K.WARN, text = "{name} left: unhappy", many = "{n} left: unhappy", tip = &"mood"},
	&"house_cold": {kind = K.WARN, text = "A house was cold last night: no wood", many = "{n} houses were cold last night: no wood", tip = &"heat"},
	&"hungry": {kind = K.WARN, text = "{name} went hungry: no food left", many = "{n} went hungry: no food left", tip = &"food"},
	&"thirsty": {kind = K.WARN, text = "{name} went thirsty: no water left", many = "{n} went thirsty: no water left", tip = &"water"},
	&"left_hungry": {kind = K.WARN, text = "{name} left: unhappy, hungry", many = "{n} left: unhappy, hungry", tip = &"food"},
	&"left_thirsty": {kind = K.WARN, text = "{name} left: unhappy, thirsty", many = "{n} left: unhappy, thirsty", tip = &"water"},
	&"storage_full": {kind = K.WARN, text = "Storage full: goods dropped", tip = &"storage"},
	&"built": {kind = K.INFO, text = "{building} built"},
	&"winter_failed": {kind = K.WARN, text = "Winter took too many: {have}/{need}. Survive next winter with {need}", tip = &"winter_goal"},
	&"needs_worker": {kind = K.INFO, text = "{building} built: no idle villager for it", tip = &"jobs"},
	&"no_builders": {kind = K.WARN, text = "No builders free", tip = &"builders"},
	&"nothing_in_reach": {kind = K.WARN, text = "{building}: nothing left in reach", tip = &"regrow"},
	&"moved": {kind = K.INFO, text = "{building} moved", tip = &"move", once = true},
	&"night": {kind = K.INFO, text = "Night: everyone went home", tip = &"night", once = true},
	&"withered": {kind = K.WARN, text = "A field withered", many = "{n} fields withered", tip = &"wither"},
	&"pen_thirsty": {kind = K.WARN, text = "The {animals} are thirsty", tip = &"trough"},
	&"animal_lost": {kind = K.WARN, text = "A {animal} died of thirst", tip = &"trough"},
	&"animal_born": {kind = K.GOOD, text = "{name}"},
	&"goal": {kind = K.GOOD, text = "Goal done: {name}"},
	&"autumn": {kind = K.INFO, text = "Autumn: winter in {n} days, stock food and firewood", tip = &"seasons"},
	&"winter_soon": {kind = K.WARN, text = "Winter in {n} days: frost kills corn and cabbage", tip = &"winter"},
	&"winter": {kind = K.INFO, text = "Winter: nothing grows and nobody comes for {n} days", tip = &"winter"},
	&"spring": {kind = K.GOOD, text = "Spring: the snow melts"},
	&"frost": {kind = K.WARN, text = "Frost: a field died", many = "Frost: {n} fields died", tip = &"winter"},
}
const TIPS := {
	&"arrivals": "Newcomers come each dawn: 1, or 2 at an average mood of 75, 3 at 90 (food variety at home lifts mood). Each needs a free bed and food and water for 2 days per villager.",
	&"arrival_bed": "A newcomer comes each dawn only if there's a free bed. A House has 2 beds.",
	&"arrival_food": "Newcomers want 2 days of food for everyone: 2 per villager.",
	&"arrival_water": "Newcomers want 2 days of water for everyone: 2 per villager.",
	&"beds": "Villagers without a bed sleep in the cold camp. That makes them unhappy, and after 3 unhappy dawns they leave. A House has 2 beds.",
	&"food": "Everyone eats 1 food at dawn, from home first. Hungry villagers are unhappy, and after 3 unhappy dawns they leave. More kinds of food at home make them happier.",
	&"water": "Everyone drinks 1 water at dawn. Thirsty villagers are unhappy, and after 3 unhappy dawns they leave. Staff a Well.",
	&"heat": "A house burns 1 wood every 2 nights (every night in winter). Its residents fetch wood and food from the yard at nightfall. A cold house makes them unhappy.",
	&"mood": "Mood comes from food, water, a bed, heat and food variety at home. Below 30 for 3 dawns, a villager leaves.",
	&"storage": "Each storage stack (a yard square, or a place in a Storage Shed or Storehouse) holds 10 of one good. When no stack has room for a good, it's dropped and its makers stop. B, Storage tab: paint squares or build a shed.",
	&"jobs": "Each circle is a worker slot: filled = working, empty = open for the next idle villager, slashed = closed. Click a circle to open or close it. Jobs (J) sets which building fills first.",
	&"builders": "Villagers without a job build, and so do workers whose workplace has nothing to do right now. One is kept free while blueprints wait. Close a slot (click a filled circle) to free more.",
	&"regrow": "Rocks don't grow back. Trees and bushes do, after a few days. Move the hut near fresh ones: click it, then Move (M).",
	&"move": "Its workers walk to the new spot and work what's inside the circle. Moving is free; a built hut needs clear ground.",
	&"night": "Work stops at night. Villagers sleep in their house, or in the camp if they have none.",
	&"wither": "Ripe crops wither if nobody harvests them in time. Give the Farmhouse more workers.",
	&"trough": "A rancher fills the trough from storage. After 2 dry days the animals die.",
	&"seasons": "A year has 4 months of 7 days: spring, summer, autumn and winter. Winter is hard: stock up in autumn. Hover the top bar's stock for what winter needs.",
	&"winter": "In winter nothing grows: fields rest, trees and bushes don't come back, and nobody sows. Frost kills corn and cabbage; carrots and turnips wait in the ground. Houses burn 1 wood every night and the cold hurts more. No newcomers until spring.",
	&"winter_goal": "The hamlet is founded at a spring dawn with enough villagers. Spring comes every 28 days: stash food and firewood again and keep everyone fed, warm and housed.",
}
## The "winter in N days" warning fires this many days before winter (M24).
const WINTER_WARN_DAYS := 2
## "Nobody moved in" for the same reason repeats every this many dawns (P4).
const SKIP_REPEAT_DAYS := 2
const LEAVE_RULE := {&"hungry": &"left_hungry", &"thirsty": &"left_thirsty", &"homeless": &"left_homeless",
	&"cold": &"left_cold", &"unhappy": &"left_unhappy"}

@export var host: LocalHost
@export var toasts: Toasts
@export var settings: GameSettings

var _pending: Dictionary = {}  # rule id -> {names: Array, args: Dictionary}
var _skip_reason := &""
var _skip_day := -99
var _storage_full_day := -1


func _ready() -> void:
	host.event_emitted.connect(_on_event)


func _on_event(ev: Dictionary) -> void:
	var world := host.world
	match ev.type:
		&"WorldCreated", &"WorldLoaded":
			_pending.clear()
			_skip_reason = &""
			_skip_day = -99
			_storage_full_day = -1
		&"WorkerArrived":
			if ev.tick > 0:
				_skip_reason = &""
				var town: Town = world.towns[ev.town_id]
				fire(&"arrival" if _has_open_slot(world, town) else &"arrival_no_job", {name = ev.name})
		&"ArrivalSkipped":
			if ev.reason != _skip_reason or world.day - _skip_day >= SKIP_REPEAT_DAYS:
				_skip_reason = ev.reason
				_skip_day = world.day
				fire(StringName("arrival_" + String(ev.reason)), {have = ev.have, need = ev.need})
		&"WorkerAte", &"WorkerHungry":
			var w: Worker = world.workers.get(ev.worker_id)
			if w != null and w.homeless_days > 0 and w.homeless_days < HouseNeeds.LEAVE_DAYS:
				_batch(&"homeless_night", w.name, {n = w.homeless_days})
			if ev.type == &"WorkerHungry" and w != null:
				_batch(&"hungry", w.name)
		&"HouseCold":
			_batch(&"house_cold", "")
		&"WorkerThirsty":
			var w: Worker = world.workers.get(ev.worker_id)
			if w != null:
				_batch(&"thirsty", w.name)
		&"WorkerLeaving":
			if LEAVE_RULE.has(ev.reason):
				_batch(LEAVE_RULE[ev.reason], ev.name)
		&"ItemsDropped":
			_check_drop.call_deferred(ev.worker_id)
		&"BuildingCompleted":
			var b: Building = world.buildings.get(ev.building_id)
			if b != null:
				var town: Town = world.towns[b.town_id]
				var staff := b.open_slots() > 0 and b.workers.is_empty() and not _will_staff(world, town, b)
				fire(&"needs_worker" if staff else &"built", {building = b.def().display_name})
		&"BlueprintPlaced":
			var town := world.first_town()
			if town.idle_count(world) == 0:
				fire(&"no_builders")
		&"WorkplaceIdle":
			var b: Building = world.buildings.get(ev.building_id)
			if b != null:
				fire(&"nothing_in_reach", {building = b.def().display_name})
		&"NightFell":
			fire(&"night")
		&"BuildingMoved":
			var b: Building = world.buildings.get(ev.building_id)
			if b != null:
				fire(&"moved", {building = b.def().display_name})
		&"FieldStageChanged":
			if ev.state == FieldTile.State.WITHERED:
				_batch(&"frost" if ev.get("frost", false) else &"withered", "")
		&"PenThirsty":
			var pen := _pen_animal(world, ev.building_id)
			if pen != null:
				fire(&"pen_thirsty", {animals = pen.plural.to_lower()})
		&"AnimalLost":
			var pen := _pen_animal(world, ev.building_id)
			if pen != null:
				fire(&"animal_lost", {animal = pen.display_name.to_lower()})
		&"AnimalBorn":
			var pen := _pen_animal(world, ev.building_id)
			if pen != null:
				fire(&"animal_born", {name = pen.birth_text})
		&"SeasonStarted":  # M24
			match ev.season:
				&"autumn":
					fire(&"autumn", {n = Calendar.days_until(ev.day, &"winter")})
				&"winter":
					fire(&"winter", {n = Calendar.DAYS_PER_MONTH})
				&"spring":
					fire(&"spring")
		&"DayStarted":
			if Calendar.days_until(ev.day, &"winter") == WINTER_WARN_DAYS:
				fire(&"winter_soon", {n = WINTER_WARN_DAYS})
		&"GoalCompleted":
			var i := GoalSystem.index_of(ev.step)
			if i >= 0:
				fire(&"goal", {name = GoalSystem.STEPS[i].title})
		&"WinterSurvivalFailed":
			fire(&"winter_failed", {have = ev.have, need = ev.need})


## Shows a rule's line, with its tip the first time (when tips are on). `once` rules only
## ever show as that first-time tip.
func fire(id: StringName, args := {}) -> void:
	var rule: Dictionary = RULES[id]
	var tip_id: StringName = rule.get("tip", &"")
	var first := tip_id != &"" and settings.tips_on and not settings.tip_seen(tip_id)
	if rule.get("once", false) and not first:
		return
	var key := "many" if int(args.get("n", 1)) > 1 and rule.has("many") and args.get("batched", false) else "text"
	toasts.show_toast(String(rule[key]).format(args), rule.kind, TIPS[tip_id] if first else "")
	if first:
		settings.mark_tip_seen(tip_id)


## Text a rule would show (tests).
static func text_of(id: StringName, args := {}) -> String:
	return String(RULES[id].text).format(args)


## Collects one rule's events from the same tick into one line.
func _batch(id: StringName, name: String, args := {}) -> void:
	if not _pending.has(id):
		_pending[id] = {names = [], args = args}
		_flush.call_deferred(id)
	(_pending[id].names as Array).append(name)


func _flush(id: StringName) -> void:
	var p: Dictionary = _pending.get(id, {})
	_pending.erase(id)
	if p.is_empty():
		return
	var names: Array = p.names
	var args: Dictionary = (p.args as Dictionary).duplicate()
	args.name = names[0]
	if names.size() > 1:
		args.n = names.size()
		args.batched = true
	fire(id, args)


## A drop by someone who isn't leaving means nothing had room (leavers drop what they carry).
## Whether AutoFillSystem will give the just-finished `b` a worker (M20): idle villagers beyond
## the builder it keeps free, after the open slots of the workplaces ahead of it in Jobs order.
static func _will_staff(world: WorldState, town: Town, b: Building) -> bool:
	var free := town.idle_count(world) - (1 if town.blueprint_count(world) > 0 else 0)
	for bid in town.job_order:
		if bid == b.id:
			break
		var other: Building = world.buildings[bid]
		free -= maxi(0, other.open_slots() - other.workers.size())
	return free > 0


## A finished workplace with an open slot nobody has taken yet (M20).
static func _has_open_slot(world: WorldState, town: Town) -> bool:
	for bid in town.job_order:
		var b: Building = world.buildings[bid]
		if b.workers.size() < b.open_slots():
			return true
	return false


func _check_drop(worker_id: int) -> void:
	var w: Worker = host.world.workers.get(worker_id)
	if w == null or w.leaving or host.world.day == _storage_full_day:
		return
	_storage_full_day = host.world.day
	fire(&"storage_full")


static func _pen_animal(world: WorldState, building_id: int) -> AnimalDef:
	var b: Building = world.buildings.get(building_id)
	var pen := b.def().get_component(AnimalPenComponent) as AnimalPenComponent if b != null else null
	return Defs.animal(pen.animal) if pen != null else null
