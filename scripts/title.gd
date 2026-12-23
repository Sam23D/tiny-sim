extends Node2D
## Title screen (M15): the demo hamlet behind the menu. Starts the demo and frames the camera.

@onready var _host: LocalHost = $LocalHost
@onready var _director: DemoDirector = $DemoDirector
@onready var _camera: TitleCamera = $Camera


func _ready() -> void:
	_host.event_emitted.connect(func(ev: Dictionary) -> void:
		if ev.type == &"WorldCreated":
			_camera.frame.call_deferred(_host.world))
	_director.start()
