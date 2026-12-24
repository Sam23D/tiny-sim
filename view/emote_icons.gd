class_name EmoteIcons
## Villager emote bubbles (M22), cut from the Kenney Emotes pack (pixel style 1: white square
## speech bubble, 10x3 cells of 16 px). Two "need" bubbles are composed once: the empty bubble
## (0,0) with a game item at half size inside (a carrot = food, a log = wood for heat). Berries
## and the water bucket didn't read at that size, so thirst uses the pack's own drop.

const SIZE := 16
const SHEET := preload("res://assets/kenney/emotes/emotes_pixel_style1.png")
const WORLD_SHEETS := {
	0: preload("res://assets/kenney/tiny_town/tiny_town_sheet.png"),
	1: preload("res://assets/kenney/tiny_farm/tiny_farm_sheet.png"),
}
const CELLS := {
	&"leaving": Vector2i(4, 0),   # broken heart
	&"thirsty": Vector2i(0, 2),   # drop
	&"camp": Vector2i(1, 1),      # zz
	&"angry": Vector2i(5, 1),
	&"sad": Vector2i(4, 1),
	&"dropped": Vector2i(5, 2),   # cross
	&"nothing": Vector2i(9, 0),   # question
	&"idle": Vector2i(3, 0),      # three dots
	&"home": Vector2i(6, 0),      # hearts
	&"happy": Vector2i(3, 1),
	&"goal": Vector2i(8, 1),      # stars
}
const EMPTY := Vector2i(0, 0)
## Need bubbles: [world sheet source, cell] drawn at half size into the empty bubble at INSET.
const NEEDS := {
	&"hungry": [1, Vector2i(8, 0)],   # Tiny Farm carrot
	&"cold": [0, Vector2i(10, 8)],    # Tiny Town log
}
const INSET := Vector2i(4, 3)

static var _cache: Dictionary = {}  # emote id -> Texture2D


static func texture(id: StringName) -> Texture2D:
	if not _cache.has(id):
		if NEEDS.has(id):
			_cache[id] = _need(NEEDS[id][0], NEEDS[id][1])
		else:
			var t := AtlasTexture.new()
			t.atlas = SHEET
			t.region = Rect2(Vector2(CELLS[id] * SIZE), Vector2(SIZE, SIZE))
			_cache[id] = t
	return _cache[id]


static func has(id: StringName) -> bool:
	return CELLS.has(id) or NEEDS.has(id)


static func _need(source: int, cell: Vector2i) -> ImageTexture:
	var img := (SHEET as Texture2D).get_image().get_region(Rect2i(EMPTY * SIZE, Vector2i(SIZE, SIZE)))
	img.convert(Image.FORMAT_RGBA8)
	var icon := (WORLD_SHEETS[source] as Texture2D).get_image().get_region(Rect2i(cell * SIZE, Vector2i(SIZE, SIZE)))
	icon.convert(Image.FORMAT_RGBA8)
	icon.resize(SIZE / 2, SIZE / 2, Image.INTERPOLATE_NEAREST)
	img.blend_rect(icon, Rect2i(Vector2i.ZERO, icon.get_size()), INSET)
	return ImageTexture.create_from_image(img)
