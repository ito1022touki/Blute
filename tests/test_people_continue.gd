extends SceneTree
## Phase 4: when the player's nation falls, the people's story can go on as
## another nation of the same people. Through the real interface: the exile scroll
## offers it, the picker lists living nations of the people (never the conqueror),
## taking one moves the player there without moving any land or army, the end
## screen offers the picker before the epilogue, and the succession records
## (split, rename, union, continue) survive a save and load.
##   godot --headless --path . -s res://tests/test_people_continue.gd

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


func _dialog_buttons(ui: GameUI) -> Array:
	return _find(ui._dialog_layer, func(x): return x is Button and not x.is_queued_for_deletion())


func _btn_text(b: Button) -> String:
	var rts := _find(b, func(x): return x is RichTextLabel)
	return rts[0].get_parsed_text() if not rts.is_empty() else b.text


func _press(ui: GameUI, part: String) -> bool:
	for b in _dialog_buttons(ui):
		if part in _btn_text(b):
			b.pressed.emit()
			return true
	return false


func _clear_dialogs(ui: GameUI) -> void:
	for c in ui._dialog_layer.get_children():
		c.queue_free()


func _collapse(sim: Simulation, loser: NationRegistry.Nation, taker: NationRegistry.Nation) -> void:
	for pid in sim.provinces_of(loser.id):
		sim.controller[pid] = taker.id
	sim.diplomacy._capitulate(loser)


func _initialize() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	var ui: GameUI = main.ui
	var sim: Simulation = main.sim
	var eth: Ethnicity = sim.ethnicity

	# 1. start as 고조선 with 예맥 chosen
	main._on_start("res://data/scenarios/ancient.json")
	await process_frame
	ui.pick_eth = "yemaek"
	var gjs := sim.nation_by_tag("GJS")
	var buy := sim.nation_by_tag("BUY")
	var jin := sim.nation_by_tag("JIN")
	var han := sim.nation_by_tag("HAN")
	ui.nation_chosen.emit(gjs.id)
	await process_frame
	check(sim.player == gjs.id and eth.player_eth == "yemaek", "the game starts as 고조선, people 예맥")

	# 2. 고조선 falls to 한
	var buy_provs := Array(sim.provinces_of(buy.id))
	var buy_units := sim.military.units_of(buy.id).size()
	_collapse(sim, gjs, han)
	check(not gjs.is_alive(), "고조선 has fallen")
	var cands := eth.candidates_for_player(gjs.id)
	var cids := cands.map(func(c): return int(c[0]))
	check(cids.has(buy.id) and cids.has(jin.id), "the candidates include 부여 and 진국 (%s)" % [cands])
	check(not cids.has(han.id), "the conqueror 한 is never a candidate")
	check(eth.successors_of(gjs.id).is_empty(), "conquest passes no story on")

	# 3. the exile scroll offers to go on; the picker lists them
	_clear_dialogs(ui)
	await process_frame
	ui.show_exiled()
	await process_frame
	check(_press(ui, "다른 나라로 이어 한다"), "the exile scroll offers to go on with another nation of 예맥")
	await process_frame
	var picker := _dialog_buttons(ui).map(func(b): return _btn_text(b))
	check(picker.any(func(t): return buy.name in t) and picker.any(func(t): return jin.name in t),
		"the picker lists 부여 and 진국 (%s)" % [picker])
	check(not picker.any(func(t): return han.name + " (" in t), "the picker does not list 한")
	check(picker.size() <= 6, "at most five nations and one way back")

	# 4. taking 부여: the player moves, nothing else does
	var diff_before := buy.modifiers.filter(func(m): return m.get("id") == "difficulty").size()
	check(_press(ui, buy.name + " ("), "부여 can be taken")
	await process_frame
	check(sim.player == buy.id, "the player now plays 부여")
	check(eth.player_eth == "yemaek", "the people is still 예맥")
	check(Array(sim.provinces_of(buy.id)) == buy_provs, "부여 keeps exactly its own land")
	if buy_units >= 0:
		check(sim.military.units_of(buy.id).size() == buy_units, "부여 keeps exactly its own armies")
	check(han.is_alive() and not sim.provinces_of(han.id).is_empty(), "한 keeps 고조선's land")
	var cont := eth.succession.filter(func(r): return String(r["type"]) == "continue")
	check(cont.size() == 1 and int(cont[0]["from"]) == gjs.id and int(cont[0]["to"]) == buy.id, "a 'continue' record links 고조선 to 부여")
	var diff_after := buy.modifiers.filter(func(m): return m.get("id") == "difficulty").size()
	check(diff_after == (1 if ui.difficulty_level() == 0 else 0), "the game's difficulty goes with the player (%d -> %d)" % [diff_before, diff_after])
	check(not sim.legacy.ended, "the game goes on")

	# 5. the end screen: 부여 falls too; the picker comes before the epilogue
	_clear_dialogs(ui)
	await process_frame
	_collapse(sim, buy, han)
	ui.show_epilogue("fallen")
	await process_frame
	var texts := _dialog_buttons(ui).map(func(b): return _btn_text(b))
	check(texts.any(func(t): return jin.name in t), "at the end the picker offers 진국 (%s)" % [texts])
	check(texts.any(func(t): return "여기서 끝낸다" in t), "and a way to end here")
	check(_press(ui, "여기서 끝낸다"), "ending here")
	await process_frame
	texts = _dialog_buttons(ui).map(func(b): return _btn_text(b))
	check(texts.any(func(t): return "처음 화면으로" in t), "shows the real epilogue (%s)" % [texts])
	_clear_dialogs(ui)
	await process_frame

	# 6. a people with no living nation left gets no picker
	var rom := sim.nation_by_tag("ROM")
	eth.set_player("latin")
	var lat := eth.candidates_for_player(rom.id)
	print("     latin candidates: %s" % [lat])
	check(lat.all(func(c): return eth.of_nation(int(c[0])) == "latin" or eth.related("latin").any(func(r): return int(r["nation"]) == int(c[0]))),
		"latin candidates are only latin nations")

	# 7. other succession records
	eth.set_player("yemaek")
	var n_before := eth.succession.size()
	sim.history.transform(jin, "hist_goguryeo")      # any rename works for the record
	var last: Dictionary = eth.succession[-1]
	check(eth.succession.size() == n_before + 1 and int(last["to"]) == jin.id and String(last["type"]) == "dynasty" and last.has("from_name"),
		"a rename is recorded with the old name")
	eth.record(jin.id, 9999, "split")
	check(eth.of_nation(9999) == eth.of_nation(jin.id), "a split nation takes its parent's people")
	eth.record(jin.id, han.id, "union")
	check(eth.successors_of(jin.id).has(han.id), "a union passes the story on")
	eth.record(jin.id, han.id, "union")
	check(eth.successors_of(jin.id).count(han.id) == 1, "the same record twice in a year is kept once")

	# 8. save and load keep the records
	var d := eth.to_dict()
	var e2 := Ethnicity.new(sim)
	e2.load_era("ancient")
	e2.load_dict(d)
	check(e2.succession.size() == eth.succession.size(), "succession survives save/load (%d)" % e2.succession.size())
	check(e2.succession.any(func(r): return String(r["type"]) == "continue" and int(r["to"]) == buy.id), "the continue record survives")

	print("FAILS: %d" % fails)
	quit(1 if fails > 0 else 0)
