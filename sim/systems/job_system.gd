class_name JobSystem
## Idle workers pick their next job: deliver (or drop) what they carry -> at night fetch food or
## wood for home (M18), then sleep ->
## work their slot (gather / farm / craft) -> build, lay walkways, haul piles -> wander.
## Unassigned villagers go straight to the town jobs; since M25 a villager whose workplace has
## nothing to do right now pitches in too (one short job at a time, keeping their slot), and goes
## back to the workplace as soon as it has work again. Also runs the wander job. Leavers are
## DaySystem's.

const WANDER_RADIUS := 4
const WANDER_TRIES := 6
const PAUSE_MIN := 4
const PAUSE_MAX := 12
## Town jobs a villager can pitch in with (M25).
const TOWN_JOBS: Array[Job.Kind] = [Job.Kind.CLEAR, Job.Kind.SUPPLY, Job.Kind.BUILD, Job.Kind.PAVE, Job.Kind.HAUL]

## An assigned villager looks for a town job on one tick in HELP_EVERY (staggered by id, so the
## dawn rush doesn't search every site for everyone at once); in between they wander a little.
const HELP_EVERY := 4

## Off (tests of other rules): assigned villagers with nothing to do wander, as before M25.
static var pitch_in := true


static func tick(world: WorldState, emit: Callable) -> void:
	for w: Worker in world.workers.values():
		if w.leaving:
			continue
		if w.job != null:
			if w.job.kind == Job.Kind.WANDER:
				_run_wander(world, w, emit)
			continue
		if w.carry_qty > 0:
			HaulSystem.deliver_or_drop(world, w, emit)
			continue
		if world.is_night():
			if HouseNeeds.try_shop(world, w, emit):  # M18: one load home for the pantry first
				continue
			if SleepSystem.bedtime(world, w):
				SleepSystem.start(world, w, emit)
			continue
		if w.assignment >= 0 and _take_workplace_job(world, w, emit):
			continue
		if (w.assignment < 0 or (pitch_in and (world.tick + w.id) % HELP_EVERY == 0)) and _take_town_job(world, w, emit):
			continue
		_start_wander(world, w, emit)


## Build, lay a walkway or haul a pile, in that order.
static func _take_town_job(world: WorldState, w: Worker, emit: Callable) -> bool:
	return ConstructionSystem.try_take(world, w, emit) or WalkwaySystem.try_take(world, w, emit) \
		or HaulSystem.try_haul(world, w, emit)


## Read-only: an assigned villager out on a town job because their workplace had nothing to do.
static func is_helping(w: Worker) -> bool:
	return w.assignment >= 0 and w.job != null and TOWN_JOBS.has(w.job.kind)


## Read-only: does the workplace have anything for its workers to do?
static func has_work(world: WorldState, b: Building) -> bool:
	if b.def().get_component(FarmComponent) != null:
		return FarmSystem.has_targets(world, b)
	if b.def().get_component(RecipeComponent) != null:
		return ProductionSystem.has_targets(world, b)
	if b.def().get_component(AnimalPenComponent) != null:
		return RanchSystem.has_targets(world, b)
	return GatherSystem.has_targets(world, b)


static func _take_workplace_job(world: WorldState, w: Worker, emit: Callable) -> bool:
	var b: Building = world.buildings[w.assignment]
	if b.def().get_component(FarmComponent) != null:
		return FarmSystem.try_take(world, w, emit)
	if b.def().get_component(RecipeComponent) != null:
		return ProductionSystem.try_take(world, w, emit)
	if b.def().get_component(AnimalPenComponent) != null:
		return RanchSystem.try_take(world, w, emit)
	return GatherSystem.try_take(world, w, emit)


## Assigned workers mill around their workplace; everyone else around the camp.
static func _start_wander(world: WorldState, w: Worker, emit: Callable) -> void:
	var anchor_id: int = w.assignment if w.assignment >= 0 else (world.towns[w.town_id] as Town).hub_id
	var anchor: Vector2i = world.buildings[anchor_id].door_front()
	for i in WANDER_TRIES:
		var target := anchor + Vector2i(world.rng.randi_range(-WANDER_RADIUS, WANDER_RADIUS),
			world.rng.randi_range(0, WANDER_RADIUS))
		if not world.is_walkable(target):
			continue
		var path: Variant = world.nav.steps(w.cell, target)
		if path == null:
			continue
		emit.call(&"JobTaken", {worker_id = w.id, kind = Job.Kind.WANDER, phase = Job.Phase.TO_TARGET,
			building_id = w.assignment, path = path})
		return
	emit.call(&"JobTaken", {worker_id = w.id, kind = Job.Kind.WANDER, phase = Job.Phase.WORKING,
		building_id = w.assignment, work_until = world.tick + PAUSE_MAX, path = []})


static func _run_wander(world: WorldState, w: Worker, emit: Callable) -> void:
	var job := w.job
	if job.phase == Job.Phase.TO_TARGET and w.path.is_empty():
		emit.call(&"JobPhaseChanged", {worker_id = w.id, phase = Job.Phase.WORKING,
			work_until = world.tick + world.rng.randi_range(PAUSE_MIN, PAUSE_MAX), path = []})
	elif job.phase == Job.Phase.WORKING and world.tick >= job.work_until:
		emit.call(&"JobEnded", {worker_id = w.id, reason = &"idle_done"})
