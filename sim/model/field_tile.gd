class_name FieldTile
extends RefCounted
## A painted field cell owned by a farmhouse.
##
## UNTILLED -till-> TILLED -sow-> SEEDED -(day)-> SPROUT -(day)-> RIPE -harvest-> TILLED
## RIPE left `wither_days` -> WITHERED -clear-> TILLED

enum State { UNTILLED, TILLED, SEEDED, SPROUT, RIPE, WITHERED }

var cell: Vector2i
var farm_id: int
var crop: StringName
var state: State = State.UNTILLED
var stage_day: int
var reserved_by: int = -1


func _init(at: Vector2i, owner_farm: int, crop_id: StringName, day: int) -> void:
	cell = at
	farm_id = owner_farm
	crop = crop_id
	stage_day = day


func has_soil() -> bool:
	return state != State.UNTILLED


## Something is planted (seed to withered): slower to walk through.
func has_crop() -> bool:
	return state >= State.SEEDED
