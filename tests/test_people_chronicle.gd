extends SceneTree
## Phase 5: the people's own chronicle. It starts with the game, keeps what touches
## the people's nations (wars, peace, alliances, falls, hand-overs, the player's
## research) and nothing about strangers or single battles, adds a picture of the
## people every fifty years and majorities won or lost each decade, keeps one copy
## of a line, survives save and load, reads in its own window from the chronicle,
## and gives the end screen a short history of the people.
##   godot --headless --path . -s res://tests/test_people_chronicle.gd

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


func _texts(ui: GameUI) -> Array:
	var out: Array = []
	for b in _find(ui._dialog_layer, func(x): return x is Button and not x.is_queued_for_deletion()):
		var rts := _find(b, func(x): return x is RichTextLabel)
		out.append(rts[0].get_parsed_text() if not rts.is_empty() else b.text)
	return out


func _clear(ui: GameUI) -> void:
	for c in ui._dialog_layer.get_children():
		c.queue_free()


func _kinds(eth: Ethnicity) -> Array:
	return eth.chronicle.map(func(c): return String(c["k"]))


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
	var rom := sim.nation_by_tag("ROM")
	var car := sim.nation_by_tag("CAR")
	ui.nation_chosen.emit(gjs.id)
	await process_frame

	# 1. the start
	check(eth.chronicle.size() >= 1 and String(eth.chronicle[0]["k"]) == "start" and "예맥" in String(eth.chronicle[0]["t"]) and gjs.name in String(eth.chronicle[0]["t"]),
		"the chronicle starts with 예맥 in 고조선 (%s)" % [eth.chronicle[0] if not eth.chronicle.is_empty() else "-"])

	# 2. what is kept and what is not
	var n0 := eth.chronicle.size()
	sim.notify("로마와 카르타고의 전쟁", "war", [rom.id, car.id], -1, "war_declared")
	check(eth.chronicle.size() == n0, "a war between strangers is not kept")
	sim.notify("부여가 전투에서 이겼습니다", "battle", [buy.id], -1, "battle")
	check(eth.chronicle.size() == n0, "a single battle is not kept")
	sim.notify("한과 부여의 전쟁", "war", [han.id, buy.id], -1, "war_declared")
	check(eth.chronicle.size() == n0 + 1 and _kinds(eth)[-1] == "war", "a war of 부여 (same people, not the player) is kept")
	sim.notify("한과 부여의 전쟁", "war", [han.id, buy.id], -1, "war_declared")
	check(eth.chronicle.size() == n0 + 1, "the same line in the same year is kept once")
	sim.notify("고조선과 부여가 동맹을 맺었습니다", "diplomacy", [gjs.id, buy.id])
	check(_kinds(eth)[-1] == "ally", "an alliance is kept")
	sim.notify("고조선 부여의 연합 제안을 거절했습니다", "diplomacy", [gjs.id, buy.id])
	check(_kinds(eth)[-1] == "ally" and not "거절" in String(eth.chronicle[-1]["t"]), "small diplomacy is not kept")
	sim.notify("고조선: 철기 연구를 마쳤습니다.", "tech", [gjs.id])
	check(_kinds(eth)[-1] == "tech", "the player's research is kept")
	sim.notify("부여: 철기 연구를 마쳤습니다.", "tech", [buy.id])
	check(not "부여: 철기" in String(eth.chronicle[-1]["t"]), "another nation's research is not")

	# 3. a fall and a hand-over of the story
	for pid in sim.provinces_of(buy.id):
		sim.controller[pid] = han.id
	sim.diplomacy._capitulate(buy)
	var texts := eth.chronicle.map(func(c): return String(c["t"]))
	check(texts.any(func(t): return buy.name in t and "무너졌" in t), "부여's fall is kept")
	check(texts.any(func(t): return buy.name in t and "정복" in t), "the conquest is written as a record")
	var gname := gjs.name
	sim.history.transform(gjs, "hist_goguryeo")
	check(_kinds(eth).count("succession") >= 1 and String(eth.chronicle[-1]["t"]).contains("바뀌었습니다") and gname in String(eth.chronicle[-1]["t"]) and gjs.name in String(eth.chronicle[-1]["t"]) and gname != gjs.name,
		"a change of dynasty is a hand-over line (%s)" % eth.chronicle[-1]["t"])

	# 4. decades: majorities and the fifty-year picture
	var before := eth.chronicle.size()
	for i in 6:
		sim.end_turn()
	var sums := eth.chronicle.filter(func(c): return String(c["k"]) == "summary")
	check(sums.size() >= 1 and "세계 사람의" in String(sums[-1]["t"]), "a picture of the people every fifty years (%d)" % sums.size())
	check(sums.size() <= 2, "but not every decade")
	print("     after 60 years: %d lines (+%d)" % [eth.chronicle.size(), eth.chronicle.size() - before])
	var sh := eth.people_share("yemaek")
	check(float(sh[0]) > 0.0 and float(sh[0]) < 0.2 and int(sh[1]) > 10, "예맥's share of the world (%.3f) and land (%d)" % [float(sh[0]), int(sh[1])])
	sim._decade()      # the real-time decade writes too, without error
	check(true, "the real-time decade runs")

	# 5. save and load
	var d := eth.to_dict()
	var e2 := Ethnicity.new(sim)
	e2.load_era("ancient")
	e2.load_dict(JSON.parse_string(JSON.stringify(d)))
	check(e2.chronicle.size() == eth.chronicle.size() and int(e2.chronicle[0]["y"]) == int(eth.chronicle[0]["y"]), "the chronicle survives save and load")
	var n1 := e2.chronicle.size()
	e2.chron(String(eth.chronicle[-1]["k"]), String(eth.chronicle[-1]["t"]), int(eth.chronicle[-1]["y"]))
	check(e2.chronicle.size() == n1, "and still keeps a line once after loading")

	# 6. the windows
	_clear(ui)
	await process_frame
	ui._show_chronicle()
	await process_frame
	var opts := _texts(ui)
	check(opts.any(func(t): return "예맥의 연대기" in t), "the chronicle offers 예맥's own (%s)" % [opts])
	for b in _find(ui._dialog_layer, func(x): return x is Button and not x.is_queued_for_deletion()):
		var rts := _find(b, func(x): return x is RichTextLabel)
		if not rts.is_empty() and "예맥의 연대기" in rts[0].get_parsed_text():
			b.pressed.emit()
			break
	await process_frame
	var sc := _find(ui._dialog_layer, func(x): return x is ScrollContainer and x.get_meta("ui_name", "") == "민족의 연대기" and not x.is_queued_for_deletion())
	check(sc.size() == 1, "its window opens")
	if sc.size() == 1:
		var labels := _find(sc[0], func(x): return x is Label)
		check(labels.any(func(l): return "예맥의 이야기가" in l.text), "and shows the start")
	_clear(ui)
	await process_frame
	var hist := eth.history_summary(7)
	check(hist.size() >= 2 and hist.size() <= 7 and "이야기가" in hist[0], "the end screen's history is short and begins at the start (%d)" % hist.size())
	for l in hist:
		print("     | " + l)
	gjs = sim.nation_by_tag("GJS")
	sim.legacy.ended = true
	ui.show_epilogue("time")
	await process_frame
	var body := _find(ui._dialog_layer, func(x): return (x is Label or x is RichTextLabel) and "예맥의 역사" in (x.get_parsed_text() if x is RichTextLabel else x.text))
	check(body.size() >= 1, "the end screen shows 예맥의 역사")

	print("FAILS: %d" % fails)
	quit(1 if fails > 0 else 0)
