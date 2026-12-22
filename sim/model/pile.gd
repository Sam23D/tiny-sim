class_name Pile
extends RefCounted
## Goods lying on a walkable cell (refunds, demolished storage, overflow). Haulers clear it.

var cell: Vector2i
var items: Dictionary = {}  # item -> qty
var reserved_by: int = -1


func _init(at: Vector2i) -> void:
	cell = at


func total() -> int:
	var n := 0
	for qty: int in items.values():
		n += qty
	return n


## First item by insertion order; haulers take one item type per trip.
func first_item() -> StringName:
	return items.keys()[0] if not items.is_empty() else &""
