class_name Worker
extends RefCounted
## A villager. Belongs to a town, optionally fills a workplace slot, carries one item type.

const CARRY_MAX := 5

var id: int
var town_id: int
var name: String
var tint: Color
var cell: Vector2i
var job: Job = null
## Remaining cells to walk, next step first. Set from job events.
var path: Array[Vector2i] = []
## Building id of the workplace slot, -1 = unassigned.
var assignment: int = -1
var home: int = -1
var carry_item: StringName = &""
var carry_qty: int = 0
var hunger_days: int = 0
var homeless_days: int = 0


func _init(worker_id: int, owner_town: int, worker_name: String, worker_tint: Color, at: Vector2i) -> void:
	id = worker_id
	town_id = owner_town
	name = worker_name
	tint = worker_tint
	cell = at


func is_idle() -> bool:
	return job == null


func is_working() -> bool:
	return job != null and job.phase == Job.Phase.WORKING and job.kind != Job.Kind.WANDER
