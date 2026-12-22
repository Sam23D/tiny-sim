class_name EventBus
extends RefCounted
## Collects events produced during a step and publishes them to views on flush().
## An event is a Dictionary: payload fields plus `id`, `tick` and `type`.

signal event_emitted(event: Dictionary)

var last_event_id: int = 0
## When true every event is kept in `history` (tests, replays).
var record: bool = false
var history: Array[Dictionary] = []
var _pending: Array[Dictionary] = []


func make(tick: int, type: StringName, payload: Dictionary) -> Dictionary:
	last_event_id += 1
	var ev := payload.duplicate()
	ev.id = last_event_id
	ev.tick = tick
	ev.type = type
	return ev


func push(ev: Dictionary) -> void:
	_pending.append(ev)
	if record:
		history.append(ev)


func flush() -> void:
	var batch := _pending
	_pending = []
	for ev in batch:
		event_emitted.emit(ev)
