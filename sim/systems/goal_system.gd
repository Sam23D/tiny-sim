class_name GoalSystem
## Goal steps (M13, spec §11): one ordered step at a time. A building step for a workplace
## (woodcutter, well, ...) also needs a worker assigned to one of them. Only the current step is checked,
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
		title = "Open a Quarry", hint = "Stone for the farmhouse and roads."},
	{id = &"S_storage", kind = &"storage_stacks", target = 24,
		title = "Grow storage", hint = "Each stack holds 10 of one good."},
	{id = &"S_farmhouse", kind = &"building", def = &"farmhouse", target = 1,
		title = "Build a Farmhouse", hint = "Steady food. Pick its crop in its panel."},
	{id = &"S_happy", kind = &"house_mood", target = 70,
		title = "Keep a house happy", hint = "Click a house to see what it needs."},
	{id = &"S_harvest", kind = &"harvested", target = 6,
		title = "Harvest 6 fields", hint = "Press F, paint fields by the Farmhouse."},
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
		if step.is_empty() or not met(world, town, step):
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
		&"storage_stacks":  # M21: yard squares + storage buildings' stacks (M16-M20: squares only)
			return town.stacks
		&"house_mood":  # M18: the happiest house
			var best := 0
			for bid in town.building_ids:
				var b: Building = world.buildings[bid]
				if HouseNeeds.is_house(b):
					best = maxi(best, HouseNeeds.house_mood(world, b))
			return best
	return 0


## Workplace building steps need a worker too (M20: open slots staff themselves when someone is idle).
static func needs_worker(step: Dictionary) -> bool:
	return step.kind == &"building" and Defs.building(step.def).get_component(WorkplaceComponent) != null


## Completed buildings of the step's def with at least one worker.
static func staffed(world: WorldState, town: Town, step: Dictionary) -> int:
	var n := 0
	for bid in town.building_ids:
		var b: Building = world.buildings[bid]
		if b.def_id == step.def and b.is_complete() and not b.workers.is_empty():
			n += 1
	return n


## Open slots on the step's completed buildings (M20): 0 means the player closed them all.
static func open_slots(world: WorldState, town: Town, step: Dictionary) -> int:
	var n := 0
	for bid in town.building_ids:
		var b: Building = world.buildings[bid]
		if b.def_id == step.def and b.is_complete():
			n += b.open_slots()
	return n


static func met(world: WorldState, town: Town, step: Dictionary) -> bool:
	if progress(world, town, step) < int(step.target):
		return false
	return not needs_worker(step) or staffed(world, town, step) >= 1


## For saves from before M13: the first step not met yet by what the town has now.
static func first_unmet(world: WorldState, town: Town) -> int:
	for i in STEPS.size():
		if not met(world, town, STEPS[i]):
			return i
	return STEPS.size()
