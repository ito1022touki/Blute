extends RefCounted
## Computer fleets: a coastal realm with neighbours across the water keeps a
## few warships (more in a war that can be fought at sea), and in war sends
## them at enemy fleets near its coasts, or to blockade an enemy port.

## nid -> [year, array of foreign nation ids reachable along a sea lane]
static var _rivals := {}


static func warship_type(sim, n) -> int:
	var best := -1
	var bs := -1.0
	for i in sim.rules.units.size():
		var d: Dictionary = sim.rules.units[i]
		if not d.get("naval", false) or d.get("transport", false):
			continue
		if sim.military.unit_available(n, i) != "":
			continue
		var s := float(d["attack"]) + float(d["defense"])
		if s > bs:
			bs = s
			best = i
	return best


static func is_warship(sim, u: Dictionary) -> bool:
	var d: Dictionary = sim.military.unit_def(u)
	return d.get("naval", false) and not d.get("transport", false)


## Nations whose coasts our harbors reach by a sea lane (once a year).
static func sea_rivals(sim, n) -> Array:
	var c: Array = _rivals.get(n.id, [])
	if not c.is_empty() and int(c[0]) == int(sim.year) and int(c[2]) == sim.get_instance_id():
		return c[1]
	var out := []
	for pid in sim.provinces_of(n.id):
		if not sim.sea_routes.harbors.has(pid):
			continue
		for q in sim.military.step_targets(n.id, pid, true):
			var o := int(sim.nations.owner_of[int(q)])
			if o != 0 and o != n.id and not (o in out):
				out.append(o)
	_rivals[n.id] = [int(sim.year), out, sim.get_instance_id()]
	return out


static func fleet_target(sim, n) -> int:
	var rivals := sea_rivals(sim, n)
	if rivals.is_empty():
		return 0
	var sea_war := false
	for e in sim.diplomacy.at_war_with_list(n.id):
		if e in rivals:
			sea_war = true
			break
	if sea_war:
		return clampi(2 + n.province_count / 10, 2, 6)
	return clampi(n.province_count / 15, 0, 3)


static func warships_of(sim, nid: int) -> Array:
	var out := []
	for u in sim.military.units_of(nid):
		if is_warship(sim, u):
			out.append(u)
	return out


## Once a year: build toward the target fleet, one or two ships at a time.
static func yearly(sim, n, most := 2) -> void:
	if sim.era_rule("war_mode") != "units" or sim.civ.on():
		return
	var t := warship_type(sim, n)
	if t < 0:
		return
	var want := fleet_target(sim, n)
	var have := warships_of(sim, n.id).size()
	for r in sim.recruit_queue:
		if int(r["n"]) == n.id and int(r["t"]) >= 0 and bool(sim.rules.units[int(r["t"])].get("naval", false)):
			have += 1
	if have >= want:
		return
	var port := home_port(sim, n)
	if port <= 0:
		return
	var at_war: bool = sim.diplomacy.is_at_war(n.id)
	var batch := mini(want - have, mini(most, 2 if at_war else 1))
	for i in batch:
		# keep a little income: a fleet is not worth a bankrupt realm
		if float(n.last.get("net", 0.0)) < 1.0 and n.gold < 120.0:
			return
		if sim.military.can_recruit(n, port, t) != "":
			return
		sim.military.recruit(n, port, t)


## The port facing the enemy (or our first harbor).
static func home_port(sim, n) -> int:
	var enemies: Array = sim.diplomacy.at_war_with_list(n.id)
	var fallback := 0
	var cap_c: Vector2 = sim.map.get_province(n.capital)["center"] if n.capital > 0 else Vector2.ZERO
	var fd := INF
	for pid in sim.provinces_of(n.id):
		if sim.controller[pid] != n.id or not sim.sea_routes.harbors.has(pid):
			continue
		var d: float = (sim.map.get_province(pid)["center"] as Vector2).distance_to(cap_c)
		if d < fd:
			fd = d
			fallback = pid
		if not enemies.is_empty():
			for q in sim.military.step_targets(n.id, pid, true):
				if sim.controller[int(q)] in enemies:
					return pid
	return fallback


## Every other week: the fleet goes after enemy ships near our coasts, else
## blockades an enemy port next to ours, else waits at home.
static func operate(sim, n) -> void:
	var ships := []
	var others := []
	for u in sim.military.units_of(n.id):
		if not sim.military.is_naval(u):
			continue
		if is_warship(sim, u):
			ships.append(u)
		else:
			others.append(u)
	if ships.is_empty() and others.is_empty():
		return
	var port := home_port(sim, n)
	if port <= 0:
		return
	for u in others:
		if int(u["p"]) != port and (u["path"] as Array).is_empty():
			sim.military.order_move(int(u["id"]), port)
	if ships.is_empty():
		return
	var target := 0
	var enemies: Array = sim.diplomacy.at_war_with_list(n.id)
	if not enemies.is_empty():
		target = _enemy_fleet_target(sim, n, ships, enemies, port)
		if target == 0:
			for q in sim.military.step_targets(n.id, port, true):
				if sim.controller[int(q)] in enemies and sim.military.passable(n.id, int(q)):
					target = int(q)
					break
	if target == 0 or (Transport.escort_port(sim, n.id) > 0 and _escort_first(sim, n, target)):
		var ep := Transport.escort_port(sim, n.id)    # a landing sails from there: guard it
		if ep > 0:
			target = ep
	if target == 0:
		target = port
	for u in ships:
		if int(u["p"]) == target:
			continue
		var path: Array = u["path"]
		if not path.is_empty() and int(path[path.size() - 1]) == target:
			continue
		sim.military.order_move(int(u["id"]), target)


## The nearest enemy stack of ships (by sea from our port) that our fleet can
## take on: those blockading us first.
static func _enemy_fleet_target(sim, n, ships: Array, enemies: Array, port: int) -> int:
	var stacks := {}
	for v in sim.units:
		if int(v["n"]) in enemies and float(v["hp"]) > 5.0 and sim.military.is_naval(v):
			var p := int(v["p"])
			if not stacks.has(p):
				stacks[p] = []
			stacks[p].append(v)
	if stacks.is_empty():
		return 0
	var mine: float = NavalWar.power(sim, ships, "attack")
	var home: Vector2 = sim.map.get_province(port)["center"]
	var best := 0
	var bd := INF
	for p in stacks:
		var d: float = (sim.map.get_province(p)["center"] as Vector2).distance_to(home)
		if sim.nations.owner_of[p] == n.id:
			d *= 0.3    # blockading our own coast: deal with it first
		if d > 450.0 or d >= bd:
			continue
		if mine < NavalWar.power(sim, stacks[p], "defense") * 0.8:
			continue
		if not sim.military.passable(n.id, p):
			continue
		if sim.military.find_path(n.id, port, p, 400, true).is_empty() and p != port:
			continue
		bd = d
		best = p
	return best


## A landing waits for its escort unless the enemy fleet we chase is close to it.
static func _escort_first(sim, n, target: int) -> bool:
	var ep := Transport.escort_port(sim, n.id)
	if target == ep:
		return false
	return not (target in sim.sea_links.get(ep, []))


const NavalWar := preload("res://scripts/sim/naval_war.gd")
const Transport := preload("res://scripts/sim/transport.gd")
