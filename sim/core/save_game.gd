class_name SaveGame
## JSON snapshot of WorldState (spec §14), stored in saves_dir() as <slot>.json. Jobs, paths and reservations are not saved: workers
## restart idle and rebuild their work from state, so a loaded game is consistent but its
## future differs from the uninterrupted run. Map terrain is regenerated from the seed.

## 2 (M10) adds walkways; 3 (M11) adds pen state on buildings; 4 (M13) replaces the goal
## set with goal_step; 5 (M14) adds idle_reported on buildings. Older saves still load.
const VERSION := 5
const OLDEST := 1


static func capture(world: WorldState, last_event_id: int) -> Dictionary:
	var towns := []
	for t: Town in world.towns.values():
		towns.append({id = t.id, name = t.name, hub_id = t.hub_id, building_ids = t.building_ids,
			worker_ids = t.worker_ids, job_order = t.job_order, auto_fill = t.auto_fill,
			goal_step = t.goal_step, harvested = _cells(t.harvested_cells.keys()), founded = t.founded, lost = t.lost})
	var buildings := []
	for b: Building in world.buildings.values():
		buildings.append({id = b.id, def = b.def_id, town_id = b.town_id, cell = _v(b.cell),
			complete = b.is_complete(), storage = _bag(b.storage), workers = b.workers, residents = b.residents,
			delivered = _bag(b.delivered), work_done = b.work_done,
			animals = b.animals, trough = b.trough, produce = b.produce, dry_days = b.dry_days, breed_days = b.breed_days, idle_reported = b.idle_reported})
	var workers := []
	for w: Worker in world.workers.values():
		workers.append({id = w.id, town_id = w.town_id, name = w.name, tint = w.tint.to_html(), cell = _v(w.cell),
			assignment = w.assignment, home = w.home, carry_item = w.carry_item, carry_qty = w.carry_qty,
			hunger_days = w.hunger_days, thirst_days = w.thirst_days, homeless_days = w.homeless_days, leaving = w.leaving})
	var nodes := []
	for n: ResourceNode in world.nodes.values():
		nodes.append({id = n.id, def = n.def_id, cell = _v(n.cell), stage = n.stage, stage_day = n.stage_day})
	var fields := []
	for f: FieldTile in world.fields.values():
		fields.append({cell = _v(f.cell), farm_id = f.farm_id, crop = f.crop, state = f.state, stage_day = f.stage_day})
	var piles := []
	for p: Pile in world.piles.values():
		piles.append({cell = _v(p.cell), items = _bag(p.items)})
	var walkways := []
	for wk: Walkway in world.walkways.values():
		walkways.append({cell = _v(wk.cell), def = wk.def_id, town_id = wk.town_id, built = wk.built})
	return {version = VERSION, map_seed = world.map_seed, width = world.map.width, height = world.map.height,
		tick = world.tick, day = world.day, speed = world.speed, ticks_per_day = world.ticks_per_day,
		rng_state = str(world.rng.get_state()), next_id = world.peek_id(), last_event_id = last_event_id,
		towns = towns, buildings = buildings, workers = workers, nodes = nodes, fields = fields, piles = piles,
		walkways = walkways}


## A fresh WorldState from a snapshot (also accepts one parsed back from JSON), or null.
static func restore(data: Dictionary) -> WorldState:
	var version := int(data.get("version", -1))
	if version < OLDEST or version > VERSION:
		return null
	var world := WorldState.new()
	world.map_seed = int(data.map_seed)
	world.map = MapGen.generate(world.map_seed, int(data.width), int(data.height))
	world.tick = int(data.tick)
	world.day = int(data.day)
	world.speed = int(data.speed)
	world.ticks_per_day = int(data.ticks_per_day)
	world.rng = SimRng.new()
	world.rng.set_state(String(data.rng_state).to_int())
	for d: Dictionary in data.towns:
		var t := Town.new(int(d.id), d.name)
		t.hub_id = int(d.hub_id)
		t.building_ids.assign(_ints(d.building_ids))
		t.worker_ids.assign(_ints(d.worker_ids))
		t.job_order.assign(_ints(d.job_order))
		t.auto_fill = d.auto_fill
		t.autofill_dirty = d.auto_fill
		t.goal_step = int(d.get("goal_step", -1))  # -1: pre-M13 save, mapped once buildings load
		for c in d.harvested:
			t.harvested_cells[_cell(c)] = true
		t.founded = d.founded
		t.lost = d.lost
		world.towns[t.id] = t
	for d: Dictionary in data.buildings:
		var b := Building.new(int(d.id), StringName(d.def), int(d.town_id), _cell(d.cell),
			Building.State.COMPLETE if d.complete else Building.State.BLUEPRINT)
		b.storage = _unbag(d.storage)
		b.workers.assign(_ints(d.workers))
		b.residents.assign(_ints(d.residents))
		b.delivered = _unbag(d.delivered)
		b.work_done = int(d.work_done)
		b.animals = int(d.get("animals", 0))
		b.trough = int(d.get("trough", 0))
		b.produce = int(d.get("produce", 0))
		b.dry_days = int(d.get("dry_days", 0))
		b.breed_days = int(d.get("breed_days", 0))
		b.idle_reported = bool(d.get("idle_reported", false))
		world.buildings[b.id] = b
	for d: Dictionary in data.workers:
		var w := Worker.new(int(d.id), int(d.town_id), d.name, Color.html(d.tint), _cell(d.cell))
		w.assignment = int(d.assignment)
		w.home = int(d.home)
		w.carry_item = StringName(d.carry_item)
		w.carry_qty = int(d.carry_qty)
		w.hunger_days = int(d.hunger_days)
		w.thirst_days = int(d.get("thirst_days", 0))  # saves before M9 have no thirst
		w.homeless_days = int(d.homeless_days)
		w.leaving = d.leaving
		world.workers[w.id] = w
	for d: Dictionary in data.nodes:
		var n := ResourceNode.new(int(d.id), StringName(d.def), _cell(d.cell), int(d.stage), int(d.stage_day))
		world.nodes[n.id] = n
	for d: Dictionary in data.fields:
		var f := FieldTile.new(_cell(d.cell), int(d.farm_id), StringName(d.crop), int(d.stage_day))
		f.state = int(d.state) as FieldTile.State
		world.fields[f.cell] = f
	for d: Dictionary in data.piles:
		var p := Pile.new(_cell(d.cell))
		p.items = _unbag(d.items)
		world.piles[p.cell] = p
	for d: Dictionary in data.get("walkways", []):
		var wk := Walkway.new(_cell(d.cell), StringName(d.def), int(d.town_id), bool(d.built))
		world.walkways[wk.cell] = wk
	world.restore_indexes(int(data.next_id))
	for t: Town in world.towns.values():
		if t.goal_step < 0:  # pre-M13: founded stays founded, else the first step not met yet
			t.goal_step = GoalSystem.STEPS.size() if t.founded else GoalSystem.first_unmet(world, t)
	return world


## Overrides the saves folder (tests).
static var dir_override := ""


## user:// is already per project everywhere (on the web: IndexedDB /userfs/godot/app_userdata/<name>).
## Headless runs (tests) use their own folder, so they never overwrite the player's saves.
static func saves_dir() -> String:
	if dir_override != "":
		return dir_override
	return "user://saves_headless" if DisplayServer.get_name() == "headless" else "user://saves"


## Unix time the slot was last written, or 0 when it doesn't exist.
static func modified(slot: String) -> int:
	return FileAccess.get_modified_time(path_for(slot)) if FileAccess.file_exists(path_for(slot)) else 0


static func write(slot: String, data: Dictionary) -> Error:
	DirAccess.make_dir_recursive_absolute(saves_dir())
	var file := FileAccess.open(path_for(slot), FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(JSON.stringify(data, "\t"))
	return OK


## Parsed snapshot, or {} when the slot is missing or unreadable.
static func read(slot: String) -> Dictionary:
	if not FileAccess.file_exists(path_for(slot)):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path_for(slot)))
	return parsed if parsed is Dictionary else {}


static func path_for(slot: String) -> String:
	return saves_dir().path_join(slot + ".json")


static func _v(c: Vector2i) -> Array:
	return [c.x, c.y]


static func _cell(a: Array) -> Vector2i:
	return Vector2i(int(a[0]), int(a[1]))


static func _cells(cells: Array) -> Array:
	return cells.map(func(c: Vector2i) -> Array: return [c.x, c.y])


static func _ints(a: Array) -> Array:
	return a.map(func(v: Variant) -> int: return int(v))


static func _keys(d: Dictionary) -> Array:
	return d.keys().map(func(k: Variant) -> String: return String(k))


static func _bag(bag: Dictionary) -> Dictionary:
	var out := {}
	for item: StringName in bag:
		out[String(item)] = bag[item]
	return out


static func _unbag(d: Dictionary) -> Dictionary:
	var out := {}
	for item in d:
		out[StringName(item)] = int(d[item])
	return out
