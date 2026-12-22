class_name WorkplaceComponent
extends Resource
## Worker slots the player fills with [-]/[+].

@export var slots: int = 2
@export var work_speed: float = 1.0
## Badge shown over assigned workers (world tileset source + atlas coords).
@export var tool_source: int = 0
@export var tool_atlas: Vector2i = Vector2i(8, 10)
