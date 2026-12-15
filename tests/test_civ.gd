extends SceneTree
## Unit-per-province war: moves, zones of control, blows both ways, volleys,
## walls and capture, room for new units, ranks and skills, re-arming, saving.
var fails := 0

func ok(c: bool, what: String) -> void:
	if not c:
		fails += 1
		print("FAIL: ", what)
	else:
		print("ok: ", what)


func type_of(sim: Simulation, id: String) -> int:
	for t in sim.rules.units.size():
		if String(sim.rules.units[t]["id"]) == id:
			return t
	return -1


func _init() -> void:
	var sim := Simulation.new()
	sim.setup()
	sim.new_game("res://data/scenarios/ancient.json", "MAC", 11)
	var me := sim.nation_by_tag("MAC")
	var foe := sim.nation_by_tag("THR")
	var civ := sim.civ
	ok(civ.on(), "ancient war is unit-per-province")
	sim.diplomacy.declare_war(me.id, foe.id)
	ok(sim.diplomacy.at_war_with(me.id, foe.id), "at war")
	# a border: our province next to theirs, neither a city
	var from := 0
	var to := 0
	for p in sim.provinces_of(foe.id):
		if civ.is_city(p):
			continue
		for q in sim.neighbors_of(p):
			if sim.controller[q] == me.id and not civ.is_city(q):
				from = q
				to = p
				break
		if to > 0:
			break
	ok(from > 0 and to > 0, "found a border")
	# clear the stage
	for u in sim.units:
		if int(u["p"]) == from or int(u["p"]) == to:
			u["hp"] = 0.0
	sim.military._remove_dead()
	var spear := type_of(sim, "spearman")
	var archer := type_of(sim, "archer")
	var mine := sim.military._new_unit(me.id, spear, from)
	mine["p"] = from
	var theirs := sim.military._new_unit(foe.id, spear, to)
	theirs["p"] = to
	sim.military.mark_dirty()
	ok(civ.land_unit_at(from) == mine and civ.land_unit_at(to) == theirs, "one unit each side")
	var r := civ.reachable(mine)
	ok((r["attack"] as Dictionary).has(to), "the enemy can be struck")
	ok(not (r["ends"] as Dictionary).has(to), "and not walked into")
	var pv := civ.preview(mine, to)
	ok(String(pv["kind"]) == "melee", "a melee blow")
	ok(float(pv["to_def"]) > 0.0 and float(pv["to_att"]) > 0.0, "both sides expect harm")
	var res := civ.attack(mine, to)
	ok(bool(res.get("done", false)), "blow struck")
	ok(float(theirs["hp"]) < 100.0 and float(mine["hp"]) < 100.0, "both hurt in melee")
	ok(float(theirs["hp"]) >= 100.0 - float(pv["to_def"]) * 1.2 - 0.5, "harm close to the forecast")
	ok(float(mine["mv"]) == 0.0, "an attack ends the move")
	ok(not civ.hits.is_empty() and int(civ.hits[-1]["to"]) == to, "the blow is logged for the map")
	# a volley takes no return blow
	mine["t"] = archer
	mine["hp"] = 100.0
	mine["mv"] = civ.max_mp(mine)
	theirs["hp"] = 100.0
	var pv2 := civ.preview(mine, to)
	ok(String(pv2["kind"]) == "ranged" and float(pv2["to_att"]) == 0.0, "volley forecast: no harm back")
	civ.attack(mine, to)
	ok(float(mine["hp"]) == 100.0 and float(theirs["hp"]) < 100.0, "volley: only the target is hurt")
	# zone of control: a step next to the enemy ends the move
	ok(civ.in_zoc(me.id, from), "our border province lies in the enemy's zone")
	mine["t"] = spear
	mine["mv"] = civ.max_mp(mine)
	var zoc := 0
	for q in sim.neighbors_of(from):
		if q != to and sim.controller[q] == me.id and civ.land_unit_at(q).is_empty() and to in sim.neighbors_of(q):
			zoc = q
			break
	if zoc > 0:
		ok(civ.in_zoc(me.id, zoc), "province next to the enemy is in its zone")
		ok(civ.move_to(mine, zoc), "can step there")
		ok(float(mine["mv"]) == 0.0, "and the step ends the move")
		mine["p"] = from
		sim.military.mark_dirty()
	else:
		print("skip: no zone-of-control province on this border")
	# walls and capture
	var city := 0
	for p in sim.provinces_of(foe.id):
		if civ.is_city(p):
			city = p
			break
	ok(city > 0, "the foe has a city")
	var gate := int(sim.neighbors_of(city)[0])
	for u in sim.units:
		if int(u["p"]) == city or int(u["p"]) == gate:
			u["hp"] = 0.0
	sim.military._remove_dead()
	mine["p"] = gate
	mine["mv"] = civ.max_mp(mine)
	mine["hp"] = 100.0
	sim.controller[gate] = me.id
	sim.military.mark_dirty()
	ok(civ.city_hp_of(city) >= 100.0, "walls start whole")
	var pc := civ.preview(mine, city)
	ok(String(pc["kind"]) == "city", "a blow at the walls")
	civ.attack(mine, city)
	ok(civ.city_hp_of(city) < civ.city_max_hp(city), "walls take damage")
	civ._set_city_hp(city, 0.0)
	mine["mv"] = civ.max_mp(mine)
	mine["hp"] = 100.0
	var pcap := civ.preview(mine, city)
	ok(String(pcap.get("kind", "")) == "capture", "fallen walls invite capture")
	var why := civ.command(mine, city)
	ok(why == "", "capture order accepted")
	ok(sim.controller[city] == me.id, "the city is ours")
	ok(int(mine["p"]) == city, "the unit stands in it")
	# room for new units
	n_fill(sim, me)
	ok(civ.free_places(me.id) <= 0, "every province of ours holds a unit")
	me.gold = 1000.0
	me.production = 1000.0
	me.manpower = 1000.0
	ok(sim.military.can_recruit(me, me.capital, UnitLines.best_for_id(sim, me, "spearman")).find("빈 땅") >= 0, "no room, no recruit")
	# ranks and skills
	var u := mine
	u["xp"] = 0
	u["lvl"] = 0
	u.erase("promo")
	civ._gain_xp(u, 15)
	ok(civ.level(u) == 1 and civ.promo_left(u) == 1, "first rank waits for a skill")
	var opts := civ.perk_options(u)
	ok(opts.size() >= 3, "a few skills to choose from")
	ok(civ.take_perk(u, "shieldwall"), "skill taken")
	ok(civ.promo_left(u) == 0 and civ.has_perk(u, "shieldwall"), "rank spent")
	ok(not civ.take_perk(u, "shock"), "no second pick without a rank")
	# re-arming
	var levy := type_of(sim, "levy")
	u["t"] = levy
	u["mv"] = civ.max_mp(u)
	sim.controller[int(u["p"])] = me.id
	ok(civ.upgrade_type(u) == UnitLines.best_for_id(sim, me, "spearman"), "levies re-arm as spearmen (or this people's own spearmen)")
	var g0 := me.gold
	ok(civ.upgrade(u), "re-armed")
	ok(int(u["t"]) == UnitLines.best_for_id(sim, me, "spearman") and me.gold < g0 and civ.has_perk(u, "shieldwall"), "paid, new kind, skill kept")
	# saving
	civ._set_city_hp(city, 37.0)
	var path := "user://test_civ.json"
	sim.save_to(path)
	var s2 := Simulation.new()
	s2.setup()
	s2.load_from(path)
	ok(absf(s2.civ.city_hp_of(city) - 37.0) < 0.01, "wall damage saved")
	var u2 := s2.military.find_unit(int(u["id"]))
	ok(not u2.is_empty() and s2.civ.has_perk(u2, "shieldwall") and int(u2["lvl"]) == 1, "rank and skill saved")
	print("FAILURES: %d" % fails)
	quit()


func n_fill(sim: Simulation, me: NationRegistry.Nation) -> void:
	var t := type_of(sim, "levy")
	for p in sim.provinces_of(me.id):
		if sim.controller[p] == me.id and sim.civ.land_unit_at(p).is_empty():
			var v := sim.military._new_unit(me.id, t, p)
			v["p"] = p
	sim.military.mark_dirty()
