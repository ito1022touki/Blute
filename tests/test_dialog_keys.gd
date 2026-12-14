extends SceneTree
## Number keys pick a scroll's choices; Enter takes a lone one.

var fails := 0

func ok(c: bool, what: String) -> void:
	if c:
		print("ok  ", what)
	else:
		fails += 1
		print("FAIL ", what)

func _initialize() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	var ui = main.ui
	var picked := [-1]
	ui.dialog("시험", "고르기", [["하나", func(): picked[0] = 0], ["둘", func(): picked[0] = 1]])
	await process_frame
	ok(ui.has_dialog(), "dialog open")
	ok(not ui.pick_dialog_choice(-1), "enter does not take one of two")
	ok(ui.pick_dialog_choice(1), "key 2 picks")
	ok(picked[0] == 1, "second choice ran")
	await process_frame
	ok(not ui.has_dialog(), "dialog closed")
	ui.dialog("시험", "하나뿐", [["확인", func(): picked[0] = 9]])
	await process_frame
	ok(not ui.pick_dialog_choice(3), "key 4 out of range")
	ok(ui.pick_dialog_choice(-1), "enter takes lone choice")
	ok(picked[0] == 9, "lone choice ran")
	# leaving a game keeps it in the autosave
	main._on_start("res://data/scenarios/ancient.json")
	main._on_nation_chosen(main.sim.nation_by_tag("ROM").id)
	await process_frame
	main.sim.end_turn()
	if FileAccess.file_exists(main.AUTOSAVE):
		DirAccess.remove_absolute(main.AUTOSAVE)
	main._to_menu()
	ok(FileAccess.file_exists(main.AUTOSAVE), "menu exit wrote the autosave")
	var s2 := Simulation.new()
	s2.setup()
	ok(s2.load_from(main.AUTOSAVE) == OK if s2.has_method("load_from") else false, "autosave loads")
	print("FAILURES ", fails)
	quit(1 if fails > 0 else 0)
