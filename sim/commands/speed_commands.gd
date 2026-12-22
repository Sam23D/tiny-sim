class_name SpeedCommands
## SetSpeed{multiplier}: 0 pauses, otherwise 1, 2 or 4.


static func register(gateway: CommandGateway) -> void:
	gateway.register(&"SetSpeed", SpeedCommands.set_speed)


static func set_speed(world: WorldState, _actor_id: int, cmd: Dictionary) -> Dictionary:
	var multiplier: int = cmd.get("multiplier", -1)
	if not SimClock.SPEEDS.has(multiplier):
		return {ok = false, reason = &"invalid_speed"}
	if multiplier == world.speed:
		return {ok = true, events = []}
	return {ok = true, events = [[&"SpeedChanged", {speed = multiplier}]]}
