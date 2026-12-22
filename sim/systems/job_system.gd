class_name JobSystem
## Idle workers pick their next job: deliver what they carry -> work their slot ->
## (M2: build, haul) -> wander. Also runs the wander job itself.

const WANDER_RADIUS := 4
const WANDER_TRIES := 6
const PAUSE_MIN := 4
const PAUSE_MAX := 12


static func tick(world: WorldState, emit: Callable) -> void:
	for w: Worker in world.workers.values():
		if w.job != null:
			if w.job.kind == Job.Kind.WANDER:
				_run_wander(world, w, emit)
			continue
		if w.carry_qty > 0 and HaulSystem.try_deliver(world, w, emit):
			continue
		if w.assignment >= 0 and GatherSystem.try_take(world, w, emit):
			continue
		_start_wander(world, w, emit)


## Assigned workers mill around their workplace; everyone else around the camp.
static func _start_wander(world: WorldState, w: Worker, emit: Callable) -> void:
	var anchor_id: int = w.assignment if w.assignment >= 0 else (world.towns[w.town_id] as Town).hub_id
	var anchor: Vector2i = world.buildings[anchor_id].door_cell() + Vector2i.DOWN
	for i in WANDER_TRIES:
		var target := anchor + Vector2i(world.rng.randi_range(-WANDER_RADIUS, WANDER_RADIUS),
			world.rng.randi_range(0, WANDER_RADIUS))
		if not world.is_walkable(target):
			continue
		var path: Variant = world.nav.steps(w.cell, target)
		if path == null:
			continue
		emit.call(&"JobTaken", {worker_id = w.id, kind = Job.Kind.WANDER, phase = Job.Phase.TO_TARGET,
			node_id = -1, building_id = w.assignment, storage_id = -1, work_until = -1, path = path})
		return
	emit.call(&"JobTaken", {worker_id = w.id, kind = Job.Kind.WANDER, phase = Job.Phase.WORKING,
		node_id = -1, building_id = w.assignment, storage_id = -1,
		work_until = world.tick + PAUSE_MAX, path = []})


static func _run_wander(world: WorldState, w: Worker, emit: Callable) -> void:
	var job := w.job
	if job.phase == Job.Phase.TO_TARGET and w.path.is_empty():
		emit.call(&"JobPhaseChanged", {worker_id = w.id, phase = Job.Phase.WORKING,
			work_until = world.tick + world.rng.randi_range(PAUSE_MIN, PAUSE_MAX), storage_id = -1, path = []})
	elif job.phase == Job.Phase.WORKING and world.tick >= job.work_until:
		emit.call(&"JobEnded", {worker_id = w.id, reason = &"idle_done"})
