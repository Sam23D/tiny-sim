class_name GameStart
## Hands the title screen's choice to main.tscn across the scene change (M15): a new game on a
## seed, or a save slot to load. main.gd takes it once; with nothing pending (tests, F6 in the
## editor) main starts seed 1 as before.

## Maps the scripted player founds the hamlet on (test_m3 SEEDS probe, M13): new games pick one.
const TESTED_SEEDS: Array[int] = [2, 3, 5, 6, 11, 21]

static var pending: Dictionary = {}


static func new_game(map_seed: int) -> void:
	pending = {mode = &"new", seed = map_seed}


static func load_slot(slot: String) -> void:
	pending = {mode = &"load", slot = slot}


static func random_seed() -> int:
	return TESTED_SEEDS[randi() % TESTED_SEEDS.size()]


## The pending start, cleared.
static func take() -> Dictionary:
	var p := pending
	pending = {}
	return p


## The newest save slot with data ("" when there is none).
static func newest_slot() -> String:
	var best := ""
	var best_time := 0
	for slot: String in [SaveService.QUICK, SaveService.AUTOSAVE]:
		var t := SaveGame.modified(slot)
		if t > best_time and not SaveGame.read(slot).is_empty():
			best = slot
			best_time = t
	return best
