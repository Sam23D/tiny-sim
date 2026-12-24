class_name WorkersView
extends Node2D
## Spawns a WorkerView per worker and routes worker events to it. Read-only.

const WORKER_SCENE := preload("res://view/worker_view.tscn")

@export var host: LocalHost
@export var tools: ToolController

## A villager's tool struck while working (WorkFx throws chips).
signal worker_hit(worker_id: int)

var _views: Dictionary = {}  # worker id -> WorkerView
var _selected := -1


func _ready() -> void:
	host.event_emitted.connect(_on_event)
	if tools:
		tools.worker_selected.connect(_on_worker_selected)


func _on_event(ev: Dictionary) -> void:
	match ev.type:
		&"WorldCreated":
			_clear()
		&"WorldLoaded":
			_clear()
			for w: Worker in host.world.workers.values():
				_spawn(w)
		&"WorkerArrived":
			_spawn(host.world.workers[ev.worker_id])
		&"WorkerMoved":
			# Slow ground takes longer to cross; fast ground lets two steps fit in a tick (M10).
			_views[ev.worker_id].move_to(ev.to, _step_seconds() * ev.get("cost", MoveCosts.GRASS) / MoveCosts.GRASS)
		&"WorkerLeft":
			if _views.has(ev.worker_id):
				_views[ev.worker_id].queue_free()
				_views.erase(ev.worker_id)
		_:
			if ev.has("worker_id") and _views.has(ev.worker_id) and host.world.workers.has(ev.worker_id):
				_views[ev.worker_id].refresh(host.world.workers[ev.worker_id], host.world)


func _spawn(w: Worker) -> void:
	var view: WorkerView = WORKER_SCENE.instantiate()
	add_child(view)
	view.setup(w)
	view.hit.connect(worker_hit.emit)
	view.refresh(w, host.world)
	_views[w.id] = view


func _clear() -> void:
	for v: Node in _views.values():
		v.queue_free()
	_views.clear()
	_selected = -1


func _process(_delta: float) -> void:
	var paused := host.world == null or host.world.speed == 0
	for v: WorkerView in _views.values():
		v.paused = paused


## The on-screen view of a worker, or null (EmoteLayer follows it).
func view_of(worker_id: int) -> WorkerView:
	return _views.get(worker_id)


func _on_worker_selected(worker_id: int) -> void:
	if _views.has(_selected):
		_views[_selected].set_selected(false)
	_selected = worker_id
	if _views.has(worker_id):
		_views[worker_id].set_selected(true)


## Real seconds per tick at the current speed, so tweens finish as the next step lands.
func _step_seconds() -> float:
	return 1.0 / (host.tick_hz * maxi(host.world.speed, 1))
