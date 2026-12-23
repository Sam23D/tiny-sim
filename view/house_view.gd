class_name HouseView
extends Node2D
## House needs on the map (M18): smoke puffs over occupied, warm houses at night. What a house
## lacks shows only in its panel (BuildingPanel needs row), not over the sprite. Read-only.

const PUFF := Color(0.95, 0.95, 1.0, 0.95)
const SMOKE_EVERY := 0.6  # seconds per puff cycle

@export var host: LocalHost

var _time := 0.0


func _process(delta: float) -> void:
	_time += delta
	queue_redraw()


func _draw() -> void:
	var world := host.world if host != null else null
	if world == null:
		return
	var night := world.is_night()
	for b: Building in world.buildings.values():
		if not HouseNeeds.is_house(b) or b.residents.is_empty():
			continue
		var top := Vector2(b.cell * 16) + Vector2(b.def().footprint.x * 8, 0)
		if night and needs_smoke(b):
			_draw_smoke(top + Vector2(5, -2))


## The house has heat for tonight: a log left or nights banked.
static func needs_smoke(b: Building) -> bool:
	return b.heat_nights > 0 or int(b.pantry.get(HouseNeeds.FUEL, 0)) > 0


func _draw_smoke(base: Vector2) -> void:
	for i in 4:
		var t := fmod(_time / SMOKE_EVERY + i / 4.0, 1.0)
		var size := 3.0 + roundf(t * 2.0)  # puffs grow as they rise
		var p := base + Vector2(sin(t * 6.0 + i) * 2.0 - size / 2.0, -t * 16.0)
		var c := PUFF
		c.a *= 1.0 - t * 0.8
		draw_rect(Rect2(p.round(), Vector2(size, size)), c)
