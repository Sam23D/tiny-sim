class_name Defs
## Loads every definition under res://data once; lookups by id.

static var items: Dictionary = {}      # StringName -> ItemDef
static var buildings: Dictionary = {}  # StringName -> BuildingDef
static var nodes: Dictionary = {}      # StringName -> NodeDef
static var crops: Dictionary = {}      # StringName -> CropDef
static var _loaded := false


static func ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	items = _load_dir("res://data/items")
	buildings = _load_dir("res://data/buildings")
	nodes = _load_dir("res://data/nodes")
	crops = _load_dir("res://data/crops")


static func item(id: StringName) -> ItemDef:
	ensure_loaded()
	return items[id]


static func building(id: StringName) -> BuildingDef:
	ensure_loaded()
	return buildings[id]


static func node(id: StringName) -> NodeDef:
	ensure_loaded()
	return nodes[id]


static func crop(id: StringName) -> CropDef:
	ensure_loaded()
	return crops[id]


static func _load_dir(path: String) -> Dictionary:
	var out := {}
	for file in DirAccess.get_files_at(path):
		file = file.trim_suffix(".remap")  # exported builds list foo.tres.remap
		if not file.ends_with(".tres"):
			continue
		var res: Resource = load(path.path_join(file))
		out[res.get(&"id")] = res
	return out
