class_name FieldsView
extends Node2D
## Fields: soil strips (light = tilled, dark = sown) plus crop stages; untilled fields get a
## dotted outline. Read-only. The soil sits on snow in winter (SeasonSkin, M24).

const FARM := 1
## Horizontal soil strips in Tiny Farm: left, middle, right, single.
const LIGHT_ROW := 5
const DARK_ROW := 4
const SINGLE_COL := 3
const UNTILLED_COLOR := Color(0.45, 0.28, 0.16, 0.9)
const TILE := 16

@export var host: LocalHost

@onready var _soil: TileMapLayer = $Soil
@onready var _crops: TileMapLayer = $Crops


func _ready() -> void:
	host.event_emitted.connect(_on_event)


func _on_event(ev: Dictionary) -> void:
	match ev.type:
		&"WorldCreated", &"WorldLoaded", &"SeasonStarted":
			_soil.clear()
			_crops.clear()
			for c: Vector2i in host.world.fields:
				_redraw(c)
			queue_redraw()
		&"FieldPainted", &"FieldErased":
			for c: Vector2i in ev.cells:
				_redraw_with_neighbours(c)
			queue_redraw()
		&"FieldWorked", &"FieldStageChanged":
			_redraw_with_neighbours(ev.cell)
			queue_redraw()


func _draw() -> void:
	for f: FieldTile in host.world.fields.values():
		if f.has_soil():
			continue
		var r := Rect2(Vector2(f.cell * TILE) + Vector2(2, 2), Vector2(TILE - 4, TILE - 4))
		for i in range(0, 12, 3):
			draw_line(r.position + Vector2(i, 0), r.position + Vector2(i + 1.5, 0), UNTILLED_COLOR)
			draw_line(r.position + Vector2(i, 12), r.position + Vector2(i + 1.5, 12), UNTILLED_COLOR)
			draw_line(r.position + Vector2(0, i), r.position + Vector2(0, i + 1.5), UNTILLED_COLOR)
			draw_line(r.position + Vector2(12, i), r.position + Vector2(12, i + 1.5), UNTILLED_COLOR)


func _redraw_with_neighbours(c: Vector2i) -> void:
	for dx in [-1, 0, 1]:
		_redraw(c + Vector2i(dx, 0))


func _redraw(c: Vector2i) -> void:
	var f: FieldTile = host.world.fields.get(c)
	_crops.erase_cell(c)
	if f == null or not f.has_soil():
		_soil.erase_cell(c)
		return
	var row := LIGHT_ROW if f.state == FieldTile.State.TILLED else DARK_ROW
	var left := _soil_at(c + Vector2i.LEFT)
	var right := _soil_at(c + Vector2i.RIGHT)
	var col := SINGLE_COL
	if left and right:
		col = 1
	elif right:
		col = 0
	elif left:
		col = 2
	var soil := SeasonSkin.tile(Calendar.season(host.world.day), FARM, Vector2i(col, row))
	_soil.set_cell(c, soil.x, Vector2i(soil.y, soil.z))
	if f.state >= FieldTile.State.SEEDED:
		var crop := Defs.crop(f.crop)
		_crops.set_cell(c, FARM, crop.stage_atlas[f.state - FieldTile.State.SEEDED])


func _soil_at(c: Vector2i) -> bool:
	var f: FieldTile = host.world.fields.get(c)
	return f != null and f.has_soil()
