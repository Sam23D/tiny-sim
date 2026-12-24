extends SceneTree
## Regenerates data/*.tres (items, buildings, nodes, crops). Source 0 = Tiny Town, 1 = Tiny Farm.
## Run: godot --headless --path . -s tools/gen_data.gd  (hand edits to those .tres get overwritten)
const T := 0
const F := 1
const N := Vector2i(-1, -1)
## Blueprint menu data per buildable building: [category, menu_order, description].
const MENU := {
	&"house": [&"housing", 10, "Two beds. Villagers sleep here instead of at the camp."],
	&"well": [&"water", 15, "Villagers draw water here. Everyone drinks one bucket a day."],
	&"woodcutter": [&"gathering", 20, "Workers chop mature trees nearby and haul the wood."],
	&"forager": [&"gathering", 30, "Workers pick ripe berry bushes nearby for food."],
	&"quarry": [&"gathering", 40, "Workers break rocks nearby into stone. Rocks run out."],
	&"farmhouse": [&"farming", 50, "Workers sow and harvest the fields you paint nearby. Pick the crop here."],
	&"chicken_coop": [&"ranching", 70, "Chickens lay an egg a day. Keep the trough full and they multiply."],
	&"cow_pasture": [&"ranching", 80, "Cows give milk. They drink a lot: build a well nearby."],
	&"storage_shed": [&"storage", 60, "Squeezes 6 stacks into 4 tiles. Cheap: wood only."],
	&"storehouse": [&"storage", 65, "Squeezes 20 stacks into 9 tiles, behind stone walls."],
}
## Buildings with a Move action in their panel (M19).
const MOVABLE := [&"woodcutter", &"forager", &"quarry"]

func _initialize() -> void:
	for d in ["items", "buildings", "nodes", "crops", "walkways", "animals"]:
		DirAccess.make_dir_recursive_absolute("res://data/" + d)
	# Last two: the stack drawn on a storage square (M16): log, rock pile, crop crates, barrel, basket, bucket.
	_item(&"wood", "Wood", [&"material"], T, Vector2i(10, 8), T, Vector2i(10, 8))
	_item(&"stone", "Stone", [&"material"], F, Vector2i(5, 7), F, Vector2i(5, 7))
	_item(&"berries", "Berries", [&"food"], F, Vector2i(6, 6), F, Vector2i(11, 3))
	_item(&"carrot", "Carrot", [&"food"], F, Vector2i(8, 0), F, Vector2i(11, 0))
	# M17 crops: Farm row r has stages (4..7, r), the harvested icon (8, r) and a full crate (11, r).
	_item(&"turnip", "Turnip", [&"food"], F, Vector2i(8, 1), F, Vector2i(11, 1))
	_item(&"corn", "Corn", [&"food"], F, Vector2i(8, 2), F, Vector2i(11, 2))
	_item(&"cabbage", "Cabbage", [&"food"], F, Vector2i(8, 4), F, Vector2i(11, 4))
	_item(&"water", "Water", [&"drink"], T, Vector2i(11, 10), F, Vector2i(1, 7))
	_item(&"egg", "Egg", [&"food"], F, Vector2i(5, 10), F, Vector2i(3, 6))
	_item(&"milk", "Milk", [&"food"], F, Vector2i(3, 10), F, Vector2i(4, 10))

	var house_roof := [Vector2i(0,4), Vector2i(1,4), Vector2i(2,4), Vector2i(0,5), Vector2i(3,5), Vector2i(2,5)]
	var red_roof := [Vector2i(4,4), Vector2i(5,4), Vector2i(6,4), Vector2i(4,5), Vector2i(7,5), Vector2i(6,5)]
	var red_roof_chimney := [Vector2i(4,4), Vector2i(7,4), Vector2i(6,4), Vector2i(4,5), Vector2i(7,5), Vector2i(6,5)]
	var wood_wall := [Vector2i(0,7), Vector2i(2,7), Vector2i(3,6)]
	var stone_wall := [Vector2i(4,7), Vector2i(6,7), Vector2i(7,6)]

	_building(&"camp", "Camp", Vector2i(3, 2), Vector2i(1, 1), {}, 0, false, F,
		[Vector2i(1,7), Vector2i(4,6), Vector2i(2,6), Vector2i(1,8), N, Vector2i(0,8)], [])
	_building(&"house", "House", Vector2i(3, 3), Vector2i(1, 2), {&"wood": 10}, 40, true, T,
		house_roof + wood_wall, [_c(HousingComponent, {beds = 2})])
	# Gathering huts (M19): 2x2, door bottom-right, movable. Roof row + wall row from Tiny Town.
	_building(&"woodcutter", "Woodcutter's Lodge", Vector2i(2, 2), Vector2i(1, 1), {&"wood": 8}, 30, true, T,
		[Vector2i(4,4), Vector2i(7,4), Vector2i(0,7), Vector2i(1,7)], [_c(WorkplaceComponent, {slots = 2, tool_source = T, tool_atlas = Vector2i(7, 10)}), _c(GatherComponent, {node_tag = &"tree", radius = 6})])
	_building(&"forager", "Forager's Hut", Vector2i(2, 2), Vector2i(1, 1), {&"wood": 6}, 25, true, T,
		[Vector2i(0,4), Vector2i(2,4), Vector2i(0,6), Vector2i(1,7)],
		[_c(WorkplaceComponent, {slots = 2, tool_source = T, tool_atlas = Vector2i(9, 10)}), _c(GatherComponent, {node_tag = &"bush", radius = 6})])
	_building(&"quarry", "Quarry Camp", Vector2i(2, 2), Vector2i(1, 1), {&"wood": 10}, 35, true, T,
		[Vector2i(0,4), Vector2i(3,4), Vector2i(4,7), Vector2i(5,7)], [_c(WorkplaceComponent, {slots = 2, tool_source = T, tool_atlas = Vector2i(7, 9)}), _c(GatherComponent, {node_tag = &"rock", radius = 6})])
	_building(&"farmhouse", "Farmhouse", Vector2i(3, 3), Vector2i(1, 2), {&"wood": 12, &"stone": 4}, 50, true, T,
		red_roof_chimney + stone_wall, [_c(WorkplaceComponent, {slots = 2, tool_source = F, tool_atlas = Vector2i(4, 7)}), _c(FarmComponent, {crop = &"carrot", radius = 5})])
	# Storage buildings (M21): stacks like yard squares, used from the door front.
	# Shed: barn planks over a window and the braced door (Farm). Storehouse: Town battlements,
	# bricks with a window slit, the stone doorway in the middle.
	_building(&"storage_shed", "Storage Shed", Vector2i(2, 2), Vector2i(1, 1), {&"wood": 8}, 25, true, F,
		[Vector2i(6,7), Vector2i(8,7), Vector2i(8,10), Vector2i(6,10)], [_c(StorageComponent, {stacks = 6})])
	_building(&"storehouse", "Storehouse", Vector2i(3, 3), Vector2i(1, 2), {&"wood": 20, &"stone": 10}, 60, true, T,
		[Vector2i(3,8), Vector2i(4,8), Vector2i(5,8), Vector2i(6,10), Vector2i(5,10), Vector2i(6,10), Vector2i(6,10), Vector2i(6,6), Vector2i(6,10)],
		[_c(StorageComponent, {stacks = 20})])
	# Well: roof over the well shaft; the door is the shaft, workers stand below it.
	_building(&"well", "Well", Vector2i(1, 2), Vector2i(0, 1), {&"wood": 8}, 25, true, T,
		[Vector2i(8, 7), Vector2i(8, 8)],
		[_c(WorkplaceComponent, {slots = 1, tool_source = T, tool_atlas = Vector2i(10, 10)}),
		 _c(RecipeComponent, {output = &"water", output_qty = 4, work_ticks = 12, keep_per_head = 4, keep_min = 20})])

	# Ranch pens (M11): Town fences, the gate is the door (open cell in the bottom row).
	# Animals and the trough are drawn by AnimalsView inside the fence.
	_animal(&"chicken", "Chicken", "Chickens", Vector2i(2, 10), &"egg", 1, 1, 2, "A chick hatched")
	_animal(&"cow", "Cow", "Cows", Vector2i(1, 10), &"milk", 2, 2, 4, "A calf was born")
	_building(&"chicken_coop", "Chicken Coop", Vector2i(5, 4), Vector2i(2, 3), {&"wood": 10}, 40, true, T,
		_pen_stamp(5, 4),
		[_c(WorkplaceComponent, {slots = 1, tool_source = T, tool_atlas = Vector2i(10, 10)}),
		 _c(AnimalPenComponent, {animal = &"chicken", capacity = 6, starting = 2, trough_capacity = 12, nest_capacity = 12,
			collect_ticks = 8, trough_atlas = _v2([Vector2i(2, 8), Vector2i(3, 8)]), trough_full_atlas = _v2([Vector2i(2, 9), Vector2i(3, 9)])})])
	_building(&"cow_pasture", "Cow Pasture", Vector2i(6, 5), Vector2i(2, 4), {&"wood": 16, &"stone": 4}, 60, true, T,
		_pen_stamp(6, 5),
		[_c(WorkplaceComponent, {slots = 1, tool_source = F, tool_atlas = Vector2i(4, 10)}),
		 _c(AnimalPenComponent, {animal = &"cow", capacity = 4, starting = 2, trough_capacity = 16, nest_capacity = 16,
			collect_ticks = 10, trough_atlas = _v2([Vector2i(2, 8), Vector2i(3, 8)]), trough_full_atlas = _v2([Vector2i(2, 9), Vector2i(3, 9)])})])

	# Tree: 0 sapling -> 1 young -> 2 mature (chop) -> 3 stump -> 0. Last arg: move cost
	# (100 = grass): every node is walkable, just slow (spec §3.3, M10).
	_node(&"tree", &"tree", 1, 20, &"wood", 3, [
		_s(&"sapling", T, Vector2i(5, 1), N, 1, -2, 150),
		_s(&"young", T, Vector2i(4, 2), N, 2, -2, 200),
		_s(&"mature", T, Vector2i(4, 1), Vector2i(4, 0), -1, 3, 250),
		_s(&"stump", F, Vector2i(2, 3), N, 0, -2, 125)])
	# Berry bush: 0 ripe (pick) -> 1 picked -> 0
	_node(&"berry_bush", &"bush", 1, 10, &"berries", 2, [
		_s(&"ripe", F, Vector2i(6, 6), N, -1, 1, 200),
		_s(&"picked", F, Vector2i(3, 3), N, 0, -2, 200)])
	# Rock: 0 pile (break) -> 1 stones (break) -> removed. Finite.
	_node(&"rock", &"rock", 0, 30, &"stone", 2, [
		_s(&"pile", F, Vector2i(5, 7), N, -1, 1, 333),
		_s(&"stones", F, Vector2i(5, 6), N, -1, -1, 333)])

	# Walkways (M10): painted cell by cell, laid by idle villagers. Move cost: grass is 100.
	_walkway(&"dirt_path", "Dirt path", 75, {}, 6, T, Vector2i(1, 2), 10,
		"Trodden dirt. Villagers walk 1.3x faster on it. Free, just labour.")
	_walkway(&"stone_road", "Stone road", MoveCosts.FASTEST, {&"stone": 1}, 10, T, Vector2i(7, 3), 20,
		"Cobbles set in the grass. Villagers walk 1.7x faster. 1 stone a tile.")

	# Crops (M17): id, Farm row, days per stage, yield per field, days ripe before withering, menu order.
	_crop(&"carrot", 0, 1, 3, 2, 0, true)    # root crops survive winter in the ground (M26)
	_crop(&"turnip", 1, 1, 2, 4, 1, true)    # small, but keeps 4 days in the field
	_crop(&"corn", 2, 2, 5, 2, 2, false)     # slow, a full basket per field (5 = a carry); frost kills it
	_crop(&"cabbage", 4, 1, 4, 1, 3, false)  # big and fast, withers after a day; frost kills it
	print("data generated")
	quit()

func _crop(id: StringName, row: int, days: int, qty: int, wither: int, order: int, underground: bool) -> void:
	var d := CropDef.new()
	d.underground = underground
	d.id = id
	d.stage_atlas = [Vector2i(4, row), Vector2i(5, row), Vector2i(6, row), Vector2i(7, row)]
	d.days_per_stage = days
	d.wither_days = wither
	d.yield_item = id
	d.yield_qty = qty
	d.menu_order = order
	_save(d, "crops/" + id)

func _c(type: Script, props: Dictionary) -> Resource:
	var r: Resource = type.new()
	for k in props: r.set(k, props[k])
	return r

func _s(n: StringName, src: int, atlas: Vector2i, top: Vector2i, grow_to: int, harvest_to: int, move_cost: int) -> NodeStage:
	var s := NodeStage.new()
	s.name = n; s.source = src; s.atlas = atlas; s.top_atlas = top; s.grow_to = grow_to; s.harvest_to = harvest_to
	s.move_cost = move_cost
	return s

func _item(id: StringName, label: String, tags: Array[StringName], src: int, atlas: Vector2i,
		stack_src: int, stack_atlas: Vector2i) -> void:
	var d := ItemDef.new()
	d.id = id; d.display_name = label; d.tags = tags; d.icon_source = src; d.icon_atlas = atlas
	d.stack_source = stack_src; d.stack_atlas = stack_atlas
	_save(d, "items/" + id)

func _building(id: StringName, label: String, fp: Vector2i, door: Vector2i, cost: Dictionary, work: int,
		buildable: bool, src: int, stamp: Array, comps: Array, overlay: Array = []) -> void:
	assert(stamp.size() == fp.x * fp.y, "%s stamp size" % id)
	var d := BuildingDef.new()
	d.id = id; d.display_name = label; d.footprint = fp; d.door = door; d.cost = cost
	d.build_work = work; d.buildable = buildable; d.stamp_source = src
	d.movable = MOVABLE.has(id)
	if MENU.has(id):
		d.category = MENU[id][0]; d.menu_order = MENU[id][1]; d.description = MENU[id][2]
	var typed: Array[Vector2i] = []
	for v in stamp: typed.append(v)
	d.stamp = typed
	var top: Array[Vector2i] = []
	for v in overlay: top.append(v)
	d.overlay = top
	var cs: Array[Resource] = []
	for c in comps: cs.append(c)
	d.components = cs
	_save(d, "buildings/" + id)

func _node(id: StringName, tag: StringName, grow_days: int, work: int, item: StringName, qty: int, stages: Array) -> void:
	var d := NodeDef.new()
	d.id = id; d.tag = tag; d.grow_days = grow_days; d.work_ticks = work; d.yield_item = item; d.yield_qty = qty
	var typed: Array[NodeStage] = []
	for s in stages: typed.append(s)
	d.stages = typed
	_save(d, "nodes/" + id)

## Fence ring w x h (Town fences): corners, rails, and a gate gap at bottom column 2 flanked
## by rail ends. Interior cells are empty (grass shows through).
func _pen_stamp(w: int, h: int) -> Array:
	var N := Vector2i(-1, -1)
	var out := []
	for y in h:
		for x in w:
			var c := N
			if y == 0:
				c = Vector2i(8, 3) if x == 0 else (Vector2i(10, 3) if x == w - 1 else Vector2i(9, 3))
			elif y == h - 1:
				if x == 0: c = Vector2i(8, 5)
				elif x == w - 1: c = Vector2i(11, 5)
				elif x == 1: c = Vector2i(10, 6)      # rail ends at the gate
				elif x == 2: c = N                    # gate (door)
				elif x == 3: c = Vector2i(8, 6)       # rail starts after the gate
				else: c = Vector2i(9, 6)
			elif x == 0:
				c = Vector2i(8, 4)
			elif x == w - 1:
				c = Vector2i(10, 4)
			out.append(c)
	return out

func _v2(a: Array) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for v in a: out.append(v)
	return out

func _animal(id: StringName, label: String, plural: String, atlas: Vector2i, product: StringName, per_day: int,
		water: int, breed: int, birth: String) -> void:
	var d := AnimalDef.new()
	d.id = id; d.display_name = label; d.plural = plural; d.atlas_source = F; d.atlas = atlas
	d.product = product; d.product_per_day = per_day; d.water_per_day = water; d.breed_days = breed
	d.birth_text = birth
	_save(d, "animals/" + id)

func _walkway(id: StringName, label: String, move_cost: int, cost: Dictionary, labour: int, src: int,
		atlas: Vector2i, order: int, desc: String) -> void:
	var d := WalkwayDef.new()
	d.id = id; d.display_name = label; d.move_cost = move_cost; d.cost = cost; d.labour_ticks = labour
	d.atlas_source = src; d.atlas = atlas; d.menu_order = order; d.description = desc
	_save(d, "walkways/" + id)

func _save(r: Resource, path: String) -> void:
	var err := ResourceSaver.save(r, "res://data/%s.tres" % path)
	assert(err == OK, path)
