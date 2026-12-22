class_name DevCamera
extends Camera2D
## Free camera: WASD/arrows pan, wheel zoom, middle-drag pan. Stays inside Camera2D limits.

@export var pan_speed: float = 200.0
@export var zoom_step: float = 0.25
@export var min_zoom: float = 0.5
@export var max_zoom: float = 6.0

var _dragging := false


func _process(delta: float) -> void:
	var dir := Input.get_vector(&"cam_left", &"cam_right", &"cam_up", &"cam_down")
	if dir != Vector2.ZERO:
		position += dir * pan_speed * delta / zoom.x
		_clamp_to_limits()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		# Wheel over a panel never zooms. A ScrollContainer at its top/bottom limit (or a
		# non-scrolling part of a panel) lets the wheel through to _unhandled_input.
		if mb.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN] \
				and get_viewport().gui_get_hovered_control() != null:
			return
		match mb.button_index:
			MOUSE_BUTTON_WHEEL_UP:
				if mb.pressed: _set_zoom(zoom.x + zoom_step)
			MOUSE_BUTTON_WHEEL_DOWN:
				if mb.pressed: _set_zoom(zoom.x - zoom_step)
			MOUSE_BUTTON_MIDDLE:
				_dragging = mb.pressed
	elif event is InputEventMouseMotion and _dragging:
		position -= (event as InputEventMouseMotion).relative / zoom.x
		_clamp_to_limits()


func _set_zoom(value: float) -> void:
	var z := clampf(value, min_zoom, max_zoom)
	zoom = Vector2(z, z)
	_clamp_to_limits()


## Keeps `position` where the view can still move, so panning never "sticks" past an edge.
func _clamp_to_limits() -> void:
	var half := get_viewport_rect().size / zoom / 2.0
	var lo := Vector2(limit_left, limit_top) + half
	var hi := Vector2(limit_right, limit_bottom) - half
	if lo.x <= hi.x:
		position.x = clampf(position.x, lo.x, hi.x)
	if lo.y <= hi.y:
		position.y = clampf(position.y, lo.y, hi.y)
