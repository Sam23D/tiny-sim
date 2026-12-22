class_name BuildingPanel
extends PanelContainer
## Details for the selected building: status, slots [-] n/m [+], workers or residents,
## storage (StorageList: icon rows + capacity) or fields, and Demolish/Cancel. Reads state; sends commands.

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
@onready var _storage_list: StorageList = %StorageList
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
	elif def.get_component(AnimalPenComponent) != null:
		_status.text = RanchSystem.status(world, b)
	elif workplace != null:
		_status.text = "Working" if JobSystem.has_work(world, b) else "Nothing to do"
	elif b.id == (world.towns[b.town_id] as Town).hub_id:
		_status.text = "Night shelter for the homeless (%d tonight)" % (world.towns[b.town_id] as Town).homeless_count(world)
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
	_storage_list.visible = def.get_component(StorageComponent) != null and b.is_complete()
	if _storage_list.visible:
		_storage_list.show_building(world, b)  # icon rows replace the goods line (M12)
	elif def.get_component(FarmComponent) != null and b.is_complete():
		goods = "Fields %d (F to paint)" % FarmSystem.field_count(world, b)
	var pen := def.get_component(AnimalPenComponent) as AnimalPenComponent
	_goods.theme_type_variation = &"Label"
	if pen != null and b.is_complete():
		goods = pen_lines(b)
		if b.animals > 0 and b.trough < RanchSystem.daily_need(b):
			_goods.theme_type_variation = &"LabelWarn"  # tomorrow's dawn falls short
	_goods.text = goods
	_goods.visible = goods != ""

	var is_hub: bool = b.id == (world.towns[b.town_id] as Town).hub_id
	_remove.visible = not is_hub
	_remove.text = "Demolish" if b.is_complete() else "Cancel"


## "Chickens 4/6 (next in 1 day)\nTrough 7/12 water\nEggs waiting 3/12".
static func pen_lines(b: Building) -> String:
	var pen := b.def().get_component(AnimalPenComponent) as AnimalPenComponent
	var animal := Defs.animal(pen.animal)
	var herd := "%s %d/%d" % [animal.plural, b.animals, pen.capacity]
	if b.animals >= 2 and b.animals < pen.capacity:
		var left := maxi(animal.breed_days - b.breed_days, 1)
		herd += " (next in %d day%s)" % [left, "" if left == 1 else "s"]
	var product := Defs.item(animal.product).display_name
	if animal.product == &"egg":
		product += "s"
	return "%s\nTrough %d/%d water (%d a day)\n%s waiting %d/%d" % [herd, b.trough, pen.trough_capacity,
		RanchSystem.daily_need(b), product, b.produce, pen.nest_capacity]


func _on_remove() -> void:
	var b: Building = host.world.buildings.get(tools.selected_id)
	if b != null:
		host.submit({type = &"Demolish" if b.is_complete() else &"CancelBuilding", building_id = b.id})
