class_name SpeedOverlay
extends Node2D
## Dev view of move costs (M10): tints every walkable cell by how fast villagers cross it
## (green faster than grass, clear on grass, orange to red slower). Solid cells are left alone.
## F4 toggles. Read-only.

const TILE := 16

@export var host: LocalHost


func _ready() -> void:
	visible = false


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key.pressed and not key.echo and key.keycode == KEY_F4:
		visible = not visible


func _process(_delta: float) -> void:
	if visible:
		queue_redraw()


func _draw() -> void:
	if host == null or host.world == null:
		return
	var w := host.world
	for y in w.map.height:
		for x in w.map.width:
			var c := Vector2i(x, y)
			var col := color_for(w.nav.cost(c))
			if col.a > 0.0:
				draw_rect(Rect2(Vector2(c * TILE), Vector2(TILE, TILE)), col, true)


## Tint for a move cost: green for walkways, none for grass, orange to red for slow ground.
static func color_for(cost: int) -> Color:
	if cost <= 0 or cost == MoveCosts.GRASS:
		return Color(0, 0, 0, 0)
	if cost < MoveCosts.GRASS:
		return Color(0.3, 1.0, 0.4, 0.45)
	var t := clampf((cost - MoveCosts.GRASS) / 233.0, 0.0, 1.0)  # 100 grass .. 333 rock
	return Color(1.0, lerpf(0.75, 0.15, t), 0.1, lerpf(0.25, 0.55, t))
