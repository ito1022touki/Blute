extends SceneTree
## 노선 in real time moves every month (it used to move once a ten-year turn, so the
## bar sat still for minutes): progress counts months, a step takes about 1-3 years.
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
	main._on_nation_chosen(sim.nation_by_tag("HAN").id)
	await process_frame
	var me := sim.player_nation()
	sim.realtime = true
	sim.player_auto_pick = false
	me.route_node = ""
	var av: Array = sim.politics.available_nodes(me)
	check(not av.is_empty(), "a 노선 step to start")
	if av.is_empty():
		_done(); return
	var id := String(av[0]["id"])
	check(sim.politics.start_node(me, id), "the player starts %s" % id)
	var node: Dictionary = sim.rules.route_node(me.route_set, id)
	var need := sim.politics.route_len(node)
	check(need >= 4 and need <= 100, "a step takes months, not decades (%d months)" % need)
	var f0 := sim.politics.route_fraction(me)
	sim._month()
	sim._month()
	var f1 := sim.politics.route_fraction(me)
	check(f1 > f0, "two months later the bar moved (%.3f -> %.3f)" % [f0, f1])
	var txt := sim.politics.route_left_text(me, node)
	check(txt.contains("개월") or txt.contains("년"), "time left in years/months (%s)" % txt)
	for i in need + 2:
		sim._month()
	check(me.route_done.has(id), "the step finished within its months")
	check(me.route_node == "", "the player's 노선 slot is empty again (no auto pick)")
	_done()

func _done() -> void:
	print("FAILURES: %d" % fails)
	quit(1 if fails > 0 else 0)
