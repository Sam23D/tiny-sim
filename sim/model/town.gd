class_name Town
extends RefCounted
## Per-town ledger. `stock` and `capacity` are projections of the town's storage buildings.

var id: int
var name: String
## The camp: arrival point and idle gathering spot.
var hub_id: int = -1
var building_ids: Array[int] = []
var worker_ids: Array[int] = []
var stock: Dictionary = {}  # StringName item id -> int
var capacity: int = 0
## Workplace ids in fill priority (Jobs panel order).
var job_order: Array[int] = []
var auto_fill: bool = false
## Set by events that should trigger an auto-fill pass; cleared by AutoFillApplied.
var autofill_dirty: bool = false
## Index of the current goal step (GoalSystem.STEPS); STEPS.size() once founded.
var goal_step: int = 0
## Field cells harvested at least once (the harvest step).
var harvested_cells: Dictionary = {}
var founded: bool = false
var lost: bool = false


func _init(town_id: int, town_name: String) -> void:
	id = town_id
	name = town_name


func recompute(world: WorldState) -> void:
	stock.clear()
	capacity = 0
	for bid in building_ids:
		var b: Building = world.buildings[bid]
		if b.state != Building.State.COMPLETE:
			continue
		var storage := b.def().get_component(StorageComponent) as StorageComponent
		if storage == null:
			continue
		capacity += storage.capacity
		for item: StringName in b.storage:
			stock[item] = stock.get(item, 0) + b.storage[item]


func amount(item: StringName) -> int:
	return stock.get(item, 0)


func amount_tagged(tag: StringName) -> int:
	var total := 0
	for item: StringName in stock:
		if Defs.item(item).has_tag(tag):
			total += stock[item]
	return total


func used() -> int:
	var total := 0
	for qty: int in stock.values():
		total += qty
	return total


func can_afford(cost: Dictionary) -> bool:
	for item: StringName in cost:
		if amount(item) < cost[item]:
			return false
	return true


func food() -> int:
	return amount_tagged(&"food")


func free_beds(world: WorldState) -> int:
	var n := 0
	for bid in building_ids:
		var b: Building = world.buildings[bid]
		n += b.beds() - b.residents.size()
	return n


func idle_count(world: WorldState) -> int:
	var n := 0
	for wid in worker_ids:
		if (world.workers[wid] as Worker).assignment < 0:
			n += 1
	return n


func homeless_count(world: WorldState) -> int:
	var n := 0
	for wid in worker_ids:
		if (world.workers[wid] as Worker).home < 0:
			n += 1
	return n


func blueprint_count(world: WorldState) -> int:
	var n := 0
	for bid in building_ids:
		if not (world.buildings[bid] as Building).is_complete():
			n += 1
	return n
