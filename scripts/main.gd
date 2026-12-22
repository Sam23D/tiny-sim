extends Node2D
## Game entry: starts a new game and frames the camera on the camp (also after a restart).

const TILE := 16

@export var map_seed: int = 1

@onready var _host: LocalHost = $LocalHost
@onready var _camera: DevCamera = $Camera


func _ready() -> void:
	_host.event_emitted.connect(func(ev: Dictionary) -> void:
		if ev.type == &"WorldCreated" or ev.type == &"WorldLoaded":
			_frame_camera.call_deferred())
	_host.new_game(map_seed)


func _frame_camera() -> void:
	var world := _host.world
	_camera.limit_left = 0
	_camera.limit_top = 0
	_camera.limit_right = world.map.width * TILE
	_camera.limit_bottom = world.map.height * TILE
	var camp: Building = world.buildings[world.first_town().hub_id]
	_camera.position = Vector2(camp.cell + camp.def().footprint / 2) * TILE
