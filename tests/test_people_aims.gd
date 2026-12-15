extends SceneTree
## Phase 6: the people's six aims (민족의 염원). They are measured against the
## people's own start, the two the people holds dearest count half again, they
## move the right way when the people gains or loses land and allies, a fall of
## every nation of the people leaves the line broken, a full aim is written in
## the chronicle once, they survive save and load (an old save gets a fresh
## start), the goals tab shows them, and the end screen judges them with fame.
##   godot --headless --path . -s res://tests/test_people_aims.gd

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


func _aim(eth: Ethnicity, id: String) -> Dictionary:
	for a in eth.aims():
		if a["id"] == id:
			return a
	return {}


func _initialize() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	var ui: GameUI = main.ui
	var sim: Simulation = main.sim
	var eth: Ethnicity = sim.ethnicity

	main._on_start("res://data/scenarios/ancient.json")
	await process_frame
	ui.pick_eth = "yemaek"
	var gjs := sim.nation_by_tag("GJS")
	var buy := sim.nation_by_tag("BUY")
	var han := sim.nation_by_tag("HAN")
	ui.nation_chosen.emit(gjs.id)
	await process_frame

	# 1. the start
	var list := eth.aims()
	check(list.size() == 6, "six aims (%d)" % list.size())
	var focus := list.filter(func(a): return a["focus"]).map(func(a): return a["id"])
	check(focus == ["homeland", "lineage"], "예맥 holds homeland and lineage dearest (%s)" % [focus])
	check(float(_aim(eth, "homeland")["max"]) == 60.0 and float(_aim(eth, "culture")["max"]) == 40.0, "a dear aim is worth 60, the others 40")
	check(float(_aim(eth, "homeland")["value"]) >= 0.95, "at the start the homeland is whole (%.2f)" % float(_aim(eth, "homeland")["value"]))
	check(absf(float(_aim(eth, "kin")["value"]) - 0.5) < 0.01 and absf(float(_aim(eth, "legacy")["value"]) - 0.5) < 0.01,
		"growth aims start half way (%.2f, %.2f)" % [float(_aim(eth, "kin")["value"]), float(_aim(eth, "legacy")["value"])])
	check(float(_aim(eth, "lineage")["value"]) >= 0.7, "a living nation keeps the line")
	var tot0 := eth.aims_total()
	print("     start: %d / %d %s" % [int(tot0[0]), int(tot0[1]), tot0[2]])
	for a in list:
		print("       %s %s: %s (%d)" % ["*" if a["focus"] else " ", a["name"], a["detail"], int(a["points"])])
	check(String(tot0[2]) != "", "the total has a grade")

	# 2. gains and losses move the aims
	var han_provs := Array(sim.provinces_of(han.id)).slice(0, 20)
	sim.nations.transfer(PackedInt32Array(han_provs), gjs.id)
	for pid in han_provs:
		sim.controller[pid] = gjs.id
	check(float(_aim(eth, "kin")["value"]) > 0.5, "taking land raises the kin aim (%.2f)" % float(_aim(eth, "kin")["value"]))
	var home: Array = eth.aim_base["homeland"]
	var lost := PackedInt32Array()
	for pid in home:
		if int(sim.nations.owner_of[int(pid)]) == buy.id:
			lost.append(int(pid))
	sim.nations.transfer(lost, han.id)
	for pid in lost:
		sim.controller[pid] = han.id
	check(lost.size() > 0 and float(_aim(eth, "homeland")["value"]) < 0.95, "losing 부여's land to 한 lowers the homeland aim (%.2f)" % float(_aim(eth, "homeland")["value"]))
	var ex0 := float(_aim(eth, "exchange")["value"])
	sim.notify("고조선과 진국이 동맹을 맺었습니다", "diplomacy", [gjs.id, sim.nation_by_tag("JIN").id])
	check(float(_aim(eth, "exchange")["value"]) > ex0, "an alliance raises the exchange aim")
	for i in 12:
		sim.notify("동맹 %d" % i + "을 맺었습니다 (동맹)", "diplomacy", [gjs.id, han.id])
	check(float(_aim(eth, "exchange")["value"]) <= 0.21, "talk alone does not fill the exchange aim (%.2f)" % float(_aim(eth, "exchange")["value"]))
	sim.diplomacy.make_alliance(gjs.id, sim.nation_by_tag("JIN").id)
	check(float(_aim(eth, "exchange")["value"]) >= 0.4, "a standing ally counts more (%.2f)" % float(_aim(eth, "exchange")["value"]))

	# 3. a full aim is written once
	eth.aims_done.clear()
	var more := Array(sim.provinces_of(han.id)).slice(0, 150)
	sim.nations.transfer(PackedInt32Array(more), gjs.id)
	for pid in more:
		sim.controller[pid] = gjs.id
	check(float(_aim(eth, "kin")["value"]) >= 0.999, "much more land fills the kin aim (%.2f)" % float(_aim(eth, "kin")["value"]))
	eth._check_aims()
	eth._check_aims()
	var amb := eth.chronicle.filter(func(c): return String(c["k"]) == "ambition" and "가까운 나라들의 번영" in String(c["t"]))
	check(amb.size() == 1, "a full aim is in the chronicle once (%d)" % amb.size())

	# 4. every nation of the people falls: the line is broken
	for nid in [gjs.id, buy.id]:
		var n := sim.nation(nid)
		for pid in sim.provinces_of(nid):
			sim.controller[pid] = han.id
		sim.diplomacy._capitulate(n)
	check(float(_aim(eth, "lineage")["value"]) < 0.7, "with no living nation the line is broken (%.2f)" % float(_aim(eth, "lineage")["value"]))
	check(float(_aim(eth, "homeland")["value"]) == 0.0, "and the homeland is lost")

	# 5. save and load; an old save gets a fresh start
	var d: Dictionary = JSON.parse_string(JSON.stringify(eth.to_dict()))
	var e2 := Ethnicity.new(sim)
	e2.load_era("ancient")
	e2.load_dict(d)
	check(e2.aim_base.get("homeland", []).size() == eth.aim_base["homeland"].size() and e2.aims_done == eth.aims_done, "the aims survive save and load")
	d.erase("aim_base")
	var e3 := Ethnicity.new(sim)
	e3.load_era("ancient")
	e3.load_dict(d)
	check(e3.aims().size() == 6 and not e3.aim_base.is_empty(), "a save from before the aims starts them afresh")

	# 6. the goals tab and the end screen
	main._on_start("res://data/scenarios/ancient.json")
	await process_frame
	ui.pick_eth = "yemaek"
	ui.nation_chosen.emit(sim.nation_by_tag("GJS").id)
	await process_frame
	var box := VBoxContainer.new()
	ui.root.add_child(box)
	ui._tab_goals(box, sim.player_nation())
	var head := _find(box, func(x): return x.get_meta("ui_name", "") == "민족의 염원")
	check(head.size() == 1, "the goals tab shows 예맥의 염원")
	var stars := _find(box, func(x): return x is Label and x.text.begins_with("★ "))
	check(stars.size() == 2, "with the two dear aims starred")
	box.queue_free()
	for c in ui._dialog_layer.get_children():
		c.queue_free()
	await process_frame
	ui.show_epilogue("time")
	await process_frame
	var body := _find(ui._dialog_layer, func(x): return (x is Label or x is RichTextLabel) and "최종 평가" in (x.get_parsed_text() if x is RichTextLabel else x.text))
	check(body.size() >= 1, "the end screen judges fame and the aims together")

	print("FAILS: %d" % fails)
	quit(1 if fails > 0 else 0)
