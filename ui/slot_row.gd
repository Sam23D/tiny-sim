class_name SlotRow
extends HBoxContainer
## One circle per worker slot of a workplace (M20): the villager's face = they work it, empty ring =
## open (the next idle villager takes it), slashed = closed. Clicking a circle opens or closes
## that slot (SetSlotOpen). Used by the building panel and the Jobs panel rows. Reads state;
## sends commands.

const TIPS := {
	&"filled": "%s works here. Click to close this slot",
	&"open": "Open: the next idle villager takes it. Click to close",
	&"closed": "Closed: nobody works here. Click to open",
}

var host: LocalHost
var building_id := -1


func _init() -> void:
	add_theme_constant_override(&"separation", 1)


## Shows `b`'s slots, adding or removing circles to match its slot count.
func show_building(world: WorldState, b: Building) -> void:
	building_id = b.id
	var view := b.slot_view()
	while get_child_count() > view.size():
		var extra := get_child(get_child_count() - 1)
		remove_child(extra)
		extra.queue_free()
	while get_child_count() < view.size():
		add_child(_circle(get_child_count()))
	for i in view.size():
		var button := get_child(i) as TextureButton
		var state: StringName = view[i].state
		var worker: Worker = world.workers.get(view[i].worker_id)
		button.texture_normal = SlotIcons.worker_texture(worker) if state == &"filled" and worker != null else SlotIcons.texture(state)
		button.set_meta(&"state", state)
		var tip: String = TIPS[state]
		button.tooltip_text = tip % (world.workers[view[i].worker_id] as Worker).name if state == &"filled" else tip


func _circle(slot: int) -> TextureButton:
	var button := TextureButton.new()
	button.name = "Slot%d" % slot
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = Vector2(SlotIcons.SIZE, SlotIcons.SIZE)
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.pressed.connect(_on_pressed.bind(slot))
	return button


func _on_pressed(slot: int) -> void:
	var b: Building = host.world.buildings.get(building_id) if host != null and host.world != null else null
	if b == null or slot >= b.slot_open.size():
		return
	host.submit({type = &"SetSlotOpen", building_id = b.id, slot = slot, open = not b.slot_open[slot]})
