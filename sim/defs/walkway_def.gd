class_name WalkwayDef
extends Resource
## A walkway type (dirt path, stone road): painted cell by cell, laid by idle villagers, and
## faster to walk on than grass (M10).

@export var id: StringName
@export var display_name: String
## Move points to step onto a finished cell (MoveCosts: grass 100, lower is faster).
@export var move_cost: int = 100
## Materials per cell, fetched from storage by the worker who lays it.
@export var cost: Dictionary = {}
## Ticks of work to lay one cell.
@export var labour_ticks: int = 6
@export var atlas_source: int = 0
@export var atlas: Vector2i
## Blueprint menu (Paths section).
@export var menu_order: int = 0
@export_multiline var description: String = ""
