class_name SeasonSkin
## Season looks for the map (M24): which tile the views draw for a summer tile in autumn and
## winter. Autumn uses Tiny Town's orange trees and forest; winter uses Tiny Ski snow (TileSet
## source 2) and winter_tiles (source 3: stone road and field soil with the grass swapped for
## snow, made by tools/gen_winter_tiles.gd). Pure and static; tiles are Vector3i(source, x, y).

const TOWN := 0
const FARM := 1
const SKI := 2
const WINTER := 3
const SNOW := Vector3i(SKI, 0, 0)
const SNOW_SPECKLED := Vector3i(SKI, 5, 0)
const PINE_TOP := Vector3i(SKI, 6, 0)
const PINE_BOTTOM := Vector3i(SKI, 6, 1)
## Grass cells that get speckled snow: 1 in SPECKLE_EVERY, by a cell hash.
const SPECKLE_EVERY := 6
## Tiny Town's orange forest cluster sits this far right of the green one.
const AUTUMN_FOREST_SHIFT := Vector2i(3, 0)
## Summer tile -> {season: tile}. Missing = unchanged. Ripe bushes keep their berries on the snow;
## buildings, fences and the dirt path have no grass in them and stay as they are.
const TILES := {
	Vector3i(TOWN, 4, 1): {&"autumn": Vector3i(TOWN, 3, 1), &"winter": PINE_BOTTOM},  # tall tree
	Vector3i(TOWN, 4, 0): {&"autumn": Vector3i(TOWN, 3, 0), &"winter": PINE_TOP},     # its top (Canopy)
	Vector3i(TOWN, 4, 2): {&"autumn": Vector3i(TOWN, 3, 2), &"winter": Vector3i(SKI, 6, 2)},  # young tree
	Vector3i(TOWN, 5, 1): {&"winter": Vector3i(SKI, 6, 2)},   # sapling: small snowy pine
	Vector3i(FARM, 2, 3): {&"winter": Vector3i(SKI, 11, 3)},  # stump under snow
	Vector3i(FARM, 5, 7): {&"winter": Vector3i(SKI, 9, 6)},   # rock under snow
	Vector3i(FARM, 3, 3): {&"winter": Vector3i(SKI, 7, 2)},   # picked bush: bare twigs
	Vector3i(TOWN, 7, 3): {&"winter": Vector3i(WINTER, 0, 0)},  # stone road
	Vector3i(FARM, 0, 4): {&"winter": Vector3i(WINTER, 0, 1)}, Vector3i(FARM, 1, 4): {&"winter": Vector3i(WINTER, 1, 1)},
	Vector3i(FARM, 2, 4): {&"winter": Vector3i(WINTER, 2, 1)}, Vector3i(FARM, 3, 4): {&"winter": Vector3i(WINTER, 3, 1)},
	Vector3i(FARM, 0, 5): {&"winter": Vector3i(WINTER, 0, 2)}, Vector3i(FARM, 1, 5): {&"winter": Vector3i(WINTER, 1, 2)},
	Vector3i(FARM, 2, 5): {&"winter": Vector3i(WINTER, 2, 2)}, Vector3i(FARM, 3, 5): {&"winter": Vector3i(WINTER, 3, 2)},
}


## A node stage, walkway or field-soil tile in `season`.
static func tile(season: StringName, source: int, atlas: Vector2i) -> Vector3i:
	var summer := Vector3i(source, atlas.x, atlas.y)
	var by_season: Dictionary = TILES.get(summer, {})
	return by_season.get(season, summer)


## A ground cell in `season`: winter covers every terrain with snow, the tufts and flowers
## (and a few grass cells) speckled.
static func ground_tile(season: StringName, summer: Vector3i, terrain: int, cell: Vector2i) -> Vector3i:
	if season != &"winter":
		return summer
	if terrain == MapData.Terrain.TUFTS or terrain == MapData.Terrain.FLOWERS:
		return SNOW_SPECKLED
	return SNOW_SPECKLED if _hash(cell) % SPECKLE_EVERY == 0 else SNOW


## Forest cells: {cell: tile} to draw for forest cell `c` whose summer 9-slice piece (offset
## into the green cluster at `origin`) is `piece`. Winter grows snowy pines two tiles tall: the
## rows alternate crown/trunk from the forest's top edge, staggered by column, so an edge
## column whose first row is a trunk puts its crown on the open cell above.
static func forest_tiles(season: StringName, origin: Vector2i, piece: Vector2i, map: MapData, c: Vector2i) -> Dictionary:
	match season:
		&"autumn":
			var a := origin + AUTUMN_FOREST_SHIFT + piece
			return {c: Vector3i(TOWN, a.x, a.y)}
		&"winter":
			var depth := 0
			while depth < map.height and map.is_forest(c + Vector2i(0, -depth - 1)):
				depth += 1
			var crown := (depth + posmod(c.x, 2)) % 2 == 1
			var out := {c: PINE_TOP if crown else PINE_BOTTOM}
			if depth == 0 and not crown:
				out[c + Vector2i.UP] = PINE_TOP
			return out
	var s := origin + piece
	return {c: Vector3i(TOWN, s.x, s.y)}


static func _hash(c: Vector2i) -> int:
	return absi(c.x * 73856093 ^ c.y * 19349663)
