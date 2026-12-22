class_name WorkersView
extends Node2D
## Spawns a WorkerView per worker and routes worker events to it. Read-only.

const WORKER_SCENE := preload("res://view/worker_view.tscn")

@export var host: LocalHost

var _views: Dictionary = {}  # worker id -> WorkerView


func _ready() -> void:
	host.event_emitted.connect(_on_event)


func _on_event(ev: Dictionary) -> void:
	match ev.type:
		&"WorldCreated":
			for v: Node in _views.values():
				v.queue_free()
			_views.clear()
		&"WorkerArrived":
			var view: WorkerView = WORKER_SCENE.instantiate()
			add_child(view)
			view.setup(host.world.workers[ev.worker_id])
			_views[ev.worker_id] = view
		&"WorkerMoved":
			_views[ev.worker_id].move_to(ev.to, _step_seconds())
		&"WorkerLeft":
			if _views.has(ev.worker_id):
				_views[ev.worker_id].queue_free()
				_views.erase(ev.worker_id)
		_:
			if ev.has("worker_id") and _views.has(ev.worker_id):
				_views[ev.worker_id].refresh(host.world.workers[ev.worker_id], host.world)


## Real seconds per tick at the current speed, so tweens finish as the next step lands.
func _step_seconds() -> float:
	return 1.0 / (host.tick_hz * maxi(host.world.speed, 1))
