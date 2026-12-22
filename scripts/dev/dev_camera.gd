class_name DevCamera
extends Camera2D
## Free-fly dev camera: arrows/WASD pan, wheel zoom, middle-drag pan.

@export var pan_speed: float = 200.0
@export var zoom_step: float = 0.25
@export var min_zoom: float = 0.5
@export var max_zoom: float = 6.0

var _dragging := false


func _process(delta: float) -> void:
	var dir := Input.get_vector(&"ui_left", &"ui_right", &"ui_up", &"ui_down")
	position += dir * pan_speed * delta / zoom.x


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		match mb.button_index:
			MOUSE_BUTTON_WHEEL_UP:
				if mb.pressed: _set_zoom(zoom.x + zoom_step)
			MOUSE_BUTTON_WHEEL_DOWN:
				if mb.pressed: _set_zoom(zoom.x - zoom_step)
			MOUSE_BUTTON_MIDDLE:
				_dragging = mb.pressed
	elif event is InputEventMouseMotion and _dragging:
		position -= (event as InputEventMouseMotion).relative / zoom.x


func _set_zoom(value: float) -> void:
	var z := clampf(value, min_zoom, max_zoom)
	zoom = Vector2(z, z)
