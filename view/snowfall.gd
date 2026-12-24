class_name Snowfall
extends Node2D
## Light snowfall on winter days (M24). View-only: its own RNG, never the sim's; real time, frozen
## while the game is paused. The flakes live in one TILE-sized field that repeats over the world,
## so they stay put on the map when the camera pans and keep their density at any zoom. Each is a
## 2x2 white square over a blue-grey shadow square (plain white vanishes on snow), drawn at whole
## pixels. It fades in and out over FADE_S when winter starts or ends.

const TILE := Vector2(640, 360)
const COUNT := 110
const SIZE := 2.0
const FALL := Vector2(10.0, 18.0)   # px/s, per flake
const DRIFT := -3.0                 # px/s sideways (a light wind)
const SWAY := 5.0                   # px
const FADE_S := 1.5
const FLAKE := Color(1, 1, 1)
const SHADOW := Color8(112, 138, 186)

@export var host: LocalHost

var _pos := PackedVector2Array()
var _speed := PackedFloat32Array()
var _phase := PackedFloat32Array()
var _time := 0.0
var _strength := 0.0
var _rng := RandomNumberGenerator.new()


func _init() -> void:
	_rng.seed = 24  # its own: snow must not change the game
	_pos.resize(COUNT)
	_speed.resize(COUNT)
	_phase.resize(COUNT)
	for i in COUNT:
		_pos[i] = Vector2(_rng.randf() * TILE.x, _rng.randf() * TILE.y)
		_speed[i] = _rng.randf_range(FALL.x, FALL.y)
		_phase[i] = _rng.randf_range(0.0, TAU)


func _ready() -> void:
	if host:
		host.event_emitted.connect(_on_event)


## A new or loaded world starts with its season's snow at once (even while paused), no fade.
func _on_event(ev: Dictionary) -> void:
	if ev.type == &"WorldCreated" or ev.type == &"WorldLoaded":
		_strength = 1.0 if active() else 0.0
		queue_redraw()


## Whether it's snowing now (winter by the calendar).
func active() -> bool:
	return host != null and host.world != null and Calendar.is_winter(host.world.day)


## 0 (no snow) .. 1 (full snowfall), fading with the season.
func strength() -> float:
	return _strength


## Field positions of the flakes (tests).
func positions() -> PackedVector2Array:
	return _pos.duplicate()


## Top-left corners of the flakes drawn inside `view` (local coords): always whole pixels.
func points_in(view: Rect2) -> PackedVector2Array:
	var out := PackedVector2Array()
	if _strength <= 0.0:
		return out
	var x0 := floori(view.position.x / TILE.x)
	var y0 := floori(view.position.y / TILE.y)
	var x1 := floori(view.end.x / TILE.x)
	var y1 := floori(view.end.y / TILE.y)
	for ty in range(y0, y1 + 1):
		for tx in range(x0, x1 + 1):
			var base := Vector2(tx * TILE.x, ty * TILE.y)
			for i in COUNT:
				var p := _flake_at(i) + base
				if view.has_point(p):
					out.append(p)
	return out


func _flake_at(i: int) -> Vector2:
	var sway := sin(_time * 1.3 + _phase[i]) * SWAY
	var p := Vector2(fposmod(_pos[i].x + sway, TILE.x), _pos[i].y)
	return (p - Vector2(SIZE, SIZE) / 2.0).round()


func _process(delta: float) -> void:
	advance(delta)


## Moves the snow `seconds` of real time (tests call this directly). Paused: frozen.
func advance(seconds: float) -> void:
	var target := 1.0 if active() else 0.0
	if host and host.world and host.world.speed == 0:
		return
	if _strength == 0.0 and target == 0.0:
		return
	_strength = move_toward(_strength, target, seconds / FADE_S)
	_time += seconds
	for i in COUNT:
		_pos[i] = Vector2(fposmod(_pos[i].x + DRIFT * seconds, TILE.x), fposmod(_pos[i].y + _speed[i] * seconds, TILE.y))
	queue_redraw()


func _draw() -> void:
	if _strength <= 0.0:
		return
	var view := get_global_transform_with_canvas().affine_inverse() * get_viewport_rect()
	var flake := FLAKE
	var shadow := SHADOW
	flake.a = _strength
	shadow.a = _strength
	for at in points_in(view.grow(SIZE)):
		draw_rect(Rect2(at + Vector2.ONE, Vector2(SIZE, SIZE)), shadow)
		draw_rect(Rect2(at, Vector2(SIZE, SIZE)), flake)
