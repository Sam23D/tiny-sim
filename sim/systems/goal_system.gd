class_name GoalSystem
## MVP goals (spec §11). G1-G3 are checked every tick, G4 only at the day rollover.
## All four -> TownFounded. Nobody left at a rollover -> TownLost.

const GOALS := [
	{id = &"G1", title = "Roof over every head", hint = "Complete 3 houses", kind = &"houses", target = 3},
	{id = &"G2", title = "Steady harvest", hint = "Harvest 6 field tiles", kind = &"harvested", target = 6},
	{id = &"G3", title = "Growing hamlet", hint = "Reach 10 villagers", kind = &"population", target = 10},
	{id = &"G4", title = "Full larder", hint = "60 food at dawn", kind = &"food", target = 60},
]


static func tick(world: WorldState, emit: Callable) -> void:
	_check(world, emit, false)


static func on_day(world: WorldState, emit: Callable) -> void:
	_check(world, emit, true)
	for town: Town in world.towns.values():
		if not town.lost and town.worker_ids.is_empty():
			emit.call(&"TownLost", {town_id = town.id})


static func progress(world: WorldState, town: Town, goal: Dictionary) -> int:
	match goal.kind:
		&"houses":
			var n := 0
			for bid in town.building_ids:
				var b: Building = world.buildings[bid]
				if b.is_complete() and b.def().get_component(HousingComponent) != null:
					n += 1
			return n
		&"harvested":
			return town.harvested_cells.size()
		&"population":
			return town.worker_ids.size()
		&"food":
			return town.food()
	return 0


static func _check(world: WorldState, emit: Callable, at_dawn: bool) -> void:
	for town: Town in world.towns.values():
		if town.founded or town.lost:
			continue
		for goal: Dictionary in GOALS:
			if town.goals.has(goal.id) or (goal.kind == &"food" and not at_dawn):
				continue
			if progress(world, town, goal) >= goal.target:
				emit.call(&"GoalCompleted", {town_id = town.id, goal = goal.id})
		if town.goals.size() == GOALS.size():
			emit.call(&"TownFounded", {town_id = town.id})
