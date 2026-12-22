class_name AnimalsView
extends Node2D
## Draws each finished pen's animals and trough (M11). Animals hop between spots inside the
## fence every 1-3 s; that wandering is view-only (its own RNG seeded by the pen id), never sim
## state. The trough shows water while it holds any. Read-only.

const TILE := 16
const FARM_SHEET := preload("res://assets/kenney/tiny_farm/tiny_farm_sheet.png")
const TOWN_SHEET := preload("res://assets/kenney/tiny_town/tiny_town_sheet.png")

@export var host: LocalHost

var _pens: Dictionary = {}  # building id -> {animals: Array[Sprite2D], trough: Array[Sprite2D], rng, next: Array[float]}


func _ready() -> void:
	host.event_emitted.connect(_on_event)


func _on_event(ev: Dictionary) -> void:
	match ev.type:
		&"WorldCreated", &"WorldLoaded":
			redraw()
		&"BuildingPlaced", &"BuildingCompleted", &"AnimalBorn", &"AnimalLost", &"TroughFilled", &"PenProduced":
			_sync(ev.building_id)
		&"BuildingDemolished":
			_drop(ev.building_id)


func redraw() -> void:
	for id in _pens.keys():
		_drop(id)
	if host.world == null:
		return
	for b: Building in host.world.buildings.values():
		_sync(b.id)


## Sprites shown for pen `building_id` (tests and tools).
func animal_count(building_id: int) -> int:
	return (_pens[building_id].animals as Array).size() if _pens.has(building_id) else 0


func trough_full(building_id: int) -> bool:
	if not _pens.has(building_id):
		return false
	var pen := (host.world.buildings[building_id] as Building).def().get_component(AnimalPenComponent) as AnimalPenComponent
	return ((_pens[building_id].trough as Array)[0] as Sprite2D).region_rect.position == Vector2(pen.trough_full_atlas[0] * TILE)


## Pixel rect inside the fence where animals may stand (below the trough row on the left).
static func interior(b: Building) -> Rect2:
	var fp := b.def().footprint
	return Rect2(Vector2((b.cell + Vector2i.ONE) * TILE), Vector2((fp - Vector2i(2, 2)) * TILE))


func _sync(building_id: int) -> void:
	var b: Building = host.world.buildings.get(building_id)
	if b == null:
		_drop(building_id)
		return
	var pen := b.def().get_component(AnimalPenComponent) as AnimalPenComponent
	if pen == null or not b.is_complete():
		return
	if not _pens.has(b.id):
		var rng := RandomNumberGenerator.new()
		rng.seed = b.id
		var trough: Array[Sprite2D] = []
		for i in 2:
			var s := _tile_sprite(FARM_SHEET, pen.trough_atlas[i])
			s.position = Vector2((b.cell + Vector2i(1 + i, 1)) * TILE) + Vector2(8, 8)
			add_child(s)
			trough.append(s)
		_pens[b.id] = {animals = [] as Array[Sprite2D], trough = trough, rng = rng, next = []}
	var data: Dictionary = _pens[b.id]
	var cells: Array[Vector2i] = pen.trough_full_atlas if b.trough > 0 else pen.trough_atlas
	for i in 2:
		(data.trough[i] as Sprite2D).region_rect = Rect2(Vector2(cells[i] * TILE), Vector2(TILE, TILE))
	var animal := Defs.animal(pen.animal)
	var sprites: Array = data.animals
	while sprites.size() < b.animals:
		var s := _tile_sprite(FARM_SHEET if animal.atlas_source == 1 else TOWN_SHEET, animal.atlas)
		s.position = _spot(b, data.rng)
		add_child(s)
		sprites.append(s)
		data.next.append(data.rng.randf_range(0.5, 3.0))
	while sprites.size() > b.animals:
		(sprites.pop_back() as Sprite2D).queue_free()
		data.next.pop_back()


func _drop(building_id: int) -> void:
	if not _pens.has(building_id):
		return
	var data: Dictionary = _pens[building_id]
	for s: Sprite2D in data.animals + data.trough:
		s.queue_free()
	_pens.erase(building_id)


func _process(delta: float) -> void:
	for bid: int in _pens:
		var b: Building = host.world.buildings.get(bid)
		if b == null:
			continue
		var data: Dictionary = _pens[bid]
		for i in (data.animals as Array).size():
			data.next[i] -= delta
			if data.next[i] > 0.0:
				continue
			data.next[i] = data.rng.randf_range(1.0, 3.0)
			var s: Sprite2D = data.animals[i]
			var to := _spot(b, data.rng)
			if absf(to.x - s.position.x) > 0.5:
				s.flip_h = to.x > s.position.x  # Kenney animals face left
			create_tween().tween_property(s, "position", to, 0.6)


## A random standing spot inside the fence, clear of the trough (top-left inner cells).
func _spot(b: Building, rng: RandomNumberGenerator) -> Vector2:
	var r := interior(b)
	for i in 8:
		var p := Vector2(rng.randf_range(r.position.x + 6, r.end.x - 6), rng.randf_range(r.position.y + 6, r.end.y - 6))
		var trough := Rect2(r.position, Vector2(2 * TILE, TILE))
		if not trough.grow(2).has_point(p):
			return p.round()
	return (r.end - Vector2(8, 8)).round()


func _tile_sprite(sheet: Texture2D, atlas: Vector2i) -> Sprite2D:
	var s := Sprite2D.new()
	s.texture = sheet
	s.region_enabled = true
	s.region_rect = Rect2(Vector2(atlas * TILE), Vector2(TILE, TILE))
	return s
