class_name GameHotkeys
extends Node
## Global shortcuts that become sim commands. Space toggles pause, 1/2/3 pick 1x/2x/4x.

@export var host: LocalHost

var _resume_speed := 1


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"speed_toggle_pause"):
		var speed := host.world.speed
		if speed == 0:
			_set_speed(_resume_speed)
		else:
			_resume_speed = speed
			_set_speed(0)
	elif event.is_action_pressed(&"speed_1"):
		_set_speed(1)
	elif event.is_action_pressed(&"speed_2"):
		_set_speed(2)
	elif event.is_action_pressed(&"speed_3"):
		_set_speed(4)
	else:
		return
	get_viewport().set_input_as_handled()


func _set_speed(multiplier: int) -> void:
	host.submit({type = &"SetSpeed", multiplier = multiplier})
