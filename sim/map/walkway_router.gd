class_name WalkwayRouter
## Routes a walkway drag around obstacles (read-only query for the PATH tool). Shortest
## 4-connected route over cells a walkway can go on (WalkwayCommands.plan_error == "") or
## existing walkways; among equally short routes, the one with the fewest turns. Ends that
## sit on an obstacle snap to the nearest open cell. Empty when there's no route.

const STEP := 20
## Small enough that it never makes a route longer, just picks the straightest of equals.
const TURN := 2
## Tie-break for the first leg: horizontal first unless vertical_first (Shift).
const FIRST_LEG := 1
## How far an end on an obstacle may snap to an open cell.
const SNAP_RADIUS := 3
const DIRS: Array[Vector2i] = [Vector2i.RIGHT, Vector2i.LEFT, Vector2i.DOWN, Vector2i.UP]


static func route(world: WorldState, def_id: StringName, from: Vector2i, to: Vector2i,
		vertical_first: bool = false) -> Array[Vector2i]:
	var ok := func(c: Vector2i) -> bool: return passable(world, def_id, c)
	var a: Variant = _snap(world, ok, from, to)
	var b: Variant = _snap(world, ok, to, from)
	if a == null or b == null:
		return []
	return _search(world.map.width, world.map.height, ok, a, b, vertical_first)


## A walkway of `def_id` can be planned here, or one is already laid/planned (routes reuse it).
static func passable(world: WorldState, def_id: StringName, c: Vector2i) -> bool:
	return world.walkways.has(c) or WalkwayCommands.plan_error(world, def_id, c) == &""


## `c` itself when open, else the open cell within SNAP_RADIUS nearest to it (ties: nearer to
## `toward`, then reading order). null when none.
static func _snap(world: WorldState, ok: Callable, c: Vector2i, toward: Vector2i) -> Variant:
	if ok.call(c):
		return c
	var best: Variant = null
	var best_key := []
	for dy in range(-SNAP_RADIUS, SNAP_RADIUS + 1):
		for dx in range(-SNAP_RADIUS, SNAP_RADIUS + 1):
			var n := c + Vector2i(dx, dy)
			var d := absi(dx) + absi(dy)
			if d == 0 or d > SNAP_RADIUS or not world.map.in_bounds(n) or not ok.call(n):
				continue
			var key := [d, absi(n.x - toward.x) + absi(n.y - toward.y), n.y, n.x]
			if best == null or key < best_key:
				best = n
				best_key = key
	return best


## A* over (cell, heading) states with a binary heap. Manhattan * STEP is admissible.
static func _search(width: int, height: int, ok: Callable, a: Vector2i, b: Vector2i,
		vertical_first: bool) -> Array[Vector2i]:
	if a == b:
		return [a] as Array[Vector2i]
	var cost := {}   # state -> best g
	var came := {}   # state -> previous state (-1 = start)
	var heap: Array = []  # [f, tie, state]
	var tie := 0
	var start := (a.y * width + a.x) * 5 + 4  # heading 4 = none yet
	cost[start] = 0
	came[start] = -1
	_push(heap, [_h(a, b), tie, start])
	while not heap.is_empty():
		var top: Array = _pop(heap)
		var state: int = top[2]
		var cell_i := state / 5
		var heading := state % 5
		var cell := Vector2i(cell_i % width, cell_i / width)
		var g: int = cost[state]
		if top[0] > g + _h(cell, b):
			continue  # stale entry
		if cell == b:
			return _unwind(came, state, width)
		for d in 4:
			var n := cell + DIRS[d]
			if n.x < 0 or n.y < 0 or n.x >= width or n.y >= height or not ok.call(n):
				continue
			var step := STEP
			if heading == 4:
				var vertical := d >= 2
				if vertical != vertical_first:
					step += FIRST_LEG
			elif heading != d:
				step += TURN
			var ns := (n.y * width + n.x) * 5 + d
			var ng := g + step
			if not cost.has(ns) or ng < cost[ns]:
				cost[ns] = ng
				came[ns] = state
				tie += 1
				_push(heap, [ng + _h(n, b), tie, ns])
	return []


static func _h(c: Vector2i, b: Vector2i) -> int:
	return (absi(c.x - b.x) + absi(c.y - b.y)) * STEP


static func _unwind(came: Dictionary, state: int, width: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var s := state
	while s != -1:
		var ci := s / 5
		out.append(Vector2i(ci % width, ci / width))
		s = came[s]
	out.reverse()
	return out


static func _push(heap: Array, item: Array) -> void:
	heap.append(item)
	var i := heap.size() - 1
	while i > 0:
		var p := (i - 1) / 2
		if heap[p] <= heap[i]:
			break
		var t: Array = heap[p]
		heap[p] = heap[i]
		heap[i] = t
		i = p


static func _pop(heap: Array) -> Array:
	var top: Array = heap[0]
	var last: Array = heap.pop_back()
	if heap.is_empty():
		return top
	heap[0] = last
	var i := 0
	var n := heap.size()
	while true:
		var l := i * 2 + 1
		var r := l + 1
		var m := i
		if l < n and heap[l] < heap[m]:
			m = l
		if r < n and heap[r] < heap[m]:
			m = r
		if m == i:
			break
		var t: Array = heap[m]
		heap[m] = heap[i]
		heap[i] = t
		i = m
	return top
