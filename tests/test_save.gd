extends SceneTree
## Saves are safe: a second save keeps the first as a backup, a broken file is refused
## without touching the running game, and the backup still opens.
##   godot --headless --path . -s res://tests/test_save.gd

var failures := 0


func check(cond: bool, label: String) -> void:
	print(("PASS " if cond else "FAIL ") + label)
	if not cond:
		failures += 1


func _init() -> void:
	var sim := Simulation.new()
	sim.setup()
	sim.new_game("res://data/scenarios/ancient.json", "ROM", 777)
	var path := "user://test_save/s.json"
	DirAccess.make_dir_recursive_absolute("user://test_save")
	for f in [path, path + ".bak", path + ".tmp"]:
		if FileAccess.file_exists(f):
			DirAccess.remove_absolute(f)
	check(sim.save_to(path) == OK, "first save")
	var t1 := sim.turn
	sim.end_turn()
	check(sim.save_to(path) == OK, "second save")
	check(FileAccess.file_exists(path + ".bak"), "the earlier save is kept as a backup")
	check(not FileAccess.file_exists(path + ".tmp"), "no half-written file left over")
	# break the newest save
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string("{\"version\": 1, \"turn\": 3")
	f.close()
	var turn_now := sim.turn
	var prov_now := sim.player_nation().province_count
	check(sim.load_from(path) != OK, "a broken save is refused")
	check(sim.turn == turn_now and sim.player_nation().province_count == prov_now, "the running game is untouched")
	f = FileAccess.open(path, FileAccess.WRITE)
	f.store_string("{\"version\": 1, \"turn\": 3}")
	f.close()
	check(sim.load_from(path) != OK, "a save missing parts is refused")
	check(sim.turn == turn_now, "still untouched")
	check(sim.load_from(path + ".bak") == OK and sim.turn == t1, "the backup opens at the earlier turn")
	sim.end_turn()
	check(sim.turn == t1 + 1, "and plays on")
	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)
