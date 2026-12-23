class_name BuildingDef
extends Resource
## A placeable building. Behaviour comes from `components`; this holds shape, cost and art.

@export var id: StringName
@export var display_name: String
@export var footprint: Vector2i = Vector2i(3, 3)
## Footprint-local door cell; always on the bottom row. The only walkable footprint cell.
@export var door: Vector2i = Vector2i(1, 2)
@export var cost: Dictionary = {}  # StringName item id -> int
@export var build_work: int = 40
## False for buildings that only exist from the start (the camp).
@export var buildable: bool = true
## The building panel offers Move (M19): the small gathering huts follow their bushes, trees, rocks.
@export var movable: bool = false
## Blueprint menu: section id, position (ascending, unique) and a one-line description.
@export var category: StringName = &""
@export var menu_order: int = 0
@export var description: String = ""
@export var stamp_source: int = 0
## Row-major atlas coords, footprint.x * footprint.y entries. (-1, -1) leaves the cell empty.
@export var stamp: Array[Vector2i] = []
## Optional second layer drawn above `stamp` (e.g. the barn roof eaves over its gable).
## Empty, or the same size as `stamp`.
@export var overlay: Array[Vector2i] = []
@export var components: Array[Resource] = []


func get_component(type: Script) -> Resource:
	for c in components:
		if c.get_script() == type:
			return c
	return null


func stamp_at(local: Vector2i) -> Vector2i:
	return stamp[local.y * footprint.x + local.x]


func overlay_at(local: Vector2i) -> Vector2i:
	return overlay[local.y * footprint.x + local.x] if not overlay.is_empty() else Vector2i(-1, -1)
