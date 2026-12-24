class_name FarmSystem
## Farmhouse workers tend their farm's fields: harvest > sow > till > clear withered. Nobody sows
## in winter (M26); harvesting root crops, tilling and clearing go on.

## Work ticks per task, keyed by the field state the task starts from.
const WORK := {
	FieldTile.State.UNTILLED: 8,
	FieldTile.State.TILLED: 4,
	FieldTile.State.RIPE: 6,
	FieldTile.State.WITHERED: 4,
}
## Lower = done first.
const PRIORITY := {
	FieldTile.State.RIPE: 0,
	FieldTile.State.TILLED: 1,
	FieldTile.State.UNTILLED: 2,
	FieldTile.State.WITHERED: 3,
}
const NEXT := {
	FieldTile.State.UNTILLED: FieldTile.State.TILLED,
	FieldTile.State.TILLED: FieldTile.State.SEEDED,
	FieldTile.State.RIPE: FieldTile.State.TILLED,
	FieldTile.State.WITHERED: FieldTile.State.TILLED,
}


static func tick(world: WorldState, emit: Callable) -> void:
	for w: Worker in world.workers.values():
		var job := w.job
		if job == null or job.kind != Job.Kind.FARM:
			continue
		if job.phase == Job.Phase.TO_TARGET and w.path.is_empty():
			_start_work(world, w, emit)
		elif job.phase == Job.Phase.WORKING and world.tick >= job.work_until:
			_finish(world, w, emit)


static func try_take(world: WorldState, w: Worker, emit: Callable) -> bool:
	var farm: Building = world.buildings[w.assignment]
	var best: FieldTile = null
	for f: FieldTile in world.fields.values():
		if f.farm_id != farm.id or f.reserved_by >= 0 or not workable(world, f):
			continue
		if best == null or _better(f, best, w.cell):
			best = f
	if best == null:
		return false
	var path: Variant = world.nav.steps(w.cell, best.cell)
	if path == null:
		return false
	emit.call(&"JobTaken", {worker_id = w.id, kind = Job.Kind.FARM, phase = Job.Phase.TO_TARGET,
		building_id = farm.id, cell = best.cell, path = path})
	return true


## Higher priority first, then nearer, then top-left (deterministic tie-break).
static func _better(a: FieldTile, b: FieldTile, from: Vector2i) -> bool:
	var pa: int = PRIORITY[a.state]
	var pb: int = PRIORITY[b.state]
	if pa != pb:
		return pa < pb
	var da := Vector2(a.cell).distance_squared_to(from)
	var db := Vector2(b.cell).distance_squared_to(from)
	if da != db:
		return da < db
	return a.cell.y < b.cell.y or (a.cell.y == b.cell.y and a.cell.x < b.cell.x)


## Read-only: can a farmer work this field today? Tilled soil waits for spring in winter (M26).
static func workable(world: WorldState, f: FieldTile) -> bool:
	if not WORK.has(f.state):
		return false
	return not (f.state == FieldTile.State.TILLED and Calendar.is_winter(world.day))


## Read-only: does this farm have any field that needs a hand?
static func has_targets(world: WorldState, farm: Building) -> bool:
	for f: FieldTile in world.fields.values():
		if f.farm_id == farm.id and workable(world, f):
			return true
	return false


## The crop this farm sows next (M17): the player's pick, else the def's default.
static func crop_of(farm: Building) -> StringName:
	if farm.crop != &"":
		return farm.crop
	return (farm.def().get_component(FarmComponent) as FarmComponent).crop


## Every crop in panel order (M17).
static func crops() -> Array[CropDef]:
	Defs.ensure_loaded()
	var out: Array[CropDef] = []
	for c: CropDef in Defs.crops.values():
		out.append(c)
	out.sort_custom(func(a: CropDef, b: CropDef) -> bool: return a.menu_order < b.menu_order or \
		(a.menu_order == b.menu_order and String(a.id) < String(b.id)))
	return out


## "Corn: ripe in 4 days, 5 a field, withers 2 days after, dies at the first frost".
static func crop_line(crop: CropDef) -> String:
	var ripe := crop.days_per_stage * 2
	return "%s: ripe in %d day%s, %d a field, withers %d day%s after, %s" % [Defs.item(crop.yield_item).display_name,
		ripe, "" if ripe == 1 else "s", crop.yield_qty, crop.wither_days, "" if crop.wither_days == 1 else "s",
		"survives winter in the ground" if crop.underground else "dies at the first frost"]


static func field_count(world: WorldState, farm: Building) -> int:
	var n := 0
	for f: FieldTile in world.fields.values():
		if f.farm_id == farm.id:
			n += 1
	return n


static func _start_work(world: WorldState, w: Worker, emit: Callable) -> void:
	var f: FieldTile = world.fields.get(w.job.cell)
	if f == null or f.farm_id != w.job.building_id or not workable(world, f):
		emit.call(&"JobEnded", {worker_id = w.id, reason = &"target_gone"})
		return
	var workplace := world.buildings[w.job.building_id].def().get_component(WorkplaceComponent) as WorkplaceComponent
	emit.call(&"JobPhaseChanged", {worker_id = w.id, phase = Job.Phase.WORKING,
		work_until = world.tick + w.work_ticks(WORK[f.state], workplace.work_speed), path = []})


static func _finish(world: WorldState, w: Worker, emit: Callable) -> void:
	var f: FieldTile = world.fields.get(w.job.cell)
	if f == null or not workable(world, f):
		emit.call(&"JobEnded", {worker_id = w.id, reason = &"target_gone"})
		return
	var crop := Defs.crop(f.crop)
	var harvest := f.state == FieldTile.State.RIPE
	var ev := {worker_id = w.id, cell = f.cell, state = NEXT[f.state],
		item = crop.yield_item, qty = mini(crop.yield_qty, Worker.CARRY_MAX - w.carry_qty) if harvest else 0}
	if f.state == FieldTile.State.TILLED:  # sowing takes the farm's current crop (M17)
		ev.crop = crop_of(world.buildings[f.farm_id])
	emit.call(&"FieldWorked", ev)
	if harvest:
		HaulSystem.continue_to_storage(world, w, emit)
	else:
		emit.call(&"JobEnded", {worker_id = w.id, reason = &"tended"})
