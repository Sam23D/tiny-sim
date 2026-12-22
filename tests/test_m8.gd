extends SceneTree
## M8 checks: every buildable def carries blueprint-menu data (category, order, description).
## Run: godot --headless --path . -s tests/test_m8.gd

const MENU_ORDER: Array[StringName] = [&"house", &"woodcutter", &"forager", &"quarry", &"farmhouse", &"storehouse"]

var _failures: Array[String] = []


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame  # nodes added from here on get _ready() right away
	_test_defs()
	for f in _failures:
		printerr("FAIL: " + f)
	print("M8 tests: %s" % ("PASS" if _failures.is_empty() else "%d failed" % _failures.size()))
	quit(0 if _failures.is_empty() else 1)


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures.append(what)


func _test_defs() -> void:
	Defs.ensure_loaded()
	var orders := {}
	for d: BuildingDef in Defs.buildings.values():
		if not d.buildable:
			continue
		_check(d.category != &"", "%s has a menu category" % d.id)
		_check(d.menu_order > 0, "%s has a menu order" % d.id)
		_check(d.description != "", "%s has a description" % d.id)
		_check(not orders.has(d.menu_order), "%s menu order %d is unique" % [d.id, d.menu_order])
		orders[d.menu_order] = d.id
	_check(not Defs.building(&"camp").buildable, "camp is not buildable")
	var ids: Array[StringName] = []
	for d in Defs.buildable_buildings():
		ids.append(d.id)
	_check(ids == MENU_ORDER, "buildable_buildings() in menu order (got %s)" % [ids])
