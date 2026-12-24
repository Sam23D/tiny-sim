class_name BuildingPanel
extends PanelContainer
## Details for the selected building: status, worker slot circles (M20, SlotRow), workers or residents, fields,
## and Move (movable huts, M19) + Demolish/Cancel. A selected storage square (M16) shows its yard instead: "This square:
## Carrots 7/10" and the yard's goods (StorageList). Reads state; sends commands.

@export var host: LocalHost
@export var tools: ToolController

var _dirty := false

@onready var _title: Label = %Title
@onready var _status: Label = %Status
@onready var _slots: HBoxContainer = %Slots
@onready var _slot_row: SlotRow = %SlotCircles
@onready var _people: Label = %People
@onready var _goods: Label = %Goods
@onready var _storage_list: StorageList = %StorageList
@onready var _crops: HBoxContainer = %Crops
@onready var _needs: GridContainer = %Needs  # house needs (M18), 2 columns: icon tinted green/red per need
var _crop_buttons := {}  # crop id -> Button (M17)
@onready var _remove: Button = %Remove
@onready var _move: Button = %Move


func _ready() -> void:
	visible = false
	tools.selection_changed.connect(func(_id: int) -> void: _dirty = true)
	host.event_emitted.connect(func(_ev: Dictionary) -> void: _dirty = true)
	_slot_row.host = host
	_remove.pressed.connect(_on_remove)
	_move.pressed.connect(func() -> void: tools.start_move(tools.selected_id))
	MenuChrome.add_close_button(_title, func() -> void: tools.select(-1))
	_build_crop_buttons()
	_build_need_chips()


## Icon tints for the house needs row: met (green) or missing (red).
const NEED_MET := Color(0.55, 1.0, 0.45)
const NEED_MISSING := Color(1.0, 0.4, 0.35)


## One chip per house need: Water, Food, Heat, Variety ([icon] label). Children: Icon, Label.
func _build_need_chips() -> void:
	for n: Dictionary in need_states(null):
		var box := HBoxContainer.new()
		box.name = "Need_" + String(n.id)
		box.add_theme_constant_override(&"separation", 1)
		box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		box.mouse_filter = Control.MOUSE_FILTER_PASS
		var icon := TextureRect.new()
		icon.name = "Icon"
		icon.texture = ItemIcons.texture(n.icon)
		icon.custom_minimum_size = Vector2(ItemIcons.TILE, ItemIcons.TILE)
		icon.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_child(icon)
		var label := Label.new()
		label.name = "Label"
		label.text = n.label
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_child(label)
		_needs.add_child(box)


## A house's needs (M18), in row order: {id, icon, label, met, tip}. `b` null gives the layout.
static func need_states(b: Building, day := 1) -> Array[Dictionary]:
	var pantry: Dictionary = b.pantry if b != null else {}
	var wood := int(pantry.get(HouseNeeds.FUEL, 0))
	var heat := b != null and (b.heat_nights > 0 or wood > 0)
	var kinds := HouseNeeds.kinds(pantry).size()
	var out: Array[Dictionary] = [
		{id = &"water", icon = HouseNeeds.WATER, label = "Water", met = int(pantry.get(HouseNeeds.WATER, 0)) > 0,
			tip = "Water at home: residents drink from the pantry first (thirsty -50)"},
		{id = &"food", icon = &"carrot", label = "Food", met = HouseNeeds.food_in(pantry) > 0,
			tip = "Food at home: residents eat from the pantry first"},
		{id = &"heat", icon = HouseNeeds.FUEL, label = "Heat", met = heat,
			tip = heat_tip(day)},
		{id = &"variety", icon = &"corn", label = "Variety", met = kinds >= 2,
			tip = "2+ food kinds at home: +10 mood per extra kind, up to +30"},
	]
	return out


## "Wood at home: 1 wood heats the house 2 nights (warm +10, cold -10)"; 1 night, cold -20 in winter (M26).
static func heat_tip(day: int) -> String:
	var n := HouseNeeds.nights_per_wood(day)
	return "Wood at home: 1 wood heats the house %d night%s (warm +%d, cold %d)%s" % [n, "" if n == 1 else "s",
		HouseNeeds.PARTS[&"warm"], HouseNeeds.cold_points(day), " in winter" if Calendar.is_winter(day) else ""]


## Tints the needs row for `b`; the heat and variety lines ride in their tooltips.
func _show_needs(b: Building) -> void:
	var lines := house_lines(b, host.world.day).split("\n")
	var extra := {&"water": "Water %d/%d" % [int(b.pantry.get(HouseNeeds.WATER, 0)), HouseNeeds.WATER_CAP],
		&"heat": lines[0], &"variety": lines[1]}
	for n: Dictionary in need_states(b, host.world.day):
		var box := _needs.get_node("Need_" + String(n.id)) as HBoxContainer
		(box.get_node("Icon") as TextureRect).modulate = NEED_MET if n.met else NEED_MISSING  # icon tint
		(box.get_node("Label") as Label).theme_type_variation = &"LabelGood" if n.met else &"LabelWarn"
		box.tooltip_text = ("Has: " if n.met else "Missing: ") + String(n.tip)
		if extra.has(n.id):
			box.tooltip_text = String(extra[n.id]) + "\n" + box.tooltip_text


## One toggle button per crop (its harvested icon); pressing one sets the Farmhouse's crop.
func _build_crop_buttons() -> void:
	var group := ButtonGroup.new()
	for crop: CropDef in FarmSystem.crops():
		var btn := Button.new()
		btn.toggle_mode = true
		btn.button_group = group
		btn.focus_mode = Control.FOCUS_NONE
		btn.theme_type_variation = &"SmallButton"
		btn.icon = ItemIcons.texture(crop.yield_item)
		btn.tooltip_text = FarmSystem.crop_line(crop)
		btn.name = "Crop_" + String(crop.id)
		var id := crop.id
		btn.pressed.connect(func() -> void: host.submit({type = &"SetFarmCrop", building_id = tools.selected_id, crop = id}))
		_crops.add_child(btn)
		_crop_buttons[crop.id] = btn


func _process(_delta: float) -> void:
	if _dirty:
		_dirty = false
		_refresh()


func _refresh() -> void:
	var world := host.world
	if world != null and world.storage.has(tools.selected_square):
		visible = true
		_show_square(world, world.storage[tools.selected_square])
		return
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
	elif HouseNeeds.is_house(b):
		var mood := HouseNeeds.house_mood(world, b)
		_status.text = "Empty house" if mood < 0 else "Mood %d" % mood
	elif def.get_component(StorageComponent) != null:
		_status.text = storage_line(world, b)
	elif b.id == (world.towns[b.town_id] as Town).hub_id:
		_status.text = "Night shelter for the homeless (%d tonight)" % (world.towns[b.town_id] as Town).homeless_count(world)
	else:
		_status.text = ""
	_status.visible = _status.text != ""

	_slots.visible = workplace != null  # blueprints too: slots can be closed before it's done (M20)
	if _slots.visible:
		_slot_row.show_building(world, b)

	var names := PackedStringArray()
	for wid in (b.residents if def.get_component(HousingComponent) != null else b.workers):
		names.append(world.workers[wid].name)
	if def.get_component(HousingComponent) != null and b.is_complete():
		_people.text = "Beds %d/%d %s" % [b.residents.size(), b.beds(), ", ".join(names)]
	else:
		_people.text = ", ".join(names)
	_people.visible = _people.text != ""

	var goods := ""
	_storage_list.visible = false
	_crops.visible = def.get_component(FarmComponent) != null
	if _crops.visible:
		var sowing := FarmSystem.crop_of(b)
		for id: StringName in _crop_buttons:
			(_crop_buttons[id] as Button).set_pressed_no_signal(id == sowing)
		goods = "Sowing %s" % FarmSystem.crop_line(Defs.crop(sowing))
		if Calendar.is_winter(world.day):  # M26
			goods = "Winter: nobody sows until spring (root crops wait in the ground)"
		if b.is_complete():
			goods = "Fields %d (F to paint)\n%s" % [FarmSystem.field_count(world, b), goods]
	var pen := def.get_component(AnimalPenComponent) as AnimalPenComponent
	_goods.theme_type_variation = &"Label"
	if pen != null and b.is_complete():
		goods = pen_lines(b)
		if b.animals > 0 and b.trough < RanchSystem.daily_need(b):
			_goods.theme_type_variation = &"LabelWarn"  # tomorrow's dawn falls short
	_needs.visible = HouseNeeds.is_house(b) and not b.residents.is_empty()
	if _needs.visible:
		_show_needs(b)
	if HouseNeeds.is_house(b):
		goods = "" if _needs.visible else house_lines(b, world.day)  # with residents, the needs row says it
		_storage_list.visible = true
		_storage_list.show_goods(world, b.town_id, b.pantry, HouseNeeds.FOOD_CAP + HouseNeeds.WOOD_CAP + HouseNeeds.WATER_CAP)
	if def.get_component(StorageComponent) != null and b.is_complete():  # M21: its stacks' goods
		var stored := {}
		var stacks := Storage.stacks_of(world, b)
		for sq in stacks:
			if sq.qty > 0:
				stored[sq.item] = int(stored.get(sq.item, 0)) + sq.qty
		_storage_list.visible = true
		_storage_list.show_goods(world, b.town_id, stored, stacks.size() * StorageSquare.CAP)
	_goods.text = goods
	_goods.visible = goods != ""

	var is_hub: bool = b.id == (world.towns[b.town_id] as Town).hub_id
	_remove.visible = not is_hub
	_remove.text = "Demolish" if b.is_complete() else "Cancel"
	_move.visible = b.def().movable and not is_hub


func _show_square(world: WorldState, sq: StorageSquare) -> void:
	_title.text = "Storage yard"
	_status.text = square_line(sq)
	_status.visible = true
	_slots.visible = false
	_needs.visible = false
	_people.visible = false
	_goods.visible = false
	_crops.visible = false
	var cells := Storage.yard_of(world, sq.cell)
	var goods := {}
	for c in cells:
		var s: StorageSquare = world.storage[c]
		if s.qty > 0:
			goods[s.item] = int(goods.get(s.item, 0)) + s.qty
	_storage_list.visible = true
	_storage_list.show_goods(world, sq.town_id, goods, cells.size() * StorageSquare.CAP)
	_remove.visible = false  # erasing is the Y tool's Ctrl+drag; a button here would push the panel into the goals
	_move.visible = false


## A storage building (M21): "Stacks used 4/6" (one line; the list below shows the goods).
static func storage_line(world: WorldState, b: Building) -> String:
	var stacks := Storage.stacks_of(world, b)
	var used := stacks.filter(func(sq: StorageSquare) -> bool: return sq.qty > 0).size()
	return "Stacks used %d/%d" % [used, stacks.size()]


## "This square: Carrot 7/10" or "This square: empty".
static func square_line(sq: StorageSquare) -> String:
	if sq.qty == 0:
		return "This square: empty"
	return "This square: %s %d/%d" % [Defs.item(sq.item).display_name, sq.qty, StorageSquare.CAP]


## A house's heat and variety (M18): "Warm: wood for 1 more night\nFood kinds 3: carrot, corn, egg".
static func house_lines(b: Building, day := 1) -> String:
	var wood := int(b.pantry.get(HouseNeeds.FUEL, 0))
	var nights := b.heat_nights + wood * HouseNeeds.nights_per_wood(day)
	var heat := "Cold: no wood" if nights == 0 else "Wood for %d night%s" % [nights, "" if nights == 1 else "s"]
	if not b.warm:
		heat = "Cold last night" + ("" if nights == 0 else ", wood now")
	var kinds := HouseNeeds.kinds(b.pantry)
	var names := PackedStringArray()
	for item in kinds:
		names.append(Defs.item(item).display_name.to_lower())
	var variety := "No food at home" if kinds.is_empty() else "Food kinds %d: %s" % [kinds.size(), ", ".join(names)]
	return heat + "\n" + variety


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
