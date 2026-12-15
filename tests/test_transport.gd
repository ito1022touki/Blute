extends SceneTree
## Armies over the sea: every army embarks by itself (slow with its own boats,
## quick with a friendly ship in the harbor), an enemy fleet turns back an
## unescorted crossing, a warship escort gets it through, the march preview
## knows its sea legs, a blockade cuts a port's supply and income and speeds
## a siege, and the computer plans and makes landings across the water.
var fails := 0

func ok(c: bool, what: String) -> void:
	if not c:
		fails += 1
		print("FAIL: ", what)
	else:
		print("ok: ", what)


func _ship_type(sim) -> int:
	var NA = load("res://scripts/sim/naval_ai.gd")
	return NA.warship_type(sim, sim.nation_by_tag("ROM"))


func _land_type(sim) -> int:
	for i in sim.rules.units.size():
		var d: Dictionary = sim.rules.units[i]
		if not d.get("naval", false) and sim.military.unit_available(sim.nation_by_tag("ROM"), i) == "":
			return i
	return 0


func _init() -> void:
	var T = load("res://scripts/sim/transport.gd")
	var sim := Simulation.new()
	sim.setup()
	sim.new_game("res://data/scenarios/ancient.json", "HAN", 7)
	sim.realtime = true
	sim.player = 0      # watch everyone: every notice is kept
	var me := sim.nation_by_tag("ROM")
	var foe := sim.nation_by_tag("CAR")
	me.techs["sailing"] = true
	foe.techs["sailing"] = true
	var ship := _ship_type(sim)
	var land := _land_type(sim)
	ok(ship >= 0, "a warship type")
	# a harbor of ours with a sea lane to someone else's coast
	var port := 0
	var over := 0
	for p in sim.provinces_of(me.id):
		if not sim.sea_links.has(p):
			continue
		for q in sim.sea_links[p]:
			if sim.nations.owner_of[int(q)] != me.id and sim.nations.owner_of[int(q)] != 0:
				port = p
				over = int(q)
				break
		if port > 0:
			break
	ok(port > 0 and over > 0, "a Roman harbor with a sea lane to a foreign coast (%d -> %d)" % [port, over])

	# the crossing: slow with the army's own boats, quick with our ship there
	var a := sim.military._new_unit(me.id, land, port)
	a["p"] = port
	sim.military.mark_dirty()
	var slow: float = T.lane_days(sim, me.id, port, over)
	ok(sim.campaign.leg_days(a, port, over) == slow, "a sea leg takes the transport's days (%.1f)" % slow)
	ok(over in sim.military.step_targets(me.id, port), "any army with 항해술 may cross: no transport unit needed")
	var tr := sim.military._new_unit(me.id, ship, port)
	tr["p"] = port
	sim.military.mark_dirty()
	var quick: float = T.lane_days(sim, me.id, port, over)
	ok(quick < slow, "a friendly ship at the harbor makes the crossing quicker (%.1f < %.1f days)" % [quick, slow])
	# the march preview finds the sea leg and its days
	var legs: Array = T.sea_legs(sim, me.id, port, [over])
	ok(legs.size() == 1 and int(legs[0][0]) == 0 and bool(legs[0][2]), "the march preview marks the sea leg (%s)" % str(legs))
	sim.units.erase(tr)
	sim.military.mark_dirty()

	# an enemy fleet in the waters, no escort: turned back with losses
	sim.diplomacy.declare_war(me.id, foe.id)
	var raider := sim.military._new_unit(foe.id, ship, over)
	raider["p"] = over
	var raider2 := sim.military._new_unit(foe.id, ship, over)
	raider2["p"] = over
	sim.military.mark_dirty()
	ok(T.unsafe_crossing(sim, a, port, over), "the computer sees the crossing is unsafe without an escort (and waits)")
	a["path"] = [over]
	var hp0 := float(a["hp"])
	var tb0 := int(sim.get_meta("sea_turned_back", 0))
	var blocked: bool = sim.military._sea_crossing_blocked(a, port, over)
	ok(blocked and float(a["hp"]) < hp0 - 20.0 and (a["path"] as Array).is_empty(), "an unescorted crossing past an enemy fleet is turned back with heavy losses (hp %.0f -> %.0f)" % [hp0, float(a["hp"])])
	ok(int(sim.get_meta("sea_turned_back", 0)) == tb0 + 1, "the turn-back is counted")
	var said := ""
	for e in sim.log_lines:
		if "배를 잃고 돌아왔습니다" in String(e["text"]):
			said = String(e["text"])
	ok(said != "", "a clear notice says the army was turned back (%s)" % said)
	# with a strong escort it gets through
	a["hp"] = 100.0
	var escort := []
	for i in 6:
		var w := sim.military._new_unit(me.id, ship, port)
		w["p"] = port
		escort.append(w)
	sim.military.mark_dirty()
	ok(not T.unsafe_crossing(sim, a, port, over), "with six warships at the harbor it is safe to go")
	var through := 0
	for k in 5:
		raider["hp"] = 100.0
		raider2["hp"] = 100.0
		if sim.units.find(raider) < 0:
			sim.units.append(raider)
		if sim.units.find(raider2) < 0:
			sim.units.append(raider2)
		for w in escort:
			w["hp"] = 100.0
			if sim.units.find(w) < 0:
				sim.units.append(w)
		sim.military.mark_dirty()
		a["path"] = [over]
		if not sim.military._sea_crossing_blocked(a, port, over):
			through += 1
	ok(through >= 4, "six warships escort the army past two enemy ships (%d of 5)" % through)
	for w in escort:
		sim.units.erase(w)
	sim.units.erase(raider2)
	sim.military.mark_dirty()

	# blockade: an enemy fleet at our harbor
	raider["hp"] = 100.0
	if sim.units.find(raider) < 0:
		sim.units.append(raider)
	raider["p"] = port
	sim.military.mark_dirty()
	ok(sim.military.harbor_blockaded(port), "an enemy ship at the harbor blockades it")
	var lim_b: int = sim.military.supply_limit(me.id, port)
	var y_b: Dictionary = sim.economy.province_yield(port, me)
	raider["p"] = over
	sim.military.mark_dirty()
	var lim: int = sim.military.supply_limit(me.id, port)
	var y: Dictionary = sim.economy.province_yield(port, me)
	ok(lim_b < lim, "a blockaded port feeds fewer units (%d < %d)" % [lim_b, lim])
	ok(float(y_b["tax"]) < float(y["tax"]) * 0.7 and bool(y_b["blockade"]), "a blockaded port loses income (%.2f < %.2f)" % [float(y_b["tax"]), float(y["tax"])])
	# a besieged port whose harbor our ships hold falls faster
	var siege_port := 0
	for p in sim.provinces_of(foe.id):
		if sim.map.get_province(p).get("coastal", false):
			siege_port = p
			break
	var mine := sim.military._new_unit(me.id, ship, siege_port)
	mine["p"] = siege_port
	sim.military.mark_dirty()
	ok(sim.military._blockaded(me.id, siege_port), "our ship at an enemy harbor counts as a blockade for the siege")
	sim.units.erase(mine)
	sim.units.erase(a)
	sim.military.mark_dirty()

	# the computer: a realm at war plans a landing across the water
	var plans_before := int(sim.get_meta("inv_plans", 0))
	for i in 6:
		var u := sim.military._new_unit(me.id, land, sim.provinces_of(me.id)[i % sim.provinces_of(me.id).size()])
		u["p"] = sim.provinces_of(me.id)[i % sim.provinces_of(me.id).size()]
	sim.military.mark_dirty()
	T.operate(sim, me)
	var plan: Dictionary = T.plans.get(me.id, {})
	ok(not plan.is_empty() and int(sim.get_meta("inv_plans", 0)) == plans_before + 1, "the computer plans a landing (%s)" % str(plan))
	if not plan.is_empty():
		ok(sim.controller[int(plan["to"])] in sim.diplomacy.at_war_with_list(me.id) and int(plan["to"]) in sim.sea_links[int(plan["port"])],
			"it lands on an enemy coast one sea lane from its port")
		var flagged := 0
		for u in sim.military.land_units_of(me.id):
			if int(u.get("inv", 0)) == 1:
				flagged += 1
		ok(flagged >= 2 and flagged == (plan["uids"] as Array).size(), "its landing force is set aside from the fronts (%d)" % flagged)
		ok(T.escort_port(sim, me.id) == int(plan["port"]), "its fleet is sent to escort from the port")
		# run the days: the force gathers, crosses and lands (or is dropped, never stuck)
		var done := false
		for d in 200:
			sim.advance_day()
			var p2: Dictionary = T.plans.get(me.id, {})
			if p2.is_empty() or String(p2["stage"]) == "wait":
				done = true
				break
		ok(done, "the landing ends within 200 days (launched %d, landed %d, crossings %d)" % [int(sim.get_meta("inv_launched", 0)), int(sim.get_meta("inv_landed", 0)), int(sim.get_meta("sea_crossings", 0))])
		var stuck := 0
		for u in sim.military.land_units_of(me.id):
			if int(u.get("inv", 0)) == 1:
				stuck += 1
		ok(stuck == 0, "no army is left set aside after it (%d)" % stuck)
	print("FAILURES: %d" % fails)
	quit()
