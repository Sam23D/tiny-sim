class_name MapData
extends RefCounted
## Terrain grid plus the initial node spawns produced by MapGen.

enum Terrain { GRASS, TUFTS, FLOWERS, FOREST }

var width: int
var height: int
var terrain: PackedByteArray
var camp_cell: Vector2i  # top-left of the camp footprint
var spawns: Array[Dictionary] = []  # {def: StringName, cell: Vector2i, stage: int}


func _init(w: int, h: int) -> void:
	width = w
	height = h
	terrain.resize(w * h)


func size() -> Vector2i:
	return Vector2i(width, height)


func in_bounds(c: Vector2i) -> bool:
	return c.x >= 0 and c.y >= 0 and c.x < width and c.y < height


func get_terrain(c: Vector2i) -> int:
	return terrain[c.y * width + c.x]


func set_terrain(c: Vector2i, t: Terrain) -> void:
	terrain[c.y * width + c.x] = t


## Outside the map counts as forest so the border reads as continuous.
func is_forest(c: Vector2i) -> bool:
	return not in_bounds(c) or get_terrain(c) == Terrain.FOREST
