class_name NodeDef
extends Resource
## A harvestable world object (tree, berry bush, rock). Gatherers find nodes by `tag`.

@export var id: StringName
@export var tag: StringName
@export var stages: Array[NodeStage] = []
@export var grow_days: int = 1
@export var work_ticks: int = 20
@export var yield_item: StringName
@export var yield_qty: int = 1


func is_harvestable(stage: int) -> bool:
	return stages[stage].harvest_to != -2
