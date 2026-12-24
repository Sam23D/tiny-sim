class_name GoalsPanel
extends PanelContainer
## Goal steps (M13): the last finished step (green), then the current step: a picture of what
## to build, its title, where to find it in the UI ("Press B, Gathering tab, ..."), and a
## checklist ("Built 0/1", "Worker 0/1" for workplaces). The instruction follows the step:
## find it -> being built -> idle villagers take its open slots (M20 circles). "Step n of 12" below. A
## finished step flashes the title green for a second. After the last: "Hamlet founded".
## G (or the -/+ button, or a click on the collapsed panel) collapses it to its title row,
## "Goals (G) 3/12", and expands it again. Read-only.

const TILE := 16
const PREVIEW := 48
const HISTORY := 1
const FLASH_SECONDS := 1.0
## Villagers shown for the population step (Tiny Farm farmers).
const VILLAGERS: Array[Vector2i] = [Vector2i(0, 9), Vector2i(1, 9)]

@export var host: LocalHost

var _dirty := true
var _flash := 0.0
var _shown_step := -1
var collapsed := false
var _collapse: Button

@onready var _history: VBoxContainer = %History
@onready var _base: TileMapLayer = %PreviewBase
@onready var _top: TileMapLayer = %PreviewTop
@onready var _step_title: Label = %StepTitle
@onready var _where: Label = %Where
@onready var _built: Label = %Built
@onready var _worker: Label = %Worker
@onready var _count: Label = %StepCount
@onready var _title: Label = %Title


func _ready() -> void:
	host.event_emitted.connect(_on_event)
	_collapse = MenuChrome.add_collapse_button(_title, func() -> void: set_collapsed(not collapsed))
	gui_input.connect(func(event: InputEvent) -> void:
		var mb := event as InputEventMouseButton
		if collapsed and mb != null and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			set_collapsed(false)
			accept_event())
	for i in HISTORY:
		var done := Label.new()
		done.theme_type_variation = &"LabelGood"
		done.clip_text = true
		done.custom_minimum_size.x = 120
		_history.add_child(done)


func _on_event(ev: Dictionary) -> void:
	_dirty = true
	if ev.type == &"GoalCompleted":
		_flash = FLASH_SECONDS


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"toggle_goals"):
		visible = true
		set_collapsed(not collapsed)
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if _flash > 0.0:
		_flash -= delta
		_step_title.theme_type_variation = &"LabelGood" if _flash > 0.0 else &"Label"
	if not _dirty or host.world == null:
		return
	_dirty = false
	_refresh()


## Shrinks to the title row (top right stays put) or shows the step again.
func set_collapsed(on: bool) -> void:
	collapsed = on
	for child in $Box.get_children():
		(child as Control).visible = on == false or child == _title.get_parent()
	_collapse.text = "+" if on else "-"
	_collapse.tooltip_text = "Show goals (G)" if on else "Collapse (G)"
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if on else Control.CURSOR_ARROW
	_dirty = true
	MenuChrome.fit_collapsible.call_deferred(self, on, true, false)


## True while the "step done" flash shows (tests).
func flashing() -> bool:
	return _flash > 0.0


## Where storage comes from (M21): "Press B, Storage tab: Storage yard or Storage Shed."
static func yard_where_text() -> String:
	var tab := "Storage"
	for group: Array in BlueprintMenu.CATEGORIES:
		if group[0] == &"storage":
			tab = group[1]
	return "Press B, %s tab: %s or %s." % [tab, BlueprintMenu.YARD_NAME, Defs.building(&"storage_shed").display_name]


## Where a building is in the blueprint menu: "Press B, Gathering tab, Woodcutter's Lodge."
static func where_text(def: BuildingDef) -> String:
	var tab := "Other"
	for group: Array in BlueprintMenu.CATEGORIES:
		if group[0] == def.category:
			tab = group[1]
	return "Press B, %s tab, %s." % [tab, def.display_name]


func _refresh() -> void:
	var world := host.world
	var town := world.first_town()
	var steps: Array = GoalSystem.STEPS
	# Collapsed, the title keeps the progress: "Goals (G) 3/12" (or "Goals (G) done").
	_title.text = "Goals (G)"
	if collapsed:
		_title.text += " done" if town.goal_step >= steps.size() else " %d/%d" % [town.goal_step + 1, steps.size()]
	var labels := _history.get_children()
	for i in HISTORY:
		var idx := town.goal_step - HISTORY + i
		# Blank, not hidden: an empty label keeps its line, so the panel never changes height.
		(labels[i] as Label).text = (steps[idx] as Dictionary).title if idx >= 0 and idx < steps.size() else ""
	var step := GoalSystem.current(town)
	if step.is_empty():
		_step_title.text = "Hamlet founded"
		_where.text = "%d villagers. Keep growing!" % town.worker_ids.size()
		_set_check(_built, "", false)
		_set_check(_worker, "", false)
		_count.text = "All %d steps done" % steps.size()
		_show_villagers()
		return
	var target: int = step.target
	var have := mini(GoalSystem.progress(world, town, step), target)
	_step_title.text = step.title
	_step_title.tooltip_text = step.hint
	_count.text = "Step %d of %d" % [town.goal_step + 1, steps.size()]
	match step.kind:
		&"building":
			var def := Defs.building(step.def)
			var staff := GoalSystem.needs_worker(step)
			var staffed := GoalSystem.staffed(world, town, step) >= 1
			if have >= target and staff and not staffed:
				if GoalSystem.open_slots(world, town, step) == 0:
					_where.text = "Click it and open a slot: click a slashed circle."
				else:
					_where.text = "Idle villagers take its open slots. Click a circle to close or open one."
			elif have < target and _site_waiting(world, town, def.id):
				_where.text = "Villagers are building it. Free hands help."
			else:
				_where.text = where_text(def)
			_set_check(_built, "Built %d/%d" % [have, target], have >= target)
			_set_check(_worker, "Worker %d/1" % (1 if staffed else 0) if staff else "", staffed)
		&"harvested":
			_where.text = step.hint
			_set_check(_built, "Harvested %d/%d" % [have, target], have >= target)
			_set_check(_worker, "", false)
		&"storage_stacks":
			_where.text = yard_where_text()
			_set_check(_built, "Stacks %d/%d" % [have, target], have >= target)
			_set_check(_worker, "", false)
		&"house_mood":
			_where.text = step.hint
			_set_check(_built, "Mood %d/%d" % [have, target], have >= target)
			_set_check(_worker, "", false)
		_:
			_where.text = step.hint
			_set_check(_built, "Villagers %d/%d" % [have, target], have >= target)
			_set_check(_worker, "", false)
	if town.goal_step != _shown_step:
		_shown_step = town.goal_step
		if step.kind == &"building":
			_show_building(Defs.building(step.def))
		elif step.kind == &"population":
			_show_villagers()
		elif step.kind == &"storage_stacks":
			_show_yard()
		elif step.kind == &"house_mood":
			_show_building(Defs.building(&"house"))
		else:
			_show_fields()


func _set_check(label: Label, text: String, done: bool) -> void:
	label.text = text
	label.theme_type_variation = &"LabelGood" if done else &"Label"


## A blueprint of this def is waiting to be built.
static func _site_waiting(world: WorldState, town: Town, def_id: StringName) -> bool:
	for bid in town.building_ids:
		var b: Building = world.buildings[bid]
		if b.def_id == def_id and not b.is_complete():
			return true
	return false


## Four stocked squares (2x2) at 1x.
func _show_yard() -> void:
	_base.clear()
	_top.clear()
	var goods: Array[StringName] = [&"wood", &"carrot", &"stone", &"water"]
	for i in goods.size():
		var d := Defs.item(goods[i])
		_base.set_cell(Vector2i(i % 2, i / 2), d.stack_source, d.stack_atlas)
	_base.scale = Vector2.ONE
	_base.position = Vector2((PREVIEW - 2 * TILE) / 2.0, (PREVIEW - 2 * TILE) / 2.0).floor()


## The step's building at 1x, or ½ when it doesn't fit the 48 px box (coop, pastures).
func _show_building(def: BuildingDef) -> void:
	_base.clear()
	_top.clear()
	StampPainter.paint(_base, def, Vector2i.ZERO, _top)
	var px := Vector2(def.footprint * TILE)
	var s := 1.0 if px.x <= PREVIEW and px.y <= PREVIEW else 0.5
	for layer: TileMapLayer in [_base, _top]:
		layer.scale = Vector2(s, s)
		layer.position = ((Vector2(PREVIEW, PREVIEW) - px * s) / 2.0).floor()
	var pen := def.get_component(AnimalPenComponent) as AnimalPenComponent
	if pen != null:  # an empty fence doesn't say "chickens": one animal inside, at 1x
		var animal := Defs.animal(pen.animal)
		_top.clear()
		_top.scale = Vector2.ONE
		_top.set_cell(Vector2i.ZERO, animal.atlas_source, animal.atlas)
		_top.position = Vector2((PREVIEW - TILE) / 2.0, (PREVIEW - TILE) / 2.0 + 2).floor()


func _show_villagers() -> void:
	_base.clear()
	_top.clear()
	for i in VILLAGERS.size():
		_base.set_cell(Vector2i(i, 0), 1, VILLAGERS[i])
	_base.scale = Vector2.ONE
	_base.position = Vector2((PREVIEW - VILLAGERS.size() * TILE) / 2.0, (PREVIEW - TILE) / 2.0).floor()


## Harvest step: a 2x2 patch of ripe carrots (Tiny Farm row 0, col 6).
func _show_fields() -> void:
	_base.clear()
	_top.clear()
	for y in 2:
		for x in 2:
			_base.set_cell(Vector2i(x, y), 1, Vector2i(6, 0))
	_base.scale = Vector2.ONE
	_base.position = Vector2(8, 8)
