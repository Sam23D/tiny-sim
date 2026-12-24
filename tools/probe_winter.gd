extends "res://tests/test_m3.gd"
## Winter balance probe (M26): the scripted player wins, then keeps playing through the first
## winter into spring. Per seed and season: leavers by reason, cold house-nights, hungry and
## thirsty villager-dawns, population. SEEDS=1,2 DAYS=35 godot --headless --path . -s tools/probe_winter.gd


func _initialize() -> void:
	var seeds := [1, 2, 3, 4, 5, 6, 7, 8, 11, 21]
	if OS.has_environment("SEEDS"):
		seeds = Array(OS.get_environment("SEEDS").split(",")).map(func(s: String) -> int: return int(s))
	var days := int(OS.get_environment("DAYS")) if OS.has_environment("DAYS") else 35
	var winter_left := 0
	for s: int in seeds:
		var r := _play_to_win(s, days, days)
		print("seed %d: founded day %d, lost %s, pop %d on day %d" % [s, r.day, r.lost, r.pop, r.last_day])
		for key: String in r.seasons:
			var st: Dictionary = r.seasons[key]
			print("  %-12s pop %2d  left %s  cold %d  hungry %d  thirsty %d" % [key, st.pop, st.left, st.cold, st.hungry, st.thirsty])
			if key.ends_with("winter"):
				for reason: StringName in st.left:
					winter_left += int(st.left[reason])
	print("probe_winter: %d leavers in winter over %d seeds" % [winter_left, seeds.size()])
	quit(0)
