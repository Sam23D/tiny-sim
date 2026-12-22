class_name DayNight
extends CanvasModulate
## Tints the world: dusk ramps in before night, dawn fades out after the rollover. Read-only.

const NIGHT := Color(0.5, 0.55, 0.85)
const DUSK_TICKS := 30
const DAWN_TICKS := 20

@export var host: LocalHost


func _process(_delta: float) -> void:
	var world := host.world
	if world == null:
		return
	var t := world.time_of_day()
	var dusk_from := world.night_start() - DUSK_TICKS
	var amount := 0.0
	if t >= world.night_start():
		amount = 1.0
	elif t >= dusk_from:
		amount = float(t - dusk_from) / DUSK_TICKS
	elif t < DAWN_TICKS and world.day > 1:
		amount = 1.0 - float(t) / DAWN_TICKS
	color = Color.WHITE.lerp(NIGHT, amount)
