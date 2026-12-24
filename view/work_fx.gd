class_name WorkFx
extends Node2D
## Work particles (M23): wood chips, stone chips, dust and leaves when villagers chop, mine, forage
## or clear a site, and a burst when a tree falls, a rock cracks or a bush is picked. View-only:
## listens to events and reads state, never submits commands or touches the sim's RNG (it has its
## own). One pooled node draws every particle as a 2x2 pixel square at whole-pixel positions.
## Real-time motion (a hit is the tool's strike in WorkerView, so 4x speed means fewer hits per
## tree, not faster chips); everything freezes while the game is paused.

const MAX := 256
const SIZE := 2.0
## Off-screen hits further than this outside the camera emit nothing.
const CULL_MARGIN := 32.0
## A leaf drifts from the canopy on every LEAF_EVERY-th chop of a tree.
const LEAF_EVERY := 3
## Particles start fading over this last part of their life.
const FADE := 0.3
const NO_TOP := Vector2i(-1, -1)
## How steep the sideways spray is when the villager stands below or above the node.
const SIDE_SPRAY_UP := 0.4

@export var host: LocalHost
@export var workers: WorkersView

var _pos := PackedVector2Array()
var _vel := PackedVector2Array()
var _floor := PackedFloat32Array()  # y where chips land
var _age := PackedFloat32Array()
var _life := PackedFloat32Array()   # 0 = free slot
var _sway := PackedFloat32Array()
var _phase := PackedFloat32Array()
var _color := PackedColorArray()
var _kind := PackedInt32Array()
var _gravity := PackedFloat32Array()
var _outline := PackedByteArray()
var _next := 0
var _alive := 0
var _rng := RandomNumberGenerator.new()
## node id -> [cell, def_id, stage]: what a node was before NodeHarvested changed or removed it.
var _nodes: Dictionary = {}
## worker id -> hits so far (every LEAF_EVERY-th chop drops a leaf)
var _hits: Dictionary = {}


func _init() -> void:
	_rng.seed = 23  # its own, never world.rng: effects must not change the game
	_pos.resize(MAX)
	_vel.resize(MAX)
	_floor.resize(MAX)
	_age.resize(MAX)
	_life.resize(MAX)
	_sway.resize(MAX)
	_phase.resize(MAX)
	_gravity.resize(MAX)
	_outline.resize(MAX)
	_color.resize(MAX)
	_kind.resize(MAX)


func _ready() -> void:
	if host:
		host.event_emitted.connect(_on_event)
		if host.world:
			_mirror_nodes()
	if workers:
		workers.worker_hit.connect(hit)


func alive() -> int:
	return _alive


## Live particles (tests): {pos, vel, floor, color, kind, age, life}.
func particles() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for i in MAX:
		if _life[i] > 0.0:
			out.append({pos = _pos[i], vel = _vel[i], floor = _floor[i], color = _color[i], kind = _kind[i],
				age = _age[i], life = _life[i]})
	return out


## Top-left corners the particles draw at: always whole pixels (no shimmer).
func draw_points() -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in MAX:
		if _life[i] > 0.0:
			out.append(_draw_at(i))
	return out


func clear() -> void:
	for i in MAX:
		_life[i] = 0.0
	_alive = 0
	_hits.clear()
	queue_redraw()


func _on_event(ev: Dictionary) -> void:
	match ev.type:
		&"WorldCreated", &"WorldLoaded":
			clear()
			_mirror_nodes()
		&"NodeStageChanged":
			if _nodes.has(ev.node_id):
				_nodes[ev.node_id][2] = ev.stage
		&"NodeHarvested":
			_on_harvest(ev)
		&"WorkerLeft":
			_hits.erase(ev.worker_id)


func _mirror_nodes() -> void:
	_nodes.clear()
	for n: ResourceNode in host.world.nodes.values():
		_nodes[n.id] = [n.cell, n.def_id, n.stage]


## The burst for a tree falling, a rock cracking or going, a bush picked. The event lands after
## the world applied it (a gone rock is no longer in world.nodes), so read the mirror.
func _on_harvest(ev: Dictionary) -> void:
	var before: Array = _nodes.get(ev.node_id, [])
	if before.is_empty():
		return
	var cell: Vector2i = before[0]
	var def := Defs.node(before[1])
	var old_stage: int = before[2]
	var new_stage: int = ev.stage
	if new_stage == -1:
		_nodes.erase(ev.node_id)
	else:
		_nodes[ev.node_id][2] = new_stage
	var had_canopy := old_stage >= 0 and old_stage < def.stages.size() and def.stages[old_stage].top_atlas != NO_TOP
	var moment := WorkFxPresets.finish_moment(def.tag, had_canopy, new_stage)
	if moment != &"":
		burst(def.tag, moment, cell, _away(ev.get("worker_id", -1), cell))


## A villager's tool struck (WorkersView.worker_hit): chips fly off the node they're working.
func hit(worker_id: int) -> void:
	if host == null or host.world == null:
		return
	var world := host.world
	var w: Worker = world.workers.get(worker_id)
	if w == null or w.job == null or w.job.phase != Job.Phase.WORKING:
		return
	if w.job.kind != Job.Kind.GATHER and w.job.kind != Job.Kind.CLEAR:
		return
	var node: ResourceNode = world.nodes.get(w.job.node_id)
	if node == null:
		return
	var tag := node.def().tag
	var away := _away(worker_id, node.cell)
	var n := int(_hits.get(worker_id, 0)) + 1
	_hits[worker_id] = n
	burst(tag, &"hit", node.cell, away, {ripe = node.is_harvestable()})
	if tag == &"tree" and node.stage_def().top_atlas != NO_TOP and n % LEAF_EVERY == 0:
		burst(tag, &"leaf", node.cell, away)


## Unit direction from the worker to the node (chips fly away from the worker).
func _away(worker_id: int, cell: Vector2i) -> Vector2:
	var w: Worker = host.world.workers.get(worker_id) if host and host.world else null
	if w == null or w.cell == cell:
		return Vector2.RIGHT
	return Vector2(cell - w.cell).normalized()


## Spawns the preset groups for `tag`/`moment` at a node cell. False when off-screen.
func burst(tag: StringName, moment: StringName, cell: Vector2i, away: Vector2, opts: Dictionary = {}) -> bool:
	var groups: Array = WorkFxPresets.BURSTS.get(tag, {}).get(moment, [])
	var centre := Vector2(cell * 16) + Vector2(8, 8)
	if groups.is_empty() or not _on_screen(centre):
		return false
	var season := Calendar.season(host.world.day) if host and host.world else &"summer"
	for g: Dictionary in groups:
		if g.has("when") and not opts.get(g.when, false):
			continue
		if tag == &"tree" and int(g.kind) == WorkFxPresets.Kind.LEAF and season != &"summer":
			g = g.duplicate()
			g.colors = WorkFxPresets.tree_leaves(season)  # orange in autumn, snow in winter (M24)
		var count := _rng.randi_range(g.n[0], g.n[1])
		for k in count:
			_spawn(g, centre, away)
	queue_redraw()
	return true


func _spawn(g: Dictionary, centre: Vector2, away: Vector2) -> void:
	var i := _next
	_next = (_next + 1) % MAX  # a full pool reuses the oldest particle
	if _life[i] <= 0.0:
		_alive += 1
	var from: StringName = g.from
	var p := centre
	match from:
		&"contact":
			p = centre - away * 6.0 + Vector2(_rng.randf_range(-1, 1), _rng.randf_range(-2, 2))
		&"canopy":
			p = centre + Vector2(_rng.randf_range(-6, 6), -16.0 + _rng.randf_range(-6, 4))
		_:
			p = centre + Vector2(_rng.randf_range(-6, 6), _rng.randf_range(-4, 5))
	var side := away
	var up := float(g.up)
	if absf(away.x) < 0.5 and up < 1.0:
		# Hit from below or above: chips spray out low to either side, clear of the node's silhouette.
		side = Vector2(-1.0 if _rng.randf() < 0.5 else 1.0, 0.0)
		up = minf(up, SIDE_SPRAY_UP)
	var aim := (side * (1.0 - up) + Vector2.UP * up)
	aim = aim.normalized() if aim.length() > 0.01 else Vector2.UP
	var dir := aim.rotated(deg_to_rad(_rng.randf_range(-0.5, 0.5) * float(g.cone)))
	_pos[i] = p
	_vel[i] = dir * _rng.randf_range(g.speed[0], g.speed[1])
	_floor[i] = centre.y + 6.0 + _rng.randf_range(1.0, 6.0)  # the grass at the node's foot
	_age[i] = 0.0
	_life[i] = _rng.randf_range(g.life[0], g.life[1])
	_sway[i] = float(g.get("sway", 0.0))
	_phase[i] = _rng.randf_range(0.0, TAU)
	var colors: Array = g.colors
	_color[i] = colors[_rng.randi() % colors.size()]
	_kind[i] = int(g.kind)
	_gravity[i] = float(g.gravity)
	_outline[i] = 1 if g.get("outline", false) else 0


func _on_screen(p: Vector2) -> bool:
	if not is_inside_tree():
		return true
	var view := get_global_transform_with_canvas().affine_inverse() * get_viewport_rect()
	return view.grow(CULL_MARGIN).has_point(p)


func _process(delta: float) -> void:
	advance(delta)


## Moves the particles `seconds` of real time (tests call this directly). Paused: frozen.
func advance(seconds: float) -> void:
	if _alive == 0:
		return
	if host and host.world and host.world.speed == 0:
		return
	for i in MAX:
		if _life[i] <= 0.0:
			continue
		_age[i] += seconds
		if _age[i] >= _life[i]:
			_life[i] = 0.0
			_alive -= 1
			continue
		var v := _vel[i]
		var landed := _kind[i] != WorkFxPresets.Kind.DUST and v.y >= 0.0 and _pos[i].y >= _floor[i]
		if landed:
			_pos[i].y = _floor[i]
			_vel[i] = Vector2.ZERO
			continue
		v.y += _gravity[i] * seconds
		if _kind[i] == WorkFxPresets.Kind.LEAF:
			v.x *= maxf(0.0, 1.0 - 2.0 * seconds)  # air drag
			v.y = minf(v.y, 14.0)  # leaves float down
		elif _kind[i] == WorkFxPresets.Kind.DUST:
			v *= maxf(0.0, 1.0 - 3.0 * seconds)
		_vel[i] = v
		var sway := sin(_age[i] * 5.0 + _phase[i]) * _sway[i]
		_pos[i] += (v + Vector2(sway, 0.0)) * seconds
		if _kind[i] != WorkFxPresets.Kind.DUST and v.y >= 0.0 and _pos[i].y >= _floor[i]:
			_pos[i].y = _floor[i]  # landed: rests here until it fades
			_vel[i] = Vector2.ZERO
	queue_redraw()


func _draw_at(i: int) -> Vector2:
	return (_pos[i] - Vector2(SIZE, SIZE) / 2.0).round()


func _draw() -> void:
	for i in MAX:
		if _life[i] <= 0.0:
			continue
		var left := _life[i] - _age[i]
		var a := clampf(left / (_life[i] * FADE), 0.0, 1.0)
		if _kind[i] == WorkFxPresets.Kind.DUST:
			a *= 0.8
		var at := _draw_at(i)
		var c := _color[i]
		c.a = a
		draw_rect(Rect2(at, Vector2(SIZE, SIZE)), c)
		if _outline[i] == 1:
			var o := WorkFxPresets.OUTLINE
			o.a = a
			draw_rect(Rect2(at + Vector2(1, 1), Vector2.ONE), o)
