class_name TitleCamera
extends Camera2D
## Drifts slowly around a point (the demo camp) on a Lissajous path, inside the map limits.

const TILE := 16

@export var radius := Vector2(120, 48)
@export var period := 90.0  # seconds for one sweep

var focus := Vector2.ZERO
var _t := 0.0


func frame(world: WorldState) -> void:
	limit_left = 0
	limit_top = 0
	limit_right = world.map.width * TILE
	limit_bottom = world.map.height * TILE
	var camp: Building = world.buildings[world.first_town().hub_id]
	focus = Vector2(camp.cell + camp.def().footprint / 2) * TILE + Vector2(-64, 0)  # menu on the left
	position = focus


func _process(delta: float) -> void:
	_t += delta * TAU / period
	position = (focus + Vector2(sin(_t) * radius.x, sin(_t * 2.0) * radius.y)).round()
