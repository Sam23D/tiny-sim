class_name BlueprintMenu
extends PanelContainer
## Blueprint menu: category tabs over a list of that category's buildable defs, with a 1x
## preview of the hovered building. Centred on screen; its size never changes (fixed preview
## column, wrapping labels with reserved lines). Clicking a row starts placing it and closes the menu.
## Opened by the Build button on the bottom bar or B; ×, Esc, right-click or a click outside
## closes it. Tab and
## Shift+Tab cycle categories; opening while placing jumps to that blueprint's category.
## Rows come from Defs.buildable_buildings(), so new defs show up without UI changes. The Paths
## tab lists Defs.walkway_list(); picking one starts drawing walkways (M10). The Storage tab
## holds the Storage yard row, which starts painting storage squares (M16).

## [category id, header] in display order. Unknown categories go under "Other" at the end.
const CATEGORIES := [
	[&"housing", "Housing"], [&"water", "Water"], [&"gathering", "Gathering"], [&"farming", "Farming"],
	[&"storage", "Storage"], [&"ranching", "Ranching"],
]
const TILE := 16
## Fixed cost column so every row button has the same width (two icon chips fit).
const COST_WIDTH := 72.0
## Row id of the storage yard tool (not a building def).
const YARD_ID := &"storage_yard"
const YARD_NAME := "Storage yard"
const YARD_DESC := "Paint squares where villagers keep goods. Each square holds 10 of one good."
## Goods shown on the preview strip.
const YARD_PREVIEW: Array[StringName] = [&"wood", &"carrot", &"water"]

@export var host: LocalHost
@export var tools: ToolController

var _rows: Dictionary = {}  # def id -> {button: Button, cost: HBoxContainer of item chips}
var _path_rows: Dictionary = {}  # walkway def id -> Button
var _shown: BuildingDef
var _shown_path: WalkwayDef
var _yard_row: Button
var _group := ButtonGroup.new()
var _tab_group := ButtonGroup.new()
var _sections: Dictionary = {}  # tab id -> VBoxContainer of its rows
var _tab_buttons: Dictionary = {}  # tab id -> Button
var _tab_order: Array[StringName] = []
var _tab_of: Dictionary = {}  # building/walkway def id -> tab id
## Selected tab (kept between openings).
var current_tab: StringName = &""

@onready var _tabs: HBoxContainer = %Tabs
@onready var _list: VBoxContainer = %List
@onready var _scroll: ScrollContainer = %Scroll
@onready var _stamp: Control = %Stamp
@onready var _base: TileMapLayer = %StampBase
@onready var _top: TileMapLayer = %StampTop
@onready var _name: Label = %Name
@onready var _desc: Label = %Desc
@onready var _facts: Label = %Facts
@onready var _cost: HBoxContainer = %Cost
@onready var _missing: Label = %Missing


func _ready() -> void:
	_group.allow_unpress = true
	var defs := Defs.buildable_buildings()
	# Fixed preview box sized for the largest stamp, so hovering never resizes the panel.
	var biggest := Vector2i.ZERO
	for d in defs:
		biggest = biggest.max(d.footprint)
	_stamp.custom_minimum_size = Vector2(maxf(_stamp.custom_minimum_size.x, biggest.x * TILE), biggest.y * TILE)
	var groups := CATEGORIES.duplicate()
	groups.append([&"", "Other"])
	var known := CATEGORIES.map(func(c: Array) -> StringName: return c[0])
	for group: Array in groups:
		var in_group := defs.filter(func(d: BuildingDef) -> bool:
			return d.category == group[0] if group[0] != &"" else not known.has(d.category))
		if in_group.is_empty() and group[0] != &"storage":
			continue
		var tab_id: StringName = group[0] if group[0] != &"" else &"other"
		var section := _add_tab(tab_id, group[1])
		if tab_id == &"storage":
			_add_yard_row(section)
			_tab_of[YARD_ID] = tab_id
		for d: BuildingDef in in_group:
			_add_row(d, section)
			_tab_of[d.id] = tab_id
	var paths := Defs.walkway_list()
	if not paths.is_empty():
		var section := _add_tab(&"paths", "Paths")
		for d in paths:
			_add_path_row(d, section)
			_tab_of[d.id] = &"paths"
	if not _tab_order.is_empty():
		select_tab(_tab_order[0])
	tools.mode_changed.connect(_on_mode_changed)
	MenuChrome.add_close_button($Box/Title, close)


func toggle() -> void:
	if visible:
		close()
	else:
		open()


func open() -> void:
	if tools.mode in [ToolController.Mode.PLACE, ToolController.Mode.PATH] and _tab_of.has(tools.def_id):
		select_tab(_tab_of[tools.def_id])
	elif tools.mode == ToolController.Mode.STORAGE:
		select_tab(_tab_of[YARD_ID])
	visible = true
	_refresh_rows()


## Shows only `tab_id`'s rows and previews its first entry.
func select_tab(tab_id: StringName) -> void:
	if not _sections.has(tab_id):
		return
	current_tab = tab_id
	for id: StringName in _sections:
		(_sections[id] as Control).visible = id == tab_id
		(_tab_buttons[id] as Button).set_pressed_no_signal(id == tab_id)
	_scroll.scroll_vertical = 0
	var first: StringName = &""
	for def_id: StringName in _tab_of:
		if _tab_of[def_id] == tab_id:
			first = def_id
			break
	if first == YARD_ID:
		_show_yard()
	elif Defs.walkways.has(first):
		_show_path(Defs.walkway(first))
	elif first != &"":
		_show(Defs.building(first))


## Next (or previous) tab, wrapping around.
func cycle_tab(step: int) -> void:
	if _tab_order.is_empty():
		return
	var i := maxi(_tab_order.find(current_tab), 0)
	select_tab(_tab_order[posmod(i + step, _tab_order.size())])


## Tab buttons for tests and tools: tab id -> Button.
func tab_button(tab_id: StringName) -> Button:
	return _tab_buttons.get(tab_id)


func tab_ids() -> Array[StringName]:
	return _tab_order.duplicate()


func close() -> void:
	visible = false


## Row buttons for tests and tools: building or walkway def id -> Button.
func row_button(def_id: StringName) -> Button:
	if _rows.has(def_id):
		return _rows[def_id].button
	if def_id == YARD_ID:
		return _yard_row
	return _path_rows.get(def_id)


## A press outside closes the menu. On the map it's swallowed (it only dismisses); on other
## UI (a tool button, the top bar) it still goes through.
func _input(event: InputEvent) -> void:
	if MenuChrome.is_outside_press(self, event, &"opens_blueprints"):
		close()
		if get_viewport().gui_get_hovered_control() == null:
			get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"tool_build"):
		toggle()
		get_viewport().set_input_as_handled()
	elif visible and event is InputEventKey and event.pressed and (event as InputEventKey).keycode == KEY_TAB:
		cycle_tab(-1 if (event as InputEventKey).shift_pressed else 1)
		get_viewport().set_input_as_handled()
	elif visible and (event.is_action_pressed(&"tool_cancel") or (event is InputEventMouseButton
			and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_RIGHT and event.pressed)):
		close()
		get_viewport().set_input_as_handled()


func _process(_delta: float) -> void:
	if visible:
		_refresh_rows()


func _add_tab(tab_id: StringName, label: String) -> VBoxContainer:
	var b := Button.new()
	b.text = label
	b.toggle_mode = true
	b.button_group = _tab_group
	b.focus_mode = Control.FOCUS_NONE
	b.theme_type_variation = &"SmallButton"
	b.pressed.connect(func() -> void: select_tab(tab_id))
	_tabs.add_child(b)
	var section := VBoxContainer.new()
	section.name = String(tab_id).capitalize().replace(" ", "")
	section.add_theme_constant_override(&"separation", 1)
	_list.add_child(section)
	_sections[tab_id] = section
	_tab_buttons[tab_id] = b
	_tab_order.append(tab_id)
	return section


func _add_row(def: BuildingDef, parent: Container) -> void:
	var row := HBoxContainer.new()
	var b := Button.new()
	b.text = def.display_name
	b.toggle_mode = true
	b.button_group = _group
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.focus_mode = Control.FOCUS_NONE
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.pressed.connect(func() -> void: _pick(def.id))
	b.mouse_entered.connect(func() -> void: _show(def))
	row.add_child(b)
	var cost := HBoxContainer.new()
	cost.name = "Cost"
	cost.custom_minimum_size.x = COST_WIDTH
	cost.tooltip_text = short_cost(def)
	ItemIcons.fill_cost(cost, def.cost)
	row.add_child(cost)
	parent.add_child(row)
	_rows[def.id] = {button = b, cost = cost}


func _add_path_row(def: WalkwayDef, parent: Container) -> void:
	var row := HBoxContainer.new()
	var b := Button.new()
	b.text = def.display_name
	b.toggle_mode = true
	b.button_group = _group
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.focus_mode = Control.FOCUS_NONE
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.pressed.connect(func() -> void: _pick_path(def.id))
	b.mouse_entered.connect(func() -> void: _show_path(def))
	row.add_child(b)
	var cost := HBoxContainer.new()
	cost.name = "Cost"
	cost.custom_minimum_size.x = COST_WIDTH
	cost.tooltip_text = path_cost(def)
	ItemIcons.fill_cost(cost, def.cost, "a tile")
	row.add_child(cost)
	parent.add_child(row)
	_path_rows[def.id] = b


func _add_yard_row(parent: Container) -> void:
	var row := HBoxContainer.new()
	var b := Button.new()
	b.text = YARD_NAME
	b.toggle_mode = true
	b.button_group = _group
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.focus_mode = Control.FOCUS_NONE
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.pressed.connect(func() -> void:
		if tools.mode != ToolController.Mode.STORAGE:
			tools.set_mode(ToolController.Mode.STORAGE)
		close())
	b.mouse_entered.connect(_show_yard)
	row.add_child(b)
	var cost := HBoxContainer.new()
	cost.name = "Cost"
	cost.custom_minimum_size.x = COST_WIDTH
	cost.tooltip_text = "free"
	ItemIcons.fill_cost(cost, {})
	row.add_child(cost)
	parent.add_child(row)
	_yard_row = b


func _show_yard() -> void:
	_shown = null
	_shown_path = null
	_base.clear()
	_top.clear()
	# Three stocked squares, centred in the preview box.
	for x in YARD_PREVIEW.size():
		var d := Defs.item(YARD_PREVIEW[x])
		_base.set_cell(Vector2i(x, 0), d.stack_source, d.stack_atlas)
	var offset := ((_stamp.custom_minimum_size - Vector2(YARD_PREVIEW.size() * TILE, TILE)) / 2.0).floor()
	_base.position = offset
	_top.position = offset
	_name.text = YARD_NAME
	_desc.text = YARD_DESC
	_facts.text = "Free, paint with Y"
	_show_cost({})
	_missing.text = ""


func _pick_path(def_id: StringName) -> void:
	if tools.mode != ToolController.Mode.PATH or tools.def_id != def_id:
		tools.set_mode(ToolController.Mode.PATH, def_id)
	close()


func _show_path(def: WalkwayDef) -> void:
	_shown = null
	_shown_path = def
	_base.clear()
	_top.clear()
	# A 3-tile strip of the walkway, centred in the preview box.
	for x in 3:
		_base.set_cell(Vector2i(x, 0), def.atlas_source, def.atlas)
	var offset := ((_stamp.custom_minimum_size - Vector2(3 * TILE, TILE)) / 2.0).floor()
	_base.position = offset
	_top.position = offset
	_name.text = def.display_name
	_desc.text = def.description
	_facts.text = path_facts(def)
	_show_cost(def.cost, "a tile")
	_refresh_rows()


## "1.3x walking speed, 6 ticks to lay".
static func path_facts(def: WalkwayDef) -> String:
	return "%s walking speed, %d ticks a tile" % [MoveCosts.speed_label(def.move_cost), def.labour_ticks]


## "free" / "1 stone a tile".
static func path_cost(def: WalkwayDef) -> String:
	if def.cost.is_empty():
		return "free"
	var parts := PackedStringArray()
	for item: StringName in def.cost:
		parts.append("%d %s" % [def.cost[item], Defs.item(item).display_name.to_lower()])
	return " ".join(parts) + " a tile"


func _pick(def_id: StringName) -> void:
	if tools.mode != ToolController.Mode.PLACE or tools.def_id != def_id:
		tools.set_mode(ToolController.Mode.PLACE, def_id)
	close()


func _on_mode_changed(mode: ToolController.Mode, def_id: StringName) -> void:
	for id: StringName in _rows:
		(_rows[id].button as Button).set_pressed_no_signal(mode == ToolController.Mode.PLACE and id == def_id)
	for id: StringName in _path_rows:
		(_path_rows[id] as Button).set_pressed_no_signal(mode == ToolController.Mode.PATH and id == def_id)
	if _yard_row != null:
		_yard_row.set_pressed_no_signal(mode == ToolController.Mode.STORAGE)


func _refresh_rows() -> void:
	var town := host.world.first_town() if host.world != null else null
	if town == null:
		return
	for id: StringName in _rows:
		var ok := town.can_afford(Defs.building(id).cost)
		(_rows[id].button as Button).disabled = not ok
		ItemIcons.mark_short(_rows[id].cost, town)  # only the missing goods turn gold
	ItemIcons.mark_short(_cost, town)
	if _shown != null:
		_missing.text = _missing_text(_shown, town)  # empty keeps its line: no height jump
	elif _shown_path != null:
		# Path rows stay enabled: planned tiles just wait for materials.
		var short := PackedStringArray()
		for item: StringName in _shown_path.cost:
			if town.amount(item) < int(_shown_path.cost[item]):
				short.append(Defs.item(item).display_name.to_lower())
		_missing.text = "No %s yet: tiles wait for it" % " or ".join(short) if not short.is_empty() else ""


func _show(def: BuildingDef) -> void:
	_shown = def
	_shown_path = null
	_base.clear()
	_top.clear()
	StampPainter.paint(_base, def, Vector2i.ZERO, _top)
	var offset := ((_stamp.custom_minimum_size - Vector2(def.footprint * TILE)) / 2.0).floor()
	_base.position = offset
	_top.position = offset
	_name.text = def.display_name
	_desc.text = def.description
	_facts.text = facts(def)
	_show_cost(def.cost)
	_refresh_rows()


## Preview cost line: "Cost [wood]12 [stone]4" with icon chips.
func _show_cost(cost: Dictionary, suffix: String = "") -> void:
	ItemIcons.fill_cost(_cost, cost, suffix)
	var head := Label.new()
	head.text = "Cost"
	_cost.add_child(head)
	_cost.move_child(head, 0)


## "3x3, 2 workers" / "3x3, 2 beds" / "5x4, up to 6 chickens" / "2x2, holds 6 stacks of 10".
static func facts(def: BuildingDef) -> String:
	var parts := PackedStringArray(["%dx%d" % [def.footprint.x, def.footprint.y]])
	var work := def.get_component(WorkplaceComponent) as WorkplaceComponent
	var home := def.get_component(HousingComponent) as HousingComponent
	var recipe := def.get_component(RecipeComponent) as RecipeComponent
	if work != null:
		parts.append("%d worker%s" % [work.slots, "" if work.slots == 1 else "s"])
	if recipe != null and recipe.inputs.is_empty():
		parts.append("%d %s a trip" % [recipe.output_qty, Defs.item(recipe.output).display_name.to_lower()])
	if home != null:
		parts.append("%d beds" % home.beds)
	var pen := def.get_component(AnimalPenComponent) as AnimalPenComponent
	if pen != null:
		parts.append("up to %d %s" % [pen.capacity, Defs.animal(pen.animal).plural.to_lower()])
	var store := def.get_component(StorageComponent) as StorageComponent
	if store != null:  # M21
		parts.append("holds %d stacks of %d" % [store.stacks, StorageSquare.CAP])
	return ", ".join(parts)


## "12 wood 4 stone": compact cost for list rows and the preview, largest amount first.
static func short_cost(def: BuildingDef) -> String:
	var parts := _cost_parts(def)
	return " ".join(parts) if not parts.is_empty() else "free"


## "Name: 10 wood, 4 stone": the bottom bar's hint for the active blueprint.
static func describe_cost(def: BuildingDef) -> String:
	return "%s: %s" % [def.display_name, ", ".join(_cost_parts(def))]


## ["12 wood", "4 stone"]: cost entries, largest amount first (ties by item id).
static func _cost_parts(def: BuildingDef) -> PackedStringArray:
	var items: Array = def.cost.keys()
	items.sort_custom(func(a: StringName, b: StringName) -> bool:
		return def.cost[a] > def.cost[b] or (def.cost[a] == def.cost[b] and String(a) < String(b)))
	var parts := PackedStringArray()
	for item: StringName in items:
		parts.append("%d %s" % [def.cost[item], Defs.item(item).display_name.to_lower()])
	return parts


static func _missing_text(def: BuildingDef, town: Town) -> String:
	var parts := PackedStringArray()
	for item: StringName in def.cost:
		var short: int = def.cost[item] - town.amount(item)
		if short > 0:
			parts.append("%d %s" % [short, Defs.item(item).display_name.to_lower()])
	return "Need " + " ".join(parts) if not parts.is_empty() else ""
