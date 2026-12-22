class_name Toasts
extends VBoxContainer
## Short notices (texts come from RuleTips, M14). The same notice repeated while visible
## becomes "(x2)". Kind picks the pill: INFO slate, WARN red (both with light text), GOOD cream
## (dark text). A notice can carry a tip (the rule behind it, shown the first time): a "?"
## badge and wrapped lines under it, 10 s, the fade pauses while hovered, a click dismisses it.
## At most MAX_TIPS tips show; an older one drops back to its short line. Read-only.

enum Kind { INFO, WARN, GOOD }

const LIFETIME := 4.0
const TIP_LIFETIME := 10.0
const MAX_TOASTS := 4
const MAX_TIPS := 2
const TIP_WIDTH := 160.0
const PANEL_STYLE := {Kind.INFO: &"ToastPanel", Kind.WARN: &"ToastWarn", Kind.GOOD: &"ToastGood"}
const LABEL_STYLE := {Kind.INFO: &"HudLabel", Kind.WARN: &"HudLabel", Kind.GOOD: &"Label"}
const TIP_STYLE := {Kind.INFO: &"HudMuted", Kind.WARN: &"HudMuted", Kind.GOOD: &"LabelMuted"}

@export var host: LocalHost

var _toasts: Array[Dictionary] = []  # {text, count, ttl, panel, label, tip_label}


func _ready() -> void:
	host.event_emitted.connect(func(ev: Dictionary) -> void:
		if ev.type == &"WorldCreated" or ev.type == &"WorldLoaded":
			clear())


func clear() -> void:
	for t in _toasts:
		(t.panel as Node).queue_free()
	_toasts.clear()


func show_toast(text: String, kind: Kind = Kind.INFO, tip := "") -> void:
	for t in _toasts:
		if t.text == text:
			t.count += 1
			t.ttl = maxf(t.ttl, LIFETIME)
			(t.label as Label).text = "%s (x%d)" % [text, t.count]
			return
	if _toasts.size() >= MAX_TOASTS:
		(_toasts.pop_front().panel as Node).queue_free()
	if tip != "":
		var tips := _toasts.filter(func(t: Dictionary) -> bool: return t.tip_label != null and (t.tip_label as Label).visible)
		if tips.size() >= MAX_TIPS:
			_shorten(tips[0])
	var panel := PanelContainer.new()
	panel.theme_type_variation = PANEL_STYLE[kind]
	panel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var label := Label.new()
	label.text = text
	label.theme_type_variation = LABEL_STYLE[kind]
	var tip_label: Label = null
	if tip == "":
		panel.add_child(label)
	else:
		panel.mouse_filter = Control.MOUSE_FILTER_STOP
		var box := VBoxContainer.new()
		box.name = "Box"
		box.add_theme_constant_override(&"separation", 0)
		var head := HBoxContainer.new()
		head.name = "Head"
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		head.add_child(label)
		var badge := Label.new()
		badge.name = "Badge"
		badge.text = "?"
		badge.theme_type_variation = LABEL_STYLE[kind]
		head.add_child(badge)
		box.add_child(head)
		tip_label = Label.new()
		tip_label.name = "Tip"
		tip_label.text = tip
		tip_label.theme_type_variation = TIP_STYLE[kind]
		tip_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		tip_label.custom_minimum_size.x = TIP_WIDTH
		box.add_child(tip_label)
		panel.add_child(box)
		panel.gui_input.connect(_on_tip_input.bind(panel))
	add_child(panel)
	var entry := {text = text, count = 1, ttl = TIP_LIFETIME if tip != "" else LIFETIME,
		panel = panel, label = label, tip_label = tip_label, hovered = false}
	if tip != "":
		panel.mouse_entered.connect(func() -> void: entry.hovered = true)
		panel.mouse_exited.connect(func() -> void: entry.hovered = false)
	_toasts.append(entry)


## Texts on screen, oldest first (tests).
func texts() -> Array:
	return _toasts.map(func(t: Dictionary) -> String: return t.text)


## The visible tip of a notice, or "" (tests).
func tip_of(text: String) -> String:
	for t in _toasts:
		if t.text == text and t.tip_label != null and (t.tip_label as Label).visible:
			return (t.tip_label as Label).text
	return ""


func _shorten(t: Dictionary) -> void:
	(t.tip_label as Label).visible = false
	(t.panel as Control).get_node("Box/Head/Badge").visible = false
	t.ttl = minf(t.ttl, LIFETIME)


func _on_tip_input(event: InputEvent, panel: PanelContainer) -> void:
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		for i in _toasts.size():
			if _toasts[i].panel == panel:
				_toasts.remove_at(i)
				break
		panel.queue_free()
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	for i in range(_toasts.size() - 1, -1, -1):
		var t: Dictionary = _toasts[i]
		var panel := t.panel as Control
		if not t.hovered:
			t.ttl -= delta
		panel.modulate.a = clampf(t.ttl, 0.0, 1.0)
		if t.ttl <= 0.0:
			panel.queue_free()
			_toasts.remove_at(i)
