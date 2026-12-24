class_name StorageView
extends Node2D
## Storage yards (M16): darkened grass with a cream outline around each yard's edge, the stack
## sprite of the good on each square (ItemDef.stack_*), and a row of pips for how full it is
## (one per 2 goods, 5 = full). Read-only.

const TILE := 16
const TINT := Color(0.24, 0.16, 0.08, 0.16)
const EDGE := Color(0.96, 0.9, 0.75, 1)
const PIP := Color(1, 1, 1, 1)
const PIP_SHADOW := Color(0, 0, 0, 0.45)
## Goods per pip.
const PER_PIP := 2

@export var host: LocalHost

@onready var _stacks: TileMapLayer = $Stacks
@onready var _pips: Node2D = $Pips


func _ready() -> void:
	host.event_emitted.connect(_on_event)
	_pips.draw.connect(_draw_pips)


func _on_event(ev: Dictionary) -> void:
	match ev.type:
		&"WorldCreated", &"WorldLoaded", &"StoragePainted", &"StorageErased", &"ItemsStored",\
				&"ItemsWithdrawn", &"WorkerAte", &"WorkerDrank", &"DebugItemsGranted":
			refresh()


## Redraws everything from state (cheap: one sprite per square).
func refresh() -> void:
	_stacks.clear()
	if host.world == null:
		return
	for sq: StorageSquare in host.world.storage.values():
		if sq.qty > 0 and sq.building_id < 0:  # building stacks (M21) have no map cell
			var d := Defs.item(sq.item)
			_stacks.set_cell(sq.cell, d.stack_source, d.stack_atlas)
	queue_redraw()
	_pips.queue_redraw()


## Pips drawn on a square holding `qty` (tests).
static func pip_count(qty: int) -> int:
	return ceili(float(qty) / PER_PIP)


func _draw() -> void:
	if host == null or host.world == null:
		return
	var storage := host.world.storage
	for c: Vector2i in storage:
		if c.x < 0:  # a storage building's stack (M21), not a map cell
			continue
		var r := Rect2(Vector2(c * TILE), Vector2(TILE, TILE))
		draw_rect(r, TINT, true)
		if not storage.has(c + Vector2i.UP):
			draw_line(r.position + Vector2(0, 0.5), r.position + Vector2(TILE, 0.5), EDGE)
		if not storage.has(c + Vector2i.DOWN):
			draw_line(r.position + Vector2(0, TILE - 0.5), r.position + Vector2(TILE, TILE - 0.5), EDGE)
		if not storage.has(c + Vector2i.LEFT):
			draw_line(r.position + Vector2(0.5, 0), r.position + Vector2(0.5, TILE), EDGE)
		if not storage.has(c + Vector2i.RIGHT):
			draw_line(r.position + Vector2(TILE - 0.5, 0), r.position + Vector2(TILE - 0.5, TILE), EDGE)


func _draw_pips() -> void:
	if host == null or host.world == null:
		return
	for sq: StorageSquare in host.world.storage.values():
		if sq.building_id >= 0:
			continue
		var base := Vector2(sq.cell * TILE) + Vector2(3, TILE - 3)
		for i in pip_count(sq.qty):
			_pips.draw_rect(Rect2(base + Vector2(i * 2, 1), Vector2(1, 1)), PIP_SHADOW, true)
			_pips.draw_rect(Rect2(base + Vector2(i * 2, 0), Vector2(1, 1)), PIP, true)
