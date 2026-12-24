class_name WorldState
extends RefCounted
## Authoritative sim state. Only apply() mutates it; views, UI, systems and command handlers
## read it. Ids that an event introduces travel in the event (from peek_id()) so replay
## recreates the same ids.

const START_STOCK := {&"berries": 30, &"wood": 25, &"water": 20}
## The storage yard a new game starts with, beside the camp (M16).
const START_YARD := Vector2i(4, 4)

var map_seed: int = 0
var tick: int = 0
var day: int = 1
var speed: int = 1
var ticks_per_day: int = 360
var map: MapData
var nav: NavGrid
var rng: SimRng
var towns: Dictionary = {}        # int -> Town
var buildings: Dictionary = {}    # int -> Building
var workers: Dictionary = {}      # int -> Worker
var nodes: Dictionary = {}        # int -> ResourceNode
var node_at: Dictionary = {}      # Vector2i -> node id
var building_at: Dictionary = {}  # Vector2i -> building id (blueprints included)
var fields: Dictionary = {}       # Vector2i -> FieldTile
var piles: Dictionary = {}        # Vector2i -> Pile
var walkways: Dictionary = {}     # Vector2i -> Walkway (planned or built)
var storage: Dictionary = {}      # Vector2i -> StorageSquare (M16)
var _next_id: int = 1


func apply(ev: Dictionary) -> void:
	match ev.type:
		&"WorldCreated":
			_create_world(ev.map_seed, ev.width, ev.height)
		&"WorldLoaded":
			pass  # the world was built by SaveGame.restore(); views redraw from it
		&"DebugItemsGranted":
			for put: Array in ev.puts:
				_square_add(put[0], put[1], put[2])
			towns[ev.town_id].recompute(self)
		&"ClockTicked":
			tick += 1
		&"DayStarted":
			day = ev.day
		&"ArrivalSkipped", &"NightFell", &"WinterSurvivalFailed":
			pass  # reports only (M14, M27): the UI explains the rule
		&"WorkplaceIdle":
			(buildings[ev.building_id] as Building).idle_reported = true
		&"WorkplaceBusy":
			(buildings[ev.building_id] as Building).idle_reported = false
		&"SpeedChanged":
			speed = ev.speed

		# Buildings
		&"BuildingPlaced":
			var b := _add_building(ev.building_id, ev.def_id, ev.cell, ev.town_id, Building.State.COMPLETE)
			_on_completed(b)
		&"BlueprintPlaced":
			_add_building(ev.building_id, ev.def_id, ev.cell, ev.town_id, Building.State.BLUEPRINT)
			_mark_autofill(ev.town_id)
		&"BlueprintCancelled":
			var b: Building = buildings[ev.building_id]
			_remove_building(b)
			_refresh_cells(b.cells())
			_mark_autofill(ev.town_id)
		&"BuildingCompleted":
			var b: Building = buildings[ev.building_id]
			b.state = Building.State.COMPLETE
			b.delivered.clear()
			b.incoming.clear()
			_on_completed(b)
		&"BuildingDemolished":
			var b: Building = buildings[ev.building_id]
			for wid in b.residents:
				workers[wid].home = -1
			_remove_building(b)
			_refresh_cells(b.cells())
		&"BuildingMoved":  # M19: same building, new spot; nav refreshed on both
			var b: Building = buildings[ev.building_id]
			var old := b.cells()
			for c in old:
				building_at.erase(c)
			b.cell = ev.cell
			for c in b.cells():
				building_at[c] = b.id
			_refresh_cells(old + b.cells())
			if b.is_complete():
				_evict(b)
			_mark_autofill(ev.town_id)
		&"HomeAssigned":
			workers[ev.worker_id].home = ev.building_id
			buildings[ev.building_id].residents.append(ev.worker_id)

		# Workers & slots
		&"WorkerArrived":
			var w := Worker.new(ev.worker_id, ev.town_id, ev.name, ev.tint, ev.cell)
			_claim_id(w.id)
			workers[w.id] = w
			var town: Town = towns[w.town_id]
			town.worker_ids.append(w.id)
			town.autofill_dirty = true
		&"WorkerAssigned":
			workers[ev.worker_id].assignment = ev.building_id
			buildings[ev.building_id].workers.append(ev.worker_id)
		&"WorkerUnassigned":
			workers[ev.worker_id].assignment = -1
			buildings[ev.building_id].workers.erase(ev.worker_id)
		&"SlotChanged":
			var b: Building = buildings[ev.building_id]
			b.slot_open[ev.slot] = ev.open
			_mark_autofill(b.town_id)
		&"AutoFillApplied":
			towns[ev.town_id].autofill_dirty = false
		&"JobsReordered":
			towns[ev.town_id].job_order.assign(ev.ids)

		# Jobs
		&"JobTaken":
			var w: Worker = workers[ev.worker_id]
			w.job = Job.from_event(ev)
			_set_path(w, ev.path)
			_reserve(w)
			if w.job.kind == Job.Kind.SHOP:
				w.shop_day = day
		&"JobPhaseChanged":
			var w: Worker = workers[ev.worker_id]
			w.job.phase = ev.phase
			w.job.work_until = ev.work_until
			w.job.store_cell = ev.get("store_cell", Job.NO_CELL)
			_set_path(w, ev.path)
		&"JobEnded":
			var w: Worker = workers[ev.worker_id]
			_release(w)
			w.job = null
			w.path.clear()
		&"WorkerMoved":
			var w: Worker = workers[ev.worker_id]
			w.cell = ev.to
			w.path.pop_front()
			w.move_progress = ev.get("progress", 0)
			w.last_step_tick = tick

		# Nodes
		&"NodeHarvested":
			var w: Worker = workers[ev.worker_id]
			_release_node(w)
			if ev.qty > 0:
				w.carry_item = ev.item
				w.carry_qty += ev.qty
			_set_node_stage(nodes[ev.node_id], ev.stage)
		&"NodeStageChanged":
			_set_node_stage(nodes[ev.node_id], ev.stage)
		&"CraftCompleted":
			var w: Worker = workers[ev.worker_id]
			if ev.qty > 0:
				w.carry_item = ev.item
				w.carry_qty += ev.qty

		# Goods
		&"ItemsStored":
			var w: Worker = workers[ev.worker_id]
			_square_add(ev.cell, ev.item, ev.qty)
			_take_carry(w, ev.qty)
			towns[(storage[ev.cell] as StorageSquare).town_id].recompute(self)
		&"ItemsWithdrawn":
			var w: Worker = workers[ev.worker_id]
			_square_add(ev.cell, ev.item, -ev.qty)
			w.carry_item = ev.item
			w.carry_qty += ev.qty
			if w.job != null and w.job.kind == Job.Kind.SUPPLY:
				var site: Building = buildings.get(w.job.site_id)
				if site != null:
					_add_to(site.incoming, ev.item, ev.qty - w.job.amount)
				w.job.amount = ev.qty
			towns[(storage[ev.cell] as StorageSquare).town_id].recompute(self)
		&"MaterialsDelivered":
			var w: Worker = workers[ev.worker_id]
			var site: Building = buildings[ev.building_id]
			_add_to(site.delivered, ev.item, ev.qty)
			_add_to(site.incoming, ev.item, -w.job.amount)
			w.job.amount = 0
			_take_carry(w, ev.qty)
		&"BuildProgress":
			var w: Worker = workers[ev.worker_id]
			var site: Building = buildings[ev.building_id]
			site.work_done += ev.amount
			site.labor_reserved -= w.job.amount
			w.job.amount = 0
		&"PileDropped":
			var pile := _pile_at(ev.cell)
			for item: StringName in ev.items:
				_add_to(pile.items, item, ev.items[item])
		&"ItemsDropped":
			var w: Worker = workers[ev.worker_id]
			_add_to(_pile_at(ev.cell).items, ev.item, ev.qty)
			_take_carry(w, ev.qty)
		&"ItemsPickedUp":
			var w: Worker = workers[ev.worker_id]
			var pile: Pile = piles[ev.cell]
			_add_to(pile.items, ev.item, -ev.qty)
			pile.reserved_by = -1
			if pile.items.is_empty():
				piles.erase(ev.cell)
			w.carry_item = ev.item
			w.carry_qty += ev.qty

		# Storage yards (M16)
		&"StoragePainted":
			for c: Vector2i in ev.cells:
				storage[c] = StorageSquare.new(c, ev.town_id)
			towns[ev.town_id].recompute(self)
		&"StorageErased":
			var touched := {}
			for c: Vector2i in ev.cells:
				var sq: StorageSquare = storage.get(c)
				if sq != null:
					touched[sq.town_id] = true
					storage.erase(c)
			for tid: int in touched:
				towns[tid].recompute(self)

		# Fields
		&"FieldPainted":
			for c: Vector2i in ev.cells:
				var f: FieldTile = fields.get(c)
				if f == null:
					fields[c] = FieldTile.new(c, ev.farm_id, ev.crop, day)
				else:
					f.farm_id = ev.farm_id
			_refresh_cells(ev.cells)
		&"FieldErased":
			for c: Vector2i in ev.cells:
				fields.erase(c)
			_refresh_cells(ev.cells)
		&"FieldWorked":
			var w: Worker = workers[ev.worker_id]
			var f: FieldTile = fields[ev.cell]
			if f.state == FieldTile.State.RIPE:
				towns[workers[ev.worker_id].town_id].harvested_cells[f.cell] = true
			f.state = ev.state
			f.stage_day = day
			f.reserved_by = -1
			if ev.has("crop"):
				f.crop = ev.crop
			_refresh_cost(f.cell)
			if ev.qty > 0:
				w.carry_item = ev.item
				w.carry_qty += ev.qty
		&"FarmCropSet":
			buildings[ev.building_id].crop = ev.crop
		&"FieldStageChanged":
			var f: FieldTile = fields[ev.cell]
			f.state = ev.state
			f.stage_day = day
			_refresh_cost(f.cell)

		# Ranches (M11)
		&"TroughFilled":
			var w: Worker = workers[ev.worker_id]
			var b: Building = buildings[ev.building_id]
			b.trough += ev.qty
			_take_carry(w, ev.qty)
		&"PenProduced":
			var b: Building = buildings[ev.building_id]
			var pen := b.def().get_component(AnimalPenComponent) as AnimalPenComponent
			b.trough -= ev.drank
			b.produce = mini(b.produce + ev.made, pen.nest_capacity)
			b.dry_days = 0
			b.breed_days += 1
		&"AnimalBorn":
			var b: Building = buildings[ev.building_id]
			b.animals += 1
			b.breed_days = 0
		&"PenThirsty":
			(buildings[ev.building_id] as Building).dry_days += 1
		&"AnimalLost":
			var b: Building = buildings[ev.building_id]
			b.animals = maxi(b.animals - 1, 0)
			b.breed_days = 0
		&"ProduceCollected":
			var w: Worker = workers[ev.worker_id]
			var b: Building = buildings[ev.building_id]
			b.produce -= ev.qty
			if ev.qty > 0:
				w.carry_item = ev.item
				w.carry_qty += ev.qty

		# Walkways
		&"WalkwayPlanned":
			for c: Vector2i in ev.cells:
				walkways[c] = Walkway.new(c, ev.def_id, ev.town_id)
				_refresh_cost(c)  # an upgrade plan replaces a built dirt path
		&"WalkwayBuilt":
			var wk: Walkway = walkways[ev.cell]
			wk.built = true
			wk.reserved_by = -1
			var w: Worker = workers.get(ev.get("worker_id", -1))
			for item: StringName in wk.def().cost:
				if w != null and w.carry_item == item:
					_take_carry(w, mini(w.carry_qty, int(wk.def().cost[item])))
			_refresh_cost(wk.cell)
		&"WalkwayRemoved":
			for c: Vector2i in ev.cells:
				walkways.erase(c)
				_refresh_cost(c)

		# Day loop. WorkerAte/WorkerHungry are the daily tally: they also count homeless days.
		&"WorkerAte":
			var w: Worker = workers[ev.worker_id]
			if ev.has("building_id"):  # M18: from the home pantry
				_add_to((buildings[ev.building_id] as Building).pantry, ev.item, -1)
			else:
				_square_add(ev.cell, ev.item, -1)
			w.hunger_days = 0
			_tally_home(w)
			towns[w.town_id].recompute(self)
		&"WorkerHungry":
			var w: Worker = workers[ev.worker_id]
			w.hunger_days += 1
			_tally_home(w)
		&"WorkerDrank":
			var w: Worker = workers[ev.worker_id]
			if ev.has("building_id"):  # M18: from the home pantry
				_add_to((buildings[ev.building_id] as Building).pantry, ev.item, -1)
			else:
				_square_add(ev.cell, ev.item, -1)
			w.thirst_days = 0
			towns[w.town_id].recompute(self)
		&"WorkerThirsty":
			(workers[ev.worker_id] as Worker).thirst_days += 1
		# House needs (M18)
		&"PantryStocked":
			var w: Worker = workers[ev.worker_id]
			_add_to((buildings[ev.building_id] as Building).pantry, ev.item, ev.qty)
			_take_carry(w, ev.qty)
		&"HouseHeated":
			var b: Building = buildings[ev.building_id]
			if ev.burned > 0:
				_add_to(b.pantry, HouseNeeds.FUEL, -ev.burned)
				b.heat_nights = int(ev.get("nights", HouseNeeds.NIGHTS_PER_WOOD)) * ev.burned - 1  # M26: 1 in winter
			else:
				b.heat_nights -= 1
			b.warm = true
		&"HouseCold":
			(buildings[ev.building_id] as Building).warm = false
		&"WorkerMood":
			var w: Worker = workers[ev.worker_id]
			w.mood = ev.mood
			w.mood_parts = ev.parts
			w.low_mood_days = ev.low_days
		&"WorkerLeaving":
			var w: Worker = workers[ev.worker_id]
			w.leaving = true
			var town: Town = towns[w.town_id]
			town.worker_ids.erase(w.id)
			town.autofill_dirty = true
			if w.home >= 0:
				buildings[w.home].residents.erase(w.id)
				w.home = -1
		&"WorkerLeft":
			workers.erase(ev.worker_id)
		&"GoalCompleted":
			var gt: Town = towns[ev.town_id]
			gt.goal_step = int(ev.index) + 1
			gt.goal_since = day
		&"TownFounded":
			towns[ev.town_id].founded = true
		&"TownLost":
			towns[ev.town_id].lost = true


## Id the next introduced entity will get. Put it in the event; apply() claims it.
func peek_id() -> int:
	return _next_id


## Tick within the current day, 0..ticks_per_day-1.
func time_of_day() -> int:
	return tick % ticks_per_day


## Night is the last sixth of the day (ticks 300-359 at 360 ticks/day).
func night_start() -> int:
	return floori(ticks_per_day * 5 / 6.0)


func is_night() -> bool:
	return time_of_day() >= night_start()


## Tick of the next day rollover.
func dawn_tick() -> int:
	return tick - time_of_day() + ticks_per_day


## MVP has a single town; multi-town code should look towns up by id instead.
func first_town() -> Town:
	return towns.values()[0] if not towns.is_empty() else null


func is_walkable(cell: Vector2i) -> bool:
	return nav.is_walkable(cell)


## Move points to step into `cell` (MoveCosts; 0 = solid). The single source of truth: nav
## weights are refreshed from it whenever a surface changes (_refresh_cost).
func move_cost(cell: Vector2i) -> int:
	if map.is_forest(cell):
		return 0
	var b: Building = buildings.get(building_at.get(cell, -1))
	if b != null and b.is_complete() and cell != b.door_cell():
		return 0
	var n: ResourceNode = nodes.get(node_at.get(cell, -1))
	if n != null:
		return n.stage_def().move_cost
	var wk: Walkway = walkways.get(cell)
	if wk != null and wk.built:
		return wk.def().move_cost
	var f: FieldTile = fields.get(cell)
	if f != null and f.has_soil():
		return MoveCosts.FIELD_CROP if f.has_crop() else MoveCosts.FIELD_TILLED
	return MoveCosts.GRASS


## Rebuilds lookups, nav and town ledgers after SaveGame.restore() filled the entities.
func restore_indexes(next_id: int) -> void:
	_next_id = next_id
	for n: ResourceNode in nodes.values():
		node_at[n.cell] = n.id
	for b: Building in buildings.values():
		for c in b.cells():
			building_at[c] = b.id
	_rebuild_nav()
	for t: Town in towns.values():
		t.recompute(self)


func _next() -> int:
	_next_id += 1
	return _next_id - 1


func _claim_id(id: int) -> void:
	_next_id = maxi(_next_id, id + 1)


func _create_world(seed_value: int, width: int, height: int) -> void:
	map_seed = seed_value
	map = MapGen.generate(seed_value, width, height)
	rng = SimRng.new(seed_value ^ 0x5eed)
	var town := Town.new(_next(), "Hamlet")
	towns[town.id] = town
	for spawn in map.spawns:
		var n := ResourceNode.new(_next(), spawn.def, spawn.cell, spawn.stage, day)
		nodes[n.id] = n
		node_at[n.cell] = n.id
	var camp := _add_building(_next(), &"camp", map.camp_cell, town.id, Building.State.COMPLETE)
	town.hub_id = camp.id
	for c in start_yard_cells(camp):
		storage[c] = StorageSquare.new(c, town.id)
	for put: Array in Storage.fill_plan(self, town.id, START_STOCK).puts:
		_square_add(put[0], put[1], put[2])
	town.recompute(self)
	_rebuild_nav()


## The START_YARD block of paintable cells nearest the camp (same for a given seed): origins are
## tried by the distance of the block's centre to the camp's centre, ties in cell order.
func start_yard_cells(camp: Building) -> Array[Vector2i]:
	var centre := camp.center()
	var origins: Array[Vector2i] = []
	for y in range(camp.cell.y - 8, camp.cell.y + 9):
		for x in range(camp.cell.x - 8, camp.cell.x + 9):
			origins.append(Vector2i(x, y))
	var half := Vector2(START_YARD - Vector2i.ONE) / 2.0
	origins.sort_custom(func(a: Vector2i, c: Vector2i) -> bool:
		var da := (Vector2(a) + half).distance_squared_to(centre)
		var dc := (Vector2(c) + half).distance_squared_to(centre)
		return da < dc or (da == dc and (a.y < c.y or (a.y == c.y and a.x < c.x))))
	for o in origins:
		var cells: Array[Vector2i] = []
		for y in START_YARD.y:
			for x in START_YARD.x:
				cells.append(o + Vector2i(x, y))
		if cells.all(func(c: Vector2i) -> bool: return Storage.can_paint(self, c) and not _touches_building(c)):
			return cells
	return []


## Test/tool fixture (not an event): sets the town's total of `item` to `qty` across its squares.
## Returns how many didn't fit.
func fixture_set_stock(item: StringName, qty: int, town_id: int = -1) -> int:
	var town: Town = towns[town_id] if town_id >= 0 else first_town()
	for sq: StorageSquare in storage.values():
		if sq.town_id == town.id and sq.item == item:
			sq.qty = 0
			sq.item = &""
	var plan := Storage.fill_plan(self, town.id, {item: qty})
	for put: Array in plan.puts:
		_square_add(put[0], put[1], put[2])
	town.recompute(self)
	return int(plan.left.get(item, 0))


func _touches_building(c: Vector2i) -> bool:
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			if building_at.has(c + Vector2i(dx, dy)):
				return true
	return false


func _square_add(cell: Vector2i, item: StringName, qty: int) -> void:
	var sq: StorageSquare = storage[cell]
	sq.qty += qty
	sq.item = item if sq.qty > 0 else &""


func _add_building(id: int, def_id: StringName, cell: Vector2i, town_id: int, state: Building.State) -> Building:
	_claim_id(id)
	var b := Building.new(id, def_id, town_id, cell, state)
	b.slot_open = Building.default_slots(def_id)
	buildings[b.id] = b
	for c in b.cells():
		building_at[c] = b.id
	towns[town_id].building_ids.append(b.id)
	return b


func _on_completed(b: Building) -> void:
	_block_building(b)
	var pen := b.def().get_component(AnimalPenComponent) as AnimalPenComponent
	if pen != null:
		b.animals = pen.starting  # the founding pair comes with the pen
	var town: Town = towns[b.town_id]
	if b.def().get_component(WorkplaceComponent) != null:
		town.job_order.append(b.id)
	for i in Storage.stack_count(b.def_id):  # M21: a storage building's stacks, empty
		var key := Storage.stack_key(b.id, i)
		if not storage.has(key):
			storage[key] = StorageSquare.new(key, b.town_id)
	_mark_autofill(town.id)
	town.recompute(self)


func _mark_autofill(town_id: int) -> void:
	(towns[town_id] as Town).autofill_dirty = true


func _remove_building(b: Building) -> void:
	for c in b.cells():
		building_at.erase(c)
	for i in Storage.stack_count(b.def_id):  # M21: the demolish command piled their goods
		storage.erase(Storage.stack_key(b.id, i))
	buildings.erase(b.id)
	var town: Town = towns[b.town_id]
	town.building_ids.erase(b.id)
	if town.job_order.has(b.id):
		town.job_order.erase(b.id)
		town.autofill_dirty = true
	town.recompute(self)


func _block_building(b: Building) -> void:
	_refresh_cells(b.cells())
	_evict(b)


## Workers standing on a finished building's solid cells (it was built or moved over them)
## step out to its doorstep and re-plan: a footprint walled in on every side (e.g. a house
## built beside a pen) would otherwise trap them for good.
func _evict(b: Building) -> void:
	var solid := {}
	for c in b.cells():
		if c != b.door_cell():
			solid[c] = true
	for w: Worker in workers.values():
		if solid.has(w.cell):
			_release(w)
			w.job = null
			w.path.clear()
			w.cell = b.door_front()
			w.move_progress = 0


func _refresh_cost(c: Vector2i) -> void:
	nav.set_cost(c, move_cost(c))


func _refresh_cells(cells: Array) -> void:
	for c: Vector2i in cells:
		_refresh_cost(c)


func _reserve(w: Worker) -> void:
	var job := w.job
	if job.node_id >= 0:
		nodes[job.node_id].reserved_by = w.id
	match job.kind:
		Job.Kind.SUPPLY:
			_add_to(buildings[job.site_id].incoming, job.item, job.amount)
		Job.Kind.BUILD:
			buildings[job.site_id].labor_reserved += job.amount
		Job.Kind.FARM:
			fields[job.cell].reserved_by = w.id
		Job.Kind.HAUL:
			piles[job.cell].reserved_by = w.id
		Job.Kind.PAVE:
			walkways[job.cell].reserved_by = w.id


func _release(w: Worker) -> void:
	var job := w.job
	if job == null:
		return
	_release_node(w)
	var site: Building = buildings.get(job.site_id)
	match job.kind:
		Job.Kind.SUPPLY:
			if site != null and job.amount > 0:
				_add_to(site.incoming, job.item, -job.amount)
		Job.Kind.BUILD:
			if site != null:
				site.labor_reserved -= job.amount
		Job.Kind.FARM:
			var f: FieldTile = fields.get(job.cell)
			if f != null and f.reserved_by == w.id:
				f.reserved_by = -1
		Job.Kind.HAUL:
			var pile: Pile = piles.get(job.cell)
			if pile != null and pile.reserved_by == w.id:
				pile.reserved_by = -1
		Job.Kind.PAVE:
			var wk: Walkway = walkways.get(job.cell)
			if wk != null and wk.reserved_by == w.id:
				wk.reserved_by = -1


func _release_node(w: Worker) -> void:
	if w.job == null or w.job.node_id < 0:
		return
	var n: ResourceNode = nodes.get(w.job.node_id)
	if n != null and n.reserved_by == w.id:
		n.reserved_by = -1


## stage -1 removes the node and frees its cell.
func _set_node_stage(n: ResourceNode, stage: int) -> void:
	if stage == -1:
		nodes.erase(n.id)
		node_at.erase(n.cell)
		_refresh_cost(n.cell)
		return
	n.stage = stage
	n.stage_day = day
	_refresh_cost(n.cell)


## A new path starts with no banked points. Movement runs later in the same tick, so counting
## from the previous tick gives the first 100 points right away: on grass the first step lands
## on the tick the job starts, exactly as before M10.
func _set_path(w: Worker, path: Array) -> void:
	w.path.assign(path)
	w.move_progress = 0
	w.last_step_tick = tick - 1


func _tally_home(w: Worker) -> void:
	w.homeless_days = w.homeless_days + 1 if w.home < 0 else 0


func _take_carry(w: Worker, qty: int) -> void:
	w.carry_qty -= qty
	if w.carry_qty == 0:
		w.carry_item = &""


func _pile_at(cell: Vector2i) -> Pile:
	if not piles.has(cell):
		piles[cell] = Pile.new(cell)
	return piles[cell]


static func _add_to(bag: Dictionary, item: StringName, qty: int) -> void:
	var n: int = bag.get(item, 0) + qty
	if n == 0:
		bag.erase(item)
	else:
		bag[item] = n


func _rebuild_nav() -> void:
	nav = NavGrid.new(Vector2i(map.width, map.height))
	for y in map.height:
		for x in map.width:
			_refresh_cost(Vector2i(x, y))
