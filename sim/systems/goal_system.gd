class_name GoalSystem
## Goal steps (M13, spec §11): one ordered step at a time. Only the current step is checked,
## every tick; when it's met, GoalCompleted moves the town to the next one. A step already met
## when it comes up (a building put up early) completes on the next tick, so every step gets
## its own event. Passing the last step (20 villagers) founds the hamlet (TownFounded).
## Nobody left at a rollover -> TownLost.

const STEPS := [
	{id = &"S_woodcutter", kind = &"building", def = &"woodcutter", target = 1,
		title = "Build a Woodcutter", hint = "Every building needs wood."},
	{id = &"S_well", kind = &"building", def = &"well", target = 1,
		title = "Dig a Well", hint = "Villagers drink at dawn."},
	{id = &"S_house1", kind = &"building", def = &"house", target = 1,
		title = "Build a House", hint = "Homeless villagers leave after 3 nights."},
	{id = &"S_forager", kind = &"building", def = &"forager", target = 1,
		title = "Build a Forager", hint = "Berries before the first 30 run out."},
	{id = &"S_houses3", kind = &"building", def = &"house", target = 3,
		title = "Build 3 Houses", hint = "Beds for everyone you started with."},
	{id = &"S_quarry", kind = &"building", def = &"quarry", target = 1,
		title = "Open a Quarry", hint = "Stone for storehouse and farm."},
	{id = &"S_storehouse", kind = &"building", def = &"storehouse", target = 1,
		title = "Build a Storehouse", hint = "The camp fills up with water and goods."},
	{id = &"S_farmhouse", kind = &"building", def = &"farmhouse", target = 1,
		title = "Build a Farmhouse", hint = "Carrots: steady food."},
	{id = &"S_harvest", kind = &"harvested", target = 6,
		title = "Harvest 6 fields", hint = "Paint fields near the Farmhouse with F."},
	{id = &"S_coop", kind = &"building", def = &"chicken_coop", target = 1,
		title = "Build a Chicken Coop", hint = "Eggs every day. Give it a rancher."},
	{id = &"S_houses6", kind = &"building", def = &"house", target = 6,
		title = "Build 6 Houses", hint = "Room for the hamlet to grow."},
	{id = &"S_pop20", kind = &"population", target = 20,
		title = "Reach 20 villagers", hint = "Needs free beds, food and water."},
]


static func tick(world: WorldState, emit: Callable) -> void:
	for town: Town in world.towns.values():
		if town.founded or town.lost:
			continue
		var step := current(town)
		if step.is_empty() or progress(world, town, step) < int(step.target):
			continue
		emit.call(&"GoalCompleted", {town_id = town.id, step = step.id, index = town.goal_step})
		if town.goal_step >= STEPS.size():  # apply() already advanced past the last step
			emit.call(&"TownFounded", {town_id = town.id})


static func on_day(world: WorldState, emit: Callable) -> void:
	for town: Town in world.towns.values():
		if not town.lost and town.worker_ids.is_empty():
			emit.call(&"TownLost", {town_id = town.id})


## The town's current step, or {} once every step is done.
static func current(town: Town) -> Dictionary:
	return STEPS[town.goal_step] if town.goal_step >= 0 and town.goal_step < STEPS.size() else {}


static func index_of(step_id: StringName) -> int:
	for i in STEPS.size():
		if STEPS[i].id == step_id:
			return i
	return -1


static func progress(world: WorldState, town: Town, step: Dictionary) -> int:
	match step.kind:
		&"building":
			var n := 0
			for bid in town.building_ids:
				var b: Building = world.buildings[bid]
				if b.def_id == step.def and b.is_complete():
					n += 1
			return n
		&"harvested":
			return town.harvested_cells.size()
		&"population":
			return town.worker_ids.size()
	return 0


## For saves from before M13: the first step not met yet by what the town has now.
static func first_unmet(world: WorldState, town: Town) -> int:
	for i in STEPS.size():
		if progress(world, town, STEPS[i]) < int(STEPS[i].target):
			return i
	return STEPS.size()
