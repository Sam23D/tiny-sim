extends Node2D
## Game entry: starts what the title screen chose (GameStart: a new game on a seed, or a save
## to load), else a new game on `map_seed`; frames the camera on the camp (also after a restart).

const TILE := 16
const TITLE_SCENE := "res://scenes/title.tscn"

@export var map_seed: int = 1

@onready var _host: LocalHost = $LocalHost
@onready var _camera: DevCamera = $Camera
@onready var _saves: SaveService = $Saves


func _ready() -> void:
	_host.event_emitted.connect(func(ev: Dictionary) -> void:
		if ev.type == &"WorldCreated" or ev.type == &"WorldLoaded":
			_frame_camera.call_deferred())
	var start := GameStart.take()
	if start.get("mode") == &"load" and _saves.load_slot(start.slot):
		return
	_host.new_game(int(start.get("seed", map_seed)))


## Back to the title screen (pause menu "Main menu").
func to_title() -> void:
	get_tree().change_scene_to_file(TITLE_SCENE)


func _frame_camera() -> void:
	var world := _host.world
	_camera.limit_left = 0
	_camera.limit_top = 0
	_camera.limit_right = world.map.width * TILE
	_camera.limit_bottom = world.map.height * TILE
	var camp: Building = world.buildings[world.first_town().hub_id]
	_camera.position = Vector2(camp.cell + camp.def().footprint / 2) * TILE
