extends SceneTree
## Legacy score, ambitions and the end of the age in 500 AD.
##   godot --headless --path . -s res://tests/test_legacy.gd

var failures := 0


func check(cond: bool, label: String) -> void:
	print(("PASS " if cond else "FAIL ") + label)
	if not cond:
		failures += 1


func _init() -> void:
	var sim := Simulation.new()
	check(sim.setup() == OK, "rules and map load")
	check(sim.new_game("res://data/scenarios/ancient.json", "ROM", 4242) == OK, "ancient as Rome")
	var me := sim.player_nation()
	var e: Dictionary = sim.legacy.data[me.id]
	check(e["active"].size() == 3, "Rome starts with three ambitions")
	for a in e["active"]:
		print("   ambition: %s, %s, %s" % [Legacy.AMBITIONS[a["id"]]["name"], sim.legacy.describe(a), str(sim.legacy.progress(me, a))])
	var s0 := sim.legacy.score(me.id)
	check(s0 > 0.0, "Rome has a score at the start (%.0f)" % s0)
	print("   breakdown: ", sim.legacy.breakdown(me.id))
	check(sim.legacy.turns_left() == 70, "70 turns until 500 AD (%d)" % sim.legacy.turns_left())

	# battles and peace feed the score
	var foe := sim.nation_by_tag("CAR")
	sim.legacy.on_battle(me.id, foe.id)
	check(int(e["wins"]) == 1, "a won battle counts")

	# play the whole age as the computer would
	sim.player = 0
	var ended := [""]
	sim.legacy.game_ended.connect(func(r): ended[0] = r)
	var t0 := Time.get_ticks_msec()
	var guard := 0
	while ended[0] == "" and guard < 80:
		sim.end_turn()
		guard += 1
	check(ended[0] == "time", "the age ends with time (after %d turns, %d ms)" % [guard, Time.get_ticks_msec() - t0])
	check(sim.year >= 500.0, "the year is 500 AD or later (%s)" % sim.years_label())
	var done_total := 0
	var wins_total := 0
	for k in sim.legacy.data:
		done_total += sim.legacy.data[k]["done"].size()
		wins_total += int(sim.legacy.data[k]["wins"])
	check(done_total > 5, "nations fulfilled ambitions over the age (%d)" % done_total)
	check(wins_total > 10, "battles were counted (%d)" % wins_total)
	var r := sim.legacy.ranking()
	print("   top five:")
	for i in mini(5, r.size()):
		var n := sim.nation(int(r[i][0]))
		print("     %d. %s %.0f  %s" % [i + 1, n.name, float(r[i][1]), sim.legacy.title_for(n.id)])
	var rome := sim.nation_by_tag("ROM")
	for line in sim.legacy.epilogue(rome.id, "time"):
		print("   ", line)

	# saves keep it
	var path := "user://test_legacy.json"
	sim.save_to(path)
	var before := sim.legacy.score(rome.id)
	var sim2 := Simulation.new()
	sim2.setup()
	check(sim2.load_from(path) == OK, "save loads")
	print("   before: ", sim.legacy.breakdown(rome.id))
	print("   after:  ", sim2.legacy.breakdown(rome.id))
	check(absf(sim2.legacy.score(rome.id) - before) < 0.5, "score survives a save (%.1f / %.1f)" % [sim2.legacy.score(rome.id), before])
	check(sim2.legacy.ended, "the end survives a save")
	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)
