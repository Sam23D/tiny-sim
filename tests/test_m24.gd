extends SceneTree
## M24 checks: seasons. The calendar (7-day months, winter on days 22-28, the off switch), the
## season skin (every summer tile has its autumn/winter tile in the TileSet, trees keep their
## two-tile shape, no green left on the ground, roads or fields in winter), and the real scene:
## the top bar's day text and tooltip, SeasonStarted at the right dawns, the autumn / winter soon /
## winter / spring toasts, the map redrawn in season (load, dawn, after growth and harvests),
## orange and snowy leaf bursts, snowfall only in winter (fading in, frozen while paused, whole
## pixels, anchored to the map) and none of it touching the game.
## Run: godot --headless --path . -s tests/test_m24.gd

const SETTINGS_PATH := "user://settings_test_m24.cfg"
const TOWN := SeasonSkin.TOWN
const SKI := SeasonSkin.SKI

var _failures: Array[String] = []


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame
	_test_calendar()
	_test_skin()
	await _test_scene()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SETTINGS_PATH))
	for f in _failures:
		printerr("FAIL: " + f)
	print("M24 tests: %s" % ("PASS" if _failures.is_empty() else "%d failed" % _failures.size()))
	quit(0 if _failures.is_empty() else 1)


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures.append(what)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


# --- calendar ---

func _test_calendar() -> void:
	var want := {1: &"spring", 7: &"spring", 8: &"summer", 14: &"summer", 15: &"autumn", 21: &"autumn",
		22: &"winter", 28: &"winter", 29: &"spring", 50: &"winter", 57: &"spring"}
	for day: int in want:
		_check(Calendar.season(day) == want[day], "day %d is %s (got %s)" % [day, want[day], Calendar.season(day)])
	_check(Calendar.DAYS_PER_MONTH == 7 and Calendar.DAYS_PER_YEAR == 28, "months of 7 days, a 28-day year")
	_check(Calendar.day_of_season(22) == 1 and Calendar.day_of_season(28) == 7 and Calendar.day_of_season(29) == 1, "day of the season")
	_check(Calendar.year(28) == 1 and Calendar.year(29) == 2, "year 2 starts on day 29")
	_check(Calendar.days_until(15, &"winter") == 7 and Calendar.days_until(20, &"winter") == 2, "winter in 7 days on the first of autumn, 2 on day 20")
	_check(Calendar.days_until(22, &"winter") == 0 and Calendar.days_until(1, &"winter") == 21, "days until winter at its start and on day 1")
	_check(Calendar.days_until(23, &"spring") == 6 and Calendar.days_until(29, &"winter") == 21, "days until spring; next year's winter")
	_check(not Calendar.season_starts(1), "day 1 starts no season (the game does)")
	for day in [8, 15, 22, 29]:
		_check(Calendar.season_starts(day), "a season starts on day %d" % day)
	for day in [2, 9, 21, 23]:
		_check(not Calendar.season_starts(day), "no season starts on day %d" % day)
	_check(Calendar.is_winter(22) and not Calendar.is_winter(21) and not Calendar.is_winter(29), "is_winter")
	_check(Calendar.growing_days(20, 30) == 3, "growing dawns skip winter (21, 29, 30: %d)" % Calendar.growing_days(20, 30))
	_check(Calendar.growing_days(3, 7) == 4 and Calendar.growing_days(21, 28) == 0, "without winter it's the day difference; none in winter")
	Calendar.enabled = false
	_check(Calendar.season(22) == &"summer" and not Calendar.season_starts(22) and Calendar.days_until(1, &"winter") == -1,
		"calendar off: always summer, no seasons start")
	_check(TopBar.day_text(22) == "Day 22" and TopBar.season_line(22) == "", "calendar off: the top bar shows just the day")
	Calendar.enabled = true
	_check(TopBar.day_text(1) == "Day 1, Spring 1/7" and TopBar.day_text(23) == "Day 23, Winter 2/7", "top bar day text (%s)" % TopBar.day_text(23))
	_check(TopBar.season_line(1).contains("Winter in 21 days") and TopBar.season_line(1).begins_with("Year 1, Spring: day 1 of 7"), "spring tooltip: %s" % TopBar.season_line(1))
	_check(TopBar.season_line(21).contains("Winter in 1 day\n"), "one day: singular")
	_check(TopBar.season_line(23).contains("Spring in 6 days") and TopBar.season_line(30).begins_with("Year 2"), "winter tooltip and year 2")


# --- skin ---

func _test_skin() -> void:
	var ts: TileSet = load("res://data/world_tileset.tres")
	_check(ts.get_source_count() == 4 and (ts.get_source(SKI) as TileSetAtlasSource).texture.resource_path.contains("tiny_ski"),
		"the TileSet has Tiny Ski as source 2 and winter tiles as source 3")
	for summer: Vector3i in SeasonSkin.TILES:
		var by_season: Dictionary = SeasonSkin.TILES[summer]
		_check(by_season.has(&"winter"), "%s has a winter tile" % summer)
		for season: StringName in by_season:
			var t: Vector3i = by_season[season]
			_check(_exists(ts, t), "%s's %s tile %s is in the TileSet" % [summer, season, t])
	for summer in [Vector3i(TOWN, 4, 0), Vector3i(TOWN, 4, 1), Vector3i(TOWN, 4, 2)]:
		_check(SeasonSkin.tile(&"autumn", summer.x, Vector2i(summer.y, summer.z)).x == TOWN \
			and SeasonSkin.tile(&"autumn", summer.x, Vector2i(summer.y, summer.z)) != summer, "tree %s turns orange in autumn" % summer)
	# Trees: every stage that has art in winter is a Tiny Ski tile, and the tall tree keeps its
	# two-tile shape (crown above trunk, same column of the sheet).
	var tree := Defs.node(&"tree")
	for stage: NodeStage in tree.stages:
		var bottom := SeasonSkin.tile(&"winter", stage.source, stage.atlas)
		_check(bottom.x == SKI, "tree stage %s is snowy in winter" % stage.name)
		if stage.top_atlas.x >= 0:
			var top := SeasonSkin.tile(&"winter", stage.source, stage.top_atlas)
			_check(top.x == SKI and top.y == bottom.y and top.z == bottom.z - 1, "the winter tree keeps crown over trunk (%s over %s)" % [top, bottom])
	for id: StringName in [&"tree", &"berry_bush", &"rock"]:
		for stage: NodeStage in Defs.node(id).stages:
			for season in [&"spring", &"summer"]:
				_check(SeasonSkin.tile(season, stage.source, stage.atlas) == Vector3i(stage.source, stage.atlas.x, stage.atlas.y), "%s %s unchanged in %s" % [id, stage.name, season])
	var ripe := Defs.node(&"berry_bush").stages[0]
	_check(SeasonSkin.tile(&"winter", ripe.source, ripe.atlas) == Vector3i(ripe.source, ripe.atlas.x, ripe.atlas.y), "a ripe bush keeps its berries in winter")
	# Ground and paths: no grass left in winter.
	for terrain: int in WorldView.GROUND_ATLAS:
		var g: Vector2i = WorldView.GROUND_ATLAS[terrain]
		var summer := Vector3i(TOWN, g.x, g.y)
		var cells_snowy := true
		for i in 40:
			cells_snowy = cells_snowy and SeasonSkin.ground_tile(&"winter", summer, terrain, Vector2i(i * 7, i * 3)).x == SKI
		_check(cells_snowy, "terrain %d is snow in winter" % terrain)
		_check(SeasonSkin.ground_tile(&"autumn", summer, terrain, Vector2i(3, 4)) == summer, "terrain %d unchanged in autumn" % terrain)
	var speckled := 0
	for i in 600:
		if SeasonSkin.ground_tile(&"winter", Vector3i(TOWN, 0, 0), MapData.Terrain.GRASS, Vector2i(i % 30, i / 30)) == SeasonSkin.SNOW_SPECKLED:
			speckled += 1
	_check(speckled > 40 and speckled < 200, "some plain snow cells are speckled (%d of 600)" % speckled)
	for wk: WalkwayDef in Defs.walkway_list():
		var t := SeasonSkin.tile(&"winter", wk.atlas_source, wk.atlas)
		_check(not _has_grass(ts, t), "%s has no grass in winter" % wk.id)
	for row in [FieldsView.LIGHT_ROW, FieldsView.DARK_ROW]:
		for col in 4:
			_check(not _has_grass(ts, SeasonSkin.tile(&"winter", FieldsView.FARM, Vector2i(col, row)))
				and _has_grass(ts, Vector3i(FieldsView.FARM, col, row)), "field soil (%d, %d) sits on snow in winter" % [col, row])


func _exists(ts: TileSet, t: Vector3i) -> bool:
	if not ts.has_source(t.x):
		return false
	return (ts.get_source(t.x) as TileSetAtlasSource).has_tile(Vector2i(t.y, t.z))


## Whether a tile has Tiny Town grass pixels in it.
func _has_grass(ts: TileSet, t: Vector3i) -> bool:
	var src := ts.get_source(t.x) as TileSetAtlasSource
	var img := src.texture.get_image()
	var grass := Color8(132, 198, 105)
	for y in 16:
		for x in 16:
			if img.get_pixel(t.y * 16 + x, t.z * 16 + y).is_equal_approx(grass):
				return true
	return false


# --- the real scene ---

func _test_scene() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	(main.get_node("Settings") as GameSettings).path = SETTINGS_PATH
	root.add_child(main)
	await _frames(3)
	var host: LocalHost = main.get_node("LocalHost")
	host.world.speed = 0
	var wv: WorldView = main.get_node("WorldView")
	var snow: Snowfall = main.get_node("WorldView/Snowfall")
	var fx: WorkFx = main.get_node("WorldView/WorkFx")
	var toasts: Toasts = main.get_node("UI/Toasts")
	var bar: TopBar = main.get_node("UI/TopBar")
	var day_label: Label = bar.get_node("%Day")
	var cam: Camera2D = main.get_node("Camera")
	var ground: TileMapLayer = wv.get_node("Ground")
	var forest: TileMapLayer = wv.get_node("Forest")
	var nodes: TileMapLayer = wv.get_node("Nodes")
	var canopy: TileMapLayer = wv.get_node("Canopy")
	await _frames(2)
	_check(wv.season() == &"spring" and day_label.text == "Day 1, Spring 1/7", "a new game starts in spring (%s)" % day_label.text)
	_check(day_label.tooltip_text.contains("Winter in 21 days") and day_label.mouse_filter != Control.MOUSE_FILTER_IGNORE, "the day label has the season tooltip")
	var hover := InputEventMouseMotion.new()
	hover.position = day_label.get_global_rect().get_center()
	root.push_input(hover)
	await _frames(2)
	_check(root.gui_get_hovered_control() == day_label, "the mouse over the day text reaches it (tooltip), not the bar (%s)" % root.gui_get_hovered_control())
	_check(not snow.active() and snow.strength() == 0.0, "no snow in spring")
	_check(_layer_sources(ground).keys() == [TOWN], "spring ground is grass")
	# Fixture: a farmhouse with tilled fields, and a stone road by the camp (both have grass baked
	# into their summer tiles).
	var w0 := host.world
	host.submit({type = &"DebugGrant", items = {&"wood": 40, &"stone": 10}})
	host.advance_ticks(0)
	var farm_cell: Vector2i = SitePicker.best_spot(w0, &"farmhouse", {})
	host.submit({type = &"DebugPlaceBuilding", def_id = &"farmhouse", cell = farm_cell})
	host.advance_ticks(0)
	var plots: Array[Vector2i] = []
	for dy in range(-4, 7):
		for dx in range(-4, 8):
			plots.append(farm_cell + Vector2i(dx, dy))
	host.submit({type = &"PaintField", cells = plots})
	host.advance_ticks(0)
	for f: FieldTile in w0.fields.values():
		f.state = FieldTile.State.TILLED
	var camp: Building = w0.buildings[w0.first_town().hub_id]
	var lane: Array[Vector2i] = []
	for dx in range(-6, 7):
		for dy in range(1, 4):
			lane.append(camp.door_front() + Vector2i(dx, dy))
	host.submit({type = &"DebugBuildWalkway", def_id = &"stone_road", cells = lane})
	host.advance_ticks(0)
	_check(w0.fields.size() >= 4 and w0.walkways.size() >= 3, "fixture: fields (%d) and a stone road (%d)" % [w0.fields.size(), w0.walkways.size()])
	var soil: TileMapLayer = main.get_node("WorldView/Fields/Soil")
	var walkways: TileMapLayer = wv.get_node("Walkways")
	var events: Array[Dictionary] = []
	host.event_emitted.connect(func(ev: Dictionary) -> void:
		if ev.type == &"SeasonStarted":
			events.append(ev))
	var base := host.save_state()

	# Autumn dawn: SeasonStarted, the toast, orange trees and forest.
	await _to_dawn(host, base, 14)
	await _frames(2)
	_check(events.size() == 1 and events[0].season == &"autumn" and events[0].day == 15, "SeasonStarted(autumn) at the dawn of day 15 (%s)" % [events])
	_check(wv.season() == &"autumn" and day_label.text == "Day 15, Autumn 1/7", "the map and top bar turn to autumn")
	_check(toasts.texts().has(RuleTips.text_of(&"autumn", {n = 7})), "autumn toast (%s)" % [toasts.texts()])
	var settings: GameSettings = main.get_node("Settings")
	_check(settings.tip_seen(&"seasons") and RuleTips.TIPS[&"seasons"].begins_with("A year has 4 months of 7 days"), "the first season toast explains the year")
	var orange := 0
	var green := 0
	for c in forest.get_used_cells():
		var a := forest.get_cell_atlas_coords(c)
		if a.x >= 9:
			orange += 1
		elif a.x >= 6:
			green += 1
	_check(orange > 0 and green == 0, "the forest is orange (%d orange, %d green)" % [orange, green])
	_check(_nodes_in_season(host.world, nodes, canopy, &"autumn"), "every node is drawn in autumn")
	fx.clear()
	host.world.speed = 1
	fx.burst(&"tree", &"leaf", Vector2i(cam.get_screen_center_position() / 16.0), Vector2.UP)
	_check(_leaves(fx).size() > 0 and _leaves(fx).all(func(p: Dictionary) -> bool: return WorkFxPresets.LEAF_AUTUMN.has(Color(p.color.r, p.color.g, p.color.b))),
		"autumn trees drop orange leaves")
	host.world.speed = 0

	# Day 20: the warning. Day 22: winter.
	toasts.clear()
	await _to_dawn(host, base, 19)
	_check(toasts.texts().has(RuleTips.text_of(&"winter_soon", {n = 2})), "the warning 2 days before winter (%s)" % [toasts.texts()])
	toasts.clear()
	events.clear()
	await _to_dawn(host, base, 21)
	await _frames(2)
	_check(events.size() == 1 and events[0].season == &"winter", "SeasonStarted(winter) on day 22")
	_check(toasts.texts().has(RuleTips.text_of(&"winter", {n = 7})), "winter toast (%s)" % [toasts.texts()])
	_check(wv.season() == &"winter" and day_label.text == "Day 22, Winter 1/7", "the map and top bar turn to winter")
	_check(day_label.tooltip_text.contains("Spring in 7 days"), "winter tooltip counts to spring")
	_check(_layer_sources(ground).keys() == [SKI], "winter ground is all snow")
	_check(_layer_sources(forest).keys() == [SKI], "the forest is snowy pines")
	_check(_layer_sources(soil).keys() == [SeasonSkin.WINTER] and _layer_sources(walkways).keys() == [SeasonSkin.WINTER],
		"fields and the stone road sit on snow (soil %s, road %s)" % [_layer_sources(soil).keys(), _layer_sources(walkways).keys()])
	_check(_nodes_in_season(host.world, nodes, canopy, &"winter"), "every node is drawn in winter")
	# Snowfall fades in over FADE_S of play, then holds; frozen while paused.
	_check(snow.active() and snow.strength() == 0.0, "snow starts at the winter dawn and fades in")
	host.world.speed = 1
	snow.advance(Snowfall.FADE_S * 0.5)
	_check(snow.strength() > 0.3 and snow.strength() < 0.7, "half faded in (%.2f)" % snow.strength())
	snow.advance(Snowfall.FADE_S)
	_check(snow.strength() == 1.0, "full snowfall")
	var view := Rect2(cam.get_screen_center_position() - Vector2(320, 180), Vector2(640, 360))
	var pts := snow.points_in(view)
	_check(pts.size() >= Snowfall.COUNT / 2 and pts.size() <= Snowfall.COUNT * 4, "about COUNT flakes on screen (%d)" % pts.size())
	_check(Array(pts).all(func(p: Vector2) -> bool: return p == p.round()), "flakes draw at whole pixels")
	var wide := snow.points_in(Rect2(view.position - view.size / 2, view.size * 2))
	_check(wide.size() > pts.size() * 3, "zoomed out, the field repeats: the same density (%d vs %d)" % [wide.size(), pts.size()])
	var moved := snow.points_in(Rect2(view.position + Vector2(Snowfall.TILE.x, 0), view.size))
	_check(moved.size() == pts.size(), "the field is anchored to the map (a tile over: same flakes)")
	host.world.speed = 0
	var frozen := snow.positions()
	snow.advance(1.0)
	_check(snow.positions() == frozen, "snow freezes while paused")
	host.world.speed = 1
	snow.advance(0.5)
	_check(snow.positions() != frozen, "and falls while playing")
	fx.clear()
	fx.burst(&"tree", &"fell", Vector2i(cam.get_screen_center_position() / 16.0), Vector2.UP)
	_check(_leaves(fx).size() == 14 and _leaves(fx).all(func(p: Dictionary) -> bool: return WorkFxPresets.SNOW_CLUMP.has(Color(p.color.r, p.color.g, p.color.b))),
		"a felled pine sheds snow in winter")
	fx.clear()
	host.world.speed = 0
	# Redraws stay in winter: a day of growth and harvests.
	host.advance_ticks(200)
	await _frames(2)
	_check(_nodes_in_season(host.world, nodes, canopy, &"winter"), "nodes redrawn after harvests and growth stay in winter")

	# Loading a save made in winter shows snow at once, even while paused.
	var winter_save := host.save_state()
	host.load_state(base)
	await _frames(2)
	_check(wv.season() == &"spring" and not snow.active() and snow.strength() == 0.0, "back to a spring save: no snow")
	host.load_state(winter_save)
	host.world.speed = 0
	await _frames(2)
	_check(wv.season() == &"winter" and snow.strength() == 1.0, "a winter save loads with snow and snowfall")

	# Spring: the snow melts.
	toasts.clear()
	events.clear()
	await _to_dawn(host, base, 28)
	await _frames(2)
	_check(events.size() == 1 and events[0].season == &"spring" and events[0].day == 29, "SeasonStarted(spring) on day 29")
	_check(toasts.texts().has(RuleTips.text_of(&"spring")), "spring toast (%s)" % [toasts.texts()])
	_check(wv.season() == &"spring" and _layer_sources(ground).keys() == [TOWN], "spring: grass again")
	_check(_layer_sources(soil).keys() == [FieldsView.FARM] and _layer_sources(walkways).keys() == [TOWN], "spring: fields and road on grass again")
	host.world.speed = 1
	snow.advance(Snowfall.FADE_S * 2)
	_check(snow.strength() == 0.0, "the snowfall fades out")
	host.world.speed = 0

	# Calendar off: no seasons start, the map stays green.
	Calendar.enabled = false
	events.clear()
	await _to_dawn(host, base, 21)
	await _frames(2)
	_check(events.is_empty() and wv.season() == &"summer" and day_label.text == "Day 22", "calendar off: no winter")
	Calendar.enabled = true

	# Never touches the game: the same save advanced across the winter dawn with every view
	# attached, and on a bare host, ends identical.
	var a_data := _at_dawn_save(base, 21)
	host.load_state(a_data)
	host.advance_ticks(400)
	var with_views := host.save_state()
	var bare := LocalHost.new()
	bare.load_state(a_data)
	bare.advance_ticks(400)
	var without := bare.save_state()
	bare.free()
	_check(JSON.stringify(with_views) == JSON.stringify(without), "seasons' views never change the game")
	for path in ["res://view/season_skin.gd", "res://view/snowfall.gd", "res://view/world_view.gd", "res://view/fields_view.gd"]:
		var src := FileAccess.get_file_as_string(path)
		_check(not src.contains("world.rng.") and not src.contains(".submit("), "%s never uses the sim RNG or submits" % path.get_file())
	main.queue_free()
	await _frames(2)


## A copy of `base` set late at night on `day` (10 ticks before the next dawn).
func _at_dawn_save(base: Dictionary, day: int) -> Dictionary:
	var data := base.duplicate(true)
	data.day = day
	data.tick = day * int(data.ticks_per_day) - 10
	return data


## Loads `base` late on `day` and plays to the next dawn.
func _to_dawn(host: LocalHost, base: Dictionary, day: int) -> void:
	host.load_state(_at_dawn_save(base, day))
	host.world.speed = 0
	host.advance_ticks(11)
	await _frames(2)


func _layer_sources(layer: TileMapLayer) -> Dictionary:
	var out := {}
	for c in layer.get_used_cells():
		out[layer.get_cell_source_id(c)] = true
	return out


## Every node (and canopy) cell shows SeasonSkin's tile for `season`.
func _nodes_in_season(world: WorldState, nodes: TileMapLayer, canopy: TileMapLayer, season: StringName) -> bool:
	for n: ResourceNode in world.nodes.values():
		var stage := n.stage_def()
		var want := SeasonSkin.tile(season, stage.source, stage.atlas)
		if nodes.get_cell_source_id(n.cell) != want.x or nodes.get_cell_atlas_coords(n.cell) != Vector2i(want.y, want.z):
			_failures.append("node %d (%s %s) drawn as %d %s, want %s" % [n.id, n.def_id, stage.name, nodes.get_cell_source_id(n.cell),
				nodes.get_cell_atlas_coords(n.cell), want])
			return false
		if stage.top_atlas.x >= 0:
			var top := SeasonSkin.tile(season, stage.source, stage.top_atlas)
			if canopy.get_cell_source_id(n.cell + Vector2i.UP) != top.x or canopy.get_cell_atlas_coords(n.cell + Vector2i.UP) != Vector2i(top.y, top.z):
				return false
	return true


func _leaves(fx: WorkFx) -> Array[Dictionary]:
	return fx.particles().filter(func(p: Dictionary) -> bool: return p.kind == WorkFxPresets.Kind.LEAF)
