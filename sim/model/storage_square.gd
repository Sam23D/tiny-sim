class_name StorageSquare
extends RefCounted
## One painted storage square (M16): holds up to CAP of a single good. `item` is empty while the
## square is empty. Squares are walkable grass; carriers step onto them to store or take.

const CAP := 10

var cell: Vector2i
var town_id: int
var item: StringName = &""
var qty: int = 0


func _init(at: Vector2i, owner_town: int) -> void:
	cell = at
	town_id = owner_town


## How many of `it` still fit here.
func room_for(it: StringName) -> int:
	if qty == 0:
		return CAP
	return CAP - qty if it == item else 0


func is_empty() -> bool:
	return qty == 0
