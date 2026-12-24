extends SceneTree
## UI snapshots for visual checks (local only: needs a GPU window, not run in CI).
## OUT=/tmp/shots godot --path . --resolution 1280x720 -s tools/ui_snapshot.gd
## Saves 640x360 frames: main, blueprints_poor (fresh town), panels (jobs + goals + building +
## toasts), slots (slot circles: filled / open / closed, M20), panels_collapsed (Jobs + Goals collapsed), blueprints_storage + storage_buildings + demolish_square (M21), emotes (villager bubbles, M22), work_fx_chop + work_fx_fell + work_fx_mine (work particles, M23), season_autumn + season_winter (seasons, M24), worker, well (panel + low-water top bar), blueprints + blueprints_house + blueprints_paths
## (stocked town), walkways + walkways_speed (road, dirt being laid, F4 overlay), ranch (pens), storage + storage_tool (yard panel, Y tool), crops (farmhouse panel, M17), move + move_blocked (hut Move mode, M19), houses + houses_bare (night smoke, house panel needs row green/red, M18), goals / goals_coop / goals_variety / goals_stash / goals_winter / goals_founded (goal steps, M27), tips (rule tips), title / title_load (title screen),
## menu, settings, banner and, when
## present, the UI gallery dev scene. Upscale with nearest to inspect.

const WARMUP := 20


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame
	var out := OS.get_environment("OUT")
	if out == "":
		out = OS.get_cache_dir().path_join("tiny-sim-ui")
	DirAccess.make_dir_recursive_absolute(out)
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	# Never mark the player's rule tips as seen (or touch their settings) from a snapshot run.
	(main.get_node("Settings") as GameSettings).path = "user://settings_snapshot.cfg"
	await _frames(WARMUP)
	var host: LocalHost = main.get_node("LocalHost")
	var tools: ToolController = main.get_node("Tools")
	var ui := main.get_node("UI")
	await _shot(out, "main")

	# Fresh town: farmhouse unaffordable (disabled row, red Need line).
	var poor: BlueprintMenu = ui.get_node("BlueprintMenu")
	poor.open()
	poor.select_tab(&"farming")
	poor._show(Defs.building(&"farmhouse"))
	await _frames(4)
	await _shot(out, "blueprints_poor")
	poor.close()

	# A small working town: grant, a woodcutter and a house blueprint, a few ticks in.
	host.submit({type = &"DebugGrant", items = {&"wood": 60, &"stone": 10}})
	host.advance_ticks(0)
	var reserved := {}
	for def_id: StringName in [&"woodcutter", &"house"]:
		host.submit({type = &"DebugPlaceBuilding", def_id = def_id, cell = DevSpawner.best_spot(host.world, def_id, reserved)})
		host.advance_ticks(0)
	host.submit({type = &"PlaceBuilding", def_id = &"house", cell = DevSpawner.best_spot(host.world, &"house", reserved)})
	host.advance_ticks(40)
	var woodcutter := -1
	for b: Building in host.world.buildings.values():
		if b.def_id == &"woodcutter":
			woodcutter = b.id
	(ui.get_node("JobsPanel") as Control).visible = true
	(ui.get_node("GoalsPanel") as Control).visible = true
	var toasts: Toasts = ui.get_node("Toasts")
	toasts.show_toast("Cora arrived")
	toasts.show_toast("Storage full", Toasts.Kind.WARN)
	toasts.show_toast("Goal: Shelter", Toasts.Kind.GOOD)
	tools.select(woodcutter)
	await _frames(6)
	await _shot(out, "panels")

	# Slot circles (M20): a forager with its second slot closed beside the staffed woodcutter in
	# the Jobs panel: filled, open and slashed circles in one frame.
	var forager_id := host.world.peek_id()
	host.submit({type = &"DebugPlaceBuilding", def_id = &"forager", cell = DevSpawner.best_spot(host.world, &"forager", reserved)})
	host.advance_ticks(0)
	host.submit({type = &"SetSlotOpen", building_id = forager_id, slot = 1, open = false})
	host.advance_ticks(2)
	tools.select(forager_id)
	await _frames(6)
	await _shot(out, "slots")
	# Jobs and Goals collapsed to their title rows ("Jobs (J)" + idle, "Goals (G) n/12").
	var jobs_panel: JobsPanel = ui.get_node("JobsPanel")
	var goals_panel: GoalsPanel = ui.get_node("GoalsPanel")
	tools.select(-1)
	jobs_panel.set_collapsed(true)
	goals_panel.set_collapsed(true)
	(main.get_node("WorldView/Emotes") as EmoteLayer).clear()  # fresh-town "..." left from frame 1
	await _frames(6)
	await _shot(out, "panels_collapsed")
	jobs_panel.set_collapsed(false)
	goals_panel.set_collapsed(false)
	tools.select(forager_id)
	await _frames(4)

	tools.select(-1)
	tools.select_worker(host.world.workers.keys()[0])
	await _frames(6)
	await _shot(out, "worker")
	tools.select_worker(-1)

	# Movable huts (M19): the woodcutter in Move mode over a free spot (green ghost + circle),
	# then over the camp (red ghost, hint line).
	var hut: Building = host.world.buildings[woodcutter]
	var free_spot: Variant = null
	for d: Vector2i in [Vector2i(5, 0), Vector2i(-5, 0), Vector2i(0, 5), Vector2i(0, -5), Vector2i(6, 4), Vector2i(-6, 4)]:
		if BuildingCommands.move_error(host.world, hut, hut.cell + d) == &"":
			free_spot = hut.cell + d
			break
	if free_spot != null:
		var cam_m: Camera2D = main.get_node("Camera")
		var keep_m := cam_m.position
		cam_m.position = Vector2((hut.cell + free_spot) * 8) + Vector2(16, 16)
		tools.start_move(woodcutter)
		await _frames(2)
		tools._hover = free_spot + Vector2i.ONE
		tools._refresh_ghost()
		await _frames(4)
		await _shot(out, "move")
		var camp_b: Building = host.world.buildings[host.world.first_town().hub_id]
		cam_m.position = Vector2(camp_b.cell * 16) + Vector2(24, 16)
		tools._hover = camp_b.cell + Vector2i.ONE
		tools._refresh_ghost()
		await _frames(4)
		await _shot(out, "move_blocked")
		tools.set_mode(ToolController.Mode.SELECT)
		tools.select(-1)
		cam_m.position = keep_m

	# Well with a carrier, its panel open; water run low so the top bar warns.
	var well_id := host.world.peek_id()
	host.submit({type = &"DebugPlaceBuilding", def_id = &"well", cell = DevSpawner.best_spot(host.world, &"well", reserved)})
	host.advance_ticks(0)
	host.submit({type = &"AssignWorker", building_id = well_id})
	host.advance_ticks(20)
	host.world.fixture_set_stock(&"water", 3)  # fixture: less water than villagers
	host.submit({type = &"DebugGrant", items = {&"wood": 1}})  # an event refreshes the top bar
	host.advance_ticks(0)
	tools.select(well_id)
	await _frames(6)
	await _shot(out, "well")
	tools.select(-1)

	# Blueprint menu with the jobs panel open beside it; the storage yard row previewed (M16).
	var blueprints: BlueprintMenu = ui.get_node("BlueprintMenu")
	blueprints.open()
	blueprints.select_tab(&"storage")
	blueprints._show_yard()
	await _frames(4)
	await _shot(out, "blueprints")
	blueprints.select_tab(&"housing")
	blueprints._show(Defs.building(&"house"))
	await _frames(2)
	await _shot(out, "blueprints_house")
	blueprints.select_tab(&"storage")  # M21: the two storage buildings under the yard row
	blueprints._show(Defs.building(&"storehouse"))
	await _frames(2)
	await _shot(out, "blueprints_storage")
	blueprints.select_tab(&"paths")
	blueprints._show_path(Defs.walkway(&"stone_road"))
	await _frames(2)
	await _shot(out, "blueprints_paths")
	blueprints.close()

	# Walkways (M10): a built stone road from the camp door east, a dirt path planned beside
	# it (ghost tiles, villagers laying them), and the speed overlay on.
	var w := host.world
	var front: Vector2i = (w.buildings[w.first_town().hub_id] as Building).door_front()
	var road: Array[Vector2i] = ToolController.path_line(front + Vector2i(1, 1), front + Vector2i(9, 3))
	host.submit({type = &"DebugBuildWalkway", def_id = &"stone_road", cells = road})
	host.submit({type = &"PlanWalkway", def_id = &"dirt_path",
		cells = ToolController.path_line(front + Vector2i(-6, 1), front + Vector2i(-1, 4), true)})
	host.advance_ticks(30)
	# Planned stone with no stone left: ghost tiles that wait.
	w.fixture_set_stock(&"stone", 0)
	host.submit({type = &"PlanWalkway", def_id = &"stone_road", cells = ToolController.path_line(front + Vector2i(9, 4), front + Vector2i(9, 7))})
	host.advance_ticks(0)
	tools.set_mode(ToolController.Mode.PATH, &"stone_road")
	await _frames(4)
	await _shot(out, "walkways")
	var overlay: SpeedOverlay = main.get_node("WorldView/SpeedOverlay")
	overlay.visible = true
	await _frames(3)
	await _shot(out, "walkways_speed")
	overlay.visible = false
	tools.set_mode(ToolController.Mode.SELECT)

	# Ranch (M11): a coop with 5 chickens and water, a pasture with 3 cows and a dry trough,
	# the coop's panel open.
	var pens := {}
	for def_id: StringName in [&"chicken_coop", &"cow_pasture"]:
		var pid := w.peek_id()
		host.submit({type = &"DebugPlaceBuilding", def_id = def_id, cell = DevSpawner.best_spot(w, def_id, {})})
		host.advance_ticks(0)
		pens[def_id] = w.buildings.get(pid)
	var coop: Building = pens[&"chicken_coop"]
	var pasture: Building = pens[&"cow_pasture"]
	if coop != null and pasture != null:
		coop.animals = 5
		coop.trough = 9
		coop.produce = 3
		pasture.animals = 3
		host.submit({type = &"DebugGrant", items = {&"wood": 1}})  # any event: views resync
		host.advance_ticks(0)
		var animals_view: AnimalsView = main.get_node("WorldView/Animals")
		animals_view.redraw()
		tools.select(coop.id)
		var cam: Camera2D = main.get_node("Camera")
		var keep_pos := cam.position
		cam.position = Vector2((coop.cell + pasture.cell) * 8) + Vector2(40, 40)
		await _frames(30)  # let them wander a little
		await _shot(out, "ranch")
		cam.position = keep_pos
		tools.select(-1)

	# Crops (M17): a farmhouse sowing corn, mixed fields (corn ripe, cabbage sprouting, turnip seeded), its panel.
	var fid := w.peek_id()
	host.submit({type = &"DebugPlaceBuilding", def_id = &"farmhouse", cell = DevSpawner.best_spot(w, &"farmhouse", {})})
	host.advance_ticks(0)
	var farmhouse: Building = w.buildings.get(fid)
	if farmhouse != null:
		var cells: Array[Vector2i] = []
		for dy in range(-3, 4):
			for dx in range(-3, 4):
				var c := farmhouse.door_front() + Vector2i(dx, dy + 2)
				if cells.size() < 9 and FieldCommands.can_paint(w, c) and farmhouse.center().distance_to(c) <= 5.5 and c != farmhouse.door_front():
					cells.append(c)
		host.submit({type = &"PaintField", cells = cells})
		host.submit({type = &"SetFarmCrop", building_id = fid, crop = &"corn"})
		host.advance_ticks(0)
		var mix := [[&"corn", FieldTile.State.RIPE], [&"cabbage", FieldTile.State.SPROUT], [&"turnip", FieldTile.State.SEEDED]]
		var i := 0
		for c in cells:
			var f: FieldTile = w.fields.get(c)
			if f != null:
				f.crop = mix[i % 3][0]
				f.state = mix[i % 3][1]
				i += 1
		host.submit({type = &"DebugGrant", items = {&"wood": 1}})  # any event: views resync
		host.advance_ticks(0)
		var fv: Node2D = main.get_node("WorldView/Fields")
		for c in cells:
			fv.call("_redraw_with_neighbours", c)
		fv.queue_redraw()
		tools.select(fid)
		var cam2: Camera2D = main.get_node("Camera")
		var keep2 := cam2.position
		cam2.position = Vector2(farmhouse.cell * 16) + Vector2(24, 40)
		await _frames(4)
		await _shot(out, "crops")
		cam2.position = keep2
		tools.select(-1)

	# House needs (M18): a stocked, warm house at night (smoke) beside a bare one, each one's panel.
	host.submit({type = &"DebugSpawnWorkers", count = 6})  # residents for both houses
	host.advance_ticks(0)
	var hid := w.peek_id()
	host.submit({type = &"DebugPlaceBuilding", def_id = &"house", cell = DevSpawner.best_spot(w, &"house", {})})
	host.advance_ticks(0)
	var bare_id := w.peek_id()
	host.submit({type = &"DebugPlaceBuilding", def_id = &"house", cell = DevSpawner.best_spot(w, &"house", {})})
	host.advance_ticks(1)
	var home: Building = w.buildings.get(hid)
	var bare: Building = w.buildings.get(bare_id)
	if home != null and bare != null:
		var keep_speed := w.speed
		HouseNeeds.enabled = false  # keep the fixture pantries as set while time passes
		host.advance_ticks((w.night_start() - w.time_of_day() + w.ticks_per_day) % w.ticks_per_day + 20)
		HouseNeeds.enabled = true
		w.speed = keep_speed
		home.pantry = {&"carrot": 3, &"corn": 2, &"egg": 2, &"wood": 2, &"water": 3}
		home.heat_nights = 1
		bare.pantry = {}
		bare.heat_nights = 0
		for wid in home.residents:
			var r: Worker = w.workers[wid]
			r.mood = 90
			r.mood_parts = [[&"fed", 10], [&"home", 10], [&"warm", 10], [&"variety", 20]]
		host.submit({type = &"DebugGrant", items = {&"wood": 1}})
		host.advance_ticks(0)
		tools.select(hid)
		var cam3: Camera2D = main.get_node("Camera")
		var keep3 := cam3.position
		cam3.position = Vector2((home.cell + bare.cell) * 8) + Vector2(24, 24)
		await _frames(20)
		await _shot(out, "houses")
		tools.select(bare_id)  # the bare house: needs row all red
		await _frames(4)
		await _shot(out, "houses_bare")
		cam3.position = keep3
		tools.select(-1)

	# Rule tips (M14): two first-time tips and a short line.
	toasts.clear()
	toasts.show_toast("Mara moved in")
	toasts.show_toast("Nobody moved in: no free bed", Toasts.Kind.INFO, RuleTips.TIPS[&"arrival_bed"])
	toasts.show_toast("5 went hungry: no food left", Toasts.Kind.WARN, RuleTips.TIPS[&"food"])
	await _frames(3)
	await _shot(out, "tips")
	toasts.clear()

	# Goal steps (M13): 3 houses (1x picture, one step ticked), the coop (½ scale), founded; M27:
	# the food-kinds, stash and survive steps.
	w = host.world  # earlier frames may have loaded a save (a new WorldState)
	var gtown := w.first_town()
	var goals_speed := w.speed
	w.speed = 0  # paused: a stocked town would finish the early steps between frames
	for pair: Array in [[GoalSystem.index_of(&"S_houses3"), "goals"], [GoalSystem.index_of(&"S_coop"), "goals_coop"],
			[GoalSystem.index_of(&"S_variety"), "goals_variety"],
			[GoalSystem.index_of(&"S_stash"), "goals_stash"], [GoalSystem.index_of(&"S_winter"), "goals_winter"],
			[GoalSystem.STEPS.size(), "goals_founded"]]:
		gtown.goal_step = pair[0]  # fixture
		gtown.founded = pair[0] >= GoalSystem.STEPS.size()
		host.submit({type = &"DebugGrant", items = {&"berries": 1}})
		host.advance_ticks(0)
		goals_panel._dirty = true  # the grant can be refused once the yard is full: refresh anyway
		await _frames(3)
		await _shot(out, pair[1])
	gtown.goal_step = 0
	gtown.founded = false
	w.speed = goals_speed

	# Storage yard (M16): the start yard grown to 6x4 with every good, one square selected.
	var hub: Building = w.buildings[w.first_town().hub_id]
	var yard := Storage.squares(w, w.first_town().id)
	var grow: Array[Vector2i] = []
	for c in SaveGame._ring_around_yard(w, w.first_town().id, 1):
		if grow.size() < 8:
			grow.append(c)
	host.submit({type = &"PaintStorage", cells = grow})
	host.advance_ticks(0)
	var stock := {&"wood": 42, &"stone": 12, &"berries": 30, &"carrot": 18, &"egg": 9, &"milk": 6, &"water": 25}
	for item: StringName in stock:
		w.fixture_set_stock(item, stock[item])
	host.submit({type = &"DebugGrant", items = {&"wood": 1}})  # an event redraws the yard
	host.advance_ticks(0)
	var cam: Camera2D = main.get_node("Camera")
	var cam_was := cam.position
	cam.position = Vector2(yard[0].cell * 16) + Vector2(40, 30)
	tools.select_square(Storage.nearest_with(w, w.first_town().id, &"carrot", hub.cell))
	await _frames(4)
	await _shot(out, "storage")
	tools.set_mode(ToolController.Mode.STORAGE)
	await _frames(3)
	await _shot(out, "storage_tool")
	tools.set_mode(ToolController.Mode.DEMOLISH)  # M21: X also removes yard squares
	var hover_move := InputEventMouseMotion.new()
	hover_move.position = tools.get_canvas_transform() * (Vector2(yard[5].cell * 16) + Vector2(8, 8))
	root.push_input(hover_move, true)  # viewport coords (the window is scaled 2x)
	await _frames(3)
	await _shot(out, "demolish_square")
	tools.set_mode(ToolController.Mode.SELECT)
	tools.select(-1)
	# Storage buildings (M21): a Storage Shed and a stocked Storehouse beside houses, its panel open.
	var store_reserved := {}
	var shed_id := w.peek_id()
	host.submit({type = &"DebugPlaceBuilding", def_id = &"storage_shed", cell = DevSpawner.best_spot(w, &"storage_shed", store_reserved)})
	host.advance_ticks(0)
	var big_id := w.peek_id()
	host.submit({type = &"DebugPlaceBuilding", def_id = &"storehouse", cell = DevSpawner.best_spot(w, &"storehouse", store_reserved)})
	host.advance_ticks(0)
	if w.buildings.has(big_id):
		var big: Building = w.buildings[big_id]
		for put: Array in [[0, &"wood", 10], [1, &"wood", 10], [2, &"stone", 8], [3, &"corn", 10], [4, &"egg", 6]]:
			w._square_add(Storage.stack_key(big_id, put[0]), put[1], put[2])
		w.first_town().recompute(w)
		cam.position = Vector2(big.cell * 16) + Vector2(24, 24)
		if w.buildings.has(shed_id):
			cam.position = (Vector2(big.cell * 16) + Vector2((w.buildings[shed_id] as Building).cell * 16)) / 2.0 + Vector2(16, 16)
		tools.select(big_id)
		await _frames(4)
		await _shot(out, "storage_buildings")
		tools.select(-1)
	cam.position = cam_was
	# Villager emotes (M22): daytime, one bubble each over the villagers nearest the camp.
	while w.is_night() or w.time_of_day() < 30:
		host.advance_ticks(1)
	var emotes: EmoteLayer = main.get_node("WorldView/Emotes")
	emotes.clear()
	var camp: Vector2i = (w.buildings[w.first_town().hub_id] as Building).door_front()
	var near: Array = w.workers.values().filter(func(v: Worker) -> bool: return EmoteRules.visible(v) and not v.leaving)
	near.sort_custom(func(a: Worker, b: Worker) -> bool: return Vector2(a.cell - camp).length() < Vector2(b.cell - camp).length())
	var shown: Array[StringName] = [&"leaving", &"thirsty", &"hungry", &"cold", &"angry", &"dropped", &"nothing", &"idle", &"home", &"happy", &"goal", &"camp", &"sad"]
	for i in mini(near.size(), shown.size()):
		emotes.push((near[i] as Worker).id, shown[i])
	emotes.advance(0.01)
	cam.position = Vector2(camp * 16)
	await _frames(4)
	emotes.advance(0.01)
	await _shot(out, "emotes")
	emotes.clear()
	cam.position = cam_was
	# Work particles (M23): a woodcutter mid-chop, then a quarry worker mid-pick, frozen mid-burst.
	var fx: WorkFx = main.get_node("WorldView/WorkFx")
	host.submit({type = &"DebugPlaceBuilding", def_id = &"quarry", cell = DevSpawner.best_spot(w, &"quarry", reserved)})
	host.advance_ticks(0)
	var speed_was := w.speed
	for frame: Array in [[&"tree", "work_fx_chop"], [&"rock", "work_fx_mine"]]:
		var worker: Worker = null
		for i in 2000:
			for v: Worker in w.workers.values():
				if v.job != null and v.job.kind == Job.Kind.GATHER and v.job.phase == Job.Phase.WORKING \
						and w.nodes.has(v.job.node_id) and (w.nodes[v.job.node_id] as ResourceNode).def().tag == frame[0]:
					worker = v
			if worker != null:
				break
			host.advance_ticks(1)
		if worker == null:
			push_warning("no %s worker for %s" % frame)
			continue
		w.speed = 0
		cam.position = Vector2((w.nodes[worker.job.node_id] as ResourceNode).cell * 16)
		await _frames(45)  # villager tweens catch up with the fast-forwarded ticks
		emotes.clear()
		fx.clear()
		w.speed = 1
		fx.hit(worker.id)
		fx.advance(0.2)
		fx.hit(worker.id)
		fx.advance(0.12)
		w.speed = 0
		await _frames(2)
		await _shot(out, frame[1])
		if frame[0] == &"tree":  # the same tree falling: leaf shower from the canopy
			fx.clear()
			w.speed = 1
			fx.burst(&"tree", &"fell", (w.nodes[worker.job.node_id] as ResourceNode).cell, Vector2.UP)
			fx.advance(0.35)
			w.speed = 0
			await _frames(2)
			await _shot(out, "work_fx_fell")
	fx.clear()
	w.speed = speed_was
	cam.position = cam_was
	# Seasons (M24): the same town in autumn and in winter (snow, snowy pines, snowfall), through a
	# copy of the save with its day moved, as if loading a save made then; then back.
	var snow: Snowfall = main.get_node("WorldView/Snowfall")
	var before_seasons := host.save_state()
	for frame: Array in [[15, "season_autumn"], [23, "season_winter"]]:
		var data := before_seasons.duplicate(true)
		data.day = frame[0]
		host.load_state(data)
		host.world.speed = 1
		cam.position = Vector2(camp * 16) + Vector2(60, 0)
		await _frames(45)
		emotes.clear()
		snow.advance(0.4)
		host.world.speed = 0
		await _frames(2)
		await _shot(out, frame[1])
	host.load_state(before_seasons)
	await _frames(4)
	cam.position = cam_was
	var menu: GameMenu = ui.get_node("GameMenu")
	menu.open()
	await _frames(4)
	await _shot(out, "menu")
	menu.close()

	var settings: SettingsPanel = ui.get_node("SettingsPanel")
	settings.open(null)
	await _frames(4)
	await _shot(out, "settings")
	settings.visible = false

	var banner: Banner = ui.get_node("Banner")
	banner._show("Hamlet founded!", "20 villagers call it home on day 19.", true)
	await _frames(4)
	await _shot(out, "banner")
	main.queue_free()
	await _frames(2)

	# Title screen (M15): the menu over the demo hamlet, then the Load list.
	var title: Node = load("res://scenes/title.tscn").instantiate()
	root.add_child(title)
	(title.get_node("Settings") as GameSettings).path = "user://settings_snapshot.cfg"
	await _frames(40)
	await _shot(out, "title")
	(title.get_node("UI/TitleMenu") as TitleMenu).show_slots()
	await _frames(4)
	await _shot(out, "title_load")
	title.queue_free()
	await _frames(2)

	if ResourceLoader.exists("res://scenes/dev/ui_gallery_dev.tscn"):
		var gallery: Node = load("res://scenes/dev/ui_gallery_dev.tscn").instantiate()
		root.add_child(gallery)
		await _frames(6)
		await _shot(out, "gallery")
	print("ui_snapshot: saved to %s" % out)
	quit(0)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _shot(out: String, name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.save_png(out.path_join(name + ".png"))
	var big := img.duplicate() as Image
	big.resize(img.get_width() * 2, img.get_height() * 2, Image.INTERPOLATE_NEAREST)
	big.save_png(out.path_join(name + "_2x.png"))
