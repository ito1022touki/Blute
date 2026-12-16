extends SceneTree
## The separate tutorial: its scenario loads with the player's realm already
## chosen, every step's check can be met by scripted actions in order and the
## card walks to the end, skipping works, the tutorial keeps its own save file,
## and a normal new game has no tutorial. The fronts version (전쟁: 전선, the default).
##   godot --headless --path . -s res://tests/test_tutorial.gd

var failures := 0


func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		failures += 1


## The step card covers neither what the step rings nor the land it is about.
func _card_clear(t: Tutorial) -> bool:
	t._card_at = -1
	t._place_card()
	var cr: Rect2 = t._card.get_global_rect()
	for r in t._keep_clear():
		if (r as Rect2).intersects(cr):
			print("  card %s covers %s" % [cr, r])
			return false
	return true


func _tick(t: Tutorial) -> void:
	t._poll = 1.0
	t._process(0.0)


func _initialize() -> void:
	DisplayPrefs._ints["war_style"] = 1     # this walks the fronts tutorial (자세히); test_tutorial_stacks the 묶음 one
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	var ui: GameUI = main.ui
	var sim: Simulation = main.sim

	main._on_start(Tutorial.SCENARIO)
	await process_frame
	check(sim.scenario_id == "tutorial", "tutorial scenario loads")
	var me := sim.player_nation()
	check(me != null and me.tag == "JIN", "no nation choosing: the player leads 진국")
	check(main.in_game and not main.picking, "straight into the game")
	var t: Tutorial = ui.tutorial
	check(t != null and is_instance_valid(t), "the step card is up")
	check(ui.guide == null or not is_instance_valid(ui.guide), "the first-game guide stays away")
	var foe := sim.nation_by_tag("MAH")
	check(foe != null and sim.alive_nations().size() == 2, "only 진국 and a weak 마한")
	check(me.techs.has("sailing") and sim.has_building(1836, "harbor"), "항해술 and a harbour")
	check(sim.fronts.armies_of(me.id).size() == 1, "one army ready")
	for s in Tutorial.STEPS:
		check(String(s[1]).split("\n").size() <= 2, "step text is at most two lines: " + String(s[0]))

	var cam: Camera2D = ui._camera
	# 1 camera
	check(t.step == 0, "starts at step 1")
	_tick(t)
	check(t.step == 0, "nothing done: still step 1")
	cam.zoom *= 1.4
	_tick(t)
	check(t.step == 1, "zooming the camera finishes step 1")
	# 2 a unit
	var a: Dictionary = sim.fronts.armies_of(me.id)[0]
	var units := sim.fronts.units_in(a)
	main._select_units_at(int(units[0]["p"]))
	ui.army_bar._sig = ""
	ui.army_bar.refresh()
	_tick(t)
	check(t.step == 2, "picking a unit finishes step 2")
	# 3 the army
	ui.army_bar.sel = int(a["id"])
	main._army_command("select", int(a["id"]))
	_tick(t)
	check(t.step == 3, "picking the army finishes step 3")
	await process_frame
	check(t._target() == ui.army_bar._roster, "step 4 rings the division chips")
	check(_card_clear(t), "step 4: the card keeps off the division chips")
	# 4 one division
	main._army_command("pick:%d" % int(units[1]["id"]), int(a["id"]))
	_tick(t)
	check(t.step == 4, "picking one division finishes step 4")
	# 5 move
	var u: Dictionary = units[1]
	var dest := 0
	for pid in sim.provinces_of(me.id):
		if pid != int(u["p"]) and sim.military.order_move(int(u["id"]), pid):
			dest = pid
			break
	_tick(t)
	check(dest > 0 and t.step == 5, "ordering a move finishes step 5")
	# 6 research
	var opts := sim.economy.available_techs(me)
	me.research_tech = String(opts[0]) if typeof(opts[0]) == TYPE_STRING else String(opts[0].get("id", ""))
	_tick(t)
	check(t.step == 6, "picking research finishes step 6")
	# 7 노선
	var nodes: Array = sim.politics.available_nodes(me)
	check(not nodes.is_empty(), "a 노선 step can be picked")
	sim.pick_queue["route"].append(String(nodes[0]["id"]))
	_tick(t)
	check(t.step == 7, "picking a 노선 finishes step 7")
	# 8 settle two places with the picker
	var sp := ui.settle_pick()
	for pid in Tutorial.info(sim)["settle"]:
		sp.toggle(int(pid))
	check(sp.marks.size() == 2, "Shift+click marks two places (%d)" % sp.marks.size())
	sp.go()
	_tick(t)
	check(t.step == 8, "개척 (2곳) finishes step 8")
	# 9 war
	sim.truces.clear()
	check(sim.diplomacy.declare_war(me.id, foe.id), "declare war on 마한")
	_tick(t)
	check(t.step == 9, "declaring war finishes step 9")
	await process_frame
	var vr: Rect2 = t.get_viewport_rect()
	check(vr.encloses(t._land_rect()), "step 10: 마한's land is brought on screen (%s in %s)" % [t._land_rect(), vr])
	check(_card_clear(t), "step 10: the card keeps off the order row and 마한's land")
	# with no army picked the order row is empty: the army cards get the ring, not a flat bar
	var keep_sel: int = ui.army_bar.sel
	ui.army_bar.sel = 0
	ui.army_bar._sig = ""
	ui.army_bar.refresh()
	await process_frame
	check(t._target() == ui.army_bar._cards, "step 10 with no army picked rings the army cards")
	ui.army_bar.sel = keep_sel
	ui.army_bar._sig = ""
	ui.army_bar.refresh()
	await process_frame
	# 10-12 front, arrow, clear
	a = sim.fronts.armies_of(me.id)[0]
	sim.fronts.set_front(a, foe.id)
	_tick(t)
	check(t.step == 10, "a front line finishes step 10")
	sim.fronts.set_arrow(a, foe.capital)
	_tick(t)
	check(t.step == 11, "an attack arrow finishes step 11")
	main._army_command("clear", int(a["id"]))
	_tick(t)
	check(t.step == 12, "전선 지우기 finishes step 12")
	# 13 beat 마한: the real game in real time, sped up
	sim.fronts.set_front(a, foe.id)
	sim.fronts.set_arrow(a, foe.capital)
	sim.fronts.launch(a)
	var days := 0
	while days < 400 and t.step == 12:
		main._rt_day()
		days += 1
		_tick(t)
	print("마한 gave up after %d days (progress %.0f, alive %s)" % [days, sim.diplomacy.surrender_progress(foe.id), str(foe.is_alive())])
	check(t.step == 13, "the war is won within 400 days (%d)" % days)
	check(days >= 7, "the war is not over after one battle (%d days)" % days)
	# 14 a ship in the harbour
	var ship := -1
	for i in sim.rules.units.size():
		if bool(sim.rules.units[i].get("naval", false)) and sim.military.can_recruit(me, 1836, i) == "":
			ship = i
			break
	check(ship >= 0 and sim.military.recruit(me, 1836, ship), "a ship can be built at the port")
	_tick(t)
	check(t.step == 14, "building a ship finishes step 14")
	# 15 across the sea to 제주
	var isle := int(Tutorial.info(sim)["island"])
	await process_frame
	var isle_at: Vector2 = t.get_viewport().get_canvas_transform() * Vector2(main.map_data.get_province(isle)["center"])
	check(t.get_viewport_rect().has_point(isle_at), "step 15: 제주 is on screen (%s)" % isle_at)
	check(_card_clear(t), "step 15: the card keeps off 제주 and the port")
	var crossed := false
	for lu in sim.military.units_of(me.id):
		if not sim.military.is_naval(lu) and sim.military.order_move(int(lu["id"]), isle):
			crossed = true
			break
	check(crossed, "an army can be sent across the sea to 제주")
	days = 0
	while days < 200 and t.step == 14:
		main._rt_day()
		days += 1
		if days % 5 == 0:
			_tick(t)
	check(t.step == 15, "the army lands on 제주 (%d days)" % days)
	# 16 save: its own file, not the quick save
	var quick_before := FileAccess.get_modified_time(main.QUICKSAVE) if FileAccess.file_exists(main.QUICKSAVE) else -1
	main._quick_save()
	check(FileAccess.file_exists(Tutorial.SAVE), "F5 in the tutorial writes the tutorial save")
	var quick_after := FileAccess.get_modified_time(main.QUICKSAVE) if FileAccess.file_exists(main.QUICKSAVE) else -1
	check(quick_before == quick_after, "the normal quick save is untouched")
	_tick(t)
	check(t.finished, "the guide reaches the end")
	await process_frame
	check(ui.has_dialog(), "the end card is up (튜토리얼 끝)")
	var auto_before := FileAccess.get_modified_time(main.AUTOSAVE) if FileAccess.file_exists(main.AUTOSAVE) else -1
	main._save_on_leave()
	var auto_after := FileAccess.get_modified_time(main.AUTOSAVE) if FileAccess.file_exists(main.AUTOSAVE) else -1
	check(auto_before == auto_after, "leaving the tutorial does not touch the autosave")
	ui._clear(ui._dialog_layer)

	# skipping, from a fresh tutorial
	main._on_start(Tutorial.SCENARIO)
	await process_frame
	var t2: Tutorial = ui.tutorial
	check(t2 != null and is_instance_valid(t2) and t2.step == 0, "replayable: a fresh tutorial starts at step 1")
	t2.end(true)
	await process_frame
	check(not is_instance_valid(t2), "건너뛰기 closes the card")
	check(ui.has_dialog(), "and shows the end card")
	ui._clear(ui._dialog_layer)

	# a normal game has none of it
	main._on_start("res://data/scenarios/ancient.json")
	main._on_nation_chosen(sim.nation_by_tag("ROM").id)
	await process_frame
	check(not Tutorial.on(sim), "a normal new game is not the tutorial")
	check(ui.tutorial == null or not is_instance_valid(ui.tutorial), "a normal new game has no tutorial card")

	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)
