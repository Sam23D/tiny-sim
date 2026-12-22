class_name NavGrid
extends RefCounted
## Walkability + pathfinding over the tile grid (AStarGrid2D).
## Diagonal steps only when both side neighbours are walkable (no corner cutting).

var _astar := AStarGrid2D.new()


func _init(size: Vector2i) -> void:
	_astar.region = Rect2i(Vector2i.ZERO, size)
	_astar.cell_size = Vector2.ONE
	_astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	_astar.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	_astar.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	_astar.update()


func set_blocked(c: Vector2i, blocked: bool) -> void:
	_astar.set_point_solid(c, blocked)


func is_walkable(c: Vector2i) -> bool:
	return _astar.is_in_boundsv(c) and not _astar.is_point_solid(c)


## Cells from `from` to `to` inclusive; empty when `to` is blocked or unreachable.
## A blocked start is allowed so a worker caught inside a new footprint can walk out.
func find_path(from: Vector2i, to: Vector2i) -> Array[Vector2i]:
	if not is_walkable(to) or not _astar.is_in_boundsv(from):
		return []
	var start_blocked := _astar.is_point_solid(from)
	if start_blocked:
		_astar.set_point_solid(from, false)
	var path := _astar.get_id_path(from, to)
	if start_blocked:
		_astar.set_point_solid(from, true)
	return path


## Steps after `from` toward `to` (empty when already there). null when unreachable.
func steps(from: Vector2i, to: Vector2i) -> Variant:
	if from == to:
		return [] as Array[Vector2i]
	var path := find_path(from, to)
	if path.is_empty():
		return null
	return path.slice(1)
