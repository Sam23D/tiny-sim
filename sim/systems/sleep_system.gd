class_name SleepSystem
## Night: at dusk everyone not carrying drops their job; idle workers then walk home (or to the
## camp when homeless) and sleep until dawn. Carriers finish their trip first.

const CAMP_SPREAD := 2
## Workers wake over this many ticks after dawn (by id), so they don't all path at once.
const WAKE_SPREAD := 10


static func tick(world: WorldState, emit: Callable) -> void:
	var dusk := world.time_of_day() == world.night_start()
	for w: Worker in world.workers.values():
		var job := w.job
		if job == null or w.leaving:
			continue
		if job.kind == Job.Kind.SLEEP:
			_run(world, w, emit)
		elif dusk and w.carry_qty == 0:
			emit.call(&"JobEnded", {worker_id = w.id, reason = &"night"})


## Idle worker at night: go to bed.
static func start(world: WorldState, w: Worker, emit: Callable) -> void:
	var target := _bed_cell(world, w)
	var path: Variant = world.nav.steps(w.cell, target)
	if path == null or (path as Array).is_empty():
		emit.call(&"JobTaken", {worker_id = w.id, kind = Job.Kind.SLEEP, phase = Job.Phase.WORKING,
			work_until = wake_tick(world, w), path = []})
		return
	emit.call(&"JobTaken", {worker_id = w.id, kind = Job.Kind.SLEEP, phase = Job.Phase.TO_TARGET,
		building_id = w.home, path = path})


## Bedtime is spread over the first ticks of the night like waking is.
static func bedtime(world: WorldState, w: Worker) -> bool:
	return world.time_of_day() >= world.night_start() + w.id % WAKE_SPREAD


static func wake_tick(world: WorldState, w: Worker) -> int:
	return world.dawn_tick() + w.id % WAKE_SPREAD


## Asleep inside a house (views hide these workers).
static func is_indoors(w: Worker) -> bool:
	return w.job != null and w.job.kind == Job.Kind.SLEEP and w.job.phase == Job.Phase.WORKING \
		and w.home >= 0 and w.job.building_id == w.home


static func _run(world: WorldState, w: Worker, emit: Callable) -> void:
	var job := w.job
	if job.phase == Job.Phase.TO_TARGET and w.path.is_empty():
		emit.call(&"JobPhaseChanged", {worker_id = w.id, phase = Job.Phase.WORKING,
			work_until = wake_tick(world, w), storage_id = -1, path = []})
	elif job.phase == Job.Phase.WORKING and world.tick >= job.work_until:
		emit.call(&"JobEnded", {worker_id = w.id, reason = &"dawn"})


static func _bed_cell(world: WorldState, w: Worker) -> Vector2i:
	if w.home >= 0:
		return (world.buildings[w.home] as Building).door_cell()
	var front: Vector2i = world.buildings[(world.towns[w.town_id] as Town).hub_id].door_front()
	for i in 4:
		var c := front + Vector2i(world.rng.randi_range(-CAMP_SPREAD, CAMP_SPREAD), world.rng.randi_range(0, CAMP_SPREAD))
		if world.is_walkable(c):
			return c
	return front
