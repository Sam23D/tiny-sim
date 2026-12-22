class_name ItemIcons
## Item icons for the UI: AtlasTextures over the world tilesheets, cached per item.

const TILE := 16
const SHEETS := {
	0: preload("res://assets/kenney/tiny_town/tiny_town_sheet.png"),
	1: preload("res://assets/kenney/tiny_farm/tiny_farm_sheet.png"),
}

## Storage capacity (not an item): a filled Tiny Farm crate. (Farm (1,8) "chest" reads as a bale.)
const CRATE := Vector2i(11, 5)

static var _cache: Dictionary = {}  # StringName -> AtlasTexture


static func crate() -> AtlasTexture:
	if not _cache.has(&"_crate"):
		var t := AtlasTexture.new()
		t.atlas = SHEETS[1]
		t.region = Rect2(Vector2(CRATE * TILE), Vector2(TILE, TILE))
		_cache[&"_crate"] = t
	return _cache[&"_crate"]


## An icon + number chip: "[icon]12". `variation` themes the number (e.g. HudLabel in the top
## bar). Meta: item, qty. Children: Icon (TextureRect), Amount (Label).
static func chip(item_id: StringName, qty: int, variation: StringName = &"") -> HBoxContainer:
	var box := HBoxContainer.new()
	box.name = "Chip_%s" % item_id
	box.set_meta(&"item", item_id)
	box.set_meta(&"qty", qty)
	box.add_theme_constant_override(&"separation", 1)
	box.mouse_filter = Control.MOUSE_FILTER_PASS
	box.tooltip_text = Defs.item(item_id).display_name
	var icon := TextureRect.new()
	icon.name = "Icon"
	icon.texture = texture(item_id)
	icon.custom_minimum_size = Vector2(TILE, TILE)
	icon.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(icon)
	var amount := Label.new()
	amount.name = "Amount"
	amount.text = str(qty)
	amount.theme_type_variation = variation
	amount.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(amount)
	return box


## Fills `box` with one chip per cost entry, largest first (ties by id); "free" when empty;
## `suffix` (e.g. "a tile") as a trailing label. Rebuilds children; call once per def.
static func fill_cost(box: HBoxContainer, cost: Dictionary, suffix: String = "") -> void:
	for c in box.get_children():
		box.remove_child(c)
		c.queue_free()
	box.add_theme_constant_override(&"separation", 3)
	if cost.is_empty():
		var free := Label.new()
		free.text = "free"
		box.add_child(free)
		return
	var items: Array = cost.keys()
	items.sort_custom(func(a: StringName, c: StringName) -> bool:
		return cost[a] > cost[c] or (cost[a] == cost[c] and String(a) < String(c)))
	for item: StringName in items:
		box.add_child(chip(item, int(cost[item])))
	if suffix != "":
		var tail := Label.new()
		tail.text = suffix
		box.add_child(tail)


## Warn-colours each cost chip the town can't cover right now; true when all are covered.
static func mark_short(box: HBoxContainer, town: Town) -> bool:
	var all_ok := true
	for c in box.get_children():
		if not c.has_meta(&"item"):
			continue
		var ok := town.amount(c.get_meta(&"item")) >= int(c.get_meta(&"qty"))
		all_ok = all_ok and ok
		(c.get_node("Amount") as Label).theme_type_variation = &"" if ok else &"LabelWarn"
	return all_ok


## Chips shown in `box`, as [item, amount text] (tests).
static func chips_of(box: Node) -> Array:
	var out := []
	for c in box.get_children():
		if c.has_meta(&"item") and not c.is_queued_for_deletion():
			out.append([c.get_meta(&"item"), (c.get_node("Amount") as Label).text])
	return out


static func texture(item_id: StringName) -> AtlasTexture:
	if not _cache.has(item_id):
		var d := Defs.item(item_id)
		var t := AtlasTexture.new()
		t.atlas = SHEETS[d.icon_source]
		t.region = Rect2(Vector2(d.icon_atlas * TILE), Vector2(TILE, TILE))
		_cache[item_id] = t
	return _cache[item_id]
