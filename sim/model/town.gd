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


func idle_count(world: WorldState) -> int:
	var n := 0
	for wid in worker_ids:
		if (world.workers[wid] as Worker).assignment < 0:
			n += 1
	return n
