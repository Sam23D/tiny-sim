class_name WorkerView
extends Node2D
## One worker on screen: farmer sprite (variant by id), tint, badge for carried item or tool.
## Pure view: WorkersView feeds it state after events.

const TILE := 16
const FARMER_ATLAS: Array[Vector2i] = [Vector2i(0, 9), Vector2i(1, 9)]

## World tileset sources: 0 = Tiny Town, 1 = Tiny Farm.
@export var source_textures: Array[Texture2D] = []

var worker_id: int
var _tween: Tween
var _target := Vector2.ZERO
var _working := false
var _t := 0.0

@onready var _body: Sprite2D = $Body
@onready var _badge: Sprite2D = $Badge


func setup(w: Worker) -> void:
	worker_id = w.id
	_body.region_rect = Rect2(FARMER_ATLAS[w.id % FARMER_ATLAS.size()] * TILE, Vector2(TILE, TILE))
	_body.modulate = w.tint
	_target = cell_to_pos(w.cell)
	position = _target


func move_to(cell: Vector2i, seconds: float) -> void:
	var from := _target
	_target = cell_to_pos(cell)
	if _target.x != from.x:
		_body.flip_h = _target.x < from.x
	if _tween:
		_tween.kill()
	position = from
	_tween = create_tween()
	_tween.tween_property(self, "position", _target, seconds)


func refresh(w: Worker, world: WorldState) -> void:
	_working = w.is_working()
	_badge.rotation = 0.0
	if w.carry_qty > 0:
		var item := Defs.item(w.carry_item)
		_show_badge(item.icon_source, item.icon_atlas)
	elif w.assignment >= 0 and w.job != null and w.job.kind == Job.Kind.GATHER:
		var workplace := world.buildings[w.assignment].def().get_component(WorkplaceComponent) as WorkplaceComponent
		_show_badge(workplace.tool_source, workplace.tool_atlas)
	else:
		_badge.visible = false


func _process(delta: float) -> void:
	if _working:
		_t += delta
		_badge.rotation = sin(_t * 10.0) * 0.6


func _show_badge(source: int, atlas: Vector2i) -> void:
	_badge.texture = source_textures[source]
	_badge.region_rect = Rect2(atlas * TILE, Vector2(TILE, TILE))
	_badge.visible = true


static func cell_to_pos(cell: Vector2i) -> Vector2:
	return Vector2(cell * TILE) + Vector2(TILE, TILE) / 2.0
