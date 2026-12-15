extends RefCounted
## Armies over the sea. Every army embarks by itself at its harbor: with only
## its own boats the crossing is slow and open to enemy ships; a friendly ship
## in the harbor (a transport or a warship) makes it quick, and a warship
## there fights off any enemy fleet that comes at it (Military._sea_crossing_blocked).
## The computer plans landings on islands and across narrow seas, and leaves a
## guard on coasts an enemy fleet is watching.

const ON := true            ## the computer plans sea landings
const SLOW := 2.0           ## days multiplier with the army's own boats only
const PLAN_EVERY := 45      ## days between looks for a new landing
const GATHER_DAYS := 75     ## a landing that has not gathered by then is dropped
const COOLDOWN := 120       ## days after a landing (or a dropped one) before the next
const GUARD_DAYS := 60

## nid -> plan {port, to, uids, stage, since, next}
static var plans := {}
static var _sim_id := 0


static func _plans(sim) -> Dictionary:
	if _sim_id != sim.get_instance_id():
		_sim_id = sim.get_instance_id()
		plans.clear()
	return plans


static func _km(sim, from: int, to: int) -> float:
	var a: Vector2 = sim.map.get_province(from)["center"]
	var b: Vector2 = sim.map.get_province(to)["center"]
	var dx := absf(b.x - a.x)
	dx = minf(dx, float(sim.map.width) - dx)
	var lat := deg_to_rad(84.0 - (a.y + b.y) * 0.5 * 0.0439453125)
	return Vector2(dx * cos(lat), b.y - a.y).length() * sim.campaign.KM_PER_PX


## A friendly ship waits at the harbor: the army goes aboard it.
static func lifted(sim, nid: int, pid: int) -> bool:
	return NavalWar.has_lift(sim, nid, pid)


## Days an army needs for one sea lane (load, sail, land).
static func lane_days(sim, nid: int, from: int, to: int) -> float:
	var km := _km(sim, from, to)
	if sim.sea_routes.loaded and sim.sea_routes.has_route(from, to):
		var r: PackedVector2Array = sim.sea_routes.route(from, to)
		var px := 0.0
		for i in range(1, r.size()):
			px += r[i - 1].distance_to(r[i])
		km = maxf(km, px * sim.campaign.KM_PER_PX * 0.8)    # the way round the coast (lanes are drawn at the equator's scale)
	var base := km / 60.0 + 2.0
	if lifted(sim, nid, from):
		return clampf(base, 3.0, 10.0)
	return clampf(base * SLOW, 6.0, 20.0)


## The sea legs of a march: [index in path (the leg ends there), days, lifted].
static func sea_legs(sim, nid: int, from: int, path: Array) -> Array:
	var out := []
	var cur := from
	for i in path.size():
		var q := int(path[i])
		if not (q in sim.neighbors_of(cur)):
			out.append([i, lane_days(sim, nid, cur, q), lifted(sim, nid, cur)])
		cur = q
	return out


## The way a sea leg is drawn: from the town to its harbor, along the sea lane,
## and up to the town across the water.
static func lane_points(sim, a: int, b: int) -> PackedVector2Array:
	var ca: Vector2 = sim.map.get_province(a)["center"]
	var cb: Vector2 = sim.map.get_province(b)["center"]
	var out := PackedVector2Array([ca])
	if sim.sea_routes.loaded and sim.sea_routes.has_route(a, b):
		var r: PackedVector2Array = sim.sea_routes.route(a, b)
		var w := float(sim.map.width)
		var ok := r.size() >= 2
		for p in r:
			if absf(p.x - ca.x) > w * 0.5:
				ok = false     # a lane over the map's edge: draw it straight
		if ok:
			out.append_array(r)
	out.append(cb)
	return out


static func _warship(sim, v: Dictionary) -> bool:
	var d: Dictionary = sim.military.unit_def(v)
	return d.get("naval", false) and not d.get("transport", false)


static func _has_warship(sim, nid: int) -> bool:
	for v in sim.units:
		if int(v["n"]) == nid and float(v["hp"]) > 5.0 and _warship(sim, v):
			return true
	return false


## A land army about to cross from `from` to `to` with an enemy fleet in those
## waters and no warship of ours (or an ally's) at the harbor to escort it.
static func unsafe_crossing(sim, u: Dictionary, from: int, to: int) -> bool:
	if to in sim.neighbors_of(from) or sim.military.is_naval(u):
		return false
	var nid := int(u["n"])
	var foes: Array = sim.military.enemy_fleets_near(nid, from)
	if foes.is_empty():
		foes = sim.military.enemy_fleets_near(nid, to)
	if foes.is_empty():
		return false
	var ours := 0.0
	for v in sim.military.ships_at(from) + sim.military.ships_at(to):
		if (int(v["n"]) == nid or sim.diplomacy.allied(nid, int(v["n"]))) and _warship(sim, v):
			ours += float(sim.military.unit_def(v)["attack"]) * float(v["hp"]) / 100.0
	var theirs := 0.0
	for v in foes:
		theirs += float(sim.military.unit_def(v)["defense"]) * float(v["hp"]) / 100.0
	return ours < theirs * 0.9


static func _bump(sim, key: String, by := 1) -> void:
	sim.set_meta(key, int(sim.get_meta(key, 0)) + by)


# ------------------------------------------------------------------ computer

## The port a planned landing sails from (the fleet escorts it), or 0.
static func escort_port(sim, nid: int) -> int:
	var p: Dictionary = _plans(sim).get(nid, {})
	if p.is_empty() or String(p["stage"]) == "wait":
		return 0
	return int(p["port"])


## Every other week for each computer realm (Ai.operate).
static func operate(sim, n) -> void:
	if not ON or n.id == sim.player or sim.civ.on() or sim.era_rule("war_mode") != "units":
		return
	var pl := _plans(sim)
	var enemies: Array = sim.diplomacy.at_war_with_list(n.id)
	var p: Dictionary = pl.get(n.id, {})
	if enemies.is_empty():
		if not p.is_empty():
			_release(sim, p)
			pl.erase(n.id)
		_guards(sim, n, enemies)
		return
	_guards(sim, n, enemies)
	if p.is_empty() or (String(p["stage"]) == "wait" and sim.day >= int(p["next"])):
		if not p.is_empty():
			pl.erase(n.id)
		if sim.day >= int(p.get("next", 0)) and n.techs.has("sailing"):
			p = _choose(sim, n, enemies)
			if not p.is_empty():
				pl[n.id] = p
				_bump(sim, "inv_plans")
		return
	_advance(sim, n, p, enemies)


static func _units(sim, p: Dictionary) -> Array:
	var out := []
	for uid in p["uids"]:
		var u: Dictionary = sim.military.find_unit(int(uid))
		if not u.is_empty() and float(u["hp"]) > 5.0:
			out.append(u)
	return out


static func _release(sim, p: Dictionary) -> void:
	for u in _units(sim, p):
		u.erase("inv")


static func _drop(sim, n, p: Dictionary) -> void:
	_release(sim, p)
	p["stage"] = "wait"
	p["uids"] = []
	p["next"] = sim.day + COOLDOWN


## Enemy soldiers at and next to a province (what a landing meets).
static func _defence(sim, nid: int, q: int) -> float:
	var s := 0.0
	for r in [q] + sim.neighbors_of(q):
		for v in sim.military.units_at(int(r)):
			if sim.diplomacy.at_war_with(nid, int(v["n"])) and not sim.military.is_naval(v):
				s += sim.military._power(v, false) * (1.0 if int(r) == q else 0.5)
	return s


## Pick a landing: an enemy coast one sea lane from a harbor we hold, best where
## no land front reaches it (islands) and few men guard it.
static func _choose(sim, n, enemies: Array) -> Dictionary:
	var land: Array = sim.military.land_units_of(n.id)
	if land.size() < 3:
		return {}
	var on_front := {}
	for e in enemies:
		for q in sim.fronts.line_info(n.id, e)["across"]:
			on_front[q] = true
	var best := {}
	var bs := 0.0
	for pid in sim.provinces_of(n.id):
		if sim.controller[pid] != n.id or not sim.sea_links.has(pid):
			continue
		if not sim.military.enemy_fleets_near(n.id, pid).is_empty() and not _has_warship(sim, n.id):
			continue
		for q in sim.sea_links[pid]:
			q = int(q)
			if not (sim.controller[q] in enemies) or not sim.military.passable(n.id, q):
				continue
			var val := 1.0 + sqrt(maxf(float(sim.pop[q]), 0.0))
			var en = sim.nation(sim.nations.owner_of[q])
			if en != null and q == en.capital:
				val *= 2.0
			if not on_front.has(q):
				val *= 3.0      # an island or a coast no army walks to
			var dfn := _defence(sim, n.id, q)
			var sc := val / (1.0 + dfn * 0.3)
			if sc > bs:
				bs = sc
				best = {"port": pid, "to": q, "dfn": dfn}
	if best.is_empty():
		return {}
	# the landing force: enough to beat what guards the shore, never more than a third of the army
	var want := clampi(int(ceil(float(best["dfn"]) * 1.6 / 4.0)) + 2, 2, 6)
	want = mini(want, maxi(2, land.size() / 3))
	var port := int(best["port"])
	var pc: Vector2 = sim.map.get_province(port)["center"]
	var cand := []
	for u in land:
		if u.has("inv") or sim.campaign.in_fight(u) or sim.campaign.routing(u) or float(u["hp"]) < 50.0:
			continue
		cand.append([(sim.map.get_province(int(u["p"]))["center"] as Vector2).distance_to(pc), u])
	if cand.size() < 2:
		return {}
	cand.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
	var uids := []
	for i in mini(want, cand.size()):
		var u: Dictionary = cand[i][1]
		if float(cand[i][0]) > 600.0 and uids.size() >= 2:
			break
		sim.fronts.leave(u)
		u["inv"] = 1
		uids.append(int(u["id"]))
		if int(u["p"]) != port:
			sim.military.order_move(int(u["id"]), port)
	if uids.size() < 2:
		for uid in uids:
			sim.military.find_unit(int(uid)).erase("inv")
		return {}
	return {"port": port, "to": int(best["to"]), "uids": uids, "stage": "gather", "since": sim.day, "next": 0}


static func _advance(sim, n, p: Dictionary, enemies: Array) -> void:
	var us := _units(sim, p)
	if us.size() < 1:
		_drop(sim, n, p)
		return
	var port := int(p["port"])
	var to := int(p["to"])
	if sim.controller[port] != n.id:
		_drop(sim, n, p)
		return
	match String(p["stage"]):
		"gather":
			if not (sim.controller[to] in enemies):
				_drop(sim, n, p)    # taken or at peace already: back to the line
				return
			var at := 0
			for u in us:
				if int(u["p"]) == port:
					at += 1
				elif (u["path"] as Array).is_empty() and not sim.campaign.in_fight(u):
					if not sim.military.order_move(int(u["id"]), port):
						u.erase("inv")
			var foes: Array = sim.military.enemy_fleets_near(n.id, port)
			var escorted := false
			for v in sim.military.ships_at(port):
				if int(v["n"]) == n.id and _warship(sim, v):
					escorted = true
			var ready: bool = at >= us.size() or (at >= 2 and sim.day - int(p["since"]) > 40)
			if ready and (foes.is_empty() or escorted) and not unsafe_crossing(sim, us[0], port, to):
				for u in us:
					if int(u["p"]) == port and not sim.campaign.in_fight(u):
						u["path"] = [to]
						u["leg"] = 0.0
						u.erase("legto")
				p["stage"] = "cross"
				p["since"] = sim.day
				_bump(sim, "inv_launched")
			elif sim.day - int(p["since"]) > GATHER_DAYS:
				_drop(sim, n, p)
		"cross":
			var landed := 0
			var afloat := 0
			for u in us:
				if int(u["p"]) == to:
					landed += 1
				elif not (u["path"] as Array).is_empty():
					afloat += 1
			if landed > 0 and afloat == 0:
				_bump(sim, "inv_landed")
				_drop(sim, n, p)
			elif afloat == 0 or sim.day - int(p["since"]) > 60:
				_drop(sim, n, p)    # turned back at sea


## Coasts an enemy fleet watches with soldiers at its harbor: one of our
## divisions stays there so a landing does not walk in.
static func _guards(sim, n, enemies: Array) -> void:
	var guards := []
	var p: Dictionary = _plans(sim).get(n.id, {})
	var mine: Array = p.get("uids", [])
	for u in sim.military.land_units_of(n.id):
		if int(u.get("inv", 0)) == 1 and not (int(u["id"]) in mine):
			u.erase("inv")      # a landing forgotten (loaded game): back to the line
		elif int(u.get("inv", 0)) == 2:
			if enemies.is_empty() or sim.day >= int(u.get("invt", 0)):
				u.erase("inv")
				u.erase("invt")
			else:
				guards.append(int(u["p"]))
	if enemies.is_empty():
		return
	var cap := maxi(1, sim.military.land_units_of(n.id).size() / 8)
	if guards.size() >= cap:
		return
	var seen := {}
	for v in sim.units:
		if not (int(v["n"]) in enemies) or not sim.military.is_naval(v) or not _warship(sim, v):
			continue
		var fp := int(v["p"])
		if seen.has(fp):
			continue
		seen[fp] = true
		for q in [fp] + sim.sea_links.get(fp, []):
			q = int(q)
			if guards.size() >= cap:
				return
			if sim.controller[q] != n.id or q in guards or not sim.sea_links.has(q):
				continue
			var held := false
			for w in sim.military.units_at(q):
				if int(w["n"]) == n.id and not sim.military.is_naval(w):
					held = true
					break
			if held:
				continue
			var g := _nearest_free(sim, n, q)
			if g.is_empty():
				continue
			sim.fronts.leave(g)
			g["inv"] = 2
			g["invt"] = sim.day + GUARD_DAYS
			sim.military.order_move(int(g["id"]), q)
			guards.append(q)
			_bump(sim, "inv_guards")


static func _nearest_free(sim, n, q: int) -> Dictionary:
	var c: Vector2 = sim.map.get_province(q)["center"]
	var best := {}
	var bd := 350.0
	var spare: Array = sim.military.land_units_of(n.id)
	if spare.size() < 4:
		return {}
	for u in spare:
		if u.has("inv") or sim.campaign.in_fight(u) or sim.campaign.routing(u):
			continue
		var d := (sim.map.get_province(int(u["p"]))["center"] as Vector2).distance_to(c)
		if d < bd:
			bd = d
			best = u
	return best


const NavalWar := preload("res://scripts/sim/naval_war.gd")
