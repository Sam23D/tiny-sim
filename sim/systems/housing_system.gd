class_name HousingSystem
## Gives homeless workers a free bed (town order, oldest house first).


static func tick(world: WorldState, emit: Callable) -> void:
	for town: Town in world.towns.values():
		var homeless: Array[int] = []
		for wid in town.worker_ids:
			if (world.workers[wid] as Worker).home < 0:
				homeless.append(wid)
		if homeless.is_empty():
			continue
		for bid in town.building_ids:
			var b: Building = world.buildings[bid]
			var free := b.beds() - b.residents.size()
			while free > 0 and not homeless.is_empty():
				emit.call(&"HomeAssigned", {worker_id = homeless.pop_front(), building_id = b.id})
				free -= 1
