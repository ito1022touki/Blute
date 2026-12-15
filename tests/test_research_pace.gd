extends SceneTree
## Research in real time (QA #4): a small nation finishes a starting-tier tech within
## about five years (catch-up floor), and a big one is not absurdly fast.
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
	main._on_nation_chosen(sim.nation_by_tag("HAN").id)
	await process_frame
	sim.realtime = true
	sim.player_auto_pick = true
	var small: NationRegistry.Nation = null
	for n in sim.alive_nations():
		if sim.provinces_of(n.id).size() == 3 and not sim.economy.available_techs(n).is_empty():
			small = n
			break
	check(small != null, "found a 3-province nation")
	if small == null:
		_done(); return
	var opts: Array = sim.economy.available_techs(small)
	var tid := String(opts[0])
	small.research_tech = tid
	small.research_progress = 0.0
	var cost := sim.economy.tech_cost(small, tid)
	var han := sim.nation_by_tag("HAN")
	var han0 := han.techs.size()
	var done_m := -1
	for m in 60:
		sim._month()
		sim.economy.process_month()
		if small.techs.has(tid) and done_m < 0:
			done_m = m + 1
	print("small %s: %s cost %.0f done in %d months; research/turn %.1f" % [small.name, tid, cost, done_m, float(small.last.get("research", 0.0))])
	check(done_m > 0 and done_m <= 60, "the small nation finished %s within 5 years (%d months)" % [tid, done_m])
	var per_year := float(han.techs.size() - han0) / 5.0
	print("HAN techs %d -> %d" % [han0, han.techs.size()])
	check(per_year <= 2.2, "Han learns at most about 2 techs a year (%.1f)" % per_year)
	check(han.techs.size() > han0, "Han learnt something in five years")
	_done()

func _done() -> void:
	print("FAILURES: %d" % fails)
	quit(1 if fails > 0 else 0)
