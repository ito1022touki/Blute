extends SceneTree
## Fleets (fleets.gd): ships are built only in harbour cities, ships in one
## harbor group into a fleet, a fleet sails along the sea lanes, each mission
## does its thing, a sea fight has three phases, and winter storms hit ships
## crossing open sea but not those hugging the coast.
var fails := 0
const Fleets := preload("res://scripts/sim/fleets.gd")
const NavalWar := preload("res://scripts/sim/naval_war.gd")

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
	sim.realtime = true
	var me := sim.nation_by_tag("ROM")
	var foe := sim.nation_by_tag("CAR")
	if not me.techs.has("sailing"):
		me.techs["sailing"] = true
	me.gold = 5000.0
	me.production = 5000.0
	me.manpower = 5000.0
	var t := -1
	var tr := -1
	for i in sim.rules.units.size():
		var d: Dictionary = sim.rules.units[i]
		if String(d.get("id", "")) == "trireme":
			t = i
		if String(d.get("id", "")) == "transport":
			tr = i
	var port := 0
	for p in sim.provinces_of(me.id):
		if sim.sea_routes.harbors.has(p) and sim.military.step_targets(me.id, p, true).size() >= 2 and Fleets.zone_of(sim, p) >= 0:
			port = p
			break
	ok(t >= 0 and tr >= 0 and port > 0, "a warship, a transport and a port in a named sea")

	# 1. ships only in a harbour city
	var hb := int(sim.rules.building_index["harbor"])
	sim.buildings[port] &= ~(1 << hb)
	var why := sim.military.can_recruit(me, port, t)
	ok(why.find("항구") >= 0, "no harbour building: no ships (%s)" % why)
	sim.buildings[port] |= 1 << hb
	why = sim.military.can_recruit(me, port, t)
	ok(why == "", "with a harbour the ship can be built (%s)" % why)

	# 2. grouping
	var a := sim.military._new_unit(me.id, t, port)
	var b := sim.military._new_unit(me.id, t, port)
	var other := 0
	for q in sim.military.step_targets(me.id, port, true):
		other = int(q)
		break
	var c := sim.military._new_unit(me.id, t, other)
	sim.military.mark_dirty()
	ok(Fleets.can_group(sim, me.id, [a["id"], c["id"]]) != "", "ships in two harbors are not one fleet")
	var fid := Fleets.group(sim, me.id, [a["id"], b["id"]])
	ok(fid > 0 and int(a["fl"]) == fid and int(b["fl"]) == fid and Fleets.ships_of(sim, me.id, fid).size() == 2, "two ships in one harbor become %s" % Fleets.fleet_name(fid))
	ok(Fleets.fleets_of(sim, me.id) == [fid], "the realm has that one fleet")
	sim.units.erase(c)
	sim.military.mark_dirty()

	# 3. a move order sails along the lanes
	var far := 0
	for h in sim.sea_routes.harbors:
		var path := sim.military.find_path(me.id, port, int(h), 2500, true)
		if path.size() >= 3 and path.size() <= 6:
			far = int(h)
			break
	var days := Fleets.move(sim, me.id, fid, far)
	var lanes_ok := true
	var from := port
	for q in a["path"]:
		if not sim.sea_routes.has_route(from, int(q)):
			lanes_ok = false
		from = int(q)
	ok(far > 0 and days > 0.0 and lanes_ok and (a["path"] as Array).size() >= 3, "the fleet sails %d legs along sea lanes, %.0f days" % [(a["path"] as Array).size(), days])
	for i in 200:
		sim.campaign.tick_day()
		if int(a["p"]) == far and int(b["p"]) == far:
			break
	ok(int(a["p"]) == far and int(b["p"]) == far, "both ships of the fleet arrive together")
	# back home for the missions
	for u in [a, b]:
		u["p"] = port
		u["path"] = []
		u.erase("legto")
	sim.military.mark_dirty()

	# 4. missions
	sim.diplomacy.declare_war(me.id, foe.id)
	var zone := Fleets.zone_of(sim, port)
	var spot := 0
	for h in Fleets.harbors_in(sim, zone):
		if int(h) != port and sim.military.passable(me.id, int(h)) and not sim.military.find_path(me.id, port, int(h), 2500, true).is_empty():
			spot = int(h)
			break
	ok(spot > 0, "another harbor in %s" % Fleets.zone_label(sim, zone))
	# patrol: an enemy ship comes into the sea, the patrol goes at it
	ok(Fleets.set_mission(sim, me.id, fid, "patrol") == "", "patrol order taken")
	ok(Fleets.status_text(sim, me.id, fid).begins_with("순찰"), "the card says 순찰 (%s)" % Fleets.status_text(sim, me.id, fid))
	var raider := sim.military._new_unit(foe.id, t, spot)
	sim.military.mark_dirty()
	Fleets.tick_day(sim)
	ok(not (a["path"] as Array).is_empty() and int(a["path"][-1]) == spot, "the patrol sails at the enemy ship in its sea")
	var ctl: Dictionary = sim.sea_zones.control(zone) if zone >= 0 else {}
	ok(float(ctl.get(me.id, 0.0)) > 0.0, "our patrol holds part of the sea (%.2f)" % float(ctl.get(me.id, 0.0)))
	if zone >= 0:
		var share0 := float(ctl.get(me.id, 0.0))
		for u in [a, b]:
			u["fm"] = "attack"
		sim.sea_zones._ctl_day = -99
		var share1 := float(sim.sea_zones.control(zone).get(me.id, 0.0))
		for u in [a, b]:
			u["fm"] = "patrol"
		sim.sea_zones._ctl_day = -99
		ok(share0 > share1, "on patrol the fleet holds more of the sea (%.2f vs %.2f off patrol)" % [share0, share1])
	# a hand order ends the mission
	sim.military.order_move(int(a["id"]), far)
	Fleets.tick_day(sim)
	ok(Fleets.mission_of(sim, me.id, fid) == "", "a hand-given move ends the mission")
	for u in [a, b]:
		u["p"] = port
		u["path"] = []
		u.erase("legto")
	# attack: hunts the enemy fleet in the sea
	ok(Fleets.set_mission(sim, me.id, fid, "attack") == "", "attack order taken")
	ok(not (b["path"] as Array).is_empty() and int(b["path"][-1]) == spot, "the attack goes after the enemy fleet")
	for i in 120:
		sim.campaign.tick_day()
		Fleets.tick_day(sim)
		if float(raider["hp"]) <= 5.0 or not (raider in sim.units):
			break
	ok(float(raider["hp"]) < 100.0, "the hunt ends in a fight (raider at %d%%)" % int(raider["hp"]))
	sim.units.erase(raider)
	for u in [a, b]:
		u["p"] = port
		u["path"] = []
		u["hp"] = 100.0
		u.erase("legto")
		if not (u in sim.units):
			sim.units.append(u)
	sim.military.mark_dirty()
	# escort: goes where our transport waits to cross
	var ferry := sim.military._new_unit(me.id, tr, spot)
	sim.military.mark_dirty()
	ok(Fleets.set_mission(sim, me.id, fid, "escort") == "", "escort order taken")
	ok(not (a["path"] as Array).is_empty() and int(a["path"][-1]) == spot, "the escort sails to the transport's harbor")
	sim.units.erase(ferry)
	# blockade: a chosen enemy port
	var ports := Fleets.blockade_targets(sim, me.id, fid)
	ok(not ports.is_empty(), "enemy ports to blockade (%d)" % ports.size())
	if not ports.is_empty():
		var ep := int(ports[0])
		ok(Fleets.set_mission(sim, me.id, fid, "blockade", ep) == "", "blockade order taken")
		ok(int(a["path"][-1]) == ep, "the fleet sails to blockade %s" % sim.place_name(ep))
		for u in [a, b]:
			u["p"] = ep
			u["path"] = []
		sim.military.mark_dirty()
		Fleets.tick_day(sim)
		ok(sim.military.harbor_blockaded(ep) and (a["path"] as Array).is_empty(), "lying off the port blockades it")
		ok(Fleets.set_mission(sim, me.id, fid, "blockade", port) != "", "our own port cannot be blockaded")

	# 5. a sea fight in three phases
	var x := sim.military._new_unit(me.id, t, port)
	var y := sim.military._new_unit(foe.id, t, port)
	var nb := sim.next_battle_id
	NavalWar.fight(sim, [x], [y], port)
	var rep: Dictionary = sim.battles[-1]
	var names := []
	for ph in rep["phases"]:
		names.append(String(ph["name"]))
	ok(sim.next_battle_id == nb + 1 and bool(rep.get("naval", false)) and names == ["활과 노포", "충각 돌격", "올라타 싸움"],
		"three phases: %s" % ", ".join(names))
	ok(float(x["hp"]) < 100.0 and float(y["hp"]) < 100.0, "both sides lose something")
	sim.units.erase(x)
	sim.units.erase(y)

	# 6. storms: winter, open sea hurts; a coastal lane is safe
	var oa := 0
	var ob := 0
	for p in sim.sea_links:
		for q in sim.sea_links[p]:
			if Fleets.open_leg(sim, int(p), int(q)) and sim.sea_routes.has_route(int(p), int(q)):
				oa = int(p)
				ob = int(q)
				break
		if oa > 0:
			break
	var ca := port
	var cb := 0
	for q in sim.military.step_targets(me.id, port, true):
		if int(q) in sim.neighbors_of(port):
			cb = int(q)
			break
	ok(oa > 0 and cb > 0 and not Fleets.open_leg(sim, ca, cb), "an open-sea leg and a coast-hugging one")
	sim.day = 360 * 3     # January
	var s := sim.military._new_unit(me.id, t, oa)
	var hits_open := 0
	var hits_coast := 0
	for i in 400:
		s["p"] = oa
		s["path"] = [ob]
		s["legto"] = ob
		s["hp"] = 100.0
		Fleets._storm(sim, s)
		if float(s["hp"]) < 100.0:
			hits_open += 1
		s["p"] = ca
		s["path"] = [cb]
		s["legto"] = cb
		s["hp"] = 100.0
		Fleets._storm(sim, s)
		if float(s["hp"]) < 100.0:
			hits_coast += 1
	ok(hits_open > 0 and hits_coast == 0, "winter storms: %d hits at open sea, %d on the coast" % [hits_open, hits_coast])
	sim.day = 360 * 3 + 150    # summer
	var summer := 0
	for i in 200:
		s["p"] = oa
		s["path"] = [ob]
		s["legto"] = ob
		s["hp"] = 100.0
		Fleets.tick_day(sim)
		if float(s["hp"]) < 100.0:
			summer += 1
	ok(summer == 0, "no storms in summer")
	print("FAILURES: %d" % fails)
	quit()
