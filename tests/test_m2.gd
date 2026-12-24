extends SceneTree
## M2 checks: blueprints and construction, cancel/demolish, piles, housing, farming,
## auto-fill and job order, and building every MVP building from the start state.
## Run: godot --headless --path . -s tests/test_m2.gd

const DAY := 360

var _failures: Array[String] = []


func _initialize() -> void:
	_test_place_validation()
	_test_build_on_clear_ground()
	_test_clear_tree_on_site()
	_test_cancel_refunds()
	_test_demolish_storage()
	_test_housing()
	_test_farming()
	_test_wither()
	_test_auto_fill()
	_test_reorder()
	_test_build_everything()
	_test_determinism()
	for f in _failures:
		printerr("FAIL: " + f)
	print("M2 tests: %s" % ("PASS" if _failures.is_empty() else "%d failed" % _failures.size()))
	quit(0 if _failures.is_empty() else 1)


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures.append(what)


func _host(map_seed: int) -> LocalHost:
	var host := LocalHost.new()
	host.new_game(map_seed)
	return host


func _rejections(host: LocalHost) -> Array[StringName]:
	var out: Array[StringName] = []
	host.command_rejected.connect(func(_a: int, _c: Dictionary, r: StringName) -> void: out.append(r))
	return out


## Submits a command, applies it, returns the id an introduced entity would get.
func _cmd(host: LocalHost, cmd: Dictionary) -> int:
	var id := host.world.peek_id()
	host.submit(cmd)
	host.advance_ticks(0)
	return id


func _blueprint(host: LocalHost, def_id: StringName, reserved: Dictionary) -> Building:
	var spot: Variant = DevSpawner.best_spot(host.world, def_id, reserved)
	if spot == null:
		_check(false, "no spot for %s" % def_id)
		return null
	var id := _cmd(host, {type = &"PlaceBuilding", def_id = def_id, cell = spot})
	return host.world.buildings.get(id)


## `closed`: every worker slot starts closed (M20), so only AssignWorker staffs it.
func _debug_place(host: LocalHost, def_id: StringName, reserved: Dictionary, closed := false) -> Building:
	var spot: Variant = DevSpawner.best_spot(host.world, def_id, reserved)
	var id := _cmd(host, {type = &"DebugPlaceBuilding", def_id = def_id, cell = spot, closed = closed})
	return host.world.buildings.get(id)


func _run_until(host: LocalHost, done: Callable, max_ticks: int) -> int:
	for t in max_ticks:
		if done.call():
			return t
		host.advance_ticks(1)
	return -1


## Wood anywhere: storage, carried, piles, delivered to blueprints.
func _wood_total(w: WorldState) -> int:
	var n := w.first_town().amount(&"wood")
	for worker: Worker in w.workers.values():
		if worker.carry_item == &"wood":
			n += worker.carry_qty
	for pile: Pile in w.piles.values():
		n += pile.items.get(&"wood", 0)
	for b: Building in w.buildings.values():
		n += b.delivered.get(&"wood", 0)
	return n


func _test_place_validation() -> void:
	var host := _host(1)
	var w := host.world
	var reasons := _rejections(host)
	var camp: Building = w.buildings[w.first_town().hub_id]
	_cmd(host, {type = &"PlaceBuilding", def_id = &"camp", cell = Vector2i(10, 10)})
	_cmd(host, {type = &"PlaceBuilding", def_id = &"house", cell = camp.cell})
	_cmd(host, {type = &"PlaceBuilding", def_id = &"house", cell = camp.door_front() - Vector2i(1, 0)})
	_cmd(host, {type = &"PlaceBuilding", def_id = &"house", cell = Vector2i(0, 0)})
	var spot: Variant = DevSpawner.best_spot(w, &"farmhouse", {})
	_cmd(host, {type = &"PlaceBuilding", def_id = &"farmhouse", cell = spot})
	_check(reasons == [&"not_buildable", &"blocked", &"blocks_door", &"blocked", &"cant_afford"],
		"placement rejections: %s" % [reasons])
	host.free()


func _test_build_on_clear_ground() -> void:
	var host := _host(2)
	var w := host.world
	var site := _blueprint(host, &"woodcutter", {})
	_check(site != null and not site.is_complete(), "woodcutter blueprint placed")
	_check(w.is_walkable(site.cell), "blueprint footprint stays walkable")
	var took := _run_until(host, func() -> bool: return site.is_complete(), DAY)
	_check(took > 0, "idle workers build the woodcutter within a day (%d ticks)" % took)
	_check(w.first_town().amount(&"wood") == 25 - 8, "cost taken from stock (wood %d)" % w.first_town().amount(&"wood"))
	_check(not w.is_walkable(site.cell) and w.is_walkable(site.door_cell()), "finished footprint blocks, door stays open")
	_check(w.first_town().job_order == [site.id], "workplace joins the job order")
	host.free()


func _test_clear_tree_on_site() -> void:
	var host := _host(3)
	var w := host.world
	var town := w.first_town()
	var house := Defs.building(&"house")
	var target: ResourceNode = null
	var cell := Vector2i(-1, -1)
	var center := Vector2(w.map.size() / 2)
	for n: ResourceNode in w.nodes.values():
		if n.def_id != &"tree" or not n.is_harvestable() or center.distance_to(n.cell) > 14:
			continue
		for oy in 3:
			for ox in 3:
				var c := n.cell - Vector2i(ox, oy)
				if BuildingCommands.blueprint_error(w, house, c, town) == &"" and \
						not w.nav.find_path(w.buildings[town.hub_id].door_front(), c + house.door + Vector2i.DOWN * 2).is_empty():
					target = n
					cell = c
		if target != null:
			break
	_check(target != null, "found a house spot over a mature tree")
	if target == null:
		host.free()
		return
	var id := _cmd(host, {type = &"PlaceBuilding", def_id = &"house", cell = cell})
	var site: Building = w.buildings[id]
	var yields := 0
	for n in ConstructionSystem.clear_nodes(w, site):
		if n.is_harvestable():
			yields += mini(n.def().yield_qty, Worker.CARRY_MAX) if n.def().yield_item == &"wood" else 0
	var wood_before := _wood_total(w)
	var took := _run_until(host, func() -> bool: return site.is_complete(), DAY * 2)
	_check(took > 0, "house over a tree gets built (%d ticks)" % took)
	_check(not w.nodes.has(target.id), "tree removed by clearing")
	host.advance_ticks(60)
	_check(_wood_total(w) == wood_before - 10 + yields,
		"wood conserved: %d = %d - 10 + %d cleared" % [_wood_total(w), wood_before, yields])
	host.free()


func _test_cancel_refunds() -> void:
	var host := _host(4)
	var w := host.world
	var site := _blueprint(host, &"house", {})
	var started := _run_until(host, func() -> bool: return site.delivered.get(&"wood", 0) >= 5, DAY)
	_check(started >= 0 and not site.is_complete(), "some wood delivered before cancelling")
	_cmd(host, {type = &"CancelBuilding", building_id = site.id})
	_check(not w.buildings.has(site.id), "blueprint gone")
	_check(_wood_total(w) == 25, "no wood lost at cancel (%d)" % _wood_total(w))
	host.advance_ticks(DAY)
	_check(w.first_town().amount(&"wood") == 25 and w.piles.is_empty(), "refund hauled back (stock %d, piles %d)" % [w.first_town().amount(&"wood"), w.piles.size()])
	for worker: Worker in w.workers.values():
		_check(worker.job == null or worker.job.site_id != site.id, "no job left on the cancelled site")
	host.free()


func _test_demolish_storage() -> void:
	var host := _host(5)
	var w := host.world
	var reasons := _rejections(host)
	_cmd(host, {type = &"Demolish", building_id = w.first_town().hub_id})
	_check(reasons == [&"cant_demolish_camp"], "camp can't be demolished")
	# Demolishing a building with goods delivered to it (here a pen's nest) leaves a pile.
	var hut := _debug_place(host, &"house", {})
	_cmd(host, {type = &"Demolish", building_id = hut.id})
	_check(not w.buildings.has(hut.id) and w.piles.is_empty(), "an empty house leaves no pile")
	_check(w.is_walkable(hut.cell), "footprint freed")
	host.free()


func _test_housing() -> void:
	var host := _host(6)
	var w := host.world
	var town := w.first_town()
	var reserved := {}
	var houses: Array[Building] = []
	for i in 3:
		houses.append(_debug_place(host, &"house", reserved))
	host.advance_ticks(1)
	_check(town.homeless_count(w) == 0, "5 workers housed in 3 houses")
	_check(houses[0].residents.size() == 2 and houses[1].residents.size() == 2, "beds filled oldest house first")
	_cmd(host, {type = &"Demolish", building_id = houses[0].id})
	host.advance_ticks(1)
	_check(town.homeless_count(w) == 1, "losing a house leaves one homeless (%d)" % town.homeless_count(w))
	host.free()


func _test_farming() -> void:
	var host := _host(7)
	var w := host.world
	var farm := _debug_place(host, &"farmhouse", {})
	var cells: Array[Vector2i] = []
	for dy in range(-3, 4):
		for dx in range(-3, 4):
			var c := farm.door_front() + Vector2i(dx, dy + 2)
			if cells.size() < 6 and FieldCommands.can_paint(w, c) and farm.center().distance_to(c) <= 5.5 and c != farm.door_front():
				cells.append(c)
	_cmd(host, {type = &"PaintField", cells = cells})
	_check(w.fields.size() == 6, "6 fields painted (%d)" % w.fields.size())
	_cmd(host, {type = &"AssignWorker", building_id = farm.id})
	_cmd(host, {type = &"AssignWorker", building_id = farm.id})
	var seen := {}
	for t in DAY * 4:
		host.advance_ticks(1)
		for f: FieldTile in w.fields.values():
			seen[f.state] = true
	for s in [FieldTile.State.TILLED, FieldTile.State.SEEDED, FieldTile.State.SPROUT, FieldTile.State.RIPE]:
		_check(seen.has(s), "field reached state %s" % FieldTile.State.keys()[s])
	_check(w.first_town().amount(&"carrot") >= 6, "carrots harvested (%d)" % w.first_town().amount(&"carrot"))
	var reasons := _rejections(host)
	_cmd(host, {type = &"PaintField", cells = [Vector2i(0, 0)]})
	_check(reasons == [&"no_valid_cells"], "painting in the forest rejected: %s" % [reasons])
	host.free()


func _test_wither() -> void:
	var host := _host(8)
	var w := host.world
	var farm := _debug_place(host, &"farmhouse", {}, true)
	var c := farm.door_front() + Vector2i(2, 1)
	for dy in range(-3, 4):  # nearest paintable cell beside the farm (the start yard may sit there)
		if FieldCommands.can_paint(w, c):
			break
		c = farm.door_front() + Vector2i(2, dy)
	_cmd(host, {type = &"PaintField", cells = [c]})
	var f: FieldTile = w.fields.get(c)
	_check(f != null, "field painted next to the farm")
	if f == null:
		host.free()
		return
	f.state = FieldTile.State.RIPE  # fixture: ripe, nobody assigned
	f.stage_day = w.day
	host.advance_ticks(DAY)
	_check(f.state == FieldTile.State.RIPE, "still ripe after one day")
	host.advance_ticks(DAY)
	_check(f.state == FieldTile.State.WITHERED, "withered after two days unharvested")
	host.free()


func _test_auto_fill() -> void:
	var host := _host(9)
	var w := host.world
	var town := w.first_town()
	var reserved := {}
	host.advance_ticks(1)
	_check(town.idle_count(w) == 5, "no workplaces, nobody assigned")
	var wood := _debug_place(host, &"woodcutter", reserved)
	host.advance_ticks(1)
	_check(wood.workers.size() == 2, "open slots staff a new workplace (%d)" % wood.workers.size())
	_blueprint(host, &"house", reserved)
	var forager := _debug_place(host, &"forager", reserved)
	var quarry := _debug_place(host, &"quarry", reserved)
	host.advance_ticks(1)
	_check(forager.workers.size() == 2 and quarry.workers.size() == 0 and town.idle_count(w) == 1,
		"keeps one builder while a blueprint waits (forager %d, quarry %d, idle %d)" % [forager.workers.size(), quarry.workers.size(), town.idle_count(w)])
	_cmd(host, {type = &"SetSlotOpen", building_id = wood.id, slot = 1, open = false})
	host.advance_ticks(2)
	_check(wood.workers.size() == 1 and quarry.workers.size() == 1 and town.idle_count(w) == 1,
		"a closed slot stays empty; its villager takes the quarry's open slot (wood %d, quarry %d, idle %d)" % [wood.workers.size(), quarry.workers.size(), town.idle_count(w)])
	host.free()


func _test_reorder() -> void:
	var host := _host(10)
	var w := host.world
	var town := w.first_town()
	var reasons := _rejections(host)
	var reserved := {}
	var a := _debug_place(host, &"woodcutter", reserved)
	var b := _debug_place(host, &"forager", reserved)
	_cmd(host, {type = &"ReorderJobs", ids = [b.id]})
	_check(reasons == [&"order_mismatch"], "partial order rejected")
	_cmd(host, {type = &"ReorderJobs", ids = [b.id, a.id]})
	_check(town.job_order == [b.id, a.id], "order applied")
	host.advance_ticks(1)
	_check(b.workers.size() == 2 and a.workers.size() == 2, "auto-fill follows the order")
	host.free()


## Exit criterion: from the start state, a scripted player builds every MVP building and gets
## carrots, placing each blueprint when it can afford it.
func _test_build_everything() -> void:
	var host := _host(11)
	var w := host.world
	var town := w.first_town()
	var plan: Array[StringName] = [&"woodcutter", &"forager", &"house", &"quarry", &"house", &"farmhouse", &"house"]
	var staff := {&"woodcutter": 1, &"forager": 1, &"quarry": 1, &"farmhouse": 1}
	var reserved := {}
	var placed: Array[Building] = []
	var painted := false
	for t in DAY * 10:
		if not plan.is_empty() and town.can_afford(Defs.building(plan[0]).cost):
			var b := _blueprint(host, plan[0], reserved)
			if b != null:
				placed.append(b)
				for i in range(staff.get(b.def_id, 0), b.slot_open.size()):  # M20: close the slots it won't need
					_cmd(host, {type = &"SetSlotOpen", building_id = b.id, slot = i, open = false})
			plan.pop_front()
		for b in placed:
			if b.is_complete() and b.def_id == &"farmhouse" and not painted:
				painted = true
				var cells: Array[Vector2i] = []
				for dy in range(-5, 6):
					for dx in range(-5, 6):
						cells.append(Vector2i(b.center()) + Vector2i(dx, dy))
				_cmd(host, {type = &"PaintField", cells = cells.slice(0, 121)})
		host.advance_ticks(1)
	var done := {}
	for b in placed:
		if b.is_complete():
			done[b.def_id] = true
	for def_id: StringName in [&"woodcutter", &"forager", &"house", &"quarry", &"farmhouse"]:
		_check(done.has(def_id), "built %s by day %d" % [def_id, w.day])
	_check(plan.is_empty(), "every planned building was affordable in time (left: %s)" % [plan])
	_check(town.amount(&"carrot") > 0, "farm produced carrots (%d)" % town.amount(&"carrot"))
	_check(town.homeless_count(w) <= 1, "houses filled (%d homeless)" % town.homeless_count(w))
	host.free()


func _test_determinism() -> void:
	var logs: Array[String] = []
	for i in 2:
		var host := LocalHost.new()
		host.bus.record = true
		host.new_game(12)
		var reserved := {}
		_blueprint(host, &"woodcutter", reserved)
		_blueprint(host, &"house", reserved)
		host.advance_ticks(DAY * 2)
		logs.append(var_to_str(host.bus.history))
		host.free()
	_check(logs[0] == logs[1], "same seed + commands give the same event log with construction")
