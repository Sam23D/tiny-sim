class_name GrowthSystem
## Day rollover: nodes advance to `grow_to` after `grow_days`; crops grow and ripe ones wither.


static func on_day(world: WorldState, emit: Callable) -> void:
	for n: ResourceNode in world.nodes.values():
		var next := n.stage_def().grow_to
		if next >= 0 and world.day - n.stage_day >= n.def().grow_days:
			emit.call(&"NodeStageChanged", {node_id = n.id, stage = next})
	for f: FieldTile in world.fields.values():
		var crop := Defs.crop(f.crop)
		var age := world.day - f.stage_day
		var next := -1
		match f.state:
			FieldTile.State.SEEDED:
				next = FieldTile.State.SPROUT if age >= crop.days_per_stage else -1
			FieldTile.State.SPROUT:
				next = FieldTile.State.RIPE if age >= crop.days_per_stage else -1
			FieldTile.State.RIPE:
				next = FieldTile.State.WITHERED if age >= crop.wither_days else -1
		if next >= 0:
			emit.call(&"FieldStageChanged", {cell = f.cell, state = next})
