class_name DemoDirector
extends Node
## The title screen's living hamlet (M15): a fixed map with a ready-made layout, 12 villagers on
## auto-fill at 2x, day and night cycling. Each dawn tops up food and water (nobody leaves) and
## starts a house blueprint, so construction shows. Restarts after RESTART_DAYS so the map never
## fills up. Uses only existing commands; this world is never saved.

const SEED := 21
const LAYOUT: Array[StringName] = [&"well", &"woodcutter", &"forager", &"house", &"house", &"house",
	&"house", &"house", &"house", &"farmhouse", &"chicken_coop", &"well", &"storehouse"]
const VILLAGERS := 12
const RESTART_DAYS := 10
const FIELDS := 8

@export var host: LocalHost

var placed: Array[StringName] = []
var _start_day := 1


func _ready() -> void:
	host.event_emitted.connect(_on_event)


func start() -> void:
	placed.clear()
	host.new_game(SEED)
	host.advance_ticks(0)
	var w := host.world
	_start_day = w.day
	_cmd({type = &"DebugGrant", items = {&"wood": 300, &"stone": 100, &"berries": 60, &"water": 60}})
	for def_id in LAYOUT:
		var spot: Variant = SitePicker.best_spot(w, def_id, {})
		if spot == null:
			continue
		var before := w.buildings.size()
		_cmd({type = &"DebugPlaceBuilding", def_id = def_id, cell = spot})
		if w.buildings.size() > before:
			placed.append(def_id)
	_paint_fields()
	var town := w.first_town()
	_cmd({type = &"DebugSpawnWorkers", count = maxi(0, VILLAGERS - town.worker_ids.size())})
	_cmd({type = &"SetAutoFill", on = true})
	host.advance_ticks(60)  # mid-morning: everyone already at work
	_cmd({type = &"SetSpeed", multiplier = 2})


func _on_event(ev: Dictionary) -> void:
	if ev.type != &"DayStarted" or host.world == null:
		return
	if ev.day - _start_day >= RESTART_DAYS:
		start.call_deferred()
		return
	var town := host.world.first_town()
	var top_up := {}
	for item: StringName in [&"berries", &"water"]:
		if town.amount(item) < 2 * VILLAGERS + 10:
			top_up[item] = 20
	top_up[&"wood"] = 20
	host.submit({type = &"DebugGrant", items = top_up})
	var spot: Variant = SitePicker.best_spot(host.world, &"house", {})
	if spot != null:
		host.submit({type = &"PlaceBuilding", def_id = &"house", cell = spot})


func _paint_fields() -> void:
	var w := host.world
	for b: Building in w.buildings.values():
		if b.def_id != &"farmhouse":
			continue
		var cells: Array[Vector2i] = []
		var c := Vector2i(b.center())
		for dy in range(-4, 5):
			for dx in range(-4, 5):
				cells.append(c + Vector2i(dx, dy))
		cells.sort_custom(func(a: Vector2i, d: Vector2i) -> bool: return Vector2(a - c).length() < Vector2(d - c).length())
		for cell in cells:
			if w.fields.size() >= FIELDS:
				break
			_cmd({type = &"PaintField", cells = [cell]})


func _cmd(cmd: Dictionary) -> void:
	host.submit(cmd)
	host.advance_ticks(0)
