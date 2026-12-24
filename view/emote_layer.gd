class_name EmoteLayer
extends Node2D
## Villager emote bubbles (M22): short pops above a villager's head that point at what the game's
## systems are doing to them (EmoteRules says which). View-only: listens to events and reads
## state, never submits commands or touches the sim's RNG. Sits above the roofs and tree canopy in
## the world, so bubbles take the night tint. One bubble per villager; a higher-priority pop
## replaces a lower one, a lower one waits. Ongoing states re-pop every REPEAT_S. Times are real
## seconds at any game speed. Hidden villagers (asleep in a house) keep their pops waiting up to
## MAX_WAIT_S, so dawn news shows when they step outside. Settings: all / problems / off.

const SHOW_S := 2.5
const FADE_S := 0.5
const REPEAT_S := 8.0
const STATE_CHECK_S := 0.5
const MAX_WAIT_S := 20.0
## Dawn pops start after a random 0..DAWN_SPREAD_S per villager, so 25 bubbles don't burst at once.
const DAWN_SPREAD_S := 1.5
const QUEUE_MAX := 3
## Bubble centre from the villager's centre (tail over the head, clear of the carry badge).
const OFFSET := Vector2(3, -14)

@export var host: LocalHost
@export var workers: WorkersView
@export var settings: GameSettings

## worker id -> {sprite: Sprite2D, id: StringName, left: float}
var _showing: Dictionary = {}
## worker id -> [{id, delay, waited, state}] in priority order (state = re-checked before showing)
var _queues: Dictionary = {}
## "worker:emote" -> real seconds since it last showed (state re-pop cooldown)
var _since: Dictionary = {}
var _check_left := 0.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.seed = 22  # its own, never world.rng: emotes must not change the game
	host.event_emitted.connect(_on_event)
	if settings:
		settings.changed.connect(func() -> void:
			if mode() == &"off":
				clear())


func mode() -> StringName:
	return settings.emotes if settings else &"all"


## The emote a villager shows right now, or &"".
func showing(worker_id: int) -> StringName:
	return (_showing[worker_id].id as StringName) if _showing.has(worker_id) else &""


func sprite_of(worker_id: int) -> Sprite2D:
	return (_showing[worker_id].sprite as Sprite2D) if _showing.has(worker_id) else null


func queued(worker_id: int) -> Array[StringName]:
	var out: Array[StringName] = []
	for e: Dictionary in _queues.get(worker_id, []):
		out.append(e.id)
	return out


func clear() -> void:
	for s: Dictionary in _showing.values():
		(s.sprite as Node).queue_free()
	_showing.clear()
	_queues.clear()
	_since.clear()


func _on_event(ev: Dictionary) -> void:
	match ev.type:
		&"WorldCreated", &"WorldLoaded":
			clear()
			return
		&"WorkerLeft":
			_drop(int(ev.worker_id))
			return
	if host.world == null:
		return
	for pop: Array in EmoteRules.for_event(host.world, ev):
		var delay := _rng.randf() * DAWN_SPREAD_S if ev.type == &"WorkerMood" else 0.0
		for id: StringName in pop[1]:
			push(pop[0], id, delay)


## Queues `id` for a villager (filtered by the setting); replaces a lower pop that is showing.
func push(worker_id: int, id: StringName, delay := 0.0, from_state := false) -> void:
	if not _allowed(id):
		return
	_since["%d:%s" % [worker_id, id]] = 0.0
	if _showing.has(worker_id) and _showing[worker_id].id == id:
		_showing[worker_id].left = SHOW_S
		return
	var q: Array = _queues.get(worker_id, [])
	for e: Dictionary in q:
		if e.id == id:
			return
	q.append({id = id, delay = delay, waited = 0.0, state = from_state})
	q.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return EmoteRules.rank(a.id) < EmoteRules.rank(b.id))
	if q.size() > QUEUE_MAX:
		q.resize(QUEUE_MAX)
	_queues[worker_id] = q


func _allowed(id: StringName) -> bool:
	match mode():
		&"off":
			return false
		&"problems":
			return EmoteRules.PROBLEMS.has(id)
	return true


func _process(delta: float) -> void:
	advance(delta)


## Runs the bubbles forward by `seconds` of real time (tests call this directly).
func advance(seconds: float) -> void:
	if host == null or host.world == null:
		return
	var world := host.world
	for key: String in _since:
		_since[key] += seconds
	_check_left -= seconds
	if _check_left <= 0.0:
		_check_left = STATE_CHECK_S
		_check_states(world)
	for wid: int in _showing.keys():
		var s: Dictionary = _showing[wid]
		s.left -= seconds
		var w: Worker = world.workers.get(wid)
		if s.left <= 0.0 or w == null or not EmoteRules.visible(w):
			_hide(wid)
	for wid: int in _queues.keys():
		_start_next(world, wid, seconds)
	for wid: int in _showing:
		var view := workers.view_of(wid) if workers else null
		var sprite: Sprite2D = _showing[wid].sprite
		if view != null:
			sprite.position = view.position + OFFSET
		sprite.modulate.a = clampf(float(_showing[wid].left) / FADE_S, 0.0, 1.0)


func _check_states(world: WorldState) -> void:
	if mode() == &"off":
		return
	for w: Worker in world.workers.values():
		if not EmoteRules.visible(w):
			continue
		var id := EmoteRules.for_state(world, w)
		if id == &"" or float(_since.get("%d:%s" % [w.id, id], REPEAT_S)) < REPEAT_S:
			continue
		push(w.id, id, 0.0, true)


func _start_next(world: WorldState, wid: int, seconds: float) -> void:
	var q: Array = _queues[wid]
	var w: Worker = world.workers.get(wid)
	if w == null:
		_queues.erase(wid)
		return
	var visible_now := EmoteRules.visible(w)
	for e: Dictionary in q:
		e.waited += seconds
		if visible_now:
			e.delay -= seconds
	# Drop pops that waited too long, and state pops whose state ended (zz after waking up).
	var current := EmoteRules.for_state(world, w)
	q.assign(q.filter(func(e: Dictionary) -> bool:
		return e.waited <= MAX_WAIT_S + float(e.delay) and (not e.state or e.id == current)))
	if q.is_empty():
		_queues.erase(wid)
		return
	var first: Dictionary = q[0]
	if not visible_now or first.delay > 0.0:
		return
	if _showing.has(wid):
		if EmoteRules.rank(first.id) >= EmoteRules.rank(_showing[wid].id):
			return
		_hide(wid)
	q.pop_front()
	_show(wid, first.id)


func _show(wid: int, id: StringName) -> void:
	var sprite := Sprite2D.new()
	sprite.name = "Emote%d" % wid
	sprite.texture = EmoteIcons.texture(id)
	add_child(sprite)
	_showing[wid] = {sprite = sprite, id = id, left = SHOW_S}
	_since["%d:%s" % [wid, id]] = 0.0
	var view := workers.view_of(wid) if workers else null
	if view != null:
		sprite.position = view.position + OFFSET


func _hide(wid: int) -> void:
	(_showing[wid].sprite as Node).queue_free()
	_showing.erase(wid)


func _drop(wid: int) -> void:
	if _showing.has(wid):
		_hide(wid)
	_queues.erase(wid)
