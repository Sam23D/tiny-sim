class_name StampPainter
## Paints a building def's stamp (and optional overlay) onto TileMapLayers.
## Used by the placement ghost and the blueprint menu preview.


## Sets the def's stamp cells at `origin`, skipping empty (-1, -1) cells. When `top` is given,
## the overlay layer (e.g. the storehouse eaves) goes there; otherwise it is left out.
static func paint(layer: TileMapLayer, def: BuildingDef, origin: Vector2i, top: TileMapLayer = null) -> void:
	for y in def.footprint.y:
		for x in def.footprint.x:
			var local := Vector2i(x, y)
			var atlas := def.stamp_at(local)
			if atlas.x >= 0:
				layer.set_cell(origin + local, def.stamp_source, atlas)
			if top != null:
				var over := def.overlay_at(local)
				if over.x >= 0:
					top.set_cell(origin + local, def.stamp_source, over)
