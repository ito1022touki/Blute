extends SceneTree
## Drives the real main scene without a window: menu -> pick -> play turns,
## build, recruit, move, save/load, every dialog, then the modern era.
## Prints SCRIPT ERRORs if any UI path breaks. Run:
##   godot --headless --path . -s res://tests/test_ui.gd

var failures := 0


func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		failures += 1


func _initialize() -> void:
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	var ui: GameUI = main.ui
	var sim: Simulation = main.sim

	main._on_start("res://data/scenarios/ancient.json")
	var rome := sim.nation_by_tag("ROM")
	main._click(rome.capital)
	check(ui.pick_nation == rome.id, "clicking the map picks a nation")
	main._on_nation_chosen(rome.id)
	await process_frame
	check(main.in_game and sim.player == rome.id, "game started as Rome")

	# build and recruit through the same calls the buttons use
	main._click(rome.capital)
	var built := sim.economy.build(rome, rome.capital, "barracks")
	check(built, "build barracks in the capital")
	check(sim.military.recruit(rome, rome.capital, 0), "recruit a unit")
	ui.refresh()

	# select own army and order it one province away
	main._select_units_at(rome.capital)
	check(not main.unit_layer.selected_ids.is_empty(), "own units selected")
	var target: int = sim.neighbors_of(rome.capital)[0]
	main._order_move(target)

	for i in 8:
		main._end_turn()
		ui._clear(ui._dialog_layer)
		await process_frame
	check(sim.turn == 8, "eight turns played through the controller (turn %d)" % sim.turn)

	# every tab and dialog
	for t in 5:
		ui._tab_index = t
		ui.refresh()
		await process_frame
	ui.focus_nation = sim.nation_by_tag("CAR").id
	ui.refresh()
	ui.show_era_change()
	ui.show_exiled()
	sim.politics.fire_event(rome, sim.rules.events[0])
	ui.show_next_event()
	var w := sim.diplomacy.declare_war(sim.nation_by_tag("CAR").id, rome.id)
	ui._tab_index = 3
	ui.refresh()
	if not sim.wars.is_empty():
		ui.show_peace_offer({"war": sim.wars[0]["id"], "from": sim.nation_by_tag("CAR").id, "terms": "white", "provinces": 0})
	ui.show_civil_war(rome.id, sim.nation_by_tag("CAR").id)
	await process_frame
	ui._clear(ui._dialog_layer)

	main._quick_save()
	var turn_saved := sim.turn
	main._end_turn()
	main._quick_load(true)
	await process_frame
	check(sim.turn == turn_saved and sim.player == rome.id, "quick save and load")

	main._to_menu()
	main._on_start("res://data/scenarios/modern.json")
	main._on_nation_chosen(sim.nation_by_tag("KOR").id)
	for i in 4:
		main._end_turn()
		ui._clear(ui._dialog_layer)
	ui._tab_index = 0
	ui.refresh()
	check(sim.turn == 4, "modern game runs (%s)" % sim.years_label())

	main._on_start("res://data/scenarios/ancient.json")
	main._on_nation_chosen(0)
	ui.autoplay = true
	for i in 3:
		main._end_turn()
	check(sim.turn == 3, "spectator mode runs")
	# more discontent is bad news: red, and less of it green
	var bad := UiTheme.BAD.to_html(false)
	var good := UiTheme.GOOD.to_html(false)
	var up := RichTip.colorize(UiText.effects({"discontent": 6, "stability": 2}, sim), false)
	check(up.find("#%s]+6" % bad) >= 0 and up.find("#%s]+2" % good) >= 0, "discontent +6 red, stability +2 green")
	var down := RichTip.colorize(UiText.effects({"war_exhaustion": -5}, sim), false)
	check(down.find("#%s]-5" % good) >= 0, "war exhaustion -5 green")
	# every medal, painted or drawn, is one round shape centred in its square
	var kinds := Array(UiIcons.SVG.keys()) + Array(Art.ICON_ALIAS.keys())
	var bad_medals := []
	for k in kinds:
		for px in [24, 34, 38, 48]:
			var why := UiAudit.medal_fault(UiFrames.medal(String(k), px))
			if why != "":
				bad_medals.append("%s@%d %s" % [k, px, why])
	check(bad_medals.is_empty(), "every medal is centred (%d kinds; off: %s)" % [kinds.size(), str(bad_medals.slice(0, 6))])
	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)
