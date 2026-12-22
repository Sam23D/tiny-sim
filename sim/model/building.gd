class_name Building
extends RefCounted
## A placed building instance. Shape and behaviour come from its BuildingDef.

enum State { BLUEPRINT, COMPLETE }

var id: int
var def_id: StringName
var town_id: int
var cell: Vector2i  # top-left of the footprint
var state: State
var storage: Dictionary = {}  # StringName item id -> int


func _init(building_id: int, building_def: StringName, owner_town: int, top_left: Vector2i, initial: State) -> void:
	id = building_id
	def_id = building_def
	town_id = owner_town
	cell = top_left
	state = initial


func def() -> BuildingDef:
	return Defs.building(def_id)


func door_cell() -> Vector2i:
	return cell + def().door


func cells() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var size := def().footprint
	for y in size.y:
		for x in size.x:
			out.append(cell + Vector2i(x, y))
	return out
