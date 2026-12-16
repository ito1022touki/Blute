extends SceneTree
## 건설 (1.2.1, build_picker.gd): pick a building, then click every province it
## should go to, as in HOI4. Production shows on the map and in the panel.
## Also: a harbor only where the land meets the sea, queue included.
##   godot --headless --path . -s res://tests/test_build_picker.gd

var fails := 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	if not ok:
		fails += 1


func texts(n: Node, out: Array) -> Array:
	for c in n.get_children():
		if c is Label:
			out.append((c as Label).text)
		elif c is Button:
			out.append((c as Button).text)
		texts(c, out)
	return out


func buttons(n: Node, out: Array) -> Array:
	for c in n.get_children():
		if c is Button:
			out.append(c)
		buttons(c, out)
	return out


func _initialize() -> void:
	root.size = Vector2i(1600, 900)
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	main._on_start("res://data/scenarios/ancient.json")
	await process_frame
	var sim: Simulation = main.sim
	var rom := sim.nation_by_tag("ROM")
	main._on_nation_chosen(rom.id)
	await process_frame
	var ui: GameUI = main.ui
	ui._clear(ui._dialog_layer)
	if ui.guide != null and is_instance_valid(ui.guide):
		ui.guide.visible = false
	ui.autoplay = false
	if not rom.techs.has("currency"):
		rom.techs["currency"] = true
	# the command bar's 건설 opens it
	var bb: Button = ui._action_btns["건설"]
	bb.pressed.emit()
	await process_frame
	var bp := ui.build_pick()
	check(bp.open and bp.sel != "", "건설 opens the build screen with a building picked (%s)" % bp.sel)
	bp.pick("market")
	await process_frame
	check(bp.active(), "picking 시장 starts choosing provinces")
	var all := " | ".join(texts(bp.panel, []))
	check(all.contains("나라 생산"), "the panel shows the realm's production")
	check(all.contains("얻는 것이 큰 곳") and all.contains("생산 "), "and the best provinces with their production")
	# click provinces on the map: free slots start at once
	var free := []
	for pid in sim.provinces_of(rom.id):
		if bp.state(pid) == "now":
			free.append(pid)
	check(free.size() >= 3, "several provinces can take a market (%d)" % free.size())
	var mi: int = sim.rules.building_index["market"]
	main._click(int(free[0]))
	main._click(int(free[1]))
	check(sim.build_item[int(free[0])] == mi and sim.build_item[int(free[1])] == mi, "each click starts a market there")
	check(bp.state(int(free[0])) == "here", "and it shows as ordered")
	# a busy province: the click queues it; a second click takes it out
	var busy := int(free[2])
	sim.economy.build(rom, busy, "barracks")
	check(bp.state(busy) == "queue", "a busy province would queue it")
	main._click(busy)
	check(CityWorks.queue_of(sim, busy).has(mi), "the click puts it in the queue")
	main._click(busy)
	check(not CityWorks.queue_of(sim, busy).has(mi), "clicking again takes it out")
	# the gain: a market adds gold where there are people
	var g: Array = bp.gain(int(free[0]))
	check(String(g[1]).contains("금 +"), "it says what a market adds there (%s)" % g[1])
	# everywhere, the best first
	var n := bp.all_best()
	check(n > 0, "좋은 곳부터 모두 orders it in %d more provinces" % n)
	var left := 0
	for pid in sim.provinces_of(rom.id):
		if bp.state(pid) == "now" or bp.state(pid) == "queue":
			left += 1
	check(left == 0, "none left that could take one (%d)" % left)
	# Esc closes it and a click selects again
	bp.close()
	check(not bp.active(), "closing ends the picking")
	# harbors: never inland, also not through the queue
	var inland := -1
	var coast := -1
	for pid in sim.provinces_of(rom.id):
		if not bool(sim.map.get_province(pid).get("coastal", false)):
			inland = pid
		else:
			coast = pid
	check(inland > 0 and coast > 0, "Rome has inland and coastal provinces")
	sim.build_item[inland] = -1
	check(sim.economy.can_build(rom, inland, "harbor") != "", "no harbor inland")
	sim.economy.build(rom, inland, "barracks")
	check(CityWorks.can_queue(sim, rom, inland, "harbor") != "", "nor in an inland queue (%s)" % CityWorks.can_queue(sim, rom, inland, "harbor"))
	bp.pick("harbor")
	check(bp.state(inland) == "", "the build screen offers no harbor inland")
	check(bp.state(coast) in ["now", "queue", "here", "has"], "but does on the coast")
	# an old save with a harbor inland loses it on load
	var hi: int = sim.rules.building_index["harbor"]
	sim.buildings[inland] |= 1 << hi
	var q := CityWorks.queue_of(sim, inland).duplicate()
	q.append(hi)
	sim.build_queue[inland] = q
	check(sim.economy.clear_inland_harbors() == 1 and not CityWorks.queue_of(sim, inland).has(hi), "an inland harbor from an old save is taken away")
	print("FAILURES: %d" % fails)
	quit(1 if fails > 0 else 0)
