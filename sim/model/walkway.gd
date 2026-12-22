class_name Walkway
extends RefCounted
## One walkway cell: planned (a ghost waiting for a worker) or built (faster ground).

var cell: Vector2i
var def_id: StringName
var town_id: int
var built: bool = false
## Worker laying it right now (not saved; jobs restart on load).
var reserved_by: int = -1


func _init(at: Vector2i, def: StringName, town: int, is_built: bool = false) -> void:
	cell = at
	def_id = def
	town_id = town
	built = is_built


func def() -> WalkwayDef:
	return Defs.walkway(def_id)
