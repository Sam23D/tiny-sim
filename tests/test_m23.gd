extends SceneTree
## M23 checks: work particles. The chop swing (continuous, a hit per swing, gentle on bushes,
## facing the node, none while paused), the presets (chips away from the worker, leaves from the
## canopy, stone chips and dust, berries only on ripe bushes, finish moments), the pool (gravity,
## landing, whole-pixel drawing, death, the 256 cap, off-screen culling, frozen while paused) and
## the real scene: a woodcutter's chops throw chips at the tree with a leaf every third hit, a felled
## tree showers leaves, a quarry worker's pick throws stone chips and dust and the rock cracks, a
## forager flecks a bush, a builder clearing a tree, and none of it touches the game.
## Run: godot --headless --path . -s tests/test_m23.gd

const SETTINGS_PATH := "user://settings_test_m23.cfg"

var _failures: Array[String] = []


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame
	_test_swing()
	_test_presets()
	_test_pool()
	await _test_scene()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SETTINGS_PATH))
	for f in _failures:
		printerr("FAIL: " + f)
	print("M23 tests: %s" % ("PASS" if _failures.is_empty() else "%d failed" % _failures.size()))
	quit(0 if _failures.is_empty() else 1)


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures.append(what)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _count(fx: WorkFx, kind: int, colors: Array = []) -> int:
	var n := 0
	for p: Dictionary in fx.particles():
		if p.kind == kind and (colors.is_empty() or colors.has(_opaque(p.color))):
			n += 1
	return n


func _opaque(c: Color) -> Color:
	return Color(c.r, c.g, c.b, 1.0)


# --- chop swing ---

func _test_swing() -> void:
	var lo := INF
	var hi := -INF
	var jump := 0.0
	var last := WorkerView.chop_angle(0.0)
	var t := 0.0
	while t < WorkerView.SWING_S * 2.0:
		t += 0.005
		var a := WorkerView.chop_angle(t)
		lo = minf(lo, a)
		hi = maxf(hi, a)
		jump = maxf(jump, absf(a - last))
		last = a
	_check(lo >= WorkerView.BACK - 0.001 and hi <= WorkerView.STRIKE + 0.001, "swing stays between raised and landed (%.2f..%.2f)" % [lo, hi])
	_check(jump < 0.2, "swing is continuous, no snap at the loop (max step %.3f)" % jump)
	_check(is_equal_approx(WorkerView.chop_angle(0.0), WorkerView.STRIKE), "a swing starts from the landed angle")
	_check(absf(WorkerView.chop_angle(WorkerView.SWING_S * WorkerView.RAISE) - WorkerView.BACK) < 0.001, "raised at the end of the raise")
	_check(WorkerView.RAISE > 0.5, "slow raise, fast strike")


# --- presets ---

func _test_presets() -> void:
	_check(WorkFxPresets.finish_moment(&"tree", true, 3) == &"fell", "a mature tree falls (leaf shower)")
	_check(WorkFxPresets.finish_moment(&"tree", true, -1) == &"fell", "a mature tree cleared off a site falls too")
	_check(WorkFxPresets.finish_moment(&"tree", false, -1) == &"small", "a sapling or stump cleared: a few chips")
	_check(WorkFxPresets.finish_moment(&"rock", false, 1) == &"crack", "rock pile -> stones cracks")
	_check(WorkFxPresets.finish_moment(&"rock", false, -1) == &"gone", "stones removed crumble")
	_check(WorkFxPresets.finish_moment(&"bush", false, 1) == &"finish", "a picked bush flecks")
	_check(not WorkFxPresets.LEAF.has(Color8(132, 198, 105)), "leaves never use the grass green")
	for tag: StringName in [&"tree", &"rock", &"bush"]:
		_check(Defs.node(tag if tag != &"bush" else &"berry_bush").tag == tag, "node tag %s exists in the data" % tag)


# --- pool (no scene: never paused, never culled) ---

func _test_pool() -> void:
	var fx := WorkFx.new()
	var cell := Vector2i(10, 10)
	var centre := Vector2(cell * 16) + Vector2(8, 8)
	fx.burst(&"tree", &"hit", cell, Vector2.RIGHT)
	var ps := fx.particles()
	_check(ps.size() >= 4 and ps.size() <= 5, "a chop throws 4-5 chips (%d)" % ps.size())
	_check(ps.all(func(p: Dictionary) -> bool: return WorkFxPresets.CHIP.has(p.color)), "chips are trunk browns")
	_check(ps.all(func(p: Dictionary) -> bool: return p.vel.x > 0.0 and p.vel.y < 0.0), "worker on the left: chips fly right and up")
	_check(ps.all(func(p: Dictionary) -> bool: return p.pos.x < centre.x), "they start at the edge facing the worker")
	fx.clear()
	fx.burst(&"tree", &"hit", cell, Vector2.LEFT)
	_check(fx.particles().all(func(p: Dictionary) -> bool: return p.vel.x < 0.0), "worker on the right: chips fly left")
	fx.clear()
	var sides := {left = 0, right = 0, down = 0}
	for i in 6:
		fx.burst(&"tree", &"hit", cell, Vector2.UP)  # worker below the tree
	for p: Dictionary in fx.particles():
		sides.left += 1 if p.vel.x < -5.0 else 0
		sides.right += 1 if p.vel.x > 5.0 else 0
		sides.down += 1 if p.vel.y >= 0.0 else 0
	_check(sides.left > 0 and sides.right > 0 and sides.down == 0, "worker below: chips spray up to both sides, clear of the trunk (%s)" % sides)
	var vy0: float = fx.particles()[0].vel.y
	fx.advance(0.05)
	_check(fx.particles()[0].vel.y > vy0, "gravity pulls chips down")
	fx.advance(0.4)
	var landed := 0
	var below := 0
	for p: Dictionary in fx.particles():
		if p.vel == Vector2.ZERO and is_equal_approx(p.pos.y, p.floor):
			landed += 1
		if p.pos.y > p.floor + 0.001:
			below += 1
	_check(landed > 0 and below == 0, "chips land at the trunk's base (landed %d, below %d)" % [landed, below])
	_check(Array(fx.draw_points()).all(func(v: Vector2) -> bool: return v == v.round()), "drawn at whole pixels")
	fx.advance(2.0)
	_check(fx.alive() == 0 and fx.particles().is_empty(), "every particle dies (%d)" % fx.alive())

	fx.burst(&"tree", &"fell", cell, Vector2.RIGHT)
	var leaves := fx.particles().filter(func(p: Dictionary) -> bool: return p.kind == WorkFxPresets.Kind.LEAF)
	_check(leaves.size() == 14, "a felled tree drops 14 leaves (%d)" % leaves.size())
	_check(leaves.all(func(p: Dictionary) -> bool: return p.pos.y < centre.y - 8.0 and WorkFxPresets.LEAF.has(p.color)), "from the canopy above, in dark greens")
	_check(_count(fx, WorkFxPresets.Kind.CHIP) == 4, "and 4 chips")
	fx.clear()
	fx.burst(&"rock", &"hit", cell, Vector2.DOWN)
	_check(_count(fx, WorkFxPresets.Kind.CHIP, WorkFxPresets.STONE) == 3 and _count(fx, WorkFxPresets.Kind.DUST) == 1, "a pick hit: 3 stone chips and a dust puff")
	fx.clear()
	fx.burst(&"rock", &"crack", cell, Vector2.DOWN)
	_check(_count(fx, WorkFxPresets.Kind.CHIP, WorkFxPresets.STONE) == 6 and _count(fx, WorkFxPresets.Kind.DUST) == 2, "a rock cracks: 6 chips, 2 puffs")
	fx.clear()
	fx.burst(&"rock", &"gone", cell, Vector2.DOWN)
	_check(_count(fx, WorkFxPresets.Kind.CHIP, WorkFxPresets.STONE) == 10 and _count(fx, WorkFxPresets.Kind.DUST) == 4, "a rock gone: 10 chips, 4 puffs")
	var dust: Dictionary = fx.particles().filter(func(p: Dictionary) -> bool: return p.kind == WorkFxPresets.Kind.DUST)[0]
	fx.advance(0.3)
	var dust_after: Dictionary = fx.particles().filter(func(p: Dictionary) -> bool: return p.kind == WorkFxPresets.Kind.DUST)[0]
	_check(dust_after.pos.y < dust.pos.y, "dust drifts up")
	fx.clear()
	fx.burst(&"bush", &"hit", cell, Vector2.UP, {ripe = true})
	_check(_count(fx, WorkFxPresets.Kind.LEAF) == 2 and _count(fx, WorkFxPresets.Kind.CHIP, [WorkFxPresets.BERRY]) == 1, "picking a ripe bush: 2 leaves and a berry")
	fx.clear()
	fx.burst(&"bush", &"hit", cell, Vector2.UP, {ripe = false})
	_check(_count(fx, WorkFxPresets.Kind.CHIP, [WorkFxPresets.BERRY]) == 0, "no berry from a picked bush")
	fx.clear()
	for i in 30:
		fx.burst(&"rock", &"gone", cell, Vector2.DOWN)
	_check(fx.alive() == WorkFx.MAX and fx.particles().size() == WorkFx.MAX, "the pool caps at %d (%d)" % [WorkFx.MAX, fx.alive()])
	fx.free()


# --- real scene ---

func _worker_on(world: WorldState, tag: StringName) -> Worker:
	for w: Worker in world.workers.values():
		if w.job == null or w.job.kind != Job.Kind.GATHER or w.job.phase != Job.Phase.WORKING:
			continue
		var n: ResourceNode = world.nodes.get(w.job.node_id)
		if n != null and n.def().tag == tag:
			return w
	return null


func _wait_worker(host: LocalHost, tag: StringName) -> Worker:
	for i in 2000:
		var w := _worker_on(host.world, tag)
		if w != null:
			return w
		host.advance_ticks(1)
	return null


func _look_at(cam: Camera2D, cell: Vector2i) -> void:
	cam.position = Vector2(cell * 16)
	await _frames(2)


func _test_scene() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	(main.get_node("Settings") as GameSettings).path = SETTINGS_PATH
	root.add_child(main)
	await _frames(3)
	var host: LocalHost = main.get_node("LocalHost")
	var world := host.world
	world.speed = 0
	var fx: WorkFx = main.get_node("WorldView/WorkFx")
	var workers: WorkersView = main.get_node("WorldView/Workers")
	var cam: Camera2D = main.get_node("Camera")
	var wv := main.get_node("WorldView")
	_check(fx.get_index() > wv.get_node("Canopy").get_index() and fx.get_index() > wv.get_node("Houses").get_index(), "particles draw over the canopy and eaves")
	_check(fx.get_index() < wv.get_node("Emotes").get_index(), "and under the emote bubbles")

	host.submit({type = &"DebugGrant", items = {&"wood": 80, &"stone": 20}})
	host.advance_ticks(0)
	var reserved := {}
	for def_id: StringName in [&"woodcutter", &"quarry", &"forager"]:
		host.submit({type = &"DebugPlaceBuilding", def_id = def_id, cell = DevSpawner.best_spot(world, def_id, reserved)})
		host.advance_ticks(0)

	# Woodcutter: faces the tree, a hit per swing, chips at the trunk, a leaf every third hit.
	var w := _wait_worker(host, &"tree")
	_check(w != null, "fixture: a woodcutter chopping")
	if w == null:
		main.queue_free()
		return
	var tree: ResourceNode = world.nodes[w.job.node_id]
	var centre := Vector2(tree.cell * 16) + Vector2(8, 8)
	await _look_at(cam, tree.cell)
	var view := workers.view_of(w.id)
	var body: Sprite2D = view.get_node("Body")
	var badge: Sprite2D = view.get_node("Badge")
	var cell_was := w.cell
	for dx: int in [1, -1]:  # fixture: stand right of the tree, then left of it
		w.cell = tree.cell + Vector2i(dx, 0)
		view.refresh(w, world)
		var left := dx > 0
		_check(body.flip_h == left and (badge.position.x < 0.0) == left, "standing %s of the tree, faces it (flip %s, badge %s)" % ["right" if left else "left", body.flip_h, badge.position])
	w.cell = cell_was
	view.refresh(w, world)
	fx.clear()
	var hits := {n = 0}
	workers.worker_hit.connect(func(id: int) -> void:
		if id == w.id:
			hits.n += 1)
	view.paused = false
	for i in 62:  # 3.1 s
		view._process(0.05)
	_check(hits.n == 5, "a hit per 0.6 s swing: 5 in 3.1 s (%d)" % hits.n)
	var chips := _count(fx, WorkFxPresets.Kind.CHIP, WorkFxPresets.CHIP)
	_check(chips >= 20 and chips <= 25, "5 chops throw 20-25 chips (%d)" % chips)
	_check(fx.particles().all(func(p: Dictionary) -> bool: return p.pos.distance_to(centre) < 26.0), "all at the tree")
	var leaves := fx.particles().filter(func(p: Dictionary) -> bool: return p.kind == WorkFxPresets.Kind.LEAF)
	_check(leaves.size() == 1 and leaves[0].pos.y < centre.y - 8.0, "one leaf in 5 hits, from the canopy (%d)" % leaves.size())
	hits.n = 0
	view.paused = true
	for i in 62:
		view._process(0.05)
	_check(hits.n == 0, "paused: no swings or hits (%d)" % hits.n)
	var frozen := fx.particles()
	fx.advance(0.3)
	_check(fx.particles() == frozen, "paused: particles freeze")
	world.speed = 1
	fx.advance(0.3)
	_check(fx.particles() != frozen, "running: they move")
	world.speed = 0

	# Not working (walking, idle): no chips.
	fx.clear()
	for other: Worker in world.workers.values():
		if not other.is_working():
			fx.hit(other.id)
	_check(fx.alive() == 0, "only villagers working a node throw chips (%d)" % fx.alive())

	# The tree falls: a leaf shower above it.
	var harvested := {tree = false, rock = -2}
	var watch_id := tree.id
	host.event_emitted.connect(func(ev: Dictionary) -> void:
		if ev.type == &"NodeHarvested" and ev.node_id == watch_id:
			harvested.tree = true)
	fx.clear()
	for i in 200:
		if harvested.tree:
			break
		host.advance_ticks(1)
	var shower := fx.particles().filter(func(p: Dictionary) -> bool: return p.kind == WorkFxPresets.Kind.LEAF and p.pos.y < centre.y - 6.0 and absf(p.pos.x - centre.x) < 10.0)
	_check(harvested.tree and shower.size() >= 14, "the felled tree showers leaves from its canopy (%d)" % shower.size())
	_check(world.nodes.has(tree.id) and world.nodes[tree.id].stage_def().name == &"stump", "fixture: it's a stump now")

	# Quarry: stone chips and dust, then the rock cracks.
	var q := _wait_worker(host, &"rock")
	_check(q != null, "fixture: a quarry worker mining")
	if q != null:
		var rock: ResourceNode = world.nodes[q.job.node_id]
		await _look_at(cam, rock.cell)
		fx.clear()
		fx.hit(q.id)
		_check(_count(fx, WorkFxPresets.Kind.CHIP, WorkFxPresets.STONE) == 3 and _count(fx, WorkFxPresets.Kind.DUST) == 1, "a pick hit: stone chips and dust")
		var rock_id := rock.id
		var stage0 := rock.stage
		var seen := {done = false, stage = -9}
		host.event_emitted.connect(func(ev: Dictionary) -> void:
			if ev.type == &"NodeHarvested" and ev.node_id == rock_id:
				seen.done = true
				seen.stage = ev.stage)
		fx.clear()
		for i in 200:
			if seen.done:
				break
			host.advance_ticks(1)
		var want := 10 if seen.stage == -1 else 6
		_check(seen.done and _count(fx, WorkFxPresets.Kind.CHIP, WorkFxPresets.STONE) >= want, "the rock %s (stage %d -> %d): %d+ stone chips (%d)" % ["crumbles" if seen.stage == -1 else "cracks", stage0, seen.stage, want, _count(fx, WorkFxPresets.Kind.CHIP, WorkFxPresets.STONE)])

	# Forager: leaves (and a berry from a ripe bush), with the gentle swing.
	var f := _wait_worker(host, &"bush")
	_check(f != null, "fixture: a forager picking")
	if f != null:
		var bush: ResourceNode = world.nodes[f.job.node_id]
		await _look_at(cam, bush.cell)
		fx.clear()
		fx.hit(f.id)
		_check(_count(fx, WorkFxPresets.Kind.LEAF) == 2 and _count(fx, WorkFxPresets.Kind.CHIP, [WorkFxPresets.BERRY]) == (1 if bush.is_harvestable() else 0), "picking flecks leaves and a berry")
		var fview := workers.view_of(f.id)
		fview.paused = false
		var peak := 0.0
		for i in 12:
			fview._process(0.05)
			peak = maxf(peak, absf((fview.get_node("Badge") as Sprite2D).rotation))
		_check(peak <= absf(WorkerView.BACK) * WorkerView.GENTLE + 0.01, "the basket swings gently (%.2f)" % peak)

	# A builder clearing a tree off a site throws the same chips.
	var mature: ResourceNode = null
	for n: ResourceNode in world.nodes.values():
		if n.def().tag == &"tree" and n.is_harvestable() and n.reserved_by == -1:
			mature = n
			break
	var builder: Worker = null
	for other: Worker in world.workers.values():
		if not other.is_working() and not SleepSystem.is_indoors(other):
			builder = other
			break
	if mature != null and builder != null:
		await _look_at(cam, mature.cell)
		var job_was := builder.job
		var clear_job := Job.new()
		clear_job.kind = Job.Kind.CLEAR
		clear_job.phase = Job.Phase.WORKING
		clear_job.node_id = mature.id
		builder.job = clear_job  # fixture only; restored below
		fx.clear()
		fx.hit(builder.id)
		_check(_count(fx, WorkFxPresets.Kind.CHIP, WorkFxPresets.CHIP) >= 3, "clearing a tree off a site throws chips")
		builder.job = job_was
	else:
		_check(false, "fixture: a free tree and a free villager")

	# Off-screen: nothing.
	fx.clear()
	var far := Vector2i(int(cam.position.x / 16.0) + 60, int(cam.position.y / 16.0))
	_check(not fx.burst(&"tree", &"hit", far, Vector2.RIGHT) and fx.alive() == 0, "off-screen hits emit nothing")
	_check(fx.burst(&"tree", &"hit", Vector2i(cam.position / 16.0), Vector2.RIGHT), "on-screen ones do")

	# Never touches the game.
	var rng_now := world.rng.get_state()
	fx.clear()
	for other: Worker in world.workers.values():
		fx.hit(other.id)
	fx.burst(&"rock", &"gone", Vector2i(cam.position / 16.0), Vector2.UP)
	fx.advance(0.5)
	_check(world.rng.get_state() == rng_now, "effects never roll the world's RNG")
	for path in ["res://view/work_fx.gd", "res://view/work_fx_presets.gd"]:
		var src := FileAccess.get_file_as_string(path)
		_check(not src.contains("world.rng.") and not src.contains(".submit("), "%s never uses the sim RNG or submits" % path.get_file())
	main.queue_free()
	await _frames(2)
