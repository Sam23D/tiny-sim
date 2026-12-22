extends SceneTree
## M9 checks: water and the well (data so far: water item, well def).
## Run: godot --headless --path . -s tests/test_m9.gd

const DAY := 360

var _failures: Array[String] = []


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame  # nodes added from here on get _ready() right away
	_test_defs()
	for f in _failures:
		printerr("FAIL: " + f)
	print("M9 tests: %s" % ("PASS" if _failures.is_empty() else "%d failed" % _failures.size()))
	quit(0 if _failures.is_empty() else 1)


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures.append(what)


func _test_defs() -> void:
	var water := Defs.item(&"water")
	_check(water.has_tag(&"drink") and not water.has_tag(&"food"), "water is a drink, not food")
	var well := Defs.building(&"well")
	var recipe := well.get_component(RecipeComponent) as RecipeComponent
	_check(well.get_component(WorkplaceComponent) != null, "well is a workplace")
	_check(recipe != null and recipe.inputs.is_empty() and recipe.output == &"water" and recipe.output_qty == 4,
		"well recipe: no inputs, 4 water")
	_check(recipe != null and recipe.keep_per_head > 0, "well stops at a per-villager reserve")
	_check(well.cost.keys() == [&"wood"], "well costs wood only (%s)" % [well.cost])
	_check(well.footprint == Vector2i(1, 2) and well.category == &"water", "well is 1x2 under Water")
