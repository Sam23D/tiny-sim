extends Node2D
## Game entry: starts a new game and frames the camera on the camp.

const TILE := 16

@export var map_seed: int = 1

@onready var _host: LocalHost = $LocalHost
@onready var _camera: DevCamera = $Camera


func _ready() -> void:
	_host.new_game(map_seed)
	var world := _host.world
	_camera.limit_left = 0
	_camera.limit_top = 0
	_camera.limit_right = world.map.width * TILE
	_camera.limit_bottom = world.map.height * TILE
	var camp := world.buildings.values()[0] as Building
	_camera.position = Vector2(camp.cell + camp.def().footprint / 2) * TILE
