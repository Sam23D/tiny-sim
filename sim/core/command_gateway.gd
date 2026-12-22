class_name CommandGateway
extends RefCounted
## Queues player commands, validates them on drain and turns accepted ones into events.
##
## A handler is `func(world: WorldState, actor_id: int, cmd: Dictionary) -> Dictionary` and
## returns `{ok = true, events = [[type, payload], ...]}` or `{ok = false, reason = &"..."}`.
## Handlers never mutate the world; they only describe events.

signal rejected(actor_id: int, cmd: Dictionary, reason: StringName)

var _handlers: Dictionary = {}  # StringName -> Callable
var _queue: Array[Dictionary] = []


func register(type: StringName, handler: Callable) -> void:
	_handlers[type] = handler


func submit(actor_id: int, cmd: Dictionary) -> void:
	_queue.append({actor_id = actor_id, cmd = cmd})


func pending() -> int:
	return _queue.size()


## Validates queued commands in submit order. `emit` is `func(type: StringName, payload: Dictionary)`.
func drain(world: WorldState, emit: Callable) -> void:
	var batch := _queue
	_queue = []
	for entry in batch:
		var actor_id: int = entry.actor_id
		var cmd: Dictionary = entry.cmd
		var handler: Callable = _handlers.get(StringName(cmd.get("type", "")), Callable())
		if not handler.is_valid():
			rejected.emit(actor_id, cmd, &"unknown_command")
			continue
		var result: Dictionary = handler.call(world, actor_id, cmd)
		if not result.get("ok", false):
			rejected.emit(actor_id, cmd, result.get("reason", &"rejected"))
			continue
		for e: Array in result.get("events", []):
			emit.call(e[0], e[1])
