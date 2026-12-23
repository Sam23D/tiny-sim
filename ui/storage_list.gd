class_name StorageList
extends VBoxContainer
## A storage yard's goods (M12, yards since M16): a capacity bar ("75/160", warn at 90 %), then one row per
## good held (two columns since M17): icon, name, amount. Rows are kept per item and only their text changes, so
## hovering doesn't flicker. Read-only.

const WARN_AT := 0.9
const GROUPS: Array[StringName] = [&"material", &"food", &"drink"]

@onready var _bar: ProgressBar = %Bar
@onready var _cap: Label = %CapLabel
@onready var _rows: GridContainer = %Rows  # two columns (M17: 10 goods fit beside the goals panel)
@onready var _empty: Label = %Empty

var _by_item: Dictionary = {}  # StringName -> row HBoxContainer


## Shows a yard's goods: `goods` item -> qty, `capacity` its squares x 10. `world` gives the
## town totals for the tooltips.
func show_goods(world: WorldState, town_id: int, goods: Dictionary, capacity: int) -> void:
	var used := 0
	for qty: int in goods.values():
		used += qty
	_bar.max_value = maxi(capacity, 1)
	_bar.value = mini(used, capacity)
	_cap.text = "%d/%d" % [used, capacity]
	_cap.theme_type_variation = &"LabelWarn" if used >= capacity * WARN_AT else &"Label"
	var town: Town = world.towns[town_id]
	var items := sorted_items(goods)
	for item: StringName in _by_item.keys():
		if not items.has(item):
			(_by_item[item] as Control).queue_free()
			_rows.remove_child(_by_item[item])
			_by_item.erase(item)
	for i in items.size():
		var item := items[i]
		var row: HBoxContainer = _by_item.get(item)
		if row == null:
			row = _make_row(item)
			_by_item[item] = row
			_rows.add_child(row)
		_rows.move_child(row, i)
		var qty: int = goods[item]
		(row.get_node("Amount") as Label).text = str(qty)
		var d := Defs.item(item)
		row.tooltip_text = "%s: %s. %d in this yard, %d in town" % [d.display_name, ", ".join(d.tags), qty, town.amount(item)]
	_empty.visible = items.is_empty()


## Rows shown, top to bottom (tests).
func rows() -> Array[Control]:
	var out: Array[Control] = []
	for c in _rows.get_children():
		if not c.is_queued_for_deletion():
			out.append(c)
	return out


## Materials, then food, then drink (then anything else); most first; ties by id.
static func sorted_items(storage: Dictionary) -> Array[StringName]:
	var out: Array[StringName] = []
	for item: StringName in storage:
		if int(storage[item]) > 0:
			out.append(item)
	out.sort_custom(func(a: StringName, c: StringName) -> bool:
		var ga := _group(a)
		var gc := _group(c)
		if ga != gc:
			return ga < gc
		if storage[a] != storage[c]:
			return storage[a] > storage[c]
		return String(a) < String(c))
	return out


static func _group(item: StringName) -> int:
	var d := Defs.item(item)
	for i in GROUPS.size():
		if d.has_tag(GROUPS[i]):
			return i
	return GROUPS.size()


func _make_row(item: StringName) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.set_meta(&"item", item)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.mouse_filter = Control.MOUSE_FILTER_PASS
	row.add_theme_constant_override(&"separation", 1)
	var icon := TextureRect.new()
	icon.name = "Icon"
	icon.texture = ItemIcons.texture(item)
	icon.custom_minimum_size = Vector2(16, 16)
	icon.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(icon)
	var name_label := Label.new()
	name_label.name = "Name"
	name_label.text = Defs.item(item).display_name
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.clip_text = true
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(name_label)
	var amount := Label.new()
	amount.name = "Amount"
	amount.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	amount.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(amount)
	return row
