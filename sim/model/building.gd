class_name Building
extends RefCounted
## A placed building instance. Shape and behaviour come from its BuildingDef.

enum State { BLUEPRINT, COMPLETE }

var id: int
var def_id: StringName
var town_id: int
var cell: Vector2i  # top-left of the footprint
var state: State
## Assigned worker ids in assignment order (last = first to be released).
var workers: Array[int] = []
var residents: Array[int] = []
# Construction (BLUEPRINT only)
var delivered: Dictionary = {}  # item -> qty on site
var incoming: Dictionary = {}   # item -> qty reserved by workers on the way
var work_done: int = 0
var labor_reserved: int = 0
# Animal pens (M11; 0 elsewhere). Saved.
var animals: int = 0       # head count
var trough: int = 0        # water in the trough
var produce: int = 0       # eggs/milk waiting in the nest
var dry_days: int = 0      # consecutive dawns the trough fell short
var breed_days: int = 0    # watered dawns since the last birth
## Farmhouses (M17): the crop sown from now on; "" = the def's FarmComponent.crop. Saved.
var crop: StringName = &""
var idle_reported := false
## Houses (M18): food and wood kept at home, nights of heat left from the last log burned,
## and whether last night was warm. Saved.
var pantry: Dictionary = {}
var heat_nights: int = 0
var warm := true  # a gatherer with nothing in reach was reported (WorkplaceIdle, M14)
## Per worker slot (M20): true = open (an idle villager takes it on their own), false = closed.
## Sized from WorkplaceComponent.slots when the building is added; empty elsewhere. Saved.
var slot_open: Array[bool] = []


func _init(building_id: int, building_def: StringName, owner_town: int, top_left: Vector2i, initial: State) -> void:
	id = building_id
	def_id = building_def
	town_id = owner_town
	cell = top_left
	state = initial


func def() -> BuildingDef:
	return Defs.building(def_id)


func is_complete() -> bool:
	return state == State.COMPLETE


func door_cell() -> Vector2i:
	return cell + def().door


func door_front() -> Vector2i:
	return door_cell() + Vector2i.DOWN


## Middle of the footprint in cell units, for radius checks.
func center() -> Vector2:
	return Vector2(cell) + Vector2(def().footprint - Vector2i.ONE) / 2.0


func cells() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var size := def().footprint
	for y in size.y:
		for x in size.x:
			out.append(cell + Vector2i(x, y))
	return out


## Open worker slots (M20): how many villagers may work here.
func open_slots() -> int:
	return slot_open.count(true)


## The slot circles in order (M20): {state = &"filled" / &"open" / &"closed", worker_id}.
## Workers take the open slots left to right in assignment order, so closing a filled slot
## sends away the worker shown in it.
func slot_view() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var next := 0
	for i in slot_open.size():
		if not slot_open[i]:
			out.append({state = &"closed", worker_id = -1})
		elif next < workers.size():
			out.append({state = &"filled", worker_id = workers[next]})
			next += 1
		else:
			out.append({state = &"open", worker_id = -1})
	return out


## Every slot open (M20 default), sized from the def; [] when it isn't a workplace.
static func default_slots(def_id: StringName) -> Array[bool]:
	var out: Array[bool] = []
	var workplace := Defs.building(def_id).get_component(WorkplaceComponent) as WorkplaceComponent
	if workplace != null:
		out.resize(workplace.slots)
		out.fill(true)
	return out


func beds() -> int:
	var housing := def().get_component(HousingComponent) as HousingComponent
	return housing.beds if housing != null and is_complete() else 0


## Materials still to be brought (cost - delivered - incoming), per item.
func supply_needed() -> Dictionary:
	var out := {}
	for item: StringName in def().cost:
		var need: int = def().cost[item] - delivered.get(item, 0) - incoming.get(item, 0)
		if need > 0:
			out[item] = need
	return out


func fully_supplied() -> bool:
	for item: StringName in def().cost:
		if delivered.get(item, 0) < def().cost[item]:
			return false
	return true
