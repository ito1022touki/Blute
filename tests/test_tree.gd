extends SceneTree
## Research and 노선: the player's slot stays empty when one finishes (points
## banked, capped), AI nations still choose by themselves, the setting brings
## the old behaviour back, and the full-screen tree pages build and pick.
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
	var han := sim.nation_by_tag("HAN")
	main._on_nation_chosen(han.id)
	await process_frame
	var ui: GameUI = main.ui
	var me := sim.player_nation()
	check(me != null, "a player nation")
	if me == null:
		_done(); return
	sim.player_auto_pick = false
	var eco := sim.economy

	# --- the player's research
	var opts := eco.available_techs(me)
	check(opts.size() >= 2, "several techs to choose from (%d)" % opts.size())
	var tid: String = opts[0]
	me.research_tech = tid
	me.research_progress = eco.tech_cost(me, tid) - 1.0
	eco._research(me, 21.0)
	check(me.techs.has(tid), "the research finished")
	check(me.research_tech == "", "the player's slot is empty after finishing (got '%s')" % me.research_tech)
	check(absf(me.research_progress - 20.0) < 0.01, "the leftover stays banked (%.1f)" % me.research_progress)
	eco._research(me, 30.0)
	check(me.research_tech == "", "still empty a turn later")
	check(absf(me.research_progress - 50.0) < 0.01, "points keep banking while empty (%.1f)" % me.research_progress)
	me.research_progress = 390.0
	eco._research(me, 50.0)
	check(absf(me.research_progress - 400.0) < 0.01, "the bank is capped at 400 (%.1f)" % me.research_progress)
	var alerts := AlertRules.collect(sim)
	check(alerts.any(func(a): return a["key"] == "research" and String(a["title"]).contains("빈 연구 슬롯")), "the alert says 빈 연구 슬롯")

	# --- AI still chooses by itself
	var ai_n: NationRegistry.Nation = null
	for n in sim.alive_nations():
		if n.id != me.id and eco.available_techs(n).size() >= 2:
			ai_n = n
			break
	check(ai_n != null, "an AI nation with research to do")
	if ai_n != null:
		var at: String = eco.available_techs(ai_n)[0]
		ai_n.research_tech = at
		ai_n.research_progress = eco.tech_cost(ai_n, at) - 1.0
		eco._research(ai_n, 5.0)
		check(ai_n.techs.has(at) and ai_n.research_tech != "", "the AI picked its next research (%s)" % ai_n.research_tech)
		ai_n.route_node = ""
		if not sim.politics.available_nodes(ai_n).is_empty():
			sim.politics._routes(ai_n)
			check(ai_n.route_node != "", "the AI picked its next 노선 step")

	# --- the player's 노선 stays empty
	me.route_node = ""
	sim.politics._routes(me)
	check(me.route_node == "", "the player's 노선 slot stays empty")

	# --- the setting restores the old behaviour
	sim.player_auto_pick = true
	var t2: String = eco.available_techs(me)[0]
	me.research_tech = t2
	me.research_progress = eco.tech_cost(me, t2)
	eco._research(me, 1.0)
	check(me.research_tech != "" or eco.available_techs(me).is_empty(), "with 자동 선택 on the next research is chosen")
	sim.player_auto_pick = false
	me.research_tech = ""

	# --- the research page
	ui.open_tree("research")
	await process_frame
	var page: Control = ui._tree
	check(page != null and is_instance_valid(page), "the research page opens")
	if page != null:
		check(page._items.size() >= 10, "it lays out the era's techs (%d)" % page._items.size())
		var pick := ""
		for it in page._items:
			if page.state(it["id"]) == "open":
				pick = it["id"]
				break
		check(pick != "", "a tech that can be picked")
		page.choose(pick)
		check(me.research_tech == pick, "a click picks it (%s)" % me.research_tech)
		# a locked one queues the way to it
		var locked := ""
		for it in page._items:
			if page.state(it["id"]) == "locked" and page.path_to(it["id"]).size() >= 2:
				locked = it["id"]
				break
		if locked != "":
			me.research_tech = ""
			var path: Array = page.path_to(locked)
			page.choose(locked)
			check(me.research_tech == path[0], "clicking a locked tech starts the first step (%s)" % me.research_tech)
			check(sim.pick_queue["tech"].back() == locked, "and queues the rest up to it")
		page.queue_redraw()
		await process_frame
		page.close()
		await process_frame

	# --- the 노선 page
	ui.open_drawer("노선")
	await process_frame
	var rp: Control = ui._tree
	check(rp != null and is_instance_valid(rp) and rp.kind == "route", "the 노선 drawer opens the full page")
	if rp != null and is_instance_valid(rp):
		check(rp._items.size() >= 3, "it lays out the route's steps (%d)" % rp._items.size())
		var open_id := ""
		for it in rp._items:
			if rp.state(it["id"]) == "open":
				open_id = it["id"]
				break
		check(open_id != "", "a 노선 step that can be picked")
		if open_id != "":
			rp.choose(open_id)
			check(me.route_node == open_id, "a click starts the 노선 step")
		rp.close()
	_done()

func _done() -> void:
	print("FAILURES: %d" % fails)
	quit()
