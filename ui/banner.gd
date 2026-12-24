class_name Banner
extends PanelContainer
## Win and loss screen. Founding the town offers Keep playing; losing offers Restart
## (same seed). Restart is the only thing here that touches the host, via new_game().

@export var host: LocalHost

@onready var _title: Label = %Title
@onready var _body: Label = %Body
@onready var _keep: Button = %Keep
@onready var _restart: Button = %Restart


func _ready() -> void:
	visible = false
	host.event_emitted.connect(_on_event)
	_keep.pressed.connect(hide)
	_restart.pressed.connect(func() -> void: host.new_game(host.world.map_seed))


func _on_event(ev: Dictionary) -> void:
	var world := host.world
	match ev.type:
		&"WorldCreated", &"WorldLoaded":
			visible = false
		&"TownFounded":
			# M27: founded at a spring dawn, once enough villagers made it through the winter.
			_show("Hamlet founded!", "%d villagers made it through the winter (day %d)." % [world.first_town().worker_ids.size(), world.day], true)
		&"TownLost":
			_show("The hamlet is empty", "Everyone had left by day %d." % world.day, false)


func _show(title: String, body: String, won: bool) -> void:
	_title.text = title
	_body.text = body
	_keep.visible = won
	visible = true
