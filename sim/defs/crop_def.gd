class_name CropDef
extends Resource
## A field crop. Stage art order: seeded, sprout, ripe, withered (Tiny Farm source).

@export var id: StringName
@export var stage_atlas: Array[Vector2i] = []
@export var days_per_stage: int = 1
@export var wither_days: int = 2
@export var yield_item: StringName
@export var yield_qty: int = 3
## Order of the Farmhouse panel's crop buttons (M17).
@export var menu_order: int = 0
