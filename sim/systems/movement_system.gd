class_name MovementSystem
## Moves workers along their paths at the speed of the ground they step onto (M10). Each tick
## a walker gains MoveCosts.PER_TICK points and steps while it has the next cell's cost, at most
## MAX_STEPS_PER_TICK steps a tick. Banked points come from the last step (move_progress +
## 100 per tick since), so walking needs no event on ticks without a step. On grass (cost 100)
## this is one cell per tick, as before.


static func tick(world: WorldState, emit: Callable) -> void:
	for w: Worker in world.workers.values():
		if w.path.is_empty():
			continue
		# Uncapped: the step limit bounds speed, and a rock (333) needs more than 200 banked.
		var budget := w.move_progress + MoveCosts.PER_TICK * (world.tick - w.last_step_tick)
		for i in MoveCosts.MAX_STEPS_PER_TICK:
			if w.path.is_empty():
				break
			var next: Vector2i = w.path[0]
			var cost := world.move_cost(next)
			if cost <= 0:
				emit.call(&"JobEnded", {worker_id = w.id, reason = &"path_blocked"})
				break
			if budget < cost:
				break
			budget -= cost
			# apply() moves the worker, pops the path and stores the leftover points.
			emit.call(&"WorkerMoved", {worker_id = w.id, from = w.cell, to = next, cost = cost, progress = budget})
