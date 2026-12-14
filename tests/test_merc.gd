extends SceneTree
## Mercenaries: gold for soldiers without manpower, double upkeep, first to leave.
var fails := 0

func ok(c: bool, what: String) -> void:
	if not c:
		fails += 1
		print("FAIL: ", what)
	else:
		print("ok: ", what)

func _init() -> void:
	var sim := Simulation.new()
	sim.setup()
	sim.new_game("res://data/scenarios/ancient.json", "ROM", 7)
	var n := sim.nation_by_tag("ROM")
	n.gold = 1000.0
	n.manpower = 0.0
	var t := sim.military.merc_type(n)
	ok(t >= 0, "Rome can hire a type")
	var cost := sim.military.merc_cost(n)
	ok(cost > float(sim.rules.units[t]["cost_gold"]) * 2.0, "mercs cost more than levies")
	var up0 := sim.military.upkeep(n)
	var before := sim.military.units_of(n.id).size()
	var u := sim.military.hire_merc(n)
	ok(not u.is_empty(), "hired with no manpower")
	ok(sim.military.units_of(n.id).size() == before + 1, "unit appears at once")
	ok(int(u["p"]) == n.capital or sim.controller[int(u["p"])] == n.id, "at the capital, or the nearest free province of ours")
	ok(absf(n.gold - (1000.0 - cost)) < 0.01, "gold paid")
	var up1 := sim.military.upkeep(n)
	ok(up1 - up0 > float(sim.rules.units[t]["upkeep"]) * 1.5, "double upkeep")
	while sim.military.can_hire_merc(n) == "":
		sim.military.hire_merc(n)
	ok(sim.military.mercs_of(n.id) == sim.military.merc_cap(n), "cap holds")
	ok(sim.military.can_hire_merc(n) != "", "refuses past cap")
	# save and load keep the flag
	var path := "user://test_merc.json"
	sim.save_to(path)
	var s2 := Simulation.new()
	s2.setup()
	ok(s2.load_from(path) == OK, "loads")
	ok(s2.military.mercs_of(n.id) == sim.military.mercs_of(n.id), "merc flag survives save")
	# unpaid: one band leaves first
	var m0 := sim.military.mercs_of(n.id)
	sim.military.desertion(n)
	ok(sim.military.mercs_of(n.id) == m0 - 1, "a merc band leaves when unpaid")
	# disband returns no manpower
	var mp := n.manpower
	for x in sim.military.units_of(n.id):
		if x.get("merc", false):
			sim.military.disband(x)
			break
	ok(n.manpower == mp, "disbanding mercs gives no manpower")
	# AI hires in a long war
	var sim2 := Simulation.new()
	sim2.setup()
	sim2.new_game("res://data/scenarios/ancient.json", "", 4242)
	var cand := {"war": 0, "lowmp": 0, "rich": 0}
	for i in 40:
		sim2.end_turn()
		for an in sim2.alive_nations():
			if sim2.diplomacy.is_at_war(an.id):
				cand["war"] += 1
				if an.manpower < 6.0:
					cand["lowmp"] += 1
					if an.gold >= sim2.military.merc_cost(an) * 1.2 + 30.0:
						cand["rich"] += 1
	print("candidates ", cand)
	var hired := 0
	for x in sim2.units:
		if x.get("merc", false):
			hired += 1
	print("AI merc units after 40 turns: ", hired)
	print("FAILURES: ", fails)
	quit()
