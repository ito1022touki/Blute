extends SceneTree
## Right-click with nothing picked opens the nation card (나라 정보): ruler,
## government, people, five figures and how it stands with us. With a unit or
## an army picked a right-click stays an order, and so for a moment after a
## pick is let go. The card fits a small window.
##   godot --headless --path . -s res://tests/test_nation_card.gd

var fails := 0

func ok(c: bool, what: String) -> void:
	if c:
		print("ok  ", what)
	else:
		fails += 1
		print("FAIL ", what)


func _find(n: Node, name: String) -> Node:
	if n.name == name:
		return n
	for c in n.get_children():
		var f := _find(c, name)
		if f != null:
			return f
	return null


func _initialize() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	main._on_start("res://data/scenarios/ancient.json")
	main._on_nation_chosen(main.sim.nation_by_tag("ROM").id)
	await process_frame
	await process_frame
	var sim: Simulation = main.sim
	var ui = main.ui
	for i in 10:                      # opening scrolls (if any) out of the way
		if not ui.has_dialog():
			break
		ui.pick_dialog_choice(0)
		await process_frame
	print("dialogs left at start: ", ui.has_dialog())
	var car := sim.nation_by_tag("CAR")
	var rom := sim.player_nation()
	ok(car != null and rom != null, "Rome played, Carthage alive")
	var cp := car.capital
	main.unit_layer.selected_ids.clear()
	if ui.army_bar != null:
		ui.army_bar.sel = 0
	main._pick_seen_ms = -100000
	ok(main._nation_card_ok(cp), "nothing picked: a right-click on Carthage opens the card")
	ok(not main._nation_card_ok(0), "no card on the sea")
	# a unit picked: a right-click is an order
	var mine: Array = sim.military.units_of(rom.id)
	ok(not mine.is_empty(), "Rome has units")
	main.unit_layer.selected_ids[int(mine[0]["id"])] = true
	await process_frame
	ok(not main._nation_card_ok(cp), "unit picked: no card")
	# just let go: still an order for a moment
	main.unit_layer.selected_ids.clear()
	ok(not main._nation_card_ok(cp), "right after letting go: no card")
	await create_timer(0.5).timeout
	ok(main._nation_card_ok(cp), "half a second later: card")
	# the card itself
	ok(NationCard.open(ui, car.id), "card opens")
	await process_frame
	await process_frame
	ok(ui.has_dialog(), "card is a scroll")
	ok(not main._nation_card_ok(cp), "no second card over the first")
	var layer: Node = ui._dialog_layer
	var card := _find(layer, "Ruler") as Label
	ok(card != null and card.text.find(sim.rulers.title_of(car)) >= 0 and card.text.find(sim.rulers.display_name(car)) >= 0,
		"ruler line: %s" % (card.text if card != null else "?"))
	var line := _find(layer, "Line") as Label
	ok(line != null and line.text.find(sim.rules.ideology_name(car.gov)) >= 0 and line.text.find(sim.place_name(car.capital)) >= 0,
		"government and capital: %s" % (line.text if line != null else "?"))
	var stand := _find(layer, "Standing") as Label
	ok(stand != null and stand.text.begins_with("중립") or (stand != null and stand.text.find("전쟁") >= 0), "standing with us: %s" % (stand.text if stand != null else "?"))
	var fig := _find(layer, "Figures")
	ok(fig != null and fig.get_child_count() <= 5 and fig.get_child_count() >= 4, "at most five figures")
	# war shows red, alliance green
	var st: Array = NationCard.standing(sim, car)
	sim.diplomacy.declare_war(rom.id, car.id, "conquest")
	st = NationCard.standing(sim, car)
	ok(String(st[0]).find("전쟁") >= 0 and st[1] == NationCard.INK_BAD, "at war reads red")
	ok(String(NationCard.standing(sim, rom)[0]) == "우리 나라", "our own card says so")
	# fits a 1366x768 window
	for sz in [Vector2i(1366, 768), Vector2i(1600, 900)]:
		root.size = sz
		await process_frame
		await process_frame
		var vr: Rect2 = ui.get_viewport().get_visible_rect()
		var inside := true
		for c in layer.get_children():
			for p in c.get_children():
				if p is Control:
					var r: Rect2 = (p as Control).get_global_rect()
					if r.position.x < -1 or r.position.y < -1 or r.end.x > vr.size.x + 1 or r.end.y > vr.size.y + 1:
						inside = false
		ok(inside, "card inside the window at %dx%d" % [sz.x, sz.y])
	# its first choice opens diplomacy on Carthage
	ok(ui.pick_dialog_choice(0), "first choice: 외교 열기")
	await process_frame
	ok(ui.focus_nation == car.id, "diplomacy points at Carthage")
	ok(not ui.has_dialog(), "card closed")
	print("FAILURES ", fails)
	quit(1 if fails > 0 else 0)
