class_name ToolController
extends Node2D
## Mouse tools over the world: select (buildings, workers, storage squares), place a blueprint,
## paint/erase fields, paint/erase storage yards (M16), plan walkways, demolish, move a hut (M19).
## Sends commands only; draws its own previews (ghost stamp, validity, radius, drag rect).

enum Mode { SELECT, PLACE, FIELD, DEMOLISH, PATH, STORAGE, MOVE }

signal mode_changed(mode: Mode, def_id: StringName)
## A building or a storage square was selected or cleared (selected_id / selected_square).
signal selection_changed(building_id: int)
signal worker_selected(worker_id: int)

const TILE := 16
const OK_COLOR := Color(0.4, 1, 0.4, 0.25)
const BAD_COLOR := Color(1, 0.3, 0.3, 0.35)
const RING_COLOR := Color(1, 1, 1, 0.55)
const SELECT_COLOR := Color(1, 0.85, 0.3, 0.9)
const PLAN_COLOR := Color(1, 1, 1, 0.5)

@export var host: LocalHost

var mode: Mode = Mode.SELECT
var def_id: StringName = &""
var selected_id: int = -1
var selected_worker_id: int = -1
## Storage square shown in the building panel (M16); NO_CELL when none.
var selected_square: Vector2i = Storage.NO_CELL
## The building being moved in MOVE mode (M19), -1 otherwise.
var move_id: int = -1
## MOVE: is the hovered spot valid (the hint line names the problem when not).
var _move_ok := false
## Why the current hover is invalid (PLACE/FIELD/DEMOLISH), for the hint line.
var hint: String = ""
var _hover := Vector2i.ZERO
var _drag_start: Variant = null  # Vector2i while painting fields or walkways
var _drag_erase := false
var _route_key := []  # cache for path_cells(): the routed drag doesn't re-run A* every frame
var _route: Array[Vector2i] = []

@onready var _ghost: TileMapLayer = $Ghost


func _ready() -> void:
	host.event_emitted.connect(_on_event)


func set_mode(new_mode: Mode, new_def: StringName = &"") -> void:
	if new_mode == mode and new_def == def_id and new_mode != Mode.SELECT:
		new_mode = Mode.SELECT  # pressing the active tool again turns it off
		new_def = &""
	mode = new_mode
	def_id = new_def
	if mode != Mode.MOVE:
		move_id = -1
	_drag_start = null
	_refresh_ghost()
	mode_changed.emit(mode, def_id)


## Move mode for a movable building (the panel's Move button, or M with it selected): its ghost
## and work circle follow the mouse; LMB moves it there, Esc / RMB cancel. False if it can't move.
func start_move(building_id: int) -> bool:
	var b: Building = host.world.buildings.get(building_id)
	if b == null or not b.def().movable or b.id == (host.world.towns[b.town_id] as Town).hub_id:
		return false
	if mode == Mode.MOVE and move_id == building_id:
		set_mode(Mode.SELECT)  # M again turns it off
		return false
	if mode != Mode.SELECT:
		set_mode(Mode.SELECT)  # leaving another tool (or another hut's move)
	select(building_id)
	move_id = building_id
	set_mode(Mode.MOVE, b.def_id)
	return true


func select(building_id: int) -> void:
	if building_id >= 0 and selected_worker_id >= 0:
		select_worker(-1)
	selected_id = building_id
	selected_square = Storage.NO_CELL
	selection_changed.emit(selected_id)


## Shows a storage square (and its yard) in the building panel.
func select_square(cell: Vector2i) -> void:
	if selected_worker_id >= 0:
		select_worker(-1)
	selected_id = -1
	selected_square = cell
	selection_changed.emit(-1)


func select_worker(worker_id: int) -> void:
	if worker_id >= 0 and (selected_id >= 0 or selected_square != Storage.NO_CELL):
		select(-1)
	selected_worker_id = worker_id
	worker_selected.emit(worker_id)


func _on_event(ev: Dictionary) -> void:
	match ev.type:
		&"BlueprintCancelled", &"BuildingDemolished":
			if ev.building_id == move_id:
				set_mode(Mode.SELECT)
			if ev.building_id == selected_id:
				select(-1)
		&"BuildingMoved", &"BuildingCompleted":  # a blueprint finished mid-move: re-check the spot
			if ev.building_id == move_id:
				_refresh_ghost()
		&"WorldCreated", &"WorldLoaded":
			select(-1)
			select_worker(-1)
		&"WorkerLeft":
			if ev.worker_id == selected_worker_id:
				select_worker(-1)
		&"StorageErased":
			if (ev.cells as Array).has(selected_square):
				select(-1)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var cell := _event_cell(event as InputEventMouse)
		if cell != _hover:
			_hover = cell
			_refresh_ghost()
	elif event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		var mb := event as InputEventMouseButton
		_hover = _event_cell(mb)
		_refresh_ghost()
		if mb.pressed:
			_on_left_press(mb)
		elif (mode == Mode.FIELD or mode == Mode.STORAGE) and _drag_start != null:
			_finish_field_drag()
		elif mode == Mode.PATH and _drag_start != null:
			_finish_path_drag(mb.shift_pressed)
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_RIGHT \
			and event.pressed:
		_cancel()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed(&"tool_field"):
		set_mode(Mode.FIELD)
	elif event.is_action_pressed(&"tool_storage"):
		set_mode(Mode.STORAGE)
	elif event.is_action_pressed(&"tool_demolish"):
		set_mode(Mode.DEMOLISH)
	elif event.is_action_pressed(&"tool_move"):
		if mode == Mode.MOVE:
			set_mode(Mode.SELECT)
		elif selected_id >= 0:
			start_move(selected_id)
	elif event.is_action_pressed(&"tool_cancel"):
		_cancel()


func _on_left_press(mb: InputEventMouseButton) -> void:
	match mode:
		Mode.SELECT:
			var wid := _worker_near(_event_world_pos(mb))
			if wid >= 0:
				select_worker(wid)
			elif not host.world.building_at.has(_hover) and host.world.storage.has(_hover):
				select_square(_hover)
			else:
				select(host.world.building_at.get(_hover, -1))
		Mode.PLACE:
			host.submit({type = &"PlaceBuilding", def_id = def_id, cell = _place_cell()})
			if not mb.shift_pressed:
				set_mode(Mode.SELECT)
		Mode.FIELD, Mode.PATH, Mode.STORAGE:
			_drag_start = _hover
			_drag_erase = mb.ctrl_pressed
		Mode.MOVE:
			if _move_ok:
				var id := move_id
				host.submit({type = &"MoveBuilding", building_id = id, cell = _place_cell()})
				set_mode(Mode.SELECT)
				select(id)
		Mode.DEMOLISH:
			var b: Building = host.world.buildings.get(host.world.building_at.get(_hover, -1))
			if b != null:
				host.submit({type = &"Demolish" if b.is_complete() else &"CancelBuilding", building_id = b.id})
			elif host.world.walkways.has(_hover):
				host.submit({type = &"RemoveWalkway", cells = [_hover]})
			elif host.world.storage.has(_hover):  # a yard square: its goods drop as a pile (M21)
				host.submit({type = &"EraseStorage", cells = [_hover]})


func _cancel() -> void:
	if mode != Mode.SELECT:
		set_mode(Mode.SELECT)
	elif selected_worker_id >= 0:
		select_worker(-1)
	else:
		select(-1)


## Nearest visible worker within half a tile of `pos` (world pixels), or -1.
func _worker_near(pos: Vector2) -> int:
	var best := -1
	var best_d := TILE * 0.75
	for w: Worker in host.world.workers.values():
		if SleepSystem.is_indoors(w):
			continue
		var d := pos.distance_to(Vector2(w.cell * TILE) + Vector2(TILE, TILE) / 2.0)
		if d < best_d:
			best = w.id
			best_d = d
	return best


func _finish_field_drag() -> void:
	var cells: Array[Vector2i] = []
	var r := _drag_rect()
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			cells.append(Vector2i(x, y))
	if mode == Mode.STORAGE:
		host.submit({type = &"EraseStorage" if _drag_erase else &"PaintStorage", cells = cells})
	else:
		host.submit({type = &"EraseField" if _drag_erase else &"PaintField", cells = cells})
	_drag_start = null
	_refresh_ghost()


func _finish_path_drag(vertical_first: bool) -> void:
	host.submit({type = &"RemoveWalkway" if _drag_erase else &"PlanWalkway", def_id = def_id,
		cells = path_cells(_drag_start, _hover, vertical_first)})
	_drag_start = null
	_refresh_ghost()


## Cells a PATH drag from `a` to `b` covers. Painting routes around trees, rocks, buildings,
## fields and forest (WalkwayRouter: shortest, then straightest; Shift bends vertical-first)
## and falls back to the plain L-line when there's no way through. Erasing (Ctrl) always uses
## the L-line, so it removes exactly what was dragged over.
func path_cells(a: Vector2i, b: Vector2i, vertical_first: bool) -> Array[Vector2i]:
	if _drag_erase:
		return path_line(a, b, vertical_first)
	var key := [a, b, vertical_first, def_id, host.world.tick, host.world.walkways.size()]
	if key != _route_key:
		_route_key = key
		_route = WalkwayRouter.route(host.world, def_id, a, b, vertical_first)
		if _route.is_empty():
			_route = path_line(a, b, vertical_first)
	return _route


## Cells of an L-shaped line from `a` to `b`: along x first, then y (or y first when
## `vertical_first`, Shift while dragging). Includes both ends.
static func path_line(a: Vector2i, b: Vector2i, vertical_first: bool = false) -> Array[Vector2i]:
	var out: Array[Vector2i] = [a]
	var c := a
	var legs := [Vector2i(signi(b.x - a.x), 0), Vector2i(0, signi(b.y - a.y))]
	if vertical_first:
		legs.reverse()
	for step: Vector2i in legs:
		if step == Vector2i.ZERO:
			continue
		while (step.x != 0 and c.x != b.x) or (step.y != 0 and c.y != b.y):
			c += step
			out.append(c)
	return out


func _drag_cells() -> Array[Vector2i]:
	var a: Vector2i = _drag_start if _drag_start != null else _hover
	return path_cells(a, _hover, Input.is_key_pressed(KEY_SHIFT))


func _drag_rect() -> Rect2i:
	var a: Vector2i = _drag_start if _drag_start != null else _hover
	var lo := Vector2i(mini(a.x, _hover.x), mini(a.y, _hover.y))
	var hi := Vector2i(maxi(a.x, _hover.x), maxi(a.y, _hover.y))
	return Rect2i(lo, hi - lo + Vector2i.ONE)


## World cell under a mouse event (event positions are in viewport coordinates).
func _event_cell(event: InputEventMouse) -> Vector2i:
	return Vector2i((_event_world_pos(event) / TILE).floor())


func _event_world_pos(event: InputEventMouse) -> Vector2:
	return get_canvas_transform().affine_inverse() * event.position


## Footprint top-left so the mouse sits on the footprint's middle.
func _place_cell() -> Vector2i:
	return _hover - Defs.building(def_id).footprint / 2


func _refresh_ghost() -> void:
	_ghost.clear()
	hint = ""
	_move_ok = false
	if mode == Mode.PLACE:
		var def := Defs.building(def_id)
		var origin := _place_cell()
		StampPainter.paint(_ghost, def, origin)
		var err := BuildingCommands.blueprint_error(host.world, def, origin, host.world.first_town())
		hint = _reason_text(err)
	elif mode == Mode.MOVE:
		var b: Building = host.world.buildings.get(move_id)
		if b == null:
			return
		var origin := _place_cell()
		StampPainter.paint(_ghost, b.def(), origin)
		var err := BuildingCommands.move_error(host.world, b, origin)
		_move_ok = err == &""
		hint = move_hint(b, err)
	elif mode == Mode.FIELD:
		hint = "Drag to paint fields near a farmhouse (Ctrl+drag erases)"
	elif mode == Mode.STORAGE:
		var cells: Array[Vector2i] = []
		if _drag_start != null:
			cells = _drag_cells_rect()
		hint = storage_hint(host.world, cells, _drag_erase)
	elif mode == Mode.DEMOLISH:
		hint = "Click a building, walkway or storage square to remove it (blueprints are cancelled)"
	elif mode == Mode.PATH:
		var cells: Array[Vector2i] = []
		if _drag_start != null:
			cells = _drag_cells()
		if not _drag_erase:  # only new tiles cost labour and stone; reused walkways are free
			cells = cells.filter(func(c: Vector2i) -> bool: return WalkwayCommands.plan_error(host.world, def_id, c) == &"")
		hint = path_hint(Defs.walkway(def_id), cells, _drag_erase)


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	var world := host.world
	if world == null:
		return
	for b: Building in world.buildings.values():
		if not b.is_complete():
			_draw_progress(world, b)
	# Planned walkway tiles get a faint outline: a cobble ghost alone is hard to see.
	for wk: Walkway in world.walkways.values():
		if not wk.built:
			draw_rect(_cells_rect(wk.cell, Vector2i.ONE).grow(-1), PLAN_COLOR, false, 1.0)
	if world.storage.has(selected_square):
		draw_rect(_cells_rect(selected_square, Vector2i.ONE), SELECT_COLOR, false, 1.0)
	if selected_id >= 0 and world.buildings.has(selected_id):
		var b: Building = world.buildings[selected_id]
		draw_rect(_cells_rect(b.cell, b.def().footprint), SELECT_COLOR, false, 1.0)
		_draw_radius(b.def(), b.center())
	match mode:
		Mode.PLACE:
			var def := Defs.building(def_id)
			var origin := _place_cell()
			draw_rect(_cells_rect(origin, def.footprint), OK_COLOR if hint == "" else BAD_COLOR, true)
			_draw_radius(def, Vector2(origin) + Vector2(def.footprint - Vector2i.ONE) / 2.0)
		Mode.MOVE:
			var def := Defs.building(def_id)
			var origin := _place_cell()
			draw_rect(_cells_rect(origin, def.footprint), OK_COLOR if _move_ok else BAD_COLOR, true)
			_draw_radius(def, Vector2(origin) + Vector2(def.footprint - Vector2i.ONE) / 2.0)
		Mode.FIELD:
			for b: Building in world.buildings.values():
				if b.def().get_component(FarmComponent) != null:
					_draw_radius(b.def(), b.center())
			var r := _drag_rect()
			draw_rect(Rect2(Vector2(r.position * TILE), Vector2(r.size * TILE)), BAD_COLOR if _drag_erase else OK_COLOR, true)
		Mode.STORAGE:
			var r := _drag_rect()
			if _drag_erase:
				draw_rect(Rect2(Vector2(r.position * TILE), Vector2(r.size * TILE)), BAD_COLOR, true)
			else:
				for y in range(r.position.y, r.end.y):
					for x in range(r.position.x, r.end.x):
						var c := Vector2i(x, y)
						var ok := Storage.can_paint(world, c) or world.storage.has(c)
						draw_rect(_cells_rect(c, Vector2i.ONE), OK_COLOR if ok else BAD_COLOR, true)
		Mode.DEMOLISH:
			var b: Building = world.buildings.get(world.building_at.get(_hover, -1))
			if b != null and b.id != world.towns[b.town_id].hub_id:
				draw_rect(_cells_rect(b.cell, b.def().footprint), BAD_COLOR, true)
			elif b == null and (world.walkways.has(_hover) or world.storage.has(_hover)):
				draw_rect(_cells_rect(_hover, Vector2i.ONE), BAD_COLOR, true)
		Mode.PATH:
			var cells: Array[Vector2i] = [_hover]
			if _drag_start != null:
				cells = _drag_cells()
			for c in cells:
				var ok := _drag_erase or WalkwayRouter.passable(world, def_id, c)
				draw_rect(_cells_rect(c, Vector2i.ONE), BAD_COLOR if _drag_erase or not ok else OK_COLOR, true)


## Thin bar under a blueprint: first half = materials delivered, second half = labour.
func _draw_progress(_world: WorldState, b: Building) -> void:
	var def := b.def()
	var need := 0
	var have := 0
	for item: StringName in def.cost:
		need += def.cost[item]
		have += b.delivered.get(item, 0)
	var p := 0.5 * (float(have) / maxf(need, 1)) + 0.5 * (float(b.work_done) / maxf(def.build_work, 1))
	var rect := Rect2(Vector2(b.cell.x * TILE + 2, (b.cell.y + def.footprint.y) * TILE - 3), Vector2(def.footprint.x * TILE - 4, 2))
	draw_rect(rect, Color(0, 0, 0, 0.6), true)
	draw_rect(Rect2(rect.position, Vector2(rect.size.x * p, rect.size.y)), Color(0.99, 0.75, 0.33), true)


func _draw_radius(def: BuildingDef, center_cell: Vector2) -> void:
	var radius := 0
	var gather := def.get_component(GatherComponent) as GatherComponent
	var farm := def.get_component(FarmComponent) as FarmComponent
	if gather != null:
		radius = gather.radius
	elif farm != null:
		radius = farm.radius
	if radius > 0:
		draw_arc((center_cell + Vector2(0.5, 0.5)) * TILE, (radius + 0.5) * TILE, 0, TAU, 48, RING_COLOR, 1.0)


func _cells_rect(origin: Vector2i, size: Vector2i) -> Rect2:
	return Rect2(Vector2(origin * TILE), Vector2(size * TILE))


## Cells inside the current drag rectangle.
func _drag_cells_rect() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var r := _drag_rect()
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			out.append(Vector2i(x, y))
	return out


## Bottom-bar hint for STORAGE mode: "Storage yard: 12 new squares, holds 120" while dragging.
static func storage_hint(world: WorldState, cells: Array[Vector2i], erasing: bool) -> String:
	if erasing:
		var n := cells.filter(func(c: Vector2i) -> bool: return world.storage.has(c)).size()
		return "Erase storage: %d square%s (goods are left on the ground)" % [n, "" if n == 1 else "s"]
	if cells.is_empty():
		return "Storage yard: drag to paint squares, each holds 10 of one good (Ctrl+drag erases)"
	var n := cells.filter(func(c: Vector2i) -> bool: return Storage.can_paint(world, c)).size()
	return "Storage yard: %d new square%s, holds %d" % [n, "" if n == 1 else "s", n * StorageSquare.CAP]


## Bottom-bar hint for PATH mode: "Stone road: 7 tiles, 7 stone" while dragging.
static func path_hint(def: WalkwayDef, cells: Array[Vector2i], erasing: bool) -> String:
	if erasing:
		return "Erase walkways: %d tiles" % cells.size()
	if cells.is_empty():
		return "%s: drag to lay a path (Shift bends the other way, Ctrl erases)" % def.display_name
	var parts := PackedStringArray(["%s: %d tile%s" % [def.display_name, cells.size(), "" if cells.size() == 1 else "s"]])
	for item: StringName in def.cost:
		parts.append("%d %s" % [int(def.cost[item]) * cells.size(), Defs.item(item).display_name.to_lower()])
	return ", ".join(parts)


## Bottom-bar hint in MOVE mode: what clicking does here, or why it can't.
static func move_hint(b: Building, err: StringName) -> String:
	match err:
		&"":
			return "Click to move the %s here (Esc cancels)" % b.def().display_name
		&"same_cell":
			return "Move the %s: click a new spot (Esc cancels)" % b.def().display_name
		&"needs_clear":
			return "Trees, rocks or bushes in the way: a built hut needs clear ground"
	return _reason_text(err)


static func _reason_text(reason: StringName) -> String:
	match reason:
		&"":
			return ""
		&"cant_afford":
			return "Not enough materials"
		&"blocked":
			return "Blocked"
		&"door_blocked":
			return "Door is blocked"
		&"blocks_door":
			return "Would block a door"
		&"seals_door":
			return "Would wall in a doorway"
		&"on_field":
			return "On a field"
		&"on_storage":
			return "On a storage square"
	return String(reason)
