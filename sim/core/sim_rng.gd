class_name SimRng
extends RefCounted
## Seeded RNG owned by the world. Roll it when *creating* events, never inside apply(),
## so replaying the same events gives the same world.

var _rng := RandomNumberGenerator.new()


func _init(seed_value: int = 0) -> void:
	_rng.seed = seed_value


func randi_range(from: int, to: int) -> int:
	return _rng.randi_range(from, to)


func randf() -> float:
	return _rng.randf()


func get_state() -> int:
	return _rng.state


func set_state(value: int) -> void:
	_rng.state = value
