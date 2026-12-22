class_name MovementSystem
## Moves every worker with a path one cell per tick.


static func tick(world: WorldState, emit: Callable) -> void:
	for w: Worker in world.workers.values():
		if w.path.is_empty():
			continue
		var next: Vector2i = w.path[0]
		if not world.is_walkable(next):
			emit.call(&"JobEnded", {worker_id = w.id, reason = &"path_blocked"})
			continue
		emit.call(&"WorkerMoved", {worker_id = w.id, from = w.cell, to = next})
