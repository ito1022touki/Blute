extends SceneTree
## Ships keep to the water: every naval step is a sea lane with a water route,
## no lane point lies on land, and a ship is drawn on the water at its harbor
## and while it sails.
var fails := 0

func ok(c: bool, what: String) -> void:
	if not c:
		fails += 1
		print("FAIL: ", what)
	else:
		print("ok: ", what)


func wet(map: MapData, p: Vector2, slack := 0) -> bool:
	for dy in range(-slack, slack + 1):
		for dx in range(-slack, slack + 1):
			if map.province_at(p + Vector2(dx, dy)) == 0:
				return true
	return false


func _init() -> void:
	var sim := Simulation.new()
	sim.setup()
	var sr = sim.sea_routes
	ok(sr.loaded, "sea routes loaded")
	ok(sr.routes.size() > 1000, "many sea lanes (%d)" % sr.routes.size())
	# every lane point on water, every harbor on water
	var bad := 0
	for k in sr.routes:
		for p in sr.routes[k]:
			if not wet(sim.map, p):
				bad += 1
	ok(bad == 0, "no lane point on land (%d bad)" % bad)
	var badh := 0
	for pid in sr.harbors:
		if not wet(sim.map, sr.harbors[pid]):
			badh += 1
	ok(badh == 0 and sr.harbors.size() > 1000, "every harbor on water (%d bad of %d)" % [badh, sr.harbors.size()])
	# every naval step is a routed pair, and so is every sea crossing
	var unrouted := 0
	var steps := 0
	for pid in range(1, sim.map.max_id + 1):
		if not sim.map.get_province(pid).get("coastal", false):
			continue
		for q in sim.military.step_targets(1, pid, true):
			steps += 1
			if not sr.has_route(pid, int(q)):
				unrouted += 1
	for a in sim.sea_links:
		for b in sim.sea_links[a]:
			if not sr.has_route(int(a), int(b)):
				unrouted += 1
	ok(steps > 1000 and unrouted == 0, "every naval step has a water route (%d steps, %d not)" % [steps, unrouted])

	# a real ship in a game, sailing
	sim.new_game("res://data/scenarios/ancient.json", "ROM", 7)
	var me := sim.nation_by_tag("ROM")
	var t := -1
	for i in sim.rules.units.size():
		if bool(sim.rules.units[i].get("naval", false)):
			t = i
			break
	var port := 0
	for p in sim.provinces_of(me.id):
		if sim.map.get_province(p).get("coastal", false) and sim.military.step_targets(me.id, p, true).size() > 0:
			port = p
			break
	ok(t >= 0 and port > 0, "a ship type and a port")
	var u := sim.military._new_unit(me.id, t, port)
	u["p"] = port
	var here := sim.campaign.visual_pos(u, 0.0)
	ok(wet(sim.map, here), "a ship in port is drawn on water")
	var drawn_bad := 0
	var drawn := 0
	for q in sim.military.step_targets(me.id, port, true):
		u["path"] = [int(q)]
		u["legto"] = int(q)
		u["legn"] = 4.0
		for i in 9:
			u["leg"] = float(i) * 0.5
			var at := sim.campaign.visual_pos(u, 0.0)
			drawn += 1
			if not wet(sim.map, at, 1):
				drawn_bad += 1
				print("  land at ", at, " ", port, "->", q)
	ok(drawn > 0 and drawn_bad == 0, "a sailing ship is drawn on water (%d of %d on land)" % [drawn_bad, drawn])
	# a path ordered across the sea uses only lanes
	u["path"] = []
	u.erase("legto")
	var far := 0
	for p in range(1, sim.map.max_id + 1):
		var pv: Dictionary = sim.map.get_province(p)
		if pv.get("coastal", false) and sr.harbors.has(p) and p != port and sim.military.passable(me.id, p):
			if (pv["center"] as Vector2).distance_to(sim.map.get_province(port)["center"]) > 150.0:
				var path := sim.military.find_path(me.id, port, p, 2500, true)
				if path.size() >= 3:
					far = p
					var prev := port
					var lanes := true
					for s in path:
						if not sr.has_route(prev, int(s)):
							lanes = false
						prev = int(s)
					ok(lanes, "a %d-step voyage keeps to the sea lanes" % path.size())
					break
	ok(far > 0, "found a voyage")
	# the dotted road ahead of a selected ship stays on the water
	var ul := UnitLayer.new()
	ul.sim = sim
	ul.map_data = sim.map
	var ship := sim.military._new_unit(me.id, t, port)
	ship["p"] = port
	sim.military.order_move(int(ship["id"]), far)
	ship["legto"] = int(ship["path"][0])
	ship["legn"] = 4.0
	ship["leg"] = 1.0
	var road: PackedVector2Array = ul._ship_ahead(ship, sim.campaign.visual_pos(ship, 0.0))
	var road_bad := 0
	for i in road.size() - 1:
		for k in 5:
			if not wet(sim.map, road[i].lerp(road[i + 1], float(k) / 5.0), 1):
				road_bad += 1
	ok(road.size() >= 3 and road_bad == 0, "a ship's road ahead stays on water (%d points, %d on land)" % [road.size(), road_bad])
	ul.free()
	sim.units.erase(ship)
	sim.military.mark_dirty()
	# blockade: an enemy fleet at our harbor cuts tax and production
	var foe := sim.nation_by_tag("CAR")
	u["p"] = port
	u["path"] = []
	var before := sim.economy.province_yield(port, me)
	ok(not bool(before.get("blockade", true)), "no blockade at peace")
	sim.diplomacy.declare_war(me.id, foe.id)
	var raider := sim.military._new_unit(foe.id, t, port)
	raider["p"] = port
	sim.military.mark_dirty()
	ok(sim.military.harbor_blockaded(port), "an enemy fleet at our harbor blockades it")
	var after := sim.economy.province_yield(port, me)
	ok(bool(after["blockade"]) and float(after["tax"]) < float(before["tax"]) * 0.8, "blockade cuts the tax (%.2f -> %.2f)" % [float(before["tax"]), float(after["tax"])])
	# a fight between fleets is a battle record the player gets a card for
	var nb := sim.battles.size()
	var bid := sim.next_battle_id
	var mine := sim.military._new_unit(me.id, t, port)
	mine["p"] = port
	var near := int(sim.military.step_targets(me.id, port, true)[0])
	raider["p"] = near
	sim.military.mark_dirty()
	sim.military._sea_battle([u, mine], [raider], near)
	ok(sim.next_battle_id == bid + 1 and sim.battles.size() >= mini(nb + 1, Military.MAX_BATTLES), "a sea fight makes a battle record")
	var rep: Dictionary = sim.battles[-1]
	ok(bool(rep.get("naval", false)) and int(rep["a"]["count"]) == 2 and int(rep["d"]["count"]) == 1 and (rep["phases"] as Array).size() == 3,
		"the record names both fleets and the missiles, ramming and boarding (%s)" % rep.get("why", ""))
	# the computer keeps a fleet against an enemy across the water, and sends it out
	var NA = load("res://scripts/sim/naval_ai.gd")
	ok(NA.warship_type(sim, me) >= 0 and not bool(sim.rules.units[NA.warship_type(sim, me)].get("transport", false)), "a warship type (not a transport)")
	ok(NA.fleet_target(sim, me) >= 2, "at war with a rival across the sea: a fleet of at least two (%d)" % NA.fleet_target(sim, me))
	me.gold = 2000.0
	me.production = 2000.0
	me.manpower = 2000.0
	var q0 := sim.recruit_queue.size()
	sim.realtime = true     # the fleet rules are for the real-time war
	var hb: int = NA.home_port(sim, me)    # the player's ships need a harbour building (fleets.gd)
	if hb > 0:
		sim.buildings[hb] |= 1 << int(sim.rules.building_index["harbor"])
	NA.yearly(sim, me)
	sim.realtime = false
	ok(sim.recruit_queue.size() > q0 or NA.warships_of(sim, me.id).size() >= NA.fleet_target(sim, me), "the computer orders warships")
	# transports: a friendly ship at the harbor is a lift across the sea
	var NW = load("res://scripts/sim/naval_war.gd")
	ok(NW.has_lift(sim, me.id, port), "our ship at our harbor can carry soldiers")
	ok(not NW.has_lift(sim, foe.id, port) or sim.diplomacy.allied(foe.id, me.id), "an enemy's harbor without its ships gives it no lift")
	if not NW.NEED_TRANSPORT:
		var crossing := 0
		for p in sim.sea_links:
			if sim.nations.owner_of[int(p)] == me.id:
				crossing = int(p)
				break
		ok(crossing == 0 or not me.techs.has("sailing") or (sim.sea_links[crossing][0] in sim.military.step_targets(me.id, crossing)), "with the transport rule off, armies cross the sea as before")
	print("FAILURES: %d" % fails)
	quit()
