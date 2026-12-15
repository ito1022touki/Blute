extends SceneTree
## Big named seas and ships on the big rivers.
##   godot --headless --path . -s res://tests/test_sea_zones.gd

var failures := 0


func ok(cond: bool, label: String) -> void:
	print(("PASS " if cond else "FAIL ") + label)
	if not cond:
		failures += 1


func _init() -> void:
	var sim := Simulation.new()
	ok(sim.setup() == OK, "rules and map load")
	ok(sim.new_game("res://data/scenarios/ancient.json", "ROM", 77) == OK, "ancient as Rome")
	var sz = sim.sea_zones
	ok(sz.loaded, "sea zones load")
	var n: int = sz.count()
	ok(n >= 40 and n <= 90, "40-90 seas (%d)" % n)

	# every harbor in a sea, and the harbor lists agree
	var missing := 0
	for pid in sim.sea_routes.harbors:
		var z: int = sz.zone_of(int(pid))
		if z < 0 or not (int(pid) in sz.harbors_in(z)):
			missing += 1
	ok(missing == 0 and sim.sea_routes.harbors.size() > 1000,
		"every harbor has a sea (%d of %d without)" % [missing, sim.sea_routes.harbors.size()])
	var inland := 0
	for pid in range(1, sim.map.max_id + 1):
		if not sim.map.get_province(pid).get("coastal", false) and sz.zone_of(pid) >= 0:
			inland += 1
	ok(inland == 0, "inland provinces have no sea")

	# names, adjacency symmetric
	var names := {}
	for z in n:
		names[sz.zone_name(z)] = z
	for want in ["동해", "황해", "동중국해", "남중국해", "지중해 서부", "지중해 동부", "에게해", "아드리아해", "티레니아해",
			"흑해", "카스피해", "홍해", "페르시아만", "아라비아해", "벵골만", "북해", "발트해", "비스케이만", "대서양 동부"]:
		ok(names.has(want) and sz.harbors_in(int(names.get(want, -1))).size() > 0, "%s has harbors" % want)
	var asym := 0
	var links := 0
	for z in n:
		for w in sz.zones_adjacent(z):
			links += 1
			if not (z in sz.zones_adjacent(int(w))) or int(w) == z:
				asym += 1
	ok(links > n and asym == 0, "adjacency symmetric (%d links, %d bad)" % [links, asym])
	ok(int(names["에게해"]) in sz.zones_adjacent(int(names["지중해 동부"])), "Aegean touches the eastern Mediterranean")
	ok(not sz.is_open_sea(int(names["에게해"])) and sz.is_open_sea(int(names["대서양 동부"])), "open sea flag")

	# the map can ask which sea lies under the cursor
	var aeg := int(names["에게해"])
	ok(sz.zone_at(sz.labels[aeg]) == aeg, "the Aegean's label lies in the Aegean")
	ok(sz.zone_at(Vector2(4400 + 8192, 1100)) == sz.zone_at(Vector2(4400, 1100)), "zone_at wraps east-west")
	ok(sz.borders.size() > 1000, "sea borders for the map (%d points)" % sz.borders.size())

	# the Nile: a ship goes up the river
	var nile: Dictionary = {}
	for r in Rivers.all():
		if String(r["name"]) == "나일강":
			nile = r
	var nps: Array = []
	for p in nile.get("provinces", []):
		nps.append(int(p))
	var a := -1
	var b := -1
	for p in nps:
		for q in sim.sea_routes.river_links.get(int(p), []):
			if int(q) in nps:
				a = int(p)
				b = int(q)
				break
		if a > 0:
			break
	ok(a > 0, "the Nile has a river lane (%d-%d)" % [a, b])
	var t := -1
	for i in sim.rules.units.size():
		if bool(sim.rules.units[i].get("naval", false)):
			t = i
			break
	var o := int(sim.nations.owner_of[a])
	if o == 0:
		o = sim.player_nation().id
	ok(b in sim.military.step_targets(o, a, true), "a ship on the Nile can step along it")
	ok(sim.sea_routes.route(a, b).size() >= 2 and sim.sea_routes.has_route(a, b), "the river lane is a drawn route")
	var u := sim.military._new_unit(o, t, a)
	u["p"] = a
	var pos: Vector2 = sim.campaign.visual_pos(u, 0.0)
	ok(pos.distance_to(sim.sea_routes.harbor(a, Vector2.ZERO)) < 1.0, "a river ship rides on the river")
	# step along: a whole chain up the Nile
	var far := a
	var seen := {a: true}
	for _i in 6:
		var nxt := -1
		for q in sim.sea_routes.river_links.get(far, []):
			if not seen.has(int(q)) and sim.military.passable(o, int(q)):
				nxt = int(q)
				break
		if nxt < 0:
			break
		seen[nxt] = true
		far = nxt
	ok(far != a and not sim.military.find_path(o, a, far, 2500, true).is_empty(), "a naval path runs up the Nile")
	# ships still never go inland off the river
	var bad := 0
	for q in sim.military.step_targets(o, a, true):
		var c: bool = sim.map.get_province(int(q)).get("coastal", false)
		if not c and not sim.sea_routes.is_river_link(a, int(q)):
			bad += 1
	ok(bad == 0, "no inland step except along a river")

	# control: shares from fleets present, never above 1 in sum
	var z0 := -1
	for pid in sim.sea_routes.harbors:
		if sim.nations.owner_of[int(pid)] == sim.player_nation().id:
			z0 = sz.zone_of(int(pid))
			var s := sim.military._new_unit(sim.player_nation().id, t, int(pid))
			s["p"] = int(pid)
			break
	sz._ctl_day = -99
	var over := 0
	for z in n:
		var tot := 0.0
		for k in sz.control(z):
			tot += float(sz.control(z)[k])
		if tot > 1.0001:
			over += 1
	ok(over == 0, "control sums to at most 1")
	ok(float(sz.control(z0).get(sim.player_nation().id, 0.0)) > 0.0, "our fleet holds a share of its sea")
	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)
