class_name GrowthSystem
## Day rollover: nodes advance to `grow_to` after `grow_days`; crops grow and ripe ones wither.
## Ages count growing dawns (M26): nothing grows or withers on a winter dawn, and the first one
## brings frost, which kills every above-ground crop in the fields (root crops sleep till spring).


static func on_day(world: WorldState, emit: Callable) -> void:
	var day := world.day
	if Calendar.season_starts(day) and Calendar.is_winter(day):
		_frost(world, emit)
	for n: ResourceNode in world.nodes.values():
		var next := n.stage_def().grow_to
		if next >= 0 and Calendar.growing_days(n.stage_day, day) >= n.def().grow_days:
			emit.call(&"NodeStageChanged", {node_id = n.id, stage = next})
	for f: FieldTile in world.fields.values():
		var crop := Defs.crop(f.crop)
		if not f.has_crop():
			continue
		var age := Calendar.growing_days(f.stage_day, day)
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


## The first winter dawn: sown, sprouting and ripe fields of above-ground crops wither.
static func _frost(world: WorldState, emit: Callable) -> void:
	for f: FieldTile in world.fields.values():
		if f.has_crop() and f.state != FieldTile.State.WITHERED and not Defs.crop(f.crop).underground:
			emit.call(&"FieldStageChanged", {cell = f.cell, state = FieldTile.State.WITHERED, frost = true})
