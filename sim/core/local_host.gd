class_name LocalHost
extends Node
## In-process host: owns the sim, drains commands, advances ticks and publishes events.
## A future NetHost exposes the same surface (new_game, submit, world, event_emitted).
##
## Commands drain every frame, so they also apply while paused (placing blueprints
## while paused is expected). Each one lands between ticks at the current `world.tick`.

signal event_emitted(event: Dictionary)
signal command_rejected(actor_id: int, cmd: Dictionary, reason: StringName)

@export var tick_hz: float = 2.0
@export var ticks_per_day: int = 360

var world: WorldState
var bus := EventBus.new()
var gateway := CommandGateway.new()
var clock: SimClock
var possessed_actor_id: int = 1
## Rolling average of one sim tick in microseconds (perf HUD; not sim state).
var tick_usec_avg: float = 0.0
var tick_usec_max: int = 0
var _setup_done := false


func new_game(map_seed: int, width: int = 64, height: int = 48) -> void:
	_setup()
	world = WorldState.new()
	world.ticks_per_day = ticks_per_day
	_emit(&"WorldCreated", {map_seed = map_seed, width = width, height = height})
	Population.spawn_initial(world, _emit)
	bus.flush()


## Snapshot for SaveGame.write().
func save_state() -> Dictionary:
	return SaveGame.capture(world, bus.last_event_id)


## Replaces the world with a snapshot. False (world untouched) when it is unreadable.
func load_state(data: Dictionary) -> bool:
	var loaded := SaveGame.restore(data)
	if loaded == null:
		return false
	_setup()
	world = loaded
	bus.last_event_id = int(data.last_event_id)
	_emit(&"WorldLoaded", {map_seed = world.map_seed, day = world.day})
	bus.flush()
	return true


func submit(cmd: Dictionary, actor_id: int = -1) -> void:
	gateway.submit(possessed_actor_id if actor_id < 0 else actor_id, cmd)


## Runs `n` ticks immediately (tests, MCP, fast-forward). Ignores speed.
func advance_ticks(n: int) -> void:
	gateway.drain(world, _emit)
	for i in n:
		_step()
	bus.flush()


func _process(delta: float) -> void:
	if world == null:
		return
	gateway.drain(world, _emit)
	for i in clock.advance(delta, world.speed):
		_step()
	bus.flush()


## One sim tick, systems in spec §13.4 order.
func _step() -> void:
	var started := Time.get_ticks_usec()
	_run_systems()
	var spent := Time.get_ticks_usec() - started
	tick_usec_avg = lerpf(tick_usec_avg, spent, 0.05)
	tick_usec_max = maxi(tick_usec_max, spent)


func _run_systems() -> void:
	_emit(&"ClockTicked", {})
	SleepSystem.tick(world, _emit)
	ConstructionSystem.tick(world, _emit)
	GatherSystem.tick(world, _emit)
	FarmSystem.tick(world, _emit)
	ProductionSystem.tick(world, _emit)
	RanchSystem.tick(world, _emit)
	WalkwaySystem.tick(world, _emit)
	HaulSystem.tick(world, _emit)
	HouseNeeds.tick(world, _emit)
	HousingSystem.tick(world, _emit)
	AutoFillSystem.tick(world, _emit)
	JobSystem.tick(world, _emit)
	DaySystem.tick(world, _emit)
	MovementSystem.tick(world, _emit)
	GoalSystem.tick(world, _emit)
	GatherSystem.watch(world, _emit)
	if world.time_of_day() == world.night_start():
		_emit(&"NightFell", {day = world.day})
	if world.time_of_day() == 0:
		_emit(&"DayStarted", {day = world.day + 1})
		DaySystem.rollover(world, _emit)


func _emit(type: StringName, payload: Dictionary) -> void:
	var ev := bus.make(world.tick, type, payload)
	world.apply(ev)
	bus.push(ev)


func _setup() -> void:
	if _setup_done:
		return
	_setup_done = true
	clock = SimClock.new(tick_hz)
	bus.event_emitted.connect(event_emitted.emit)
	gateway.rejected.connect(command_rejected.emit)
	SpeedCommands.register(gateway)
	WorkerCommands.register(gateway)
	BuildingCommands.register(gateway)
	FieldCommands.register(gateway)
	StorageCommands.register(gateway)
	WalkwayCommands.register(gateway)
	if OS.is_debug_build():  # release exports (the web build) don't accept debug commands
		DebugCommands.register(gateway)
