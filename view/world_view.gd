class_name WorldView
extends Node2D
## Draws terrain, forest border, walkways, resource nodes, piles, blueprints and buildings from
## WorldState. Read-only: redraws from state on events, never writes to the sim.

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

## Ids are never reused and removed entities are gone from state when their event arrives,
## so the view remembers where it drew things.
var _node_cells: Dictionary = {}      # node id -> cell
var _building_cells: Dictionary = {}  # building id -> Array[Vector2i]

@onready var _ground: TileMapLayer = $Ground
@onready var _forest: TileMapLayer = $Forest
@onready var _walkways: TileMapLayer = $Walkways
@onready var _walkway_plans: TileMapLayer = $WalkwayPlans
@onready var _nodes: TileMapLayer = $Nodes
@onready var _piles: TileMapLayer = $Piles
@onready var _blueprints: TileMapLayer = $Blueprints
@onready var _buildings: TileMapLayer = $Buildings
@onready var _buildings_top: TileMapLayer = $BuildingsTop
@onready var _canopy: TileMapLayer = $Canopy


func _ready() -> void:
	host.event_emitted.connect(_on_event)


func _on_event(ev: Dictionary) -> void:
	match ev.type:
		&"WorldCreated", &"WorldLoaded":
			redraw()
		&"BuildingPlaced":
			_draw_building(host.world.buildings[ev.building_id])
		&"BlueprintPlaced":
			_draw_blueprint(host.world.buildings[ev.building_id])
		&"BuildingCompleted":
			_erase_building(ev.building_id)
			_draw_building(host.world.buildings[ev.building_id])
		&"BlueprintCancelled", &"BuildingDemolished":
			_erase_building(ev.building_id)
		&"BuildingMoved":  # M19
			_erase_building(ev.building_id)
			var b: Building = host.world.buildings[ev.building_id]
			if b.is_complete():
				_draw_building(b)
			else:
				_draw_blueprint(b)
		&"NodeHarvested", &"NodeStageChanged":
			_redraw_node_cell(ev.node_id)
		&"PileDropped", &"ItemsDropped", &"ItemsPickedUp":
			_redraw_pile(ev.cell)
		&"WalkwayPlanned", &"WalkwayRemoved":
			for c: Vector2i in ev.cells:
				_redraw_walkway(c)
		&"WalkwayBuilt":
			_redraw_walkway(ev.cell)


func redraw() -> void:
	for layer: TileMapLayer in [_ground, _forest, _walkways, _walkway_plans, _nodes, _piles, _blueprints, _buildings,
			_buildings_top, _canopy]:
		layer.clear()
	_node_cells.clear()
	_building_cells.clear()
	var world := host.world
	_draw_terrain(world.map)
	for n: ResourceNode in world.nodes.values():
		_draw_node(n)
	for b: Building in world.buildings.values():
		if b.is_complete():
			_draw_building(b)
		else:
			_draw_blueprint(b)
	for cell: Vector2i in world.piles:
		_redraw_pile(cell)
	for cell: Vector2i in world.walkways:
		_redraw_walkway(cell)


## Built walkways on their own layer; planned ones as a faded ghost. An upgrade plan (dirt ->
## stone) replaces the dirt cell, so it shows as a stone ghost until the stone is laid.
func _redraw_walkway(cell: Vector2i) -> void:
	_walkways.erase_cell(cell)
	_walkway_plans.erase_cell(cell)
	var wk: Walkway = host.world.walkways.get(cell)
	if wk == null:
		return
	var def := wk.def()
	(_walkways if wk.built else _walkway_plans).set_cell(cell, def.atlas_source, def.atlas)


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


func _redraw_node_cell(node_id: int) -> void:
	var cell: Vector2i = _node_cells.get(node_id, Vector2i(-1, -1))
	_nodes.erase_cell(cell)
	_canopy.erase_cell(cell + Vector2i.UP)
	var n: ResourceNode = host.world.nodes.get(node_id)
	if n == null:
		_node_cells.erase(node_id)
	else:
		_draw_node(n)


func _draw_building(b: Building) -> void:
	_stamp(b, _buildings, _buildings_top)


func _draw_blueprint(b: Building) -> void:
	_stamp(b, _blueprints, null)


func _stamp(b: Building, layer: TileMapLayer, top_layer: TileMapLayer) -> void:
	var def := b.def()
	_building_cells[b.id] = b.cells()
	for y in def.footprint.y:
		for x in def.footprint.x:
			var local := Vector2i(x, y)
			var atlas := def.stamp_at(local)
			if atlas.x >= 0:
				layer.set_cell(b.cell + local, def.stamp_source, atlas)
			var top := def.overlay_at(local)
			if top.x >= 0 and top_layer != null:
				top_layer.set_cell(b.cell + local, def.stamp_source, top)


func _erase_building(building_id: int) -> void:
	for c: Vector2i in _building_cells.get(building_id, []):
		_blueprints.erase_cell(c)
		_buildings.erase_cell(c)
		_buildings_top.erase_cell(c)
	_building_cells.erase(building_id)


func _redraw_pile(cell: Vector2i) -> void:
	var pile: Pile = host.world.piles.get(cell)
	if pile == null:
		_piles.erase_cell(cell)
		return
	var item := Defs.item(pile.first_item())
	_piles.set_cell(cell, item.icon_source, item.icon_atlas)
