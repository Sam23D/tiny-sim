class_name SaveGame
## JSON snapshot of WorldState (spec §14), stored in saves_dir() as <slot>.json. Jobs, paths and reservations are not saved: workers
## restart idle and rebuild their work from state, so a loaded game is consistent but its
## future differs from the uninterrupted run. Map terrain is regenerated from the seed.

## 2 (M10) adds walkways; 3 (M11) adds pen state on buildings; 4 (M13) replaces the goal
## set with goal_step; 5 (M14) adds idle_reported on buildings; 6 (M16) moves goods from
## buildings to storage squares; 9 (M19) shrinks the gathering huts to 2x2; 10 (M20) saves each
## workplace's open/closed slots and drops the town's auto_fill; 11 (M27) saves the goal step by
## id (`goal_id`, "" once founded) and the day it started (`goal_since`), so inserting steps needs
## no migration. Older saves still load (see _migrate_storage, V8_DOORS, _v9_slots, OLD_V10_IDS).
const VERSION := 11
## Doors of the gathering huts before M19 (3x3 / 2x3). A v8 hut keeps its door on the same
## world cell, so the 2x2 hut sits inside its old footprint and can't overlap anything.
const V8_DOORS := {&"woodcutter": Vector2i(1, 2), &"forager": Vector2i(1, 2), &"quarry": Vector2i(1, 2)}
const OLDEST := 1
## Door of the retired 3x6 storehouse, for its refund pile when migrating pre-M16 saves (the 3x3
## M21 Storehouse reuses the def id; only saves older than v6 hold the old one).
const STOREHOUSE_DOOR := Vector2i(1, 5)


static func capture(world: WorldState, last_event_id: int) -> Dictionary:
	var towns := []
	for t: Town in world.towns.values():
		towns.append({id = t.id, name = t.name, hub_id = t.hub_id, building_ids = t.building_ids,
			worker_ids = t.worker_ids, job_order = t.job_order,
			goal_id = String(GoalSystem.current(t).get("id", &"")), goal_since = t.goal_since,
			harvested = _cells(t.harvested_cells.keys()), founded = t.founded, lost = t.lost})
	var buildings := []
	for b: Building in world.buildings.values():
		buildings.append({id = b.id, def = b.def_id, town_id = b.town_id, cell = _v(b.cell),
			complete = b.is_complete(), workers = b.workers, residents = b.residents,
			delivered = _bag(b.delivered), work_done = b.work_done,
			animals = b.animals, trough = b.trough, produce = b.produce, dry_days = b.dry_days, breed_days = b.breed_days, idle_reported = b.idle_reported, crop = b.crop,
			pantry = _bag(b.pantry), heat_nights = b.heat_nights, warm = b.warm, slot_open = b.slot_open})
	var workers := []
	for w: Worker in world.workers.values():
		workers.append({id = w.id, town_id = w.town_id, name = w.name, tint = w.tint.to_html(), cell = _v(w.cell),
			assignment = w.assignment, home = w.home, carry_item = w.carry_item, carry_qty = w.carry_qty,
			hunger_days = w.hunger_days, thirst_days = w.thirst_days, homeless_days = w.homeless_days, leaving = w.leaving,
			mood = w.mood, mood_parts = w.mood_parts, low_mood_days = w.low_mood_days, shop_day = w.shop_day})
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
	var storage := []
	for sq: StorageSquare in world.storage.values():
		storage.append([sq.cell.x, sq.cell.y, sq.town_id, String(sq.item), sq.qty])
	return {version = VERSION, map_seed = world.map_seed, width = world.map.width, height = world.map.height,
		tick = world.tick, day = world.day, speed = world.speed, ticks_per_day = world.ticks_per_day,
		rng_state = str(world.rng.get_state()), next_id = world.peek_id(), last_event_id = last_event_id,
		towns = towns, buildings = buildings, workers = workers, nodes = nodes, fields = fields, piles = piles,
		walkways = walkways, storage = storage}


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
		t.autofill_dirty = true
		if version >= 11:  # by id (M27); an unknown id falls back to the first unmet step below
			t.goal_step = GoalSystem.STEPS.size() if d.founded else GoalSystem.index_of(StringName(d.get("goal_id", "")))
			t.goal_since = int(d.get("goal_since", 1))
		else:
			t.goal_step = int(d.get("goal_step", -1))  # -1: pre-M13 save, mapped once buildings load
			t.goal_since = int(data.get("day", 1))
		for c in d.harvested:
			t.harvested_cells[_cell(c)] = true
		t.founded = d.founded
		t.lost = d.lost
		world.towns[t.id] = t
	var retired := []  # pre-M16 storehouses (def removed): refunded as piles by _migrate_storage
	for d: Dictionary in data.buildings:
		if version < 6 and String(d.def) == "storehouse":  # the M21 Storehouse reuses the id
			retired.append(d)
			for t: Town in world.towns.values():
				t.building_ids.erase(int(d.id))
			continue
		var cell := _cell(d.cell)
		if version < 9 and V8_DOORS.has(StringName(d.def)):
			cell += V8_DOORS[StringName(d.def)] - Defs.building(StringName(d.def)).door
		var b := Building.new(int(d.id), StringName(d.def), int(d.town_id), cell,
			Building.State.COMPLETE if d.complete else Building.State.BLUEPRINT)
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
		b.crop = StringName(d.get("crop", ""))  # v7 (M17)
		b.pantry = _unbag(d.get("pantry", {}))  # v8 (M18): older houses start empty and warm
		b.heat_nights = int(d.get("heat_nights", 0))
		b.warm = bool(d.get("warm", true))
		b.slot_open = _v9_slots(data, d) if version < 10 else _slots(b.def_id, d.get("slot_open", []))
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
		# v8 (M18): mood. Older saves keep each villager's countdown: the longest of the old
		# hungry/thirsty/homeless streaks becomes the low-mood streak.
		w.mood = int(d.get("mood", HouseNeeds.START_MOOD))
		w.mood_parts = []
		for p in d.get("mood_parts", []):
			w.mood_parts.append([StringName(p[0]), int(p[1])])
		w.low_mood_days = int(d.get("low_mood_days", maxi(w.hunger_days, maxi(w.thirst_days, w.homeless_days))))
		w.shop_day = int(d.get("shop_day", -1))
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
	var stray := {}  # town id -> goods of building stacks whose building can't hold them (M21)
	for a: Array in data.get("storage", []):
		var sq := StorageSquare.new(Vector2i(int(a[0]), int(a[1])), int(a[2]))
		sq.qty = int(a[4])
		sq.item = StringName(a[3]) if sq.qty > 0 else &""
		if sq.building_id >= 0 and not _holds_stack(world, sq):
			if sq.qty > 0:
				var bag: Dictionary = stray.get_or_add(sq.town_id, {})
				bag[sq.item] = int(bag.get(sq.item, 0)) + sq.qty
			continue
		world.storage[sq.cell] = sq
	for b: Building in world.buildings.values():  # a finished storage building has all its stacks
		if b.is_complete():
			for i in Storage.stack_count(b.def_id):
				var key := Storage.stack_key(b.id, i)
				if not world.storage.has(key):
					world.storage[key] = StorageSquare.new(key, b.town_id)
	world.restore_indexes(int(data.next_id))
	for tid: int in stray:
		if world.towns.has(tid):
			_drop(world, (world.buildings[(world.towns[tid] as Town).hub_id] as Building).door_front(), stray[tid])
	if version < 6 and not data.has("storage"):
		_migrate_storage(world, data, retired)
	for t: Town in world.towns.values():
		if version < 8 and t.goal_step > GoalSystem.OLD_V10_IDS.find(&"S_farmhouse"):  # M18 added S_happy after it
			t.goal_step += 1
		if version < 11 and t.goal_step >= 0:  # an index into the pre-M27 list (M27 inserted steps)
			t.goal_step = GoalSystem.STEPS.size() if t.founded else GoalSystem.from_v10_index(t.goal_step)
		if t.goal_step < 0:  # pre-M13 (or an unknown id): founded stays founded, else the first step not met yet
			t.goal_step = GoalSystem.STEPS.size() if t.founded else GoalSystem.first_unmet(world, t)
	return world


## Pre-M16 saves kept goods inside the camp and storehouses. Paint the start yard beside the
## camp, pour each town's goods in (growing the yard ring by ring as needed), drop anything left
## as a pile at the camp door, and replace each storehouse with a pile of its build cost.
static func _migrate_storage(world: WorldState, data: Dictionary, retired: Array) -> void:
	var goods := {}  # town id -> {item: qty}
	for d: Dictionary in data.buildings:
		var tid := int(d.town_id)
		if not goods.has(tid):
			goods[tid] = {}
		for item in d.get("storage", {}):
			goods[tid][StringName(item)] = int(goods[tid].get(StringName(item), 0)) + int(d.storage[item])
	for d: Dictionary in retired:
		var refund := {&"wood": 20, &"stone": 10} if d.complete else _unbag(d.delivered)
		_drop(world, _cell(d.cell) + STOREHOUSE_DOOR, refund)
	for t: Town in world.towns.values():
		var camp: Building = world.buildings[t.hub_id]
		for c in world.start_yard_cells(camp):
			world.storage[c] = StorageSquare.new(c, t.id)
		var items: Dictionary = goods.get(t.id, {})
		var ring := 1
		var plan := Storage.fill_plan(world, t.id, items)
		while not plan.left.is_empty() and ring <= 6:
			for c in _ring_around_yard(world, t.id, ring):
				world.storage[c] = StorageSquare.new(c, t.id)
			ring += 1
			plan = Storage.fill_plan(world, t.id, items)
		for put: Array in plan.puts:
			world._square_add(put[0], put[1], put[2])
		_drop(world, camp.door_front(), plan.left)
		t.recompute(world)


## A saved building stack is kept when its building exists, is finished, belongs to the same
## town and has that many stacks (M21; anything else only comes from a hand-edited save).
static func _holds_stack(world: WorldState, sq: StorageSquare) -> bool:
	var b: Building = world.buildings.get(sq.building_id)
	return b != null and b.is_complete() and b.town_id == sq.town_id and sq.cell.y >= 0 \
		and sq.cell.y < Storage.stack_count(b.def_id)


## Paintable cells at Chebyshev distance `ring` around the town's yard squares.
static func _ring_around_yard(world: WorldState, town_id: int, ring: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var sqs: Array[StorageSquare] = []
	for sq in Storage.squares(world, town_id):
		if sq.building_id < 0:  # yard squares only: building stacks (M21) have off-map keys
			sqs.append(sq)
	if sqs.is_empty():
		return out
	var lo := sqs[0].cell
	var hi := sqs[0].cell
	for sq in sqs:
		lo = Vector2i(mini(lo.x, sq.cell.x), mini(lo.y, sq.cell.y))
		hi = Vector2i(maxi(hi.x, sq.cell.x), maxi(hi.y, sq.cell.y))
	for y in range(lo.y - ring, hi.y + ring + 1):
		for x in range(lo.x - ring, hi.x + ring + 1):
			var c := Vector2i(x, y)
			if Storage.can_paint(world, c):
				out.append(c)
	return out


static func _drop(world: WorldState, cell: Vector2i, items: Dictionary) -> void:
	if items.is_empty():
		return
	var pile := world._pile_at(cell)
	for item: StringName in items:
		WorldState._add_to(pile.items, item, int(items[item]))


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


## Saved slots padded / trimmed to the def's slot count (new slots open).
static func _slots(def_id: StringName, saved: Array) -> Array[bool]:
	var out := Building.default_slots(def_id)
	for i in mini(out.size(), saved.size()):
		out[i] = bool(saved[i])
	return out


## Pre-M20 slots: all open, whatever the old auto-fill switch said. It started off, so nearly
## every old save had it off, and closing their empty slots left a loaded town with idle
## villagers beside slashed circles nobody fills (playtest). Open slots fill on the first tick.
static func _v9_slots(_data: Dictionary, d: Dictionary) -> Array[bool]:
	return Building.default_slots(StringName(d.def))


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
