class_name MapGen
## Deterministic map from a seed: same seed and size give an identical MapData.

const BORDER := 2
const CLEARING_RADIUS := 8.0
const START_RADIUS := 12.0
## Guaranteed reachable nodes within START_RADIUS of the camp.
const START_NODES := {&"tree": 6, &"berry_bush": 3, &"rock": 2}
const ROCK_CLUSTERS := 7
const BUSH_CLUSTERS := 9
## Of the clusters above, this many sit in the grove ring so the start has nearby work.
const RING_ROCK_CLUSTERS := 2
const RING_BUSH_CLUSTERS := 3
## Ring of patchy woods around the clearing (distance from centre, in tiles).
const GROVE_INNER := 10.0
const GROVE_OUTER := 17.0
const GROVE_STRENGTH := 0.35

const TREE_SAPLING := 0
const TREE_YOUNG := 1
const TREE_MATURE := 2

const NEIGHBOURS: Array[Vector2i] = [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]


static func generate(map_seed: int, width: int, height: int) -> MapData:
	var m := MapData.new(width, height)
	var rng := RandomNumberGenerator.new()
	rng.seed = map_seed
	var center := Vector2i(width, height) / 2
	var camp := Defs.building(&"camp")
	m.camp_cell = center - camp.footprint / 2
	var taken := {}  # Vector2i -> true: camp footprint, its front row and spawns
	for y in range(-1, camp.footprint.y + 2):
		for x in range(-1, camp.footprint.x + 1):
			taken[m.camp_cell + Vector2i(x, y)] = true

	_paint_terrain(m, rng)
	_scatter_clusters(m, rng, taken, center, &"rock", ROCK_CLUSTERS, RING_ROCK_CLUSTERS, 3, 5)
	_scatter_clusters(m, rng, taken, center, &"berry_bush", BUSH_CLUSTERS, RING_BUSH_CLUSTERS, 3, 5)
	_plant_forest(m, rng, taken, center, map_seed)
	_guarantee_start_nodes(m, rng, taken, center, camp)
	return m


static func _paint_terrain(m: MapData, rng: RandomNumberGenerator) -> void:
	for y in m.height:
		for x in m.width:
			var c := Vector2i(x, y)
			if _edge_distance(m, c) < BORDER:
				m.set_terrain(c, MapData.Terrain.FOREST)
				continue
			var r := rng.randf()
			if r < 0.04:
				m.set_terrain(c, MapData.Terrain.FLOWERS)
			elif r < 0.16:
				m.set_terrain(c, MapData.Terrain.TUFTS)
			else:
				m.set_terrain(c, MapData.Terrain.GRASS)


static func _scatter_clusters(m: MapData, rng: RandomNumberGenerator, taken: Dictionary,
		center: Vector2i, def_id: StringName, clusters: int, in_ring: int, min_n: int, max_n: int) -> void:
	for i in clusters:
		var origin: Vector2i
		if i < in_ring:
			var angle := rng.randf() * TAU
			var dist := rng.randf_range(GROVE_INNER, GROVE_INNER + 4.0)
			origin = center + Vector2i(Vector2.from_angle(angle) * dist)
		else:
			origin = Vector2i(rng.randi_range(BORDER + 2, m.width - BORDER - 3),
					rng.randi_range(BORDER + 2, m.height - BORDER - 3))
		if Vector2(origin).distance_to(Vector2(center)) <= CLEARING_RADIUS + 1:
			continue
		for j in rng.randi_range(min_n, max_n):
			var c := origin + Vector2i(rng.randi_range(-2, 2), rng.randi_range(-2, 2))
			_try_spawn(m, taken, center, def_id, c, 0)


static func _plant_forest(m: MapData, rng: RandomNumberGenerator, taken: Dictionary,
		center: Vector2i, map_seed: int) -> void:
	var noise := FastNoiseLite.new()
	noise.seed = map_seed
	noise.frequency = 0.08
	for y in m.height:
		for x in m.width:
			var c := Vector2i(x, y)
			# Dense toward the border forest, patchy groves around the clearing, sparse elsewhere.
			var edge_bonus := clampf(1.0 - _edge_distance(m, c) / 8.0, 0.0, 1.0) * 0.5
			var grove := _grove_bonus(Vector2(c).distance_to(Vector2(center)))
			var dense := noise.get_noise_2d(x, y) + edge_bonus + grove > 0.25 and rng.randf() < 0.6
			if not dense and rng.randf() >= 0.02:
				continue
			var roll := rng.randf()
			var stage := TREE_SAPLING if roll < 0.05 else (TREE_YOUNG if roll < 0.25 else TREE_MATURE)
			_try_spawn(m, taken, center, &"tree", c, stage)


## Tops up START_NODES on the clearing edge, which is always reachable from the camp.
static func _guarantee_start_nodes(m: MapData, rng: RandomNumberGenerator, taken: Dictionary,
		center: Vector2i, camp: BuildingDef) -> void:
	var reachable := _flood_from(m, camp, m.camp_cell + camp.door + Vector2i.DOWN)
	var have := {}
	for s in m.spawns:
		if Vector2(s.cell).distance_to(Vector2(center)) <= START_RADIUS and _touches(reachable, s.cell):
			have[s.def] = have.get(s.def, 0) + 1
	var band: Array[Vector2i] = []
	for y in range(-11, 12):
		for x in range(-11, 12):
			var d := Vector2(x, y).length()
			if d > CLEARING_RADIUS and d <= CLEARING_RADIUS + 1.5:
				band.append(center + Vector2i(x, y))
	for def_id: StringName in START_NODES:
		var missing: int = START_NODES[def_id] - have.get(def_id, 0)
		var guard := 0
		while missing > 0 and guard < 500:
			guard += 1
			var c := band[rng.randi_range(0, band.size() - 1)]
			var stage := TREE_MATURE if def_id == &"tree" else 0
			if _try_spawn(m, taken, center, def_id, c, stage, true):
				missing -= 1


static func _try_spawn(m: MapData, taken: Dictionary, center: Vector2i, def_id: StringName,
		c: Vector2i, stage: int, allow_clearing_edge: bool = false) -> bool:
	if not m.in_bounds(c) or m.is_forest(c) or taken.has(c):
		return false
	var d := Vector2(c).distance_to(Vector2(center))
	if d <= CLEARING_RADIUS and not allow_clearing_edge:
		return false
	taken[c] = true
	m.spawns.append({def = def_id, cell = c, stage = stage})
	return true


static func _flood_from(m: MapData, camp: BuildingDef, start: Vector2i) -> Dictionary:
	var blocked := {}
	for s in m.spawns:
		blocked[s.cell] = true
	for y in camp.footprint.y:
		for x in camp.footprint.x:
			if Vector2i(x, y) != camp.door:
				blocked[m.camp_cell + Vector2i(x, y)] = true
	var seen := {start: true}
	var frontier: Array[Vector2i] = [start]
	while not frontier.is_empty():
		var c: Vector2i = frontier.pop_back()
		for dir in NEIGHBOURS:
			var n: Vector2i = c + dir
			if seen.has(n) or blocked.has(n) or m.is_forest(n):
				continue
			seen[n] = true
			frontier.append(n)
	return seen


static func _touches(reachable: Dictionary, c: Vector2i) -> bool:
	for dir in NEIGHBOURS:
		if reachable.has(c + dir):
			return true
	return false


## Tent-shaped bonus peaking halfway between GROVE_INNER and GROVE_OUTER.
static func _grove_bonus(dist: float) -> float:
	var mid := (GROVE_INNER + GROVE_OUTER) / 2.0
	var half := (GROVE_OUTER - GROVE_INNER) / 2.0
	return maxf(0.0, 1.0 - absf(dist - mid) / half) * GROVE_STRENGTH


static func _edge_distance(m: MapData, c: Vector2i) -> int:
	return mini(mini(c.x, c.y), mini(m.width - 1 - c.x, m.height - 1 - c.y))
