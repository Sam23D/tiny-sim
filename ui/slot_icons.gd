class_name SlotIcons
## Worker slot circles (M20), cut from the Kenney UI Pixel Adventure sheet: open = wood ring
## (10,3), closed = a red ring with a red slash (a "no" sign; the pack has none, so a copy of the
## ring is recoloured and slashed once), filled = the ring with the villager's face in it (their
## farmer sprite variant and tint, as on the map). The solid wood circle (11,3) used to mean
## filled, but beside the cream-centred open ring it read as an empty hole (playtest).

const SHEET := preload("res://assets/kenney/ui_pixel_adventure/small/thick/ui_adventure_small_thick_sheet.png")
const FARM := preload("res://assets/kenney/tiny_farm/tiny_farm_sheet.png")
## Face rows taken from the farmer sprite (from its first opaque row) and where they sit.
const FACE_ROWS := 9
const FACE_TOP := 3
## Pixels farther than this from the centre stay ring (keeps the face inside the outline).
const FACE_RADIUS := 5.9
const SIZE := 16
const OPEN_CELL := Vector2i(10, 3)
const FILLED_CELL := Vector2i(11, 3)
const SLASH_LIGHT := Color8(0xec, 0x6a, 0x5f)
const SLASH_DARK := Color8(0x8e, 0x3f, 0x38)
## The ring's four wood colours (outline, shade, wood, highlight) -> reds, same light order.
const RED_RING := {
	0x6d4b27ff: Color8(0x6b, 0x2a, 0x26),
	0xa4703aff: Color8(0x8e, 0x3f, 0x38),
	0xc58747ff: Color8(0xc8, 0x52, 0x48),
	0xfff1d2ff: Color8(0xff, 0xd8, 0xcf),
}

static var _cache := {}


## &"open", &"filled" or &"closed". (A slot with a villager shows worker_texture instead; the
## plain "filled" disc is only a fallback.)
static func texture(state: StringName) -> Texture2D:
	if not _cache.has(state):
		_cache[state] = _closed() if state == &"closed" else _atlas(FILLED_CELL if state == &"filled" else OPEN_CELL)
	return _cache[state]


## A filled slot: the open ring with worker `w`'s face, cached per sprite variant and tint.
static func worker_texture(w: Worker) -> Texture2D:
	var variant: Vector2i = WorkerView.FARMER_ATLAS[w.id % WorkerView.FARMER_ATLAS.size()]
	var key := "face:%s:%s" % [variant, w.tint.to_html()]
	if not _cache.has(key):
		_cache[key] = _face(variant, w.tint)
	return _cache[key]


static func _face(variant: Vector2i, tint: Color) -> ImageTexture:
	var img := SHEET.get_image().get_region(Rect2i(OPEN_CELL * SIZE, Vector2i(SIZE, SIZE)))
	img.convert(Image.FORMAT_RGBA8)
	var body := FARM.get_image().get_region(Rect2i(variant * SIZE, Vector2i(SIZE, SIZE)))
	body.convert(Image.FORMAT_RGBA8)
	var top := 0
	while top < SIZE - 1 and _row_empty(body, top):
		top += 1
	var centre := Vector2(SIZE - 1, SIZE - 1) / 2.0
	for y in FACE_ROWS:
		for x in SIZE:
			var c := body.get_pixel(x, top + y)
			var at := Vector2i(x, FACE_TOP + y)
			if c.a > 0.0 and Vector2(at).distance_to(centre) <= FACE_RADIUS:
				img.set_pixel(at.x, at.y, Color(c.r * tint.r, c.g * tint.g, c.b * tint.b, 1.0))
	return ImageTexture.create_from_image(img)


static func _row_empty(img: Image, y: int) -> bool:
	for x in img.get_width():
		if img.get_pixel(x, y).a > 0.0:
			return false
	return true


static func _atlas(cell: Vector2i) -> AtlasTexture:
	var t := AtlasTexture.new()
	t.atlas = SHEET
	t.region = Rect2(cell * SIZE, Vector2(SIZE, SIZE))
	return t


## The open ring in reds with a 2-px diagonal from bottom-left to top-right: light core, dark edges.
static func _closed() -> ImageTexture:
	var img := SHEET.get_image().get_region(Rect2i(OPEN_CELL * SIZE, Vector2i(SIZE, SIZE)))
	img.convert(Image.FORMAT_RGBA8)
	for y in SIZE:
		for x in SIZE:
			var key := img.get_pixel(x, y).to_rgba32()
			if RED_RING.has(key):
				img.set_pixel(x, y, RED_RING[key])
	for x in range(3, 13):
		var y := 15 - x
		img.set_pixel(x, y, SLASH_LIGHT)
		img.set_pixel(x + 1, y, SLASH_DARK)
		if x > 3:
			img.set_pixel(x, y - 1, SLASH_DARK)
	return ImageTexture.create_from_image(img)
