class_name WorldView
extends Node2D
## Draws terrain, forest border, resource nodes and buildings from WorldState. Read-only:
## redraws from state on events, never writes to the sim.

const TOWN := 0
## Ground atlas per MapData.Terrain (Tiny Town).
const GROUND_ATLAS := {
	MapData.Terrain.GRASS: Vector2i(0, 0),
	MapData.Terrain.TUFTS: Vector2i(1, 0),
	MapData.Terrain.FLOWERS: Vector2i(2, 0),
	MapData.Terrain.FOREST: Vector2i(0, 0),
}
## Top-left of the green 3x3 forest cluster in Tiny Town; edges pick from it.
const FOREST_ORIGIN := Vector2i(6, 0)

@export var host: LocalHost

var _node_cells: Dictionary = {}  # node id -> cell

@onready var _ground: TileMapLayer = $Ground
@onready var _forest: TileMapLayer = $Forest
@onready var _nodes: TileMapLayer = $Nodes
@onready var _buildings: TileMapLayer = $Buildings
@onready var _buildings_top: TileMapLayer = $BuildingsTop
@onready var _canopy: TileMapLayer = $Canopy


func _ready() -> void:
	host.event_emitted.connect(_on_event)


func _on_event(ev: Dictionary) -> void:
	match ev.type:
		&"WorldCreated":
			redraw()
		&"BuildingPlaced":
			_draw_building(host.world.buildings[ev.building_id])
		&"NodeHarvested", &"NodeStageChanged":
			_redraw_node_cell(ev.node_id)


## Node ids are never reused, so a missing id means the node was removed; the cell comes
## from the view's own record.
func _redraw_node_cell(node_id: int) -> void:
	var cell: Vector2i = _node_cells.get(node_id, Vector2i(-1, -1))
	_nodes.erase_cell(cell)
	_canopy.erase_cell(cell + Vector2i.UP)
	var n: ResourceNode = host.world.nodes.get(node_id)
	if n == null:
		_node_cells.erase(node_id)
	else:
		_draw_node(n)


func redraw() -> void:
	for layer: TileMapLayer in [_ground, _forest, _nodes, _buildings, _buildings_top, _canopy]:
		layer.clear()
	_node_cells.clear()
	var world := host.world
	_draw_terrain(world.map)
	for n: ResourceNode in world.nodes.values():
		_draw_node(n)
	for b: Building in world.buildings.values():
		_draw_building(b)


func _draw_terrain(map: MapData) -> void:
	for y in map.height:
		for x in map.width:
			var c := Vector2i(x, y)
			_ground.set_cell(c, TOWN, GROUND_ATLAS[map.get_terrain(c)])
			if map.is_forest(c):
				_forest.set_cell(c, TOWN, FOREST_ORIGIN + _forest_piece(map, c))


## 9-slice pick: open side on the left/top -> first column/row, right/bottom -> last.
func _forest_piece(map: MapData, c: Vector2i) -> Vector2i:
	var col := 1
	if not map.is_forest(c + Vector2i.LEFT):
		col = 0
	elif not map.is_forest(c + Vector2i.RIGHT):
		col = 2
	var row := 1
	if not map.is_forest(c + Vector2i.UP):
		row = 0
	elif not map.is_forest(c + Vector2i.DOWN):
		row = 2
	return Vector2i(col, row)


func _draw_node(n: ResourceNode) -> void:
	_node_cells[n.id] = n.cell
	var stage := n.stage_def()
	_nodes.set_cell(n.cell, stage.source, stage.atlas)
	if stage.top_atlas.x >= 0:
		_canopy.set_cell(n.cell + Vector2i.UP, stage.source, stage.top_atlas)


func _draw_building(b: Building) -> void:
	var def := b.def()
	for y in def.footprint.y:
		for x in def.footprint.x:
			var local := Vector2i(x, y)
			var atlas := def.stamp_at(local)
			if atlas.x >= 0:
				_buildings.set_cell(b.cell + local, def.stamp_source, atlas)
			var top := def.overlay_at(local)
			if top.x >= 0:
				_buildings_top.set_cell(b.cell + local, def.stamp_source, top)
