extends SceneTree
## The start page asks for a people (민족) first, then one of its nations, through
## the real interface: the list shows every people, a people's card lists its living
## nations, taking one of them keeps the chosen people, taking an unrelated nation
## gives that nation's own people, watching keeps none, the tutorial skips the page,
## and the choice survives a quick save and load.
##   godot --headless --path . -s res://tests/test_people_pick.gd

var fails := 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	if not ok:
		fails += 1


func _find(n: Node, pred: Callable) -> Array:
	var out: Array = []
	if pred.call(n):
		out.append(n)
	for c in n.get_children():
		out.append_array(_find(c, pred))
	return out


func _initialize() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	var ui: GameUI = main.ui
	var sim: Simulation = main.sim

	# 1. the start page opens on the list of peoples
	main._on_start("res://data/scenarios/ancient.json")
	await process_frame
	var people_btns := _find(ui._pick_card, func(x): return x is Button and x.has_meta("people"))
	check(people_btns.size() == sim.ethnicity.list.size(), "every people is on the list (%d of %d)" % [people_btns.size(), sim.ethnicity.list.size()])

	# 2. pressing 예맥 shows its card with its nations
	var yem: Button = null
	for b in people_btns:
		if String(b.get_meta("people")) == "yemaek":
			yem = b
	check(yem != null, "예맥 is on the list")
	yem.pressed.emit()
	await process_frame
	check(ui.pick_eth == "yemaek", "pressing a people chooses it")
	var nat_btns := _find(ui._pick_card, func(x): return x is Button and x.has_meta("nation"))
	var ids := nat_btns.map(func(b): return int(b.get_meta("nation")))
	check(ids.has(sim.nation_by_tag("GJS").id) and ids.has(sim.nation_by_tag("BUY").id) and ids.has(sim.nation_by_tag("JIN").id),
		"its card lists 고조선, 부여 and 진국")
	check(not ids.has(sim.nation_by_tag("HAN").id), "and not 한")
	var pins := ui._pick_pins.get_children().filter(func(p): return not p.is_queued_for_deletion())
	check(pins.size() == ids.size(), "the map plates show the people's nations (%d)" % pins.size())

	# 3. pressing 부여 opens its nation card (still the people chosen), start keeps 예맥
	for b in nat_btns:
		if int(b.get_meta("nation")) == sim.nation_by_tag("BUY").id:
			b.pressed.emit()
	await process_frame
	check(ui.pick_nation == sim.nation_by_tag("BUY").id, "pressing a nation looks at it")
	var line := _find(ui._pick_card, func(x): return x is Label and x.get_meta("ui_name", "") == "나라의 민족")
	check(line.size() == 1 and "예맥" in String(line[0].text), "the nation card names its people")
	ui.nation_chosen.emit(ui.pick_nation)
	await process_frame
	check(sim.player == sim.nation_by_tag("BUY").id, "the game starts as 부여")
	check(sim.ethnicity.player_eth == "yemaek", "the player's people is 예맥")

	# 4. save and load keep it
	main._quick_save()
	await process_frame
	sim.ethnicity.set_player("")
	main._quick_load()
	await process_frame
	check(main.sim.ethnicity.player_eth == "yemaek", "a quick load brings back 예맥")

	# 5. a people chosen, then an unrelated nation clicked on the map: its own people
	main._on_start("res://data/scenarios/ancient.json")
	await process_frame
	check(ui.pick_eth == "", "a new game starts with no people chosen")
	ui.pick_eth = "yemaek"
	main._click(main.sim.nation_by_tag("HAN").capital)
	await process_frame
	line = _find(ui._pick_card, func(x): return x is Label and x.get_meta("ui_name", "") == "나라의 민족")
	check(line.size() == 1 and "이어져 있지 않습니다" in String(line[0].text), "an unrelated nation says so")
	ui.nation_chosen.emit(ui.pick_nation)
	await process_frame
	check(main.sim.ethnicity.player_eth == "huaxia", "taking 한 makes the player 화하")

	# 6. a nation clicked without choosing a people: its own people
	main._on_start("res://data/scenarios/ancient.json")
	await process_frame
	main._click(main.sim.nation_by_tag("ROM").capital)
	await process_frame
	ui.nation_chosen.emit(ui.pick_nation)
	await process_frame
	check(main.sim.ethnicity.player_eth == "latin", "로마 picked straight from the map is 라틴인")

	# 7. watching: no people
	main._on_start("res://data/scenarios/ancient.json")
	await process_frame
	ui.nation_chosen.emit(0)
	await process_frame
	check(main.sim.ethnicity.player_eth == "", "watching has no people")

	# 8. back from a nation to the people's card
	main._on_start("res://data/scenarios/ancient.json")
	await process_frame
	ui.pick_eth = "celt"
	ui.refresh_pick()
	main._click(main.sim.nation_by_tag("ARV").capital)
	await process_frame
	ui.pick_reset.emit()
	await process_frame
	check(ui.pick_nation == 0 and ui.pick_eth == "celt", "the back button returns to the people's card")
	check(_find(ui._pick_card, func(x): return x is Button and x.has_meta("nation")).size() >= 9, "켈트인 lists its tribes")

	# 9. the tutorial skips the page and gets its realm's people
	main._on_start(Tutorial.SCENARIO)
	await process_frame
	check(main.sim.player != 0 and main.sim.ethnicity.player_people() != "", "the tutorial starts at once with a people (%s)" % main.sim.ethnicity.player_people())

	print("FAILURES %d" % fails)
	quit(1 if fails > 0 else 0)
