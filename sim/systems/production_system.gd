class_name ProductionSystem
## Workplaces with a RecipeComponent (the well): assigned workers walk to the door front, work
## the recipe, then carry the output to storage like a harvest. They stop when the town holds
## the recipe's reserve or no storage has room. Input-free recipes only for now.


static func tick(world: WorldState, emit: Callable) -> void:
	for w: Worker in world.workers.values():
		var job := w.job
		if job == null or job.kind != Job.Kind.CRAFT:
			continue
		if job.phase == Job.Phase.TO_TARGET and w.path.is_empty():
			_start_work(world, w, emit)
		elif job.phase == Job.Phase.WORKING and world.tick >= job.work_until:
			_finish(world, w, emit)


## Gives an assigned idle worker a craft job. False when there's nothing to do or no way there.
static func try_take(world: WorldState, w: Worker, emit: Callable) -> bool:
	var b: Building = world.buildings[w.assignment]
	if not has_targets(world, b):
		return false
	var path: Variant = world.nav.steps(w.cell, b.door_front())
	if path == null:
		return false
	emit.call(&"JobTaken", {worker_id = w.id, kind = Job.Kind.CRAFT, phase = Job.Phase.TO_TARGET,
		building_id = b.id, storage_id = -1, work_until = -1, path = path})
	return true


## Read-only: should this workplace's workers be making its recipe right now?
static func has_targets(world: WorldState, b: Building) -> bool:
	return _state(world, b) == &"working"


## Read-only status line for the building panel.
static func status(world: WorldState, b: Building) -> String:
	var recipe := b.def().get_component(RecipeComponent) as RecipeComponent
	if recipe == null:
		return ""
	var item := Defs.item(recipe.output).display_name.to_lower()
	match _state(world, b):
		&"blueprint":
			return ""
		&"enough":
			var town: Town = world.towns[b.town_id]
			return "Enough %s stored (%d/%d)" % [item, town.amount(recipe.output), reserve(world, town, recipe)]
		&"full":
			return "Storage full"
	return "Making %s" % item if b.workers.size() > 0 else "No workers"


## How much of the recipe's output the town keeps before workers stop (0 = no limit).
## Water recipes also keep each pen's daily drink (M11), so troughs don't run dry while the
## well sits at its villager reserve.
static func reserve(world: WorldState, town: Town, recipe: RecipeComponent) -> int:
	if recipe.keep_per_head <= 0:
		return 0
	var keep := maxi(recipe.keep_min, recipe.keep_per_head * town.worker_ids.size())
	if recipe.output == &"water":
		keep += RanchSystem.daily_water(world, town)
	return keep


## &"blueprint", &"enough" (reserve met), &"full" (no storage room) or &"working".
static func _state(world: WorldState, b: Building) -> StringName:
	var recipe := b.def().get_component(RecipeComponent) as RecipeComponent
	if recipe == null or not b.is_complete():
		return &"blueprint"
	var town: Town = world.towns[b.town_id]
	var keep := reserve(world, town, recipe)
	if keep > 0 and town.amount(recipe.output) >= keep:
		return &"enough"
	if not HaulSystem.has_room(world, b.town_id):
		return &"full"
	return &"working"


static func _start_work(world: WorldState, w: Worker, emit: Callable) -> void:
	var b: Building = world.buildings.get(w.job.building_id)
	if b == null or not b.is_complete():
		emit.call(&"JobEnded", {worker_id = w.id, reason = &"target_gone"})
		return
	var recipe := b.def().get_component(RecipeComponent) as RecipeComponent
	var workplace := b.def().get_component(WorkplaceComponent) as WorkplaceComponent
	var ticks := w.work_ticks(recipe.work_ticks, workplace.work_speed)
	emit.call(&"JobPhaseChanged", {worker_id = w.id, phase = Job.Phase.WORKING,
		work_until = world.tick + ticks, storage_id = -1, path = []})


static func _finish(world: WorldState, w: Worker, emit: Callable) -> void:
	var b: Building = world.buildings.get(w.job.building_id)
	if b == null:
		emit.call(&"JobEnded", {worker_id = w.id, reason = &"target_gone"})
		return
	var recipe := b.def().get_component(RecipeComponent) as RecipeComponent
	emit.call(&"CraftCompleted", {worker_id = w.id, building_id = b.id, item = recipe.output,
		qty = mini(recipe.output_qty, Worker.CARRY_MAX - w.carry_qty)})
	HaulSystem.continue_to_storage(world, w, emit)
