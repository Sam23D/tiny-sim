class_name Worker
extends RefCounted
## A villager. Belongs to a town, optionally fills a workplace slot, carries one item type.

const CARRY_MAX := 5
## Work ticks multiplier without a home (spec: 75 % speed).
const HOMELESS_SLOWDOWN := 4.0 / 3.0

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
## Dawns in a row without water.
var thirst_days: int = 0
var homeless_days: int = 0
## Mood (M18, set at dawn): 0-100, the parts behind it ([[part, points]]) and dawns in a row
## below HouseNeeds.LEAVE_BELOW. Saved.
var mood: int = HouseNeeds.START_MOOD
var mood_parts: Array = []
var low_mood_days: int = 0
## Day of the last trip to fetch food or wood for home (one a night). Saved.
var shop_day: int = -1
## Set by WorkerLeaving: no longer in the town, walking off the map.
var leaving: bool = false
## Movement (M10): points left after the last step, and the tick of that step. A new path
## resets both, so MovementSystem can derive banked points without a per-tick event.
## Not saved: jobs and paths restart on load.
var move_progress: int = 0
var last_step_tick: int = 0


func _init(worker_id: int, owner_town: int, worker_name: String, worker_tint: Color, at: Vector2i) -> void:
	id = worker_id
	town_id = owner_town
	name = worker_name
	tint = worker_tint
	cell = at


## Ticks this worker needs for `base` work ticks at a workplace of `speed`.
func work_ticks(base: int, speed: float) -> int:
	return ceili(base / speed * (HOMELESS_SLOWDOWN if home < 0 else 1.0) \
		* (HouseNeeds.BONUS_SPEED if mood >= HouseNeeds.BONUS_AT else 1.0))


func is_idle() -> bool:
	return job == null


func is_working() -> bool:
	return job != null and job.phase == Job.Phase.WORKING and job.kind != Job.Kind.WANDER
