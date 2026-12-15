extends SceneTree
## 노선 never runs dry (QA #5): once every tree is finished the nation moves to the
## repeatable "시대의 과제" set, whose steps can be taken again (longer each time).
var fails := 0
func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	if not ok: fails += 1

func _initialize() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	main._on_start("res://data/scenarios/ancient.json")
	await process_frame
	var sim: Simulation = main.sim
	main._on_nation_chosen(sim.nation_by_tag("CAR").id if sim.nation_by_tag("CAR") != null else sim.nation_by_tag("HAN").id)
	await process_frame
	var me := sim.player_nation()
	sim.realtime = true
	sim.player_auto_pick = true
	var empty_run := 0
	var worst := 0
	var reached := -1
	var repeats := 0
	for m in 480:
		sim._month()
		if not me.is_alive():
			break
		if me.route_set == sim.politics.REPEAT_SET:
			if reached < 0:
				reached = m
			if me.route_node == "":
				empty_run += 1
				worst = maxi(worst, empty_run)
			else:
				empty_run = 0
	for id in me.route_done:
		if String(id).begins_with("era_"):
			repeats += 1
	print("%s: repeat set from month %d, %d repeat steps done, longest empty run %d months, done %d" % [me.name, reached, repeats, worst, me.route_done.size()])
	check(me.is_alive(), "the nation lived 40 years")
	check(reached >= 0, "the nation reached the repeatable set within 40 years")
	check(worst <= 1, "the 노선 slot was never empty more than a month after the tree (%d)" % worst)
	check(repeats >= 3, "repeatable steps were taken (%d)" % repeats)
	var node: Dictionary = sim.rules.route_node(sim.politics.REPEAT_SET, "era_order")
	var l0 := sim.politics.route_len(node)
	var l1 := sim.politics.route_len(node, me)
	check(sim.politics.times_done(me, node) == 0 or l1 > l0, "a repeated step takes longer (%d -> %d)" % [l0, l1])
	_done()

func _done() -> void:
	print("FAILURES: %d" % fails)
	quit(1 if fails > 0 else 0)
