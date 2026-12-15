extends SceneTree
## Hints come once, at the right moment, and stay away once seen or switched off.
var fails := 0
func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	if not ok: fails += 1

func _initialize() -> void:
	Hints.reset()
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
	if ui.hints == null:
		ui.start_hints()
	var h: Hints = ui.hints
	check(h != null, "hints node exists")
	var me := sim.player_nation()
	check(me != null, "a player nation")
	if me == null:
		_done(); return
	me.stability = 60.0
	me.gold = 100.0
	check(h.pending() == "" or h.pending() == "war", "nothing (or the war) pending at a calm start: %s" % h.pending())
	me.gold = -10.0
	var p := h.pending()
	check(p == "broke" or p == "war", "empty treasury raises a hint (%s)" % p)
	h.show_hint("broke")
	check(h._card.visible, "the card shows")
	h._close()
	check(not h._card.visible, "the card closes")
	check(h.pending() != "broke", "a seen hint does not come back")
	me.stability = 20.0
	var p2 := h.pending()
	check(p2 == "unstable" or p2 == "war", "low stability raises a hint (%s)" % p2)
	Hints._mark("off")
	check(h.pending() == "", "switched off: nothing pending")
	Hints.reset()
	check(h.pending() != "", "reset brings them back")
	# losing the realm: the exile scroll shows, the hint with the same title does not follow it
	Hints.reset()
	me.gold = 100.0
	me.stability = 60.0
	me.exiled = true
	ui.show_exiled()
	check(h.pending() != "exiled", "no exile hint after the exile scroll (%s)" % h.pending())
	me.exiled = false
	Hints.reset()
	_done()

func _done() -> void:
	print("FAILURES: %d" % fails)
	quit()
