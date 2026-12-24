class_name CropDef
extends Resource
## A field crop. Stage art order: seeded, sprout, ripe, withered (Tiny Farm source).

@export var id: StringName
@export var stage_atlas: Array[Vector2i] = []
@export var days_per_stage: int = 1
@export var wither_days: int = 2
@export var yield_item: StringName
@export var yield_qty: int = 3
## Root crops (M26) stay in the ground through winter: growth and withering pause until spring.
## The others die at the first frost (the first winter dawn).
@export var underground: bool = false
## Order of the Farmhouse panel's crop buttons (M17).
@export var menu_order: int = 0
