extends SceneTree
## Work under way shows as a ring with days left; finished work brings one
## "완성" card, and the card does not stop the clock.
var fails := 0
func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	if not ok: fails += 1

func _initialize() -> void:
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
	var me := sim.player_nation()
	check(me != null, "a player nation")
	if me == null:
		_done(); return
	me.gold += 5000.0
	me.production += 5000.0
	var pid := me.capital
	var bid := ""
	for b in sim.rules.buildings:
		if not b.get("wonder", false) and sim.economy.can_build(me, pid, String(b["id"])) == "":
			bid = String(b["id"])
			break
	check(bid != "", "something can be built in the capital")
	if bid == "":
		_done(); return
	check(sim.economy.build(me, pid, bid), "building started")
	var st := ProgressChip.build_state(sim, pid)
	check(not st.is_empty(), "a build state for the capital")
	var unit := "일" if sim.realtime else "턴"
	check(String(st["text"]).ends_with(unit) and int(st["left"]) > 0, "days left shown: %s" % st["text"])
	check(float(st["frac"]) >= 0.0 and float(st["frac"]) < 1.0, "fraction in range: %.2f" % st["frac"])
	var bname := String(sim.rules.building(bid)["name"])
	var chip := ProgressChip.make(bid, bname, st["frac"], st["text"], "tip")
	root.add_child(chip)
	await process_frame
	check(chip.custom_minimum_size.x > chip.ring + 20.0, "chip is sized for its text")
	check(chip.left_text == st["text"], "chip shows the days")
	chip.queue_free()
	# the city panel uses the chip
	main._click(pid)
	await process_frame
	check(_find_chip(ui) != null, "the province panel shows a progress chip")
	# finish it: exactly one card, clock unchanged
	var cards: DoneCards = ui.done_cards
	check(cards != null, "completion cards exist")
	if cards == null:
		_done(); return
	var before := cards.shown
	var auto_before: bool = ui.autoplay
	sim.build_left[pid] = 1
	sim.economy._construction()
	await process_frame
	check(cards.shown == before + 1, "one card for the finished building (%d)" % (cards.shown - before))
	check(ui.autoplay == auto_before, "the card does not change the clock")
	check(not paused, "the tree is not paused")
	var last: Control = cards.get_child(cards.get_child_count() - 1) if cards.get_child_count() > 0 else null
	check(last != null and String(last.tooltip_text).contains(bname), "the card names the building")
	# no more than three at once
	for i in 5:
		cards.add_card("temple", "완성", "시험 %d" % i)
	await process_frame
	check(cards.get_child_count() <= DoneCards.MAX_CARDS, "at most three cards (%d)" % cards.get_child_count())
	# another nation's work makes no card
	var other := 0
	for n in sim.alive_nations():
		if n.id != me.id:
			other = n.id
			break
	var b2 := cards.shown
	sim.notify("어딘가에 신전 완공", "build", [other])
	check(cards.shown == b2, "no card for someone else's building")
	# a siege shows how far the walls have given way and about how long they hold
	sim.campaign.siege_prog[pid] = 1.0
	var sg := ProgressChip.siege_state(sim, pid)
	check(float(sg["frac"]) > 0.0 and int(sg["left"]) > 0 and String(sg["text"]).ends_with("일"), "siege state: %s %.2f" % [sg["text"], sg["frac"]])
	sim.campaign.siege_prog.erase(pid)
	_done()


func _find_chip(n: Node) -> ProgressChip:
	if n is ProgressChip:
		return n
	for c in n.get_children():
		var f := _find_chip(c)
		if f != null:
			return f
	return null


func _done() -> void:
	print("FAILURES: %d" % fails)
	quit()
