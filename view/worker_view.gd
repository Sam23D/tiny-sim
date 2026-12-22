class_name WorkerView
extends Node2D
## One worker on screen: farmer sprite (variant by id), tint, badge for carried item or tool.
## Pure view: WorkersView feeds it state after events.

const TILE := 16
const FARMER_ATLAS: Array[Vector2i] = [Vector2i(0, 9), Vector2i(1, 9)]
const HAMMER := Vector2i(8, 10)    # Tiny Town
const BACKPACK := Vector2i(11, 8)  # Tiny Town

## World tileset sources: 0 = Tiny Town, 1 = Tiny Farm.
@export var source_textures: Array[Texture2D] = []

var worker_id: int
var _tween: Tween
var _target := Vector2.ZERO
var _working := false
var _t := 0.0
var _selected := false

@onready var _body: Sprite2D = $Body
@onready var _badge: Sprite2D = $Badge


func setup(w: Worker) -> void:
	worker_id = w.id
	_body.region_rect = Rect2(FARMER_ATLAS[w.id % FARMER_ATLAS.size()] * TILE, Vector2(TILE, TILE))
	_body.modulate = w.tint
	_target = cell_to_pos(w.cell)
	position = _target


## Tweens to `cell` over `seconds`. A step that arrives while the previous one is still
## running (two steps in one tick on a road) continues from where the sprite is instead of
## snapping (Godot can't append to a started tween).
func move_to(cell: Vector2i, seconds: float) -> void:
	var from := _target
	_target = cell_to_pos(cell)
	if _target.x != from.x:
		_body.flip_h = _target.x < from.x
	var mid_step := _tween != null and _tween.is_running()
	if _tween:
		_tween.kill()
	if not mid_step:
		position = from
	_tween = create_tween()
	_tween.tween_property(self, "position", _target, seconds)


func set_selected(on: bool) -> void:
	_selected = on
	queue_redraw()


## Corner brackets around the selected worker (drawn under the sprite).
func _draw() -> void:
	if not _selected:
		return
	var c := Color(1, 0.85, 0.3)
	for corner: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
		var p := corner * 8.0
		draw_line(p, p - Vector2(corner.x * 3, 0), c)
		draw_line(p, p - Vector2(0, corner.y * 3), c)


func refresh(w: Worker, world: WorldState) -> void:
	visible = not SleepSystem.is_indoors(w)
	var asleep := w.job != null and w.job.kind == Job.Kind.SLEEP and w.job.phase == Job.Phase.WORKING
	_body.modulate = w.tint.darkened(0.35) if asleep else w.tint
	modulate.a = 0.6 if w.leaving else 1.0
	_working = w.is_working() and not asleep
	_badge.rotation = 0.0
	var job := w.job
	if w.carry_qty > 0:
		var item := Defs.item(w.carry_item)
		_show_badge(item.icon_source, item.icon_atlas)
	elif job != null and (job.kind == Job.Kind.GATHER or job.kind == Job.Kind.FARM) and world.buildings.has(job.building_id):
		var workplace := world.buildings[job.building_id].def().get_component(WorkplaceComponent) as WorkplaceComponent
		_show_badge(workplace.tool_source, workplace.tool_atlas)
	elif job != null and job.is_construction():
		_show_badge(0, HAMMER)
	elif job != null and job.kind == Job.Kind.HAUL:
		_show_badge(0, BACKPACK)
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
