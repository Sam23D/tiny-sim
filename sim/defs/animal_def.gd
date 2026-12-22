class_name AnimalDef
extends Resource
## A kind of farm animal kept in a pen (M11): what it gives, drinks and how fast it breeds.

@export var id: StringName
@export var display_name: String
@export var plural: String
## Sprite (Tiny Farm, one frame; the view flips it to face its way).
@export var atlas_source: int = 1
@export var atlas: Vector2i
## Item made each watered dawn, per animal; tagged food for eggs and milk.
@export var product: StringName
@export var product_per_day: int = 1
## Water each animal drinks from the pen's trough at dawn.
@export var water_per_day: int = 1
## Watered dawns between births (needs at least 2 animals and room in the pen).
@export var breed_days: int = 2
## Toast words: "A chick hatched" / "A calf was born".
@export var birth_text: String = ""
