extends SceneTree
## The tutorial in stack war (묶음 부대, the default): no army is made, the
## steps speak of stacks, and every step can be met in order: click a unit,
## press a stack card, move, research, 노선, settle, war, right-click 마한's
## land to attack, win, a ship, 제주, save.
##   godot --headless --path . -s res://tests/test_tutorial_stacks.gd

var failures := 0


func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		failures += 1


func _tick(t: Tutorial) -> void:
	t._poll = 1.0
	t._process(0.0)


func _initialize() -> void:
	DisplayPrefs._ints["war_style"] = 0
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	var ui: GameUI = main.ui
	var sim: Simulation = main.sim
	main._on_start(Tutorial.SCENARIO)
	await process_frame
	var me := sim.player_nation()
	var foe := sim.nation_by_tag("MAH")
	var t: Tutorial = ui.tutorial
	check(t != null and t.S == Tutorial.STACK_STEPS, "the stack steps are in use")
	check(sim.fronts.armies_of(me.id).is_empty(), "no army is made")
	check(sim.military.land_units_of(me.id).size() >= 5, "five ready units (%d)" % sim.military.land_units_of(me.id).size())
	for s in Tutorial.STACK_STEPS:
		check(String(s[1]).split("\n").size() <= 2, "step text is at most two lines: " + String(s[0]))
		check(not String(s[1]).contains("전선") and not String(s[1]).contains("화살표"), "no fronts or arrows in: " + String(s[0]))
	# 1 camera
	ui._camera.zoom *= 1.4
	_tick(t)
	check(t.step == 1, "camera finishes step 1")
	# 2 a click picks a whole stack
	var u0: Dictionary = sim.military.land_units_of(me.id)[0]
	main._select_units_at(int(u0["p"]))
	_tick(t)
	check(t.step == 2, "picking a unit finishes step 2")
	# 3 a stack card
	ui.army_bar._sig = ""
	ui.army_bar.refresh()
	await process_frame
	check(t._target() == ui.army_bar._cards, "step 3 rings the stack cards")
	var st := WarStacks.stacks(sim, me.id)
	ui.army_command.emit("stack", int(st[0]["pid"]))
	_tick(t)
	check(t.step == 3, "pressing a stack card finishes step 3")
	# 4 move
	var dest := 0
	for pid in sim.provinces_of(me.id):
		if pid != int(st[0]["pid"]) and sim.military.find_path(me.id, int(st[0]["pid"]), pid, 2500, false).size() >= 2:
			dest = pid
			break
	main._order_move(dest)
	_tick(t)
	check(t.step == 4, "a right-click move finishes step 4")
	# 5 research, 6 노선, 7 settle
	var opts := sim.economy.available_techs(me)
	me.research_tech = String(opts[0]) if typeof(opts[0]) == TYPE_STRING else String(opts[0].get("id", ""))
	_tick(t)
	sim.pick_queue["route"].append(String(sim.politics.available_nodes(me)[0]["id"]))
	_tick(t)
	var sp = ui.settle_pick()
	for pid in Tutorial.info(sim)["settle"]:
		sp.toggle(int(pid))
	sp.go()
	_tick(t)
	check(t.step == 7, "research, 노선 and settling finish steps 5-7 (%d)" % t.step)
	# 8 war
	sim.truces.clear()
	check(sim.diplomacy.declare_war(me.id, foe.id), "declare war on 마한")
	_tick(t)
	check(t.step == 8, "war finishes step 8")
	# 9 attack: every land unit right-clicks 마한's capital
	main.unit_layer.selected_ids.clear()
	for u in sim.military.land_units_of(me.id):
		main.unit_layer.selected_ids[int(u["id"])] = true
	main._order_move(foe.capital)
	_tick(t)
	check(t.step == 9, "a right-click on 마한's land finishes step 9")
	# 10 win: keep sending everyone at what is left of 마한
	var days := 0
	while days < 500 and t.step == 9:
		main._rt_day()
		days += 1
		if days % 10 == 0 and foe.is_alive():
			var left := sim.provinces_of(foe.id)
			var aim := 0
			for p in left:
				if sim.controller[p] != me.id:
					aim = p
					break
			if aim > 0:
				main.unit_layer.selected_ids.clear()
				for u in sim.military.land_units_of(me.id):
					if (u["path"] as Array).is_empty():
						main.unit_layer.selected_ids[int(u["id"])] = true
				if not main.unit_layer.selected_ids.is_empty():
					main._order_move(aim)
		_tick(t)
	print("마한 gave up after %d days" % days)
	check(t.step == 10, "the war is won within 500 days (%d)" % days)
	check(sim.fronts.armies_of(me.id).is_empty(), "still no armies")
	# 11 ship, 12 제주, 13 save
	var ship := -1
	for i in sim.rules.units.size():
		if bool(sim.rules.units[i].get("naval", false)) and sim.military.can_recruit(me, 1836, i) == "":
			ship = i
			break
	check(ship >= 0 and sim.military.recruit(me, 1836, ship), "a ship can be built")
	_tick(t)
	check(t.step == 11, "a ship finishes step 11")
	var isle := int(Tutorial.info(sim)["island"])
	for lu in sim.military.land_units_of(me.id):
		if sim.military.order_move(int(lu["id"]), isle):
			break
	days = 0
	while days < 250 and t.step == 11:
		main._rt_day()
		days += 1
		if days % 5 == 0:
			_tick(t)
	check(t.step == 12, "landing on 제주 finishes step 12 (%d days)" % days)
	main._quick_save()
	_tick(t)
	check(t.finished, "saving ends the tutorial")
	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)
