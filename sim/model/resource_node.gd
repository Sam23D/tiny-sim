class_name ResourceNode
extends RefCounted
## A tree, bush or rock on the map.

var id: int
var def_id: StringName
var cell: Vector2i
var stage: int
var stage_ticks: int = 0


func _init(node_id: int, node_def: StringName, at: Vector2i, initial_stage: int) -> void:
	id = node_id
	def_id = node_def
	cell = at
	stage = initial_stage


func def() -> NodeDef:
	return Defs.node(def_id)


func stage_def() -> NodeStage:
	return def().stages[stage]
