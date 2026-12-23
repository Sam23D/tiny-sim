class_name RanchSystem
## Animal pens (AnimalPenComponent, M11). At dawn each pen's animals drink from its trough,
## put their product in the nest and breed toward capacity; a short trough means no product,
## and from the second dry dawn one animal is lost each dawn. The pen's rancher (TEND jobs)
## fills the trough with water from storage and carries the nest to storage.


## Dawn step, after villagers drink. Pens in id order.
static func on_day(world: WorldState, emit: Callable) -> void:
	var ids: Array = world.buildings.keys()
	ids.sort()
	for bid: int in ids:
		var b: Building = world.buildings[bid]
		var pen := pen_of(b)
		if pen == null or not b.is_complete() or b.animals <= 0:
			continue
		var animal := Defs.animal(pen.animal)
		var need := b.animals * animal.water_per_day
		if b.trough >= need:
			var made := mini(b.animals * animal.product_per_day, pen.nest_capacity - b.produce)
			emit.call(&"PenProduced", {building_id = b.id, drank = need, made = made})
			# apply() already counted this watered day.
			if b.animals >= 2 and b.animals < pen.capacity and b.breed_days >= animal.breed_days:
				emit.call(&"AnimalBorn", {building_id = b.id})
		else:
			emit.call(&"PenThirsty", {building_id = b.id})
			if b.dry_days >= DaySystem.THIRST_LIMIT:
				emit.call(&"AnimalLost", {building_id = b.id, reason = &"thirst"})


## Runs TEND jobs that reached their next step.
static func tick(world: WorldState, emit: Callable) -> void:
	for w: Worker in world.workers.values():
		var job := w.job
		if job == null or job.kind != Job.Kind.TEND or not w.path.is_empty():
			continue
		var b: Building = world.buildings.get(job.building_id)
		if b == null or not b.is_complete():
			emit.call(&"JobEnded", {worker_id = w.id, reason = &"target_gone"})
			continue
		if job.item == &"water":
			_run_fill(world, w, b, emit)
		else:
			_run_collect(world, w, b, emit)


## Gives the pen's idle rancher a job: fill the trough when it's low and storage has water,
## else collect the nest. False when there's nothing to do (the rancher wanders).
static func try_take(world: WorldState, w: Worker, emit: Callable) -> bool:
	var b: Building = world.buildings[w.assignment]
	if not b.is_complete():
		return false
	var pen := pen_of(b)
	if needs_water(b):
		var route := Storage.pickup_route(world, b.town_id, &"water", w.cell, b.door_front())
		if not route.is_empty():
			var sq: StorageSquare = world.storage[route.cell]
			var qty := mini(mini(Worker.CARRY_MAX, pen.trough_capacity - b.trough), sq.qty)
			emit.call(&"JobTaken", {worker_id = w.id, kind = Job.Kind.TEND, phase = Job.Phase.TO_PICKUP,
				building_id = b.id, store_cell = route.cell, item = &"water", amount = qty, path = route.path})
			return true
	if b.produce > 0 and room_to_collect(world, b):
		var path: Variant = world.nav.steps(w.cell, b.door_front())
		if path != null:
			emit.call(&"JobTaken", {worker_id = w.id, kind = Job.Kind.TEND, phase = Job.Phase.TO_TARGET,
				building_id = b.id, item = Defs.animal(pen.animal).product, path = path})
			return true
	return false


## Read-only: is there tending to do right now (and can it be done)?
static func has_targets(world: WorldState, b: Building) -> bool:
	if not b.is_complete() or pen_of(b) == null:
		return false
	if needs_water(b) and _has_water(world, b):
		return true
	return b.produce > 0 and room_to_collect(world, b)


## Storage keeps room for a day of water (villagers + pens): eggs and milk taking the last
## squares would stop the wells and leave the troughs dry. Products wait in the nest instead.
## Collecting into an existing stack costs no water room; starting a new stack costs a square.
static func room_to_collect(world: WorldState, b: Building) -> bool:
	var town: Town = world.towns[b.town_id]
	var product := Defs.animal(pen_of(b).animal).product
	var room := Storage.room_for(world, town.id, product)
	if room <= 0:
		return false
	var keep := town.worker_ids.size() + daily_water(world, town)
	var in_stacks := room - StorageSquare.CAP * town.empty_squares
	var water_after := Storage.room_for(world, town.id, &"water") - (0 if in_stacks > 0 else StorageSquare.CAP)
	return water_after > keep


## The trough is under half, or won't cover tomorrow's drink (and has room for more).
static func needs_water(b: Building) -> bool:
	var pen := pen_of(b)
	if pen == null or b.animals <= 0 or b.trough >= pen.trough_capacity:
		return false
	return b.trough < maxi(daily_need(b), pen.trough_capacity / 2)


## Water the pen's animals drink at the next dawn.
static func daily_need(b: Building) -> int:
	var pen := pen_of(b)
	if pen == null:
		return 0
	return b.animals * Defs.animal(pen.animal).water_per_day


## Water all of a town's finished pens drink per day (the well keeps this on top of its reserve).
static func daily_water(world: WorldState, town: Town) -> int:
	var total := 0
	for bid in town.building_ids:
		var b: Building = world.buildings[bid]
		if b.is_complete():
			total += daily_need(b)
	return total


## Read-only status line for the building panel.
static func status(world: WorldState, b: Building) -> String:
	var pen := pen_of(b)
	if pen == null or not b.is_complete():
		return ""
	var animal := Defs.animal(pen.animal)
	if b.animals == 0:
		return "Empty pen"
	if b.trough < daily_need(b) and not _has_water(world, b):
		return "Thirsty: no water in storage"
	if b.workers.is_empty():
		return "No rancher"
	if b.produce > 0 and not room_to_collect(world, b):
		return "Storage full: %s wait in the nest" % Defs.item(animal.product).display_name.to_lower() + ("s" if animal.product == &"egg" else "")
	for wid in b.workers:
		var job: Job = (world.workers[wid] as Worker).job
		if job != null and job.kind == Job.Kind.TEND:
			if job.item == &"water":
				return "Filling the trough"
			return "Collecting %s" % Defs.item(animal.product).display_name.to_lower()
	return "Tended"


static func pen_of(b: Building) -> AnimalPenComponent:
	return b.def().get_component(AnimalPenComponent) as AnimalPenComponent


## Is there water in any of the town's storage squares?
static func _has_water(world: WorldState, b: Building) -> bool:
	return (world.towns[b.town_id] as Town).amount(&"water") > 0


static func _run_fill(world: WorldState, w: Worker, b: Building, emit: Callable) -> void:
	var job := w.job
	var pen := pen_of(b)
	if job.phase == Job.Phase.TO_PICKUP:
		var room := pen.trough_capacity - b.trough
		var qty := ConstructionSystem._available(world, job.store_cell, &"water", mini(job.amount, room))
		if qty <= 0:
			emit.call(&"JobEnded", {worker_id = w.id, reason = &"no_stock"})
			return
		emit.call(&"ItemsWithdrawn", {worker_id = w.id, cell = job.store_cell, item = &"water", qty = qty})
		var path: Variant = world.nav.steps(w.cell, b.door_front())
		if path == null:
			emit.call(&"JobEnded", {worker_id = w.id, reason = &"no_path"})  # carried water goes back
			return
		emit.call(&"JobPhaseChanged", {worker_id = w.id, phase = Job.Phase.TO_TARGET,
			work_until = -1, store_cell = job.store_cell, path = path})
	elif job.phase == Job.Phase.TO_TARGET:
		var qty := mini(w.carry_qty if w.carry_item == &"water" else 0, pen.trough_capacity - b.trough)
		if qty > 0:
			emit.call(&"TroughFilled", {worker_id = w.id, building_id = b.id, qty = qty})
		emit.call(&"JobEnded", {worker_id = w.id, reason = &"filled"})  # any spare water is delivered back


static func _run_collect(world: WorldState, w: Worker, b: Building, emit: Callable) -> void:
	var job := w.job
	var pen := pen_of(b)
	if job.phase == Job.Phase.TO_TARGET:
		if b.produce <= 0:
			emit.call(&"JobEnded", {worker_id = w.id, reason = &"target_gone"})
			return
		var wp := b.def().get_component(WorkplaceComponent) as WorkplaceComponent
		emit.call(&"JobPhaseChanged", {worker_id = w.id, phase = Job.Phase.WORKING,
			work_until = world.tick + w.work_ticks(pen.collect_ticks, wp.work_speed), path = []})
	elif job.phase == Job.Phase.WORKING and world.tick >= job.work_until:
		var qty := mini(b.produce, Worker.CARRY_MAX - w.carry_qty)
		emit.call(&"ProduceCollected", {worker_id = w.id, building_id = b.id, item = job.item, qty = qty})
		if w.carry_qty > 0:
			HaulSystem.continue_to_storage(world, w, emit)
		else:
			emit.call(&"JobEnded", {worker_id = w.id, reason = &"collected"})
