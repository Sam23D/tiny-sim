class_name Population
## Creates workers. Names and tints are rolled here (event creation), never in apply().

const START_WORKERS := 5
const NAMES: Array[String] = ["Ada", "Bram", "Cora", "Dell", "Edda", "Finn", "Greta", "Hugo",
	"Ines", "Jory", "Kit", "Lena", "Milo", "Nell", "Otto", "Pia", "Quin", "Rosa", "Sven", "Tilly",
	"Ulla", "Vito", "Wren", "Yara"]
## Multiplied onto the farmer sprite; subtle so the art still reads.
const TINTS: Array[Color] = [Color(1, 1, 1), Color(1, 0.84, 0.84), Color(0.84, 0.9, 1),
	Color(0.88, 1, 0.84), Color(1, 0.96, 0.76), Color(0.94, 0.86, 1)]


static func spawn_initial(world: WorldState, emit: Callable) -> void:
	var town: Town = world.first_town()
	var hub: Building = world.buildings[town.hub_id]
	var cells := _open_cells_near(world, hub.door_cell() + Vector2i.DOWN, START_WORKERS)
	for cell in cells:
		arrive(world, town, cell, emit)


## One immigrant at the camp door.
static func arrive_at_camp(world: WorldState, town: Town, emit: Callable) -> void:
	var hub: Building = world.buildings[town.hub_id]
	var cells := _open_cells_near(world, hub.door_front(), 1)
	arrive(world, town, cells[0] if not cells.is_empty() else hub.door_cell(), emit)


static func arrive(world: WorldState, town: Town, cell: Vector2i, emit: Callable) -> void:
	emit.call(&"WorkerArrived", {worker_id = world.peek_id(), town_id = town.id,
		name = _pick_name(world, town), tint = TINTS[world.rng.randi_range(0, TINTS.size() - 1)], cell = cell})


static func _pick_name(world: WorldState, town: Town) -> String:
	var used := {}
	for wid in town.worker_ids:
		used[world.workers[wid].name] = true
	for i in 8:
		var name := NAMES[world.rng.randi_range(0, NAMES.size() - 1)]
		if not used.has(name):
			return name
	return NAMES[world.rng.randi_range(0, NAMES.size() - 1)]


## Breadth-first walkable cells from `start`, nearest first.
static func _open_cells_near(world: WorldState, start: Vector2i, count: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var seen := {start: true}
	var frontier: Array[Vector2i] = [start]
	while not frontier.is_empty() and out.size() < count:
		var c: Vector2i = frontier.pop_front()
		if world.is_walkable(c):
			out.append(c)
		for dir: Vector2i in MapGen.NEIGHBOURS:
			var n: Vector2i = c + dir
			if not seen.has(n) and world.is_walkable(n):
				seen[n] = true
				frontier.append(n)
	return out
