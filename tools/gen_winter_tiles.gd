extends SceneTree
## Regenerates assets/seasons/winter_tiles.png (M24): the Tiny Town / Tiny Farm tiles that have
## grass baked in, with the grass swapped for Tiny Ski snow, so stone roads and field soil sit on
## snow in winter. All three packs are CC0. Run after changing the cell list:
## godot --headless --path . -s tools/gen_winter_tiles.gd
## Layout (16 px cells): row 0 = stone road; row 1 = sown soil strip (left, middle, right, single);
## row 2 = tilled soil strip. TileSet source 3 (SeasonSkin.WINTER).

const OUT := "res://assets/seasons/winter_tiles.png"
const TOWN := "res://assets/kenney/tiny_town/tiny_town_sheet.png"
const FARM := "res://assets/kenney/tiny_farm/tiny_farm_sheet.png"
## Grass colour -> snow colour (Tiny Ski's plain snow and its speckle); the road's pale cobbles
## darken so the cleared road still reads on white.
const SWAP := {
	Color8(132, 198, 105): Color8(238, 248, 254),
	Color8(101, 165, 86): Color8(207, 231, 247),
	Color8(192, 203, 220): Color8(139, 155, 180),
}
## [sheet, source cell, destination cell]
const CELLS := [
	[TOWN, Vector2i(7, 3), Vector2i(0, 0)],
	[FARM, Vector2i(0, 4), Vector2i(0, 1)], [FARM, Vector2i(1, 4), Vector2i(1, 1)],
	[FARM, Vector2i(2, 4), Vector2i(2, 1)], [FARM, Vector2i(3, 4), Vector2i(3, 1)],
	[FARM, Vector2i(0, 5), Vector2i(0, 2)], [FARM, Vector2i(1, 5), Vector2i(1, 2)],
	[FARM, Vector2i(2, 5), Vector2i(2, 2)], [FARM, Vector2i(3, 5), Vector2i(3, 2)],
]


func _initialize() -> void:
	var out := Image.create(64, 48, false, Image.FORMAT_RGBA8)
	var sheets := {}
	for entry: Array in CELLS:
		var path: String = entry[0]
		if not sheets.has(path):
			sheets[path] = (load(path) as Texture2D).get_image()
			(sheets[path] as Image).convert(Image.FORMAT_RGBA8)
		var src: Image = sheets[path]
		var from: Vector2i = entry[1] * 16
		var to: Vector2i = entry[2] * 16
		for y in 16:
			for x in 16:
				var c := src.get_pixel(from.x + x, from.y + y)
				for grass: Color in SWAP:
					if c.a > 0.0 and c.is_equal_approx(grass):
						c = SWAP[grass]
				out.set_pixel(to.x + x, to.y + y, c)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://assets/seasons"))
	var err := out.save_png(ProjectSettings.globalize_path(OUT))
	print("gen_winter_tiles: ", OUT, " ", error_string(err))
	quit(0 if err == OK else 1)
