class_name SimClock
extends RefCounted
## Turns real time into whole sim ticks. Pure: no nodes, no signals.

const SPEEDS: Array[int] = [0, 1, 2, 4]

var tick_hz: float
## Caps catch-up after a hitch so one slow frame can't run hundreds of ticks.
var max_ticks_per_frame: int = 8
var _acc: float = 0.0


func _init(hz: float = 2.0) -> void:
	tick_hz = hz


## Returns how many ticks are due after `delta` real seconds at `speed`.
func advance(delta: float, speed: int) -> int:
	if speed <= 0:
		return 0
	_acc += delta * tick_hz * speed
	var due := int(_acc)
	_acc -= due
	return mini(due, max_ticks_per_frame)


## 0..1 progress toward the next tick, for view interpolation.
func alpha() -> float:
	return _acc
