class_name ItemDef
extends Resource
## A carryable good. Tags group goods for rules (e.g. any `food` can be eaten).

@export var id: StringName
@export var display_name: String
@export var tags: Array[StringName] = []
## World tileset source (0 = Tiny Town, 1 = Tiny Farm) and atlas coords of the icon.
@export var icon_source: int = 0
@export var icon_atlas: Vector2i
## Sprite drawn on a storage square holding this good (M16): source and atlas coords.
@export var stack_source: int = 0
@export var stack_atlas: Vector2i


func has_tag(tag: StringName) -> bool:
	return tags.has(tag)
