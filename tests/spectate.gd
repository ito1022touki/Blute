extends SceneTree
## Spectator run for balancing: prints what happened and the biggest nations.
##   godot --headless --path . -s res://tests/spectate.gd -- [--scen=ancient|modern] [--turns=70]
func _init() -> void:
	var sim := Simulation.new()
	sim.setup()
	var scen := "ancient"
	var turns := 70
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--scen="): scen = a.substr(7)
		if a.begins_with("--turns="): turns = int(a.substr(8))
	sim.new_game("res://data/scenarios/%s.json" % scen, "", 4242)
	var kinds := {}
	var texts := {}
	sim.notified.connect(func(t, k):
		kinds[k] = int(kinds.get(k, 0)) + 1
		if k in ["peace", "world"]:
			texts[t] = true)
	var start := {}
	for n in sim.alive_nations(): start[n.id] = n.province_count
	for i in turns: sim.end_turn()
	print("kinds ", kinds)
	var hist := {}
	for n in sim.nations.nations.values():
		for h in n.history:
			var key: String = h["text"].split(":")[0]
			hist[key] = int(hist.get(key, 0)) + 1
	print("history ", hist)
	var tl := texts.keys()
	for i in mini(40, tl.size()): print("  ", tl[i])
	var arr := sim.alive_nations()
	arr.sort_custom(func(a, b): return a.province_count > b.province_count)
	for i in 15:
		var n = arr[i]
		var r = sim.politics.risks(n)
		print("%s %d (start %d) gov %s stab %d disc %d gold %d units %d div %.1f ex %d risks %s route %s done %d" % [n.name, n.province_count, int(start.get(n.id, 0)), n.gov, n.stability, n.discontent, n.gold, sim.military.units_of(n.id).size(), n.divisions, n.war_exhaustion, r, n.route_set, n.route_done.size()])
	quit()
