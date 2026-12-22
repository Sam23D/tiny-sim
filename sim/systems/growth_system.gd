class_name GrowthSystem
## Day rollover: nodes advance to `grow_to` after `grow_days` in their stage.


static func on_day(world: WorldState, emit: Callable) -> void:
	for n: ResourceNode in world.nodes.values():
		var next := n.stage_def().grow_to
		if next >= 0 and world.day - n.stage_day >= n.def().grow_days:
			emit.call(&"NodeStageChanged", {node_id = n.id, stage = next})
