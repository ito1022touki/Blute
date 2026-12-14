extends SceneTree
## Automated wars for balancing the military system.
##   godot --headless --path . -s res://tests/war_test.gd -- [--turns=8] [--seed=7]
func _init() -> void:
	var turns := 8
	var seed_v := 7
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--turns="): turns = int(a.substr(8))
		if a.begins_with("--seed="): seed_v = int(a.substr(7))
	for pair in [["ROM", "CAR", "conquest"], ["HAN", "XIO", "conquest"], ["HAN", "GJS", "client"]]:
		_run(pair[0], pair[1], pair[2], turns, seed_v)
	quit()


func _run(a_tag: String, b_tag: String, goal: String, turns: int, seed_v: int) -> void:
	var sim := Simulation.new()
	sim.setup()
	sim.new_game("res://data/scenarios/ancient.json", "", seed_v)
	var a := sim.nation_by_tag(a_tag)
	var b := sim.nation_by_tag(b_tag)
	for t in ["sailing", "horseback", "bronze"]:
		a.techs[t] = true
		b.techs[t] = true
	sim.truces.clear()
	a.claims[b.id] = true
	var ok := sim.diplomacy.declare_war(a.id, b.id, goal)
	var start_a := a.province_count
	var start_b := b.province_count
	var lines := []
	sim.notified.connect(func(t, k):
		if k in ["battle", "peace", "world"] and lines.size() < 400:
			lines.append("T%d %s" % [sim.turn, t]))
	var peace_turn := -1
	var seen := 0
	var mine := []
	for i in turns:
		sim.end_turn()
		for r in sim.battles:
			if int(r["id"]) > seen:
				seen = int(r["id"])
				var na0 := int(r["a"]["nid"])
				var nd0 := int(r["d"]["nid"])
				if (na0 == a.id and nd0 == b.id) or (na0 == b.id and nd0 == a.id):
					mine.append(r)
		if peace_turn < 0 and not sim.diplomacy.at_war_with(a.id, b.id):
			peace_turn = sim.turn
	var nb := 0
	var a_wins := 0
	var phases := {}
	for r in mine:
		var na := int(r["a"]["nid"])
		nb += 1
		var aw: bool = (r["winner"] == "a") == (na == a.id)
		if aw: a_wins += 1
	print("=== %s vs %s (%s) declared=%s, %d turns" % [a.name, b.name, goal, ok, turns])
	print("  provinces %s %d -> %d, %s %d -> %d, peace turn %d" % [a.name, start_a, a.province_count, b.name, start_b, b.province_count, peace_turn])
	print("  battles between them: %d, %s won %d" % [nb, a.name, a_wins])
	print("  units %s %d, %s %d; generals %s %d, %s %d" % [a.name, sim.military.units_of(a.id).size(), b.name, sim.military.units_of(b.id).size(), a.name, sim.officers.of(a.id).size(), b.name, sim.officers.of(b.id).size()])
	print("  exhaustion %s %.0f %s %.0f; stability %.0f / %.0f; gold %.0f / %.0f" % [a.name, a.war_exhaustion, b.name, b.war_exhaustion, a.stability, b.stability, a.gold, b.gold])
	var shown := 0
	for l in lines:
		if a.name in l or b.name in l:
			print("    ", l)
			shown += 1
			if shown > 18: break
	if not mine.is_empty():
		var r: Dictionary = mine[-1]
		print("  last battle: ", r["place"], " ", r["terrain"], " winner ", r["winner"], " phases ", r["phases"].map(func(p): return "%s a%.0f d%.0f" % [p["name"], p["a"], p["d"]]))
		print("    a mods ", r["a"]["mods"], "\n    d mods ", r["d"]["mods"])
