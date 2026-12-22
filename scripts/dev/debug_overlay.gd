class_name DebugOverlay
extends CanvasLayer
## Read-only dev HUD: FPS, mouse world position, hovered tile. F3 toggles.

@export var ground: TileMapLayer
@export var host: LocalHost

@onready var _label: Label = $Label


func _process(_delta: float) -> void:
	if not visible:
		return
	var lines := PackedStringArray(["FPS %d" % Engine.get_frames_per_second()])
	if host and host.world:
		lines.append("sim %.2f ms/tick avg, %.2f max  workers %d" % [host.tick_usec_avg / 1000.0,
			host.tick_usec_max / 1000.0, host.world.workers.size()])
	var world := get_viewport().get_canvas_transform().affine_inverse() * get_viewport().get_mouse_position()
	lines.append("mouse %d, %d" % [world.x, world.y])
	if ground:
		var cell := ground.local_to_map(ground.to_local(world))
		lines.append("tile %d, %d  atlas %s" % [cell.x, cell.y, ground.get_cell_atlas_coords(cell)])
	_label.text = "\n".join(lines)


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key.pressed and not key.echo and key.keycode == KEY_F3:
		visible = not visible
