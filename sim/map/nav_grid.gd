class_name NavGrid
extends RefCounted
## Walkability, move costs and pathfinding over the tile grid (AStarGrid2D).
## Every cell has a move cost (MoveCosts; 0 = solid). A* weights are cost / MoveCosts.FASTEST,
## so paths are the fastest route, not the shortest. Diagonal steps only when both side
## neighbours are walkable (no corner cutting).

var _astar := AStarGrid2D.new()
var _costs := PackedInt32Array()
var _width: int


func _init(size: Vector2i) -> void:
	_width = size.x
	_astar.region = Rect2i(Vector2i.ZERO, size)
	_astar.cell_size = Vector2.ONE
	_astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	_astar.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	_astar.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	_astar.update()
	_astar.fill_weight_scale_region(_astar.region, float(MoveCosts.GRASS) / MoveCosts.FASTEST)
	_costs.resize(size.x * size.y)
	_costs.fill(MoveCosts.GRASS)


## Sets what stepping into `c` costs; 0 makes it solid.
func set_cost(c: Vector2i, cost: int) -> void:
	if not _astar.is_in_boundsv(c):
		return
	_costs[c.y * _width + c.x] = maxi(cost, 0)
	_astar.set_point_solid(c, cost <= 0)
	if cost > 0:
		_astar.set_point_weight_scale(c, float(cost) / MoveCosts.FASTEST)


## Move cost of `c` (0 = solid or out of bounds).
func cost(c: Vector2i) -> int:
	if not _astar.is_in_boundsv(c):
		return 0
	return _costs[c.y * _width + c.x]


func is_walkable(c: Vector2i) -> bool:
	return cost(c) > 0


## Cells from `from` to `to` inclusive, cheapest route; empty when `to` is blocked or unreachable.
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
