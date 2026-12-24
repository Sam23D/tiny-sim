class_name StorageSquare
extends RefCounted
## One storage stack: a painted yard square (M16) or one of a storage building's stacks (M21).
## Holds up to CAP of a single good; `item` is empty while it's empty. Yard squares are walkable
## grass that carriers step onto. A building's stacks live in `world.storage` under off-map keys
## (Storage.stack_key: x <= -2), and carriers use them from the building's door front.

const CAP := 10

## The key in world.storage: the map cell of a yard square, or Storage.stack_key(...).
var cell: Vector2i
var town_id: int
## The storage building holding this stack, or -1 for a yard square (derived from the key).
var building_id: int = -1
var item: StringName = &""
var qty: int = 0


func _init(at: Vector2i, owner_town: int) -> void:
	cell = at
	town_id = owner_town
	building_id = -2 - at.x if at.x <= -2 else -1


## How many of `it` still fit here.
func room_for(it: StringName) -> int:
	if qty == 0:
		return CAP
	return CAP - qty if it == item else 0


func is_empty() -> bool:
	return qty == 0
