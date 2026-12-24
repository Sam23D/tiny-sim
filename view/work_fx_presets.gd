class_name WorkFxPresets
## Particle bursts for work effects (M23): which pixels fly when a villager hits a tree, rock or
## bush, and when it falls, cracks or is picked. Colours are sampled from the Kenney tiles (the
## packs ship no particle sprites). Light tree green is the grass colour, so leaves use the darks.

const CHIP: Array[Color] = [Color8(234, 165, 108), Color8(189, 108, 74)]
const OUTLINE := Color8(63, 38, 49)
const LEAF: Array[Color] = [Color8(71, 159, 74), Color8(46, 110, 60)]
## Tree leaves by season (M24): Tiny Town's orange tree in autumn, snow off the pines in winter.
const LEAF_AUTUMN: Array[Color] = [Color8(227, 134, 40), Color8(253, 190, 83)]
const SNOW_CLUMP: Array[Color] = [Color8(235, 243, 246), Color8(192, 203, 220)]
const STONE: Array[Color] = [Color8(139, 155, 180), Color8(192, 203, 220), Color8(235, 239, 248)]
const DUST := Color8(236, 230, 210)
const BERRY := Color8(181, 49, 66)

## Particle kinds (drawing and motion).
enum Kind { CHIP, LEAF, DUST }

## A group: n [min, max], colors, kind, speed [min, max] px/s, cone (deg around the aim), up (0 =
## straight away from the worker, 1 = straight up), gravity px/s², life [min, max] s, sway px/s
## (leaves), from: &"contact" (node edge on the worker's side) / &"canopy" (the tree top above) /
## &"cell" (anywhere on the node), when: &"ripe" = only on a ripe bush, outline: a dark pixel at the
## bottom right (wood and stone chips, so they show against the trunk or the rock).
const _CHIPS := {n = [4, 5], colors = CHIP, kind = Kind.CHIP, outline = true, speed = [55.0, 80.0], cone = 40.0, up = 0.65,
	gravity = 260.0, life = [0.6, 0.8], from = &"contact"}
const _STONES := {n = [3, 3], colors = STONE, kind = Kind.CHIP, outline = true, speed = [55.0, 80.0], cone = 40.0, up = 0.65,
	gravity = 260.0, life = [0.6, 0.8], from = &"contact"}
const _PUFF := {n = [1, 1], colors = [DUST], kind = Kind.DUST, speed = [4.0, 8.0], cone = 90.0, up = 1.0,
	gravity = -6.0, life = [0.5, 0.7], from = &"contact"}

const BURSTS := {
	&"tree": {
		&"hit": [_CHIPS],
		&"leaf": [{n = [1, 1], colors = LEAF, kind = Kind.LEAF, speed = [2.0, 6.0], cone = 360.0, up = 0.0,
			gravity = 14.0, life = [1.0, 1.3], sway = 10.0, from = &"canopy"}],
		&"fell": [
			{n = [14, 14], colors = LEAF, kind = Kind.LEAF, speed = [3.0, 10.0], cone = 360.0, up = 0.3,
				gravity = 16.0, life = [1.0, 1.4], sway = 12.0, from = &"canopy"},
			{n = [4, 4], colors = CHIP, kind = Kind.CHIP, outline = true, speed = [30.0, 50.0], cone = 120.0, up = 1.0,
				gravity = 220.0, life = [0.8, 1.1], from = &"cell"}],
		&"small": [
			{n = [4, 4], colors = CHIP, kind = Kind.CHIP, outline = true, speed = [30.0, 45.0], cone = 120.0, up = 1.0,
				gravity = 220.0, life = [0.6, 0.8], from = &"cell"},
			{n = [3, 3], colors = LEAF, kind = Kind.LEAF, speed = [3.0, 8.0], cone = 360.0, up = 0.3,
				gravity = 18.0, life = [0.8, 1.0], sway = 8.0, from = &"cell"}],
	},
	&"rock": {
		&"hit": [_STONES, _PUFF],
		&"crack": [
			{n = [6, 6], colors = STONE, kind = Kind.CHIP, outline = true, speed = [30.0, 50.0], cone = 140.0, up = 1.0,
				gravity = 220.0, life = [0.7, 0.9], from = &"cell"},
			{n = [2, 2], colors = [DUST], kind = Kind.DUST, speed = [4.0, 8.0], cone = 140.0, up = 1.0,
				gravity = -6.0, life = [0.7, 0.9], from = &"cell"}],
		&"gone": [
			{n = [10, 10], colors = STONE, kind = Kind.CHIP, outline = true, speed = [30.0, 55.0], cone = 160.0, up = 1.0,
				gravity = 220.0, life = [0.8, 1.0], from = &"cell"},
			{n = [4, 4], colors = [DUST], kind = Kind.DUST, speed = [4.0, 9.0], cone = 160.0, up = 1.0,
				gravity = -6.0, life = [0.8, 1.1], from = &"cell"}],
	},
	&"bush": {
		&"hit": [
			{n = [2, 2], colors = LEAF, kind = Kind.LEAF, speed = [12.0, 20.0], cone = 60.0, up = 0.8,
				gravity = 60.0, life = [0.5, 0.7], sway = 4.0, from = &"contact"},
			{n = [1, 1], colors = [BERRY], kind = Kind.CHIP, speed = [20.0, 30.0], cone = 40.0, up = 0.8,
				gravity = 200.0, life = [0.5, 0.6], from = &"contact", when = &"ripe"}],
		&"finish": [
			{n = [4, 4], colors = LEAF, kind = Kind.LEAF, speed = [6.0, 14.0], cone = 140.0, up = 1.0,
				gravity = 40.0, life = [0.7, 0.9], sway = 6.0, from = &"cell"}],
	},
}


## Which finish burst a NodeHarvested shows: a tree with a canopy falls (leaf shower), smaller
## trees and stumps go with a few chips; a rock cracks, or crumbles when it's gone; a bush is picked.
static func finish_moment(tag: StringName, had_canopy: bool, new_stage: int) -> StringName:
	match tag:
		&"tree":
			return &"fell" if had_canopy else &"small"
		&"rock":
			return &"gone" if new_stage == -1 else &"crack"
		&"bush":
			return &"finish"
	return &""


## A tree's falling-leaf colours in `season` (M24).
static func tree_leaves(season: StringName) -> Array[Color]:
	match season:
		&"autumn":
			return LEAF_AUTUMN
		&"winter":
			return SNOW_CLUMP
	return LEAF
