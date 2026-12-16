extends SceneTree
## The city screen (1.1): everything about one city on one scroll, and its
## buttons act at once.
##   godot --headless --path . -s res://tests/test_city_screen.gd

var fails := 0
var main: Node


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


func find_screen(n: Node) -> Node:
	for c in n.get_children():
		if c.has_meta("ui_name") and String(c.get_meta("ui_name")) == "도시 화면":
			return c
		var f := find_screen(c)
		if f != null:
			return f
	return null


func _initialize() -> void:
	root.size = Vector2i(1600, 900)
	main = load("res://scenes/main.tscn").instantiate()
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
	rom.gold = 5000.0
	rom.production = 500.0
	var pid := rom.capital
	sim.build_item[pid] = -1
	# the panel offers it
	ui.selected_pid = pid
	ui.refresh()
	await process_frame
	var open_btn = buttons(ui._prov_box, []).filter(func(b): return String((b as Button).text).contains("도시 화면"))
	check(open_btn.size() == 1, "the province panel has a 도시 화면 button")
	(open_btn[0] as Button).pressed.emit()
	await process_frame
	var scr := find_screen(ui._dialog_layer)
	check(scr != null, "the city screen opened")
	var all := " | ".join(texts(scr, []))
	for want in ["도시 인구", "식량", "생산", "금", "인력", "성장", "도시화", "공사", "지어진 건물", "지을 수 있는 것"]:
		check(all.contains(want), "it shows %s" % want)
	check(all.contains("위대한 도시"), "Rome: great city")
	# build from the screen
	var offer = buttons(scr, []).filter(func(b): return String((b as Button).text).begins_with("짓기 ") and not (b as Button).disabled)
	check(offer.size() > 0, "something can be built (%d)" % offer.size())
	(offer[0] as Button).pressed.emit()
	await process_frame
	check(sim.build_item[pid] >= 0, "pressing it started the work")
	scr = find_screen(ui._dialog_layer)
	var buy = buttons(scr, []).filter(func(b): return String((b as Button).text).contains("지금 완공"))
	check(buy.size() == 1 and not (buy[0] as Button).disabled, "the screen redrew with a buy button")
	var queue = buttons(scr, []).filter(func(b): return String((b as Button).text).begins_with("+ ") and not (b as Button).disabled)
	check(queue.size() > 0, "and the rest go into the queue")
	(queue[0] as Button).pressed.emit()
	await process_frame
	check(CityWorks.queue_of(sim, pid).size() == 1, "queued one")
	var item := sim.build_item[pid]
	scr = find_screen(ui._dialog_layer)
	buy = buttons(scr, []).filter(func(b): return String((b as Button).text).contains("지금 완공"))
	var g0 := rom.gold
	(buy[0] as Button).pressed.emit()
	await process_frame
	check(sim.has_building(pid, String(sim.rules.buildings[item]["id"])) and rom.gold < g0, "bought: the building stands, gold spent")
	check(CityWorks.queue_of(sim, pid).is_empty() and sim.build_item[pid] >= 0, "the queued one started")
	# grow this city with the national project
	ui._clear(ui._dialog_layer)
	CityScreen.open(ui, pid)
	await process_frame
	scr = find_screen(ui._dialog_layer)
	var gb = buttons(scr, []).filter(func(b): return String((b as Button).text).contains("나라 사업으로 키우기"))
	check(gb.size() == 1, "the screen offers to grow the city")
	(gb[0] as Button).pressed.emit()
	await process_frame
	check(NationProjects.of(sim, rom.id) == "grow" and NationProjects.grow_city(sim, rom.id) == pid, "pressing it sets the project on this city")
	scr = find_screen(ui._dialog_layer)
	check(" | ".join(texts(scr, [])).contains("키우는 중"), "and the screen says it is being grown")
	# a province with no town: the screen offers a new city
	var bare := -1
	for p in sim.provinces_of(rom.id):
		if sim.cities.cities_in(p).is_empty():
			bare = p
			break
	if bare > 0:
		sim.pop[bare] = maxf(sim.pop[bare], 10.0)
		ui._clear(ui._dialog_layer)
		CityScreen.open(ui, bare)
		await process_frame
		scr = find_screen(ui._dialog_layer)
		var nb = buttons(scr, []).filter(func(b): return String((b as Button).text).contains("새 도시 세우기"))
		check(nb.size() == 1, "a land with no town: the screen offers a new city")
		(nb[0] as Button).pressed.emit()
		await process_frame
		check(not sim.cities.cities_in(bare).is_empty(), "and founds it (%s)" % sim.cities.town_name(bare))
		scr = find_screen(ui._dialog_layer)
		check(" | ".join(texts(scr, [])).contains("위대한 도시까지"), "then shows the way to a great city")
	print("FAILURES: %d" % fails)
	quit(1 if fails > 0 else 0)
