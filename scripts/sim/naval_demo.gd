extends RefCounted
## Screenshot helper (--navaldemo=1): a few of the nation's ships put to sea
## between its own ports, so the water lanes can be seen. Not used in play.

static func setup(sim, n) -> void:
	var t := -1
	for i in sim.rules.units.size():
		if bool(sim.rules.units[i].get("naval", false)):
			t = i
			break
	if t < 0:
		return
	var ports: Array = []
	for p in sim.provinces_of(n.id):
		if sim.sea_routes.harbors.has(p) and sim.military.step_targets(n.id, p, true).size() > 0:
			ports.append(p)
	var home: Vector2 = sim.map.get_province(n.capital)["center"]
	ports.sort_custom(func(a, b): return (sim.map.get_province(a)["center"] as Vector2).distance_to(home) < (sim.map.get_province(b)["center"] as Vector2).distance_to(home))
	var k := 0
	for p in ports:
		if k >= 6:
			break
		var u: Dictionary = sim.military._new_unit(n.id, t, p)
		u["p"] = p
		# sail to the farthest of our ports within a few legs
		var best := -1
		var best_len := 0
		for q in ports:
			if q == p:
				continue
			var path: Array = sim.military.find_path(n.id, p, q, 800, true)
			if path.size() > best_len and path.size() <= 4:
				best = q
				best_len = path.size()
		if best > 0:
			sim.military.order_move(int(u["id"]), best)
		k += 1
	sim.military.mark_dirty()
	print("navaldemo at: ", k, " ships, ports ", ports.size(), " realtime ", sim.realtime)
