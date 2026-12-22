class_name GoalsPanel
extends PanelContainer
## Goal steps (M13): the current step with a picture of what to build, its hint and progress,
## a Build shortcut, "Step n of 12", and the last finished step above it (green). A
## finished step flashes the title green for a second. After the last step: "Hamlet founded".
## G toggles. Reads state; Build only opens the blueprint menu or starts placing.

const TILE := 16
const PREVIEW := 48
const HISTORY := 1
const FLASH_SECONDS := 1.0
## Villagers shown for the population step (Tiny Farm farmers).
const VILLAGERS: Array[Vector2i] = [Vector2i(0, 9), Vector2i(1, 9)]

@export var host: LocalHost
@export var tools: ToolController
@export var menu: BlueprintMenu

var _dirty := true
var _flash := 0.0
var _shown_step := -1

@onready var _history: VBoxContainer = %History
@onready var _preview: Control = %Preview
@onready var _base: TileMapLayer = %PreviewBase
@onready var _top: TileMapLayer = %PreviewTop
@onready var _step_title: Label = %StepTitle
@onready var _hint: Label = %Hint
@onready var _progress: Label = %Progress
@onready var _build: Button = %Build
@onready var _count: Label = %StepCount


func _ready() -> void:
	host.event_emitted.connect(_on_event)
	_build.pressed.connect(_on_build)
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
		visible = not visible
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if _flash > 0.0:
		_flash -= delta
		_step_title.theme_type_variation = &"LabelGood" if _flash > 0.0 else &"Label"
	if not _dirty or host.world == null:
		return
	_dirty = false
	_refresh()


## True while the "step done" flash shows (tests).
func flashing() -> bool:
	return _flash > 0.0


func _refresh() -> void:
	var world := host.world
	var town := world.first_town()
	var steps: Array = GoalSystem.STEPS
	var labels := _history.get_children()
	for i in HISTORY:
		var idx := town.goal_step - HISTORY + i
		# Blank, not hidden: an empty label keeps its line, so the panel never changes height.
		(labels[i] as Label).text = (steps[idx] as Dictionary).title if idx >= 0 and idx < steps.size() else ""
	var step := GoalSystem.current(town)
	if step.is_empty():
		_step_title.text = "Hamlet founded"
		_hint.text = "%d villagers. Keep growing!" % town.worker_ids.size()
		_progress.text = ""
		_build.visible = false
		_count.text = "All %d steps done" % steps.size()
		_show_villagers()
		return
	var target: int = step.target
	_step_title.text = step.title
	_hint.text = step.hint
	_progress.text = "%d/%d" % [mini(GoalSystem.progress(world, town, step), target), target]
	_count.text = "Step %d of %d" % [town.goal_step + 1, steps.size()]
	_build.visible = step.kind == &"building"
	if town.goal_step != _shown_step:
		_shown_step = town.goal_step
		if step.kind == &"building":
			_show_building(Defs.building(step.def))
		elif step.kind == &"population":
			_show_villagers()
		else:
			_show_fields()


## The step's building at 1x, or ½ when it doesn't fit the 48 px box (coop, storehouse).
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


func _on_build() -> void:
	var step := GoalSystem.current(host.world.first_town())
	if step.is_empty() or step.kind != &"building":
		return
	var def := Defs.building(step.def)
	if host.world.first_town().can_afford(def.cost):
		tools.set_mode(ToolController.Mode.PLACE, def.id)
		menu.close()
	else:
		menu.open()
		menu.select_tab(def.category)
		menu.row_button(def.id).mouse_entered.emit()  # preview it, with what's missing
