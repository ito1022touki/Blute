extends SceneTree
## Stack war (묶음 부대, the default): the player has no armies or fronts; a
## click on a stack picks every land unit of ours in that province, a
## right-click sends them together at the slowest one's pace, battles settle
## themselves. The bar above the bottom panel lists stacks, with no order
## buttons; Ctrl+1 picks the biggest stack.
##   godot --headless --path . -s res://tests/test_war_stacks.gd

var fails := 0

func ok(c: bool, what: String) -> void:
	if c:
		print("ok  ", what)
	else:
		fails += 1
		print("FAIL ", what)


func _initialize() -> void:
	DisplayPrefs._ints["war_style"] = 0
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	main._on_start("res://data/scenarios/ancient.json")
	main._on_nation_chosen(main.sim.nation_by_tag("ROM").id)
	await process_frame
	var sim: Simulation = main.sim
	var ui = main.ui
	var rom := sim.player_nation()
	ok(WarStacks.on(), "stack war is on when chosen (전쟁: 묶음)")
	ok(not sim.player_auto_army, "no automatic army for the player")
	ok(sim.fronts.armies_of(rom.id).is_empty(), "the player has no armies")

	# stacks and the bar
	var st := WarStacks.stacks(sim, rom.id)
	ok(not st.is_empty(), "Rome has stacks (%d)" % st.size())
	var total := 0
	for s in st:
		total += (s["units"] as Array).size()
	ok(total == sim.military.land_units_of(rom.id).size(), "every land unit is in one stack")
	ui.army_bar._sig = ""
	ui.army_bar.refresh()
	await process_frame
	ok(ui.army_bar._cards.get_child_count() == mini(st.size(), WarStacks.MAX_CARDS) + (1 if st.size() > WarStacks.MAX_CARDS else 0),
		"one card a stack (%d cards)" % ui.army_bar._cards.get_child_count())
	ok(ui.army_bar._orders.get_child_count() == 0, "no order buttons")

	# a card (or Ctrl+1) picks the whole biggest stack
	main._army_hotkey(0)
	var big: Dictionary = st[0]
	var want := {}
	for u in big["units"]:
		want[int(u["id"])] = true
	ok(main.unit_layer.selected_ids.size() == want.size(), "Ctrl+1 picks the biggest stack (%d units)" % want.size())
	var all_in := true
	for k in main.unit_layer.selected_ids:
		if not want.has(int(k)):
			all_in = false
	ok(all_in, "and only that stack")

	# a stack with cavalry and foot marches together
	var cap := rom.capital
	var foot := -1
	var horse := -1
	for i in sim.rules.units.size():
		var c := String(sim.rules.units[i].get("class", ""))
		if foot < 0 and c == "spear":
			foot = i
		if horse < 0 and c in ["light_cav", "heavy_cav"]:
			horse = i
	ok(foot >= 0 and horse >= 0, "a foot and a horse kind")
	for u in sim.military.land_units_of(rom.id).duplicate():
		if int(u["p"]) == cap:
			sim.units.erase(u)
	var a: Dictionary = sim.military._new_unit(rom.id, foot, cap)
	var b: Dictionary = sim.military._new_unit(rom.id, horse, cap)
	# a far province of our own, by land
	var far := 0
	var best := 0.0
	var home: Vector2 = sim.map.get_province(cap)["center"]
	for p in sim.provinces_of(rom.id):
		var path := sim.military.find_path(rom.id, cap, p, 2500, false)
		if path.size() >= 3:
			var d := (sim.map.get_province(p)["center"] as Vector2).distance_to(home)
			if d > best:
				best = d
				far = p
	ok(far > 0, "a province three steps away or more")
	main.unit_layer.selected_ids.clear()
	main.unit_layer.selected_ids[int(a["id"])] = true
	main.unit_layer.selected_ids[int(b["id"])] = true
	main._order_move(far)
	ok(int(a.get("grp", 0)) > 0 and int(a["grp"]) == int(b.get("grp", -1)), "sent together: one march group")
	var apart := 0
	var arrived := -1
	for d in 400:
		sim.advance_day()
		if int(a["p"]) != int(b["p"]):
			apart += 1
		if int(a["p"]) == far and int(b["p"]) == far:
			arrived = d
			break
	ok(arrived >= 0, "both arrived (day %d)" % arrived)
	ok(apart == 0, "never apart on the way (%d days apart)" % apart)

	# into enemy land is an attack: a battle or the land taken
	var foe := 0
	for o in sim.neighbor_nations(rom.id, false):
		foe = int(o)
		break
	ok(foe > 0, "a land neighbour")
	sim.truces.clear()
	ok(sim.diplomacy.declare_war(rom.id, foe), "war on %s" % sim.nation(foe).name)
	var target := 0
	for p in sim.provinces_of(foe):
		for q in sim.neighbors_of(p):
			if sim.nations.owner_of[q] == rom.id:
				target = p
				break
		if target > 0:
			break
	var mine := sim.military.land_units_of(rom.id)
	var near := []
	for u in mine:
		if sim.military.find_path(rom.id, int(u["p"]), target, 2500, false).size() <= 4:
			near.append(int(u["id"]))
	if near.is_empty():
		for u in mine.slice(0, 4):
			near.append(int(u["id"]))
	main.unit_layer.selected_ids.clear()
	for i in near:
		main.unit_layer.selected_ids[i] = true
	main._order_move(target)
	var fought := false
	var taken := false
	for d in 240:
		sim.advance_day()
		for f in sim.campaign.fights:
			if int(f["an"]) == rom.id or int(f["dn"]) == rom.id:
				fought = true
		if sim.controller[target] == rom.id:
			taken = true
			break
	ok(fought or taken, "the stack attacked by itself (battle %s, taken %s)" % [fought, taken])
	ok(sim.fronts.armies_of(rom.id).is_empty(), "still no armies after a war")

	# detailed war is still there in the settings
	DisplayPrefs._ints["war_style"] = 1
	ok(not WarStacks.on(), "settings: 전선 brings fronts back")
	DisplayPrefs._ints["war_style"] = 0
	print("FAILURES ", fails)
	quit(1 if fails > 0 else 0)
