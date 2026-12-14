extends SceneTree
## A whole ancient age played by the computer, with numbers on how the AI behaves.
##   godot --headless --path . -s res://tests/ai_report.gd -- [--seed=4242]
func _init() -> void:
	var seed := 4242
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--seed="): seed = int(a.substr(7))
	var sim := Simulation.new()
	sim.setup()
	sim.new_game("res://data/scenarios/ancient.json", "", seed)
	var wars_started := 0
	var peace := {"demand": 0, "concede": 0, "white": 0}
	var kinds := {}
	sim.notified.connect(func(t, k): kinds[k] = int(kinds.get(k, 0)) + 1)
	var start_alive := sim.alive_nations().size()
	var war_turns := 0
	var merc_turns := 0
	var merc_peak := 0
	var idle_gold := []
	var amb_done := {}
	var amb_set := {}
	var prev_done := {}
	var stab := []
	var neg_gold := 0
	var max_wars := 0
	var unowned0 := 0
	for p in range(1, sim.nations.owner_of.size()):
		if sim.nations.owner_of[p] == 0: unowned0 += 1
	for t in 70:
		sim.end_turn()
		var alive := sim.alive_nations()
		var at_war := 0
		var s := 0.0
		for n in alive:
			if sim.diplomacy.is_at_war(n.id): at_war += 1
			s += n.stability
			if n.gold < 0: neg_gold += 1
			var mc: int = sim.military.mercs_of(n.id)
			merc_turns += mc
			merc_peak = maxi(merc_peak, mc)
			var e: Dictionary = sim.legacy.data.get(n.id, {})
			for a in e.get("active", []):
				amb_set[a["id"]] = int(amb_set.get(a["id"], 0)) + 0  # seen
		war_turns += at_war
		stab.append(s / maxf(alive.size(), 1))
		max_wars = maxi(max_wars, at_war)
	for n in sim.alive_nations():
		var e: Dictionary = sim.legacy.data.get(n.id, {})
		for d in e.get("done", []):
			var id := String(d) if typeof(d) == TYPE_STRING else String(d.get("id", "?"))
			amb_done[id] = int(amb_done.get(id, 0)) + 1
		idle_gold.append([n.gold, n.name, n.province_count])
	idle_gold.sort_custom(func(a, b): return a[0] > b[0])
	var unowned := 0
	for p in range(1, sim.nations.owner_of.size()):
		if sim.nations.owner_of[p] == 0: unowned += 1
	var alive := sim.alive_nations()
	print("alive %d of %d, unowned provinces %d -> %d" % [alive.size(), start_alive, unowned0, unowned])
	print("nation-turns at war %.0f%%, most nations at war at once %d" % [100.0 * war_turns / (70.0 * alive.size()), max_wars])
	print("average stability by decade: ", stab.filter(func(x): return true).slice(0, 70, 10).map(func(x): return int(x)))
	print("nation-turns in debt: %d" % neg_gold)
	print("mercenary unit-turns %d, most at once in one realm %d" % [merc_turns, merc_peak])
	print("news kinds: ", kinds)
	print("ambitions done by kind: ", amb_done)
	print("richest at the end (gold, name, provinces):")
	for i in 8: print("   ", idle_gold[i])
	var hist := {}
	for n in sim.nations.nations.values():
		for h in n.history:
			var key: String = h["text"].split(":")[0]
			hist[key] = int(hist.get(key, 0)) + 1
	print("history: ", hist)
	var top := sim.legacy.ranking()
	for i in 8:
		var n := sim.nation(int(top[i][0])) if top[i] is Array else sim.nation(int(top[i]))
		print("   %d. %s fame %.0f prov %d units %d gold %d stab %d" % [i + 1, n.name, sim.legacy.score(n.id), n.province_count, sim.military.units_of(n.id).size(), n.gold, n.stability])
	quit()
