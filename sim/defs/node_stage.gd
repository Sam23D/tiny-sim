class_name NodeStage
extends Resource
## One visual/logic stage of a resource node (sapling, mature, stump...).

@export var name: StringName
@export var source: int = 0
@export var atlas: Vector2i
## Extra tile drawn one cell above (tall trees). (-1, -1) = none.
@export var top_atlas: Vector2i = Vector2i(-1, -1)
## Stage index reached after `NodeDef.grow_days` days. -1 = stays.
@export var grow_to: int = -1
## Stage index after a harvest. -2 = not harvestable here, -1 = node removed.
@export var harvest_to: int = -2
## Move points to step onto this node (MoveCosts: 100 = grass). 0 = solid.
@export var move_cost: int = 0
