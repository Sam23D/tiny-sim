class_name DefsGallery
extends Node2D
## Dev view of every data def: building stamps (door marked), node stages, item icons, crop
## stages. Use it to confirm atlas coords after editing a .tres.

const TILE := 16
const GAP := 1

@onready var _tiles: TileMapLayer = $Tiles
@onready var _top: TileMapLayer = $Top

var _doors: Array[Rect2] = []


func _ready() -> void:
	Defs.ensure_loaded()
	var x := 0
	for def: BuildingDef in _sorted(Defs.buildings):
		for ly in def.footprint.y:
			for lx in def.footprint.x:
				var atlas := def.stamp_at(Vector2i(lx, ly))
				if atlas.x >= 0:
					_tiles.set_cell(Vector2i(x + lx, ly), def.stamp_source, atlas)
				var top := def.overlay_at(Vector2i(lx, ly))
				if top.x >= 0:
					_top.set_cell(Vector2i(x + lx, ly), def.stamp_source, top)
		_doors.append(Rect2(Vector2(x + def.door.x, def.door.y) * TILE, Vector2(TILE, TILE)))
		_label(def.id, Vector2(x, def.footprint.y) * TILE)
		x += def.footprint.x + GAP

	x = 0
	for def: NodeDef in _sorted(Defs.nodes):
		for i in def.stages.size():
			var stage := def.stages[i]
			_tiles.set_cell(Vector2i(x + i, 9), stage.source, stage.atlas)
			if stage.top_atlas.x >= 0:
				_tiles.set_cell(Vector2i(x + i, 8), stage.source, stage.top_atlas)
		_label(def.id, Vector2(x, 10) * TILE)
		x += def.stages.size() + GAP

	x = 0
	for def: ItemDef in _sorted(Defs.items):
		_tiles.set_cell(Vector2i(x, 12), def.icon_source, def.icon_atlas)
		_label(def.id, Vector2(x, 13) * TILE)
		x += 3
	for def: CropDef in _sorted(Defs.crops):
		for i in def.stage_atlas.size():
			_tiles.set_cell(Vector2i(x + i, 12), 1, def.stage_atlas[i])
		_label(def.id, Vector2(x, 13) * TILE)
	queue_redraw()


func _draw() -> void:
	for r in _doors:
		draw_rect(r, Color(1, 0.2, 0.2), false, 1.0)


func _label(text: String, at: Vector2) -> void:
	var l := Label.new()
	l.text = text
	l.position = at
	add_child(l)


func _sorted(defs: Dictionary) -> Array:
	var keys := defs.keys()
	keys.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	return keys.map(func(k: StringName) -> Resource: return defs[k])
