class_name ResourceNode
extends RefCounted
## A tree, bush or rock on the map.

var id: int
var def_id: StringName
var cell: Vector2i
var stage: int
## Day the current stage started; growth compares it with the current day.
var stage_day: int
## Worker id holding this node for a gather job, -1 = free.
var reserved_by: int = -1


func _init(node_id: int, node_def: StringName, at: Vector2i, initial_stage: int, day: int) -> void:
	id = node_id
	def_id = node_def
	cell = at
	stage = initial_stage
	stage_day = day


func def() -> NodeDef:
	return Defs.node(def_id)


func stage_def() -> NodeStage:
	return def().stages[stage]


func is_harvestable() -> bool:
	return def().is_harvestable(stage)
