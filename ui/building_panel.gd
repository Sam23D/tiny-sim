class_name BuildingPanel
extends PanelContainer
## Details for the selected building: status, slots [-] n/m [+], workers or residents,
## storage or fields, and Demolish/Cancel. Reads state; sends commands.

@export var host: LocalHost
@export var tools: ToolController

var _dirty := false

@onready var _title: Label = %Title
@onready var _status: Label = %Status
@onready var _slots: HBoxContainer = %Slots
@onready var _minus: Button = %Minus
@onready var _count: Label = %Count
@onready var _plus: Button = %Plus
@onready var _people: Label = %People
@onready var _goods: Label = %Goods
@onready var _remove: Button = %Remove


func _ready() -> void:
	visible = false
	tools.selection_changed.connect(func(_id: int) -> void: _dirty = true)
	host.event_emitted.connect(func(_ev: Dictionary) -> void: _dirty = true)
	_minus.pressed.connect(func() -> void: host.submit({type = &"UnassignWorker", building_id = tools.selected_id}))
	_plus.pressed.connect(func() -> void: host.submit({type = &"AssignWorker", building_id = tools.selected_id}))
	_remove.pressed.connect(_on_remove)
	MenuChrome.add_close_button(_title, func() -> void: tools.select(-1))


func _process(_delta: float) -> void:
	if _dirty:
		_dirty = false
		_refresh()


func _refresh() -> void:
	var world := host.world
	var b: Building = world.buildings.get(tools.selected_id) if world != null else null
	visible = b != null
	if b == null:
		return
	var def := b.def()
	_title.text = def.display_name
	var workplace := def.get_component(WorkplaceComponent) as WorkplaceComponent
	if not b.is_complete():
		_status.text = ConstructionSystem.stage_of(world, b)
	elif def.get_component(RecipeComponent) != null:
		_status.text = ProductionSystem.status(world, b)
	elif workplace != null:
		_status.text = "Working" if JobSystem.has_work(world, b) else "Nothing to do"
	else:
		_status.text = ""
	_status.visible = _status.text != ""

	_slots.visible = workplace != null and b.is_complete()
	if _slots.visible:
		_count.text = "%d/%d" % [b.workers.size(), workplace.slots]
		_minus.disabled = b.workers.is_empty()
		_plus.disabled = b.workers.size() >= workplace.slots

	var names := PackedStringArray()
	for wid in (b.residents if def.get_component(HousingComponent) != null else b.workers):
		names.append(world.workers[wid].name)
	if def.get_component(HousingComponent) != null and b.is_complete():
		_people.text = "Beds %d/%d %s" % [b.residents.size(), b.beds(), ", ".join(names)]
	else:
		_people.text = ", ".join(names)
	_people.visible = _people.text != ""

	var goods := ""
	if def.get_component(StorageComponent) != null and b.is_complete():
		var parts := PackedStringArray()
		for item: StringName in b.storage:
			parts.append("%s %d" % [Defs.item(item).display_name, b.storage[item]])
		goods = "%s (%d/%d)" % [", ".join(parts), b.stored_total(), b.stored_total() + b.free_capacity()]
	elif def.get_component(FarmComponent) != null and b.is_complete():
		goods = "Fields %d (F to paint)" % FarmSystem.field_count(world, b)
	_goods.text = goods
	_goods.visible = goods != ""

	var is_hub: bool = b.id == (world.towns[b.town_id] as Town).hub_id
	_remove.visible = not is_hub
	_remove.text = "Demolish" if b.is_complete() else "Cancel"


func _on_remove() -> void:
	var b: Building = host.world.buildings.get(tools.selected_id)
	if b != null:
		host.submit({type = &"Demolish" if b.is_complete() else &"CancelBuilding", building_id = b.id})
