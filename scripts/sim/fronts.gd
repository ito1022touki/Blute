class_name Fronts
extends RefCounted
## Armies, front lines and offensives: war the way it is fought in real time.
##
## Units ("divisions") are gathered into armies. An army is given a front: the
## stretch of border it faces against one enemy. It spreads one division per
## border province, puts what is left behind the thinnest, most threatened
## spots, and digs in. While it holds, its staff plans an offensive: the plan
## grows day by day and gives the attack a bonus. When the offensive is
## launched toward a target (the arrow), each division on the line strikes the
## enemy province next to it that leads toward the target, but only where it
## has the local advantage. An army can also fall back to the line behind.
##
## The computer uses the same armies, fronts and arrows. Orders are kept for
## days (a unit is not sent back and forth every time the numbers wobble).
##
## Unit fields:  ar  army id      fs  its place on the line (province)
##               fsu  day until which that place is kept    atk  province it strikes

var sim: Simulation

## {id, n, name, gen, vs, arrow, go, fb, plan, tmpl, dec}
##   vs     enemy nation the front faces (0 = no front: the army stays where it is)
##   arrow  province the offensive aims at (0 = none)
##   go     the offensive is under way
##   fb     holding the fallback line
##   plan   days of planning (0..PLAN_MAX)
var armies: Array = []
var _next := 1
var _line_cache := {}
var _cache_day := -1

const PLAN_MAX := 30.0          ## days of planning for the full bonus
const PLAN_BONUS := 25.0        ## % attack at a full plan
const ORDER_EVERY := 3          ## days between re-planning one of the player's armies
const AI_ORDER_EVERY := 6       ## the computer's armies: a line moves slowly, and this is the costliest daily work
const KEEP_DAYS := 12           ## a division keeps its place on the line this long
const AI_ATTACK_RATIO := 1.2    ## the computer strikes only with this local edge
const PLAYER_ATTACK_RATIO := 0.8
const ARMY_NAMES := ["제1군", "제2군", "제3군", "제4군", "제5군", "제6군", "제7군", "제8군", "제9군", "제10군"]


func _init(s: Simulation) -> void:
	sim = s


func reset() -> void:
	armies.clear()
	custom.clear()
	_next = 1
	_line_cache.clear()


func m() -> Military:
	return sim.military


# ------------------------------------------------------------------ armies

func army(aid: int) -> Dictionary:
	for a in armies:
		if int(a["id"]) == aid:
			return a
	return {}


func armies_of(nid: int) -> Array:
	var out := []
	for a in armies:
		if int(a["n"]) == nid:
			out.append(a)
	return out


func army_of(u: Dictionary) -> Dictionary:
	var aid := int(u.get("ar", 0))
	return army(aid) if aid > 0 else {}


func units_in(a: Dictionary) -> Array:
	if a.is_empty():
		return []
	var aid := int(a["id"])
	var out := []
	for u in sim.units:
		if int(u.get("ar", 0)) == aid and float(u["hp"]) > 5.0:
			out.append(u)
	return out


func _free_name(nid: int) -> String:
	var used := {}
	for a in armies_of(nid):
		used[String(a["name"])] = true
	for nm in ARMY_NAMES:
		if not used.has(nm):
			return nm
	return "제%d군" % (armies_of(nid).size() + 1)


## A new army of these units (taken out of any army they were in).
func create(nid: int, uids: Array, name := "") -> Dictionary:
	_line_cache.clear()
	var a := {"id": _next, "n": nid, "name": name if name != "" else _free_name(nid), "gen": -1, "vs": 0,
		"arrow": 0, "go": false, "fb": false, "plan": 0.0, "tmpl": "", "dec": -999}
	_next += 1
	armies.append(a)
	for uid in uids:
		var u := m().find_unit(int(uid))
		if not u.is_empty() and int(u["n"]) == nid and not m().is_naval(u):
			_join(u, a)
	_pick_general(a)
	if nid == sim.player and not uids.is_empty():
		prune_empty(nid, a)
	return a


func _join(u: Dictionary, a: Dictionary) -> void:
	u["ar"] = int(a["id"])
	u.erase("fs")
	u.erase("fsu")
	u.erase("atk")


func add_units(a: Dictionary, uids: Array) -> void:
	_line_cache.clear()
	for uid in uids:
		var u := m().find_unit(int(uid))
		if not u.is_empty() and int(u["n"]) == int(a["n"]) and not m().is_naval(u):
			_join(u, a)
	_pick_general(a)
	if int(a["n"]) == sim.player:
		prune_empty(int(a["n"]), a)


## True while any division still belongs to the army (a worn-out one counts:
## it comes back), or soldiers in training are meant to join it.
func has_members(a: Dictionary) -> bool:
	var aid := int(a["id"])
	for u in sim.units:
		if int(u.get("ar", 0)) == aid:
			return true
	for r in sim.recruit_queue:
		if int(r.get("ar", 0)) == aid:
			return true
	return false


## The nation's armies left with nobody (every division moved to another army
## or died) are dissolved, with their front and arrow. One still waiting for
## its recruits is kept, and so is `keep` (the army just given the men).
func prune_empty(nid: int, keep := {}) -> void:
	for a in armies.duplicate():
		if int(a["n"]) == nid and int(a["id"]) != int(keep.get("id", -1)) and not has_members(a):
			armies.erase(a)


func leave(u: Dictionary) -> void:
	_line_cache.clear()
	u.erase("ar")
	u.erase("fs")
	u.erase("fsu")
	u.erase("atk")


func disband_army(a: Dictionary) -> void:
	_line_cache.clear()
	if a.is_empty():
		return
	for u in units_in(a):
		leave(u)
	armies.erase(a)


## The best general of the nation not leading another army takes command.
func _pick_general(a: Dictionary) -> void:
	if int(a["gen"]) >= 0 and not sim.officers.find(int(a["gen"])).is_empty():
		return
	var taken := {}
	for b in armies_of(int(a["n"])):
		if b != a and int(b["gen"]) >= 0:
			taken[int(b["gen"])] = true
	var best := {}
	for g in sim.officers.of(int(a["n"])):
		if taken.has(int(g["id"])):
			continue
		if best.is_empty() or int(g["skill"]) > int(best["skill"]):
			best = g
	a["gen"] = int(best["id"]) if not best.is_empty() else -1


func general_of(a: Dictionary) -> Dictionary:
	if a.is_empty() or int(a.get("gen", -1)) < 0:
		return {}
	return sim.officers.find(int(a["gen"]))


## Who leads these units in a fight: their army's general, else whoever stands with them.
func general_for(u: Dictionary, nid: int, pid: int) -> Dictionary:
	var g := general_of(army_of(u))
	if not g.is_empty():
		return g
	return sim.officers.commander(nid, pid)


## The attack bonus of a prepared offensive, for the units striking now.
func plan_bonus(units: Array) -> float:
	var best := 0.0
	for u in units:
		var a := army_of(u)
		if not a.is_empty() and bool(a["go"]):
			best = maxf(best, float(a["plan"]) / PLAN_MAX * PLAN_BONUS)
	return snappedf(best, 1.0)


# ------------------------------------------------------------------ the line

func _hostile(nid: int, c: int, vs: int) -> bool:
	if c == 0 or c == nid:
		return false
	if vs > 0:
		return c == vs or (sim.diplomacy.allied(vs, c) and sim.diplomacy.at_war_with(nid, c))
	return sim.diplomacy.at_war_with(nid, c)


func _friendly(nid: int, c: int) -> bool:
	return c == nid or (c != 0 and sim.diplomacy.allied(nid, c))


## The border provinces we hold that touch land held by the enemy, and the
## pairs [ours, theirs] along it (for drawing the line).
func line_info(nid: int, vs: int) -> Dictionary:
	if _cache_day != sim.day:
		_line_cache.clear()
		_cache_day = sim.day
	var key := "%d:%d" % [nid, vs]
	if _line_cache.has(key):
		return _line_cache[key]
	var _pl := Prof.t()
	var line := []
	var pairs := []
	var across := {}
	# the land we hold: our own, and what we have taken from those we fight
	var cand := Array(sim.provinces_of(nid))
	for e in sim.diplomacy.at_war_with_list(nid):
		for p in sim.provinces_of(e):
			if sim.controller[p] == nid:
				cand.append(p)
	for p in cand:
		if sim.controller[p] != nid:
			continue
		var on := false
		for q in sim.neighbors_of(p):
			if _hostile(nid, sim.controller[q], vs):
				on = true
				pairs.append([p, q])
				across[q] = true
		if on:
			line.append(p)
	var info := {"line": line, "pairs": pairs, "across": across.keys()}
	_line_cache[key] = info
	Prof.add("fr: line_info", _pl)
	return info


func front_line(nid: int, vs: int) -> Array:
	return line_info(nid, vs)["line"]


## The line behind: our provinces next to the front line but not on it.
func fallback_line(nid: int, vs: int) -> Array:
	var line := front_line(nid, vs)
	var on := {}
	for p in line:
		on[p] = true
	var out := []
	var seen := {}
	for p in line:
		for q in sim.neighbors_of(p):
			if on.has(q) or seen.has(q) or sim.controller[q] != nid:
				continue
			seen[q] = true
			out.append(q)
	return out if not out.is_empty() else line


## The part of the border this army holds: the whole border with its enemy, or
## the stretch the player painted on the map ("seg"). A painted stretch the
## war has moved away from falls back to the whole border.
func army_line_info(a: Dictionary) -> Dictionary:
	var info := line_info(int(a["n"]), int(a["vs"]))
	var key := "army:%d" % int(a["id"])
	if _line_cache.has(key) and _cache_day == sim.day:
		return _line_cache[key]
	var line: Array = FrontShift.follow(sim, a, info["line"])    # a painted stretch moves with the war
	if line.is_empty():
		line = FrontShift.share(sim, a, info["line"])           # else: the border shared between armies
	if line.size() == (info["line"] as Array).size():
		_line_cache[key] = info
		return info
	var keep := {}
	for p in line:
		keep[int(p)] = true
	var pairs := []
	for pr in info["pairs"]:
		if keep.has(int(pr[0])):
			pairs.append(pr)
	var out := {"line": line, "pairs": pairs, "across": info["across"]}
	_line_cache[key] = out
	return out


func army_line(a: Dictionary) -> Array:
	return army_line_info(a)["line"]


## The line behind: the painted fallback line ("fbl", what of it we still hold),
## or one province back from the army's front.
func army_fallback(a: Dictionary) -> Array:
	var nid := int(a["n"])
	var fbl: Array = a.get("fbl", [])
	if not fbl.is_empty():
		var out := []
		for p in fbl:
			if sim.controller[int(p)] == nid:
				out.append(int(p))
		if not out.is_empty():
			return out
	var line := army_line(a)
	var on := {}
	for p in line:
		on[p] = true
	var out2 := []
	var seen := {}
	for p in line:
		for q in sim.neighbors_of(p):
			if on.has(q) or seen.has(q) or sim.controller[q] != nid:
				continue
			seen[q] = true
			out2.append(q)
	return out2 if not out2.is_empty() else line


## A stretch painted by dragging over the map: the provinces of our side of the
## border that the stroke passed over or ran right beside. Returns
## [enemy nation, provinces]; [0, []] when the stroke touched no front.
func paint_front(nid: int, stroke: Array) -> Array:
	var touched := {}
	for p in stroke:
		touched[int(p)] = true
	# the enemy is the one whose land the stroke met most, across a border
	var votes := {}
	for p in stroke:
		var c := sim.controller[int(p)]
		var cands := [c] if c != nid else []
		if c == nid:
			for q in sim.neighbors_of(int(p)):
				cands.append(sim.controller[q])
		for e in cands:
			if e != nid and e != 0 and sim.diplomacy.at_war_with(nid, e):
				votes[e] = int(votes.get(e, 0)) + 1
	var vs := 0
	var most := 0
	for e in votes:
		if int(votes[e]) > most:
			most = int(votes[e])
			vs = int(e)
	if vs == 0:
		return [0, []]
	var seg := []
	for p in front_line(nid, vs):
		var near := touched.has(int(p))
		if not near:
			for q in sim.neighbors_of(int(p)):
				if touched.has(q) and sim.controller[q] != nid:
					near = true
					break
		if near:
			seg.append(int(p))
	return [vs, seg]


## Our own provinces a painted fallback stroke passed over, in stroke order.
func paint_fallback(nid: int, stroke: Array) -> Array:
	var out := []
	var seen := {}
	for p in stroke:
		var q := int(p)
		if seen.has(q) or q <= 0 or sim.controller[q] != nid:
			continue
		seen[q] = true
		out.append(q)
	return out


func set_segment(a: Dictionary, vs: int, seg: Array) -> void:
	_line_cache.clear()
	set_front(a, vs)
	a["seg"] = seg.duplicate()


func set_fallback_line(a: Dictionary, line: Array) -> void:
	a["fbl"] = line.duplicate()
	set_fallback(a, not line.is_empty())


## Enemy attack strength standing right across from a province of the line.
func threat_at(nid: int, vs: int, p: int) -> float:
	var t := 0.0
	for q in sim.neighbors_of(p):
		if not _hostile(nid, sim.controller[q], vs):
			continue
		for v in m().units_at(q):
			if _hostile(nid, int(v["n"]), vs) and not m().is_naval(v):
				t += m()._power(v, true)
	return t


func _power_of(units: Array, attacking: bool) -> float:
	var s := 0.0
	for u in units:
		s += m()._power(u, attacking) * (0.5 + 0.5 * sim.campaign.org_ratio(u))
	return s


## Enemy land strength within two steps of the line, on their side.
func enemy_near(nid: int, vs: int) -> float:
	var info := line_info(nid, vs)
	var zone := {}
	for q in info["across"]:
		zone[q] = true
		for r in sim.neighbors_of(q):
			if _hostile(nid, sim.controller[r], vs):
				zone[r] = true
	var s := 0.0
	for u in sim.units:
		if zone.has(int(u["p"])) and _hostile(nid, int(u["n"]), vs) and not m().is_naval(u) and float(u["hp"]) > 5.0:
			s += m()._power(u, false) * (0.5 + 0.5 * sim.campaign.org_ratio(u))
	return s


func _cdist(a: int, b: int) -> float:
	var pa: Vector2 = sim.map.get_province(a)["center"]
	var pb: Vector2 = sim.map.get_province(b)["center"]
	var w := float(sim.map.width)
	var dx := absf(pa.x - pb.x)
	dx = minf(dx, w - dx)
	return Vector2(dx, pa.y - pb.y).length()


# ------------------------------------------------------------------ orders (the player's and the computer's)

## For a newcomer: when a war starts and the player has no army, the land
## units at home become the First Army on the front with the foe, and a notice
## says what to do next. Players who form armies themselves never see this.
func _auto_army_for_player() -> void:
	var nid := sim.player
	if nid <= 0 or not armies_of(nid).is_empty():
		return
	var foe := 0
	var best := -1.0
	for o in sim.alive_nations():
		if o.id == nid or not sim.diplomacy.at_war_with(nid, o.id):
			continue
		var info := line_info(nid, o.id)
		var p := float((info["pairs"] as Array).size()) + (100.0 if not (info["pairs"] as Array).is_empty() else 0.0)
		if p > best:
			best = p
			foe = o.id
	if foe == 0:
		return
	var uids := []
	for u in m().land_units_of(nid):
		if not u.has("ar"):
			uids.append(int(u["id"]))
	if uids.is_empty():
		return
	var a := create(nid, uids)
	set_front(a, foe)
	var fn := sim.nation(foe)
	sim.notify("%s 만들어 %s 쪽 국경에 세웠습니다. '공세 화살표'로 목표를 찍고 '공격 개시'를 누르면 밀고 들어갑니다." % [Simulation.jo(String(a["name"]), "를"), fn.name if fn else "적"], "battle", [nid])


func set_front(a: Dictionary, vs: int) -> void:
	_line_cache.clear()
	a["vs"] = vs
	a["fb"] = false
	a.erase("seg")
	if not bool(a["go"]):
		a["arrow"] = 0
	for u in units_in(a):
		u.erase("fsu")


func set_arrow(a: Dictionary, target: int) -> void:
	a["arrow"] = target
	a["go"] = false
	a["fb"] = false
	if a["vs"] == 0 and target > 0:
		var c := sim.controller[target]
		if sim.diplomacy.at_war_with(int(a["n"]), c):
			a["vs"] = c


func launch(a: Dictionary) -> void:
	if a.is_empty():
		return
	if int(a["arrow"]) > 0:
		a["go"] = true
		a["fb"] = false
		_order(a)


func stop_attack(a: Dictionary) -> void:
	if a.is_empty():
		return
	a["go"] = false
	for u in units_in(a):
		if u.has("atk") and not sim.campaign.in_fight(u):
			u.erase("atk")
			u["path"] = []
		u.erase("fsu")


## Wipe the army's front, arrow and fallback line: its divisions stay where
## they are and simply hold.
func clear_orders(a: Dictionary) -> void:
	_line_cache.clear()
	stop_attack(a)
	a["vs"] = 0
	a["arrow"] = 0
	a["fb"] = false
	a.erase("seg")
	a.erase("fbl")
	for u in units_in(a):
		u.erase("fsu")


const DISENGAGE_ORG := 0.2    ## share of full order a division loses breaking off a fight


func set_fallback(a: Dictionary, on: bool) -> void:
	a["fb"] = on
	if on:
		a["go"] = false
		# falling back means now: attacks are called off and the men walk back,
		# also those standing on land they took
		for u in units_in(a):
			if sim.campaign.in_fight(u):
				# breaking off a fight costs order: the men turn their backs to the
				# enemy (HOI's withdrawal), once per fight
				if not u.has("fbo"):
					u["fbo"] = true
					u["org"] = maxf(0.0, sim.campaign.org(u) - sim.campaign.max_org(u) * DISENGAGE_ORG)
				if int(u["p"]) != _fight_pid(u):
					sim.campaign.halt(u)
			u.erase("atk")
	for u in units_in(a):
		u.erase("fsu")
	_order(a)


## The province a division is fighting for (its own when it is defending).
func _fight_pid(u: Dictionary) -> int:
	var path: Array = u["path"]
	return int(path[0]) if not path.is_empty() else int(u["p"])


# ------------------------------------------------------------------ the day

func tick_day() -> void:
	if sim.player_auto_army and sim.day % 7 == 3:
		_auto_army_for_player()
	for a in armies.duplicate():
		var us := units_in(a)
		if us.is_empty():
			# the computer's empty armies go at once; the player's when nobody is left
			# in them at all (worn-out divisions and recruits on the way keep one)
			if int(a["n"]) != sim.player or not has_members(a):
				armies.erase(a)
			continue
		if int(a["vs"]) != 0 and not sim.diplomacy.at_war_with(int(a["n"]), int(a["vs"])):
			a["vs"] = 0
			a["go"] = false
			a["arrow"] = 0
			a["fb"] = false
			a.erase("seg")
			a.erase("fbl")
		# the staff plans while the line holds; an attack uses the plan up
		if bool(a["go"]):
			var burn := 0.0
			for u in us:
				if sim.campaign.in_fight(u) and u.has("atk"):
					burn += 0.15
			if burn > 0.0:
				a["plan"] = maxf(0.0, float(a["plan"]) - minf(burn, 1.5))
			else:
				# no division fighting: the staff keeps planning, slowly
				a["plan"] = minf(PLAN_MAX, float(a["plan"]) + 0.3)
		elif int(a["vs"]) != 0:
			var placed := 0
			for u in us:
				if int(u.get("fs", -1)) == int(u["p"]) and (u["path"] as Array).is_empty():
					placed += 1
			var rate := 1.0 if placed * 10 >= us.size() * 6 else 0.3
			a["plan"] = minf(PLAN_MAX, float(a["plan"]) + rate)
		var every := ORDER_EVERY if int(a["n"]) == sim.player else AI_ORDER_EVERY
		if (sim.day + int(a["id"])) % every == 0:
			var _po := Prof.t()
			_order(a)
			Prof.add("fr: order", _po)


func _ready(u: Dictionary) -> bool:
	return not sim.campaign.in_fight(u) and not sim.campaign.routing(u) and not u.has("rv")


## Where every division of the army should stand, and who strikes.
func _order(a: Dictionary) -> void:
	var nid := int(a["n"])
	var vs := int(a["vs"])
	var us := units_in(a)
	if us.is_empty():
		return
	if vs == 0:
		# no front: a painted fallback line is still held
		if bool(a["fb"]) and not (a.get("fbl", []) as Array).is_empty():
			_place_on_line(a, us, army_fallback(a))
		return
	for u in us:
		if u.has("atk") and (u["path"] as Array).is_empty() and not sim.campaign.in_fight(u):
			u.erase("atk")
	if bool(a["go"]) and int(a["arrow"]) > 0 and _friendly(nid, sim.controller[int(a["arrow"])]):
		# the objective is taken: dig in on the new line and plan the next push
		var took := int(a["arrow"])
		var nxt := next_objective(nid, vs, took) if nid == sim.player else -1
		if nxt > 0:
			# the push goes on toward the enemy capital on its own
			a["arrow"] = nxt
			a["plan"] = float(a["plan"]) * 0.5
			a.erase("wait")
			sim.notify("%s: %s 점령. 다음 목표 %s (적 수도 쪽)로 공세를 이어갑니다" % [a["name"], sim.place_name(took), sim.place_name(nxt)], "battle", [nid], nxt)
		else:
			a["go"] = false
			a["arrow"] = 0
			a["plan"] = 0.0
			a.erase("wait")
			if nid == sim.player:
				sim.notify("%s: 공세 목표 %s 점령. 새 전선에서 다음 공세를 준비합니다" % [a["name"], sim.place_name(took)], "battle", [nid], took)
	var line := army_fallback(a) if bool(a["fb"]) else army_line(a)
	if line.is_empty():
		_no_line(a, us)
		return
	_place_on_line(a, us, line)
	if bool(a["go"]) and int(a["arrow"]) > 0 and not bool(a["fb"]):
		_strike(a, us)
	elif nid != sim.player:
		_retake(a, us, bool(a["fb"]))


## The next objective after `took` fell: the enemy-held province next to it
## (or, failing that, next to any of our land) closest to the enemy capital.
## -1 when the capital itself is ours or nothing is left to take.
func next_objective(nid: int, vs: int, took: int) -> int:
	var en := sim.nation(vs)
	if en == null or not en.is_alive():
		return -1
	var cap := en.capital
	if cap <= 0 or cap >= sim.controller.size() or _friendly(nid, sim.controller[cap]):
		return -1
	var dist := {cap: 0}
	var queue := [cap]
	while not queue.is_empty():
		var p: int = queue.pop_front()
		var d: int = dist[p]
		if d >= 60:
			continue
		for q in sim.neighbors_of(p):
			if dist.has(q) or not m().passable(nid, q):
				continue
			dist[q] = d + 1
			queue.append(q)
	var best := -1
	var bd := 1 << 30
	for q in sim.neighbors_of(took):
		if _hostile(nid, sim.controller[q], vs) and dist.has(q) and int(dist[q]) < bd:
			bd = int(dist[q])
			best = q
	if best > 0:
		return best
	for p in sim.provinces_of(nid):
		for q in sim.neighbors_of(p):
			if _hostile(nid, sim.controller[q], vs) and dist.has(q) and int(dist[q]) < bd:
				bd = int(dist[q])
				best = q
	return best


## A defender on the computer's side does not only wait: fresh divisions on
## the line walk back into their own land the enemy left empty, or strike a
## weak enemy stack there when they clearly outnumber it. Two at a time, so
## the line holds.
func _retake(a: Dictionary, us: Array, empty_only := false) -> void:
	var nid := int(a["n"])
	var vs := int(a["vs"])
	var sent := 0
	var aimed := {}
	for u in us:
		if sent >= 2:
			return
		if not _ready(u) or u.has("atk") or not (u["path"] as Array).is_empty():
			continue
		if sim.campaign.org_ratio(u) < 0.8 or float(u["hp"]) < 60.0:
			continue
		for q in sim.neighbors_of(int(u["p"])):
			if aimed.has(q) or sim.nations.owner_of[q] != nid or not _hostile(nid, sim.controller[q], vs):
				continue
			var foes := []
			for v in m().units_at(int(q)):
				if _hostile(nid, int(v["n"]), vs) and not m().is_naval(v) and float(v["hp"]) > 5.0:
					foes.append(v)
			if not foes.is_empty() and empty_only:
				continue
			if not foes.is_empty():
				var mine := 0.0
				for w in us:
					if int(w["p"]) in sim.neighbors_of(int(q)) and (w["path"] as Array).is_empty():
						mine += m()._power(w, true)
				if mine < _power_of(foes, false) * 1.6:
					continue
			u["path"] = [int(q)]
			u["atk"] = int(q)
			u["fsu"] = sim.day + KEEP_DAYS
			aimed[q] = true
			sent += 1
			break


## No land border with the enemy (a war over the sea): the army marches as one
## toward the target, or toward the nearest enemy land the computer can reach.
func _no_line(a: Dictionary, us: Array) -> void:
	var n := sim.nation(int(a["n"]))
	if n == null:
		return
	if int(n.id) != sim.player:
		sim.ai._move_group(n, us.filter(func(u): return _ready(u)), "attack")
		return
	var t := int(a["arrow"])
	if t <= 0 or not bool(a["go"]):
		return
	for u in us:
		if _ready(u) and ((u["path"] as Array).is_empty() or int(u["path"][-1]) != t):
			m().order_move(int(u["id"]), t)


func _place_on_line(a: Dictionary, us: Array, line: Array) -> void:
	var nid := int(a["n"])
	var vs := int(a["vs"])
	var on := {}
	for p in line:
		on[p] = true
	var threat := {}
	for p in line:
		threat[p] = threat_at(nid, vs, p)
	var ai := nid != sim.player and ArmyAI.SMART
	if ai:
		# the capital and the land around it are held first
		var me := sim.nation(nid)
		var cap := me.capital if me != null else -1
		if cap > 0:
			for p in line:
				if p == cap or cap in sim.neighbors_of(p):
					threat[p] = float(threat[p]) * 1.5 + 1.0
		if ArmyAI.smart(sim):
			for p in line:
				if ArmyAI.behind_river(sim, self, nid, vs, p):
					threat[p] = float(threat[p]) * ArmyAI.RIVER_HOLD
	var held := {}           # province -> our power placed there
	var count := {}
	var loose := []
	var worn := []
	var fit := 0
	for u in us:
		if bool(a["fb"]):
			u.erase("atk")           # falling back: no one stays behind to strike
		if not _ready(u) or u.has("atk"):
			continue
		if _hostile(nid, sim.controller[int(u["p"])], 0) and (u["path"] as Array).is_empty() and not bool(a["fb"]):
			continue      # standing on enemy land it took: it lays siege there until the town falls (not when falling back)
		if ai and ArmyAI.weak(sim, u):
			worn.append(u)
			continue
		fit += 1
		var s := int(u.get("fs", -1))
		if on.has(s) and (sim.day < int(u.get("fsu", 0)) or int(u["p"]) == s):
			held[s] = float(held.get(s, 0.0)) + m()._power(u, false)
			count[s] = int(count.get(s, 0)) + 1
		else:
			loose.append(u)
	if not worn.is_empty():
		# worn-out divisions rest one step behind the line while enough fit ones hold it
		if fit >= line.size():
			for u in worn:
				var r := ArmyAI.rest_spot(sim, self, nid, vs, int(u["p"]), on)
				if r > 0:
					u.erase("fs")
					_go_to(u, r)
				elif not on.has(int(u["p"])):
					loose.append(u)
		else:
			loose.append_array(worn)
	var focus := {}
	if ai and ArmyAI.smart(sim):
		var dist := _arrow_field(a) if int(a["arrow"]) > 0 else {}
		focus = ArmyAI.focus(line, threat, dist, sim, nid, vs, self)
	# first: one division on every province of the line, the most threatened first
	var order := line.duplicate()
	order.sort_custom(func(x, y): return float(threat[x]) > float(threat[y]))
	var orders := []
	for p in order:
		if loose.is_empty():
			break
		if int(count.get(p, 0)) > 0:
			continue
		var best := -1
		var bd := INF
		for i in loose.size():
			var d := _cdist(int(loose[i]["p"]), int(p))
			if d < bd:
				bd = d
				best = i
		var u: Dictionary = loose[best]
		loose.remove_at(best)
		orders.append([u, p])
		held[p] = float(held.get(p, 0.0)) + m()._power(u, false)
		count[p] = 1
	# a small reserve stands one step behind the most threatened spot, to plug a breach
	if not focus.is_empty() and us.size() >= 8 and not loose.is_empty():
		var keep := us.size() / 8
		var spot := ArmyAI.rest_spot(sim, self, nid, vs, int(order[0]), on)
		while keep > 0 and spot > 0 and not loose.is_empty():
			var u: Dictionary = loose.pop_back()
			u["fs"] = spot
			u["fsu"] = sim.day + KEEP_DAYS
			_go_to(u, spot)
			keep -= 1
	# the rest: behind the thinnest spots, where the enemy across outweighs what holds it
	for u in loose:
		var best := -1
		var bs := -INF
		for p in line:
			var need := float(threat[p]) * (ArmyAI.FOCUS_RATIO if focus.has(p) else 1.0) - float(held.get(p, 0.0))
			if focus.has(p):
				need += 1.0      # the spearhead takes the spare men even where the enemy is thin
			need -= _cdist(int(u["p"]), int(p)) * 0.01      # a little nearer is a little better
			if need > bs:
				bs = need
				best = int(p)
		if best < 0:
			continue
		orders.append([u, best])
		held[best] = float(held.get(best, 0.0)) + m()._power(u, false)
		count[best] = int(count.get(best, 0)) + 1
	for o in orders:
		var u: Dictionary = o[0]
		var p := int(o[1])
		u["fs"] = p
		u["fsu"] = sim.day + KEEP_DAYS
		_go_to(u, p)
	# those already placed and standing: stay put and dig in
	for u in us:
		if _ready(u) and not u.has("atk") and int(u.get("fs", -1)) == int(u["p"]) and not (u["path"] as Array).is_empty():
			var path: Array = u["path"]
			if int(path[-1]) != int(u["p"]) and not on.has(int(path[-1])):
				u["path"] = []


func _go_to(u: Dictionary, p: int) -> void:
	if int(u["p"]) == p:
		u["path"] = []
		return
	var path: Array = u["path"]
	if not path.is_empty() and int(path[-1]) == p:
		return
	var nid := int(u["n"])
	var found := m().find_path(nid, int(u["p"]), p, 1500)
	# march behind our own lines where a road through our land exists; where it
	# does not (the line was cut, or lies over the sea) take the way there is
	var safe := true
	for q in found:
		if not _friendly(nid, sim.controller[int(q)]) and int(q) != p:
			safe = false
			break
	if not safe:
		var alt := _friendly_path(nid, int(u["p"]), p)
		if not alt.is_empty():
			found = alt
	u["path"] = found


## A path that stays on our own and allied land (breadth first, land and sea links).
func _friendly_path(nid: int, from: int, to: int) -> Array:
	var prev := {from: -1}
	var queue := [from]
	var n := sim.nation(nid)
	var sea := n != null and n.techs.has("sailing")
	while not queue.is_empty():
		var p: int = queue.pop_front()
		if p == to:
			break
		var nb: Array = sim.neighbors_of(p)
		if sea and sim.sea_links.has(p):
			nb = nb + sim.sea_links[p]
		for q in nb:
			if prev.has(q) or not _friendly(nid, sim.controller[q]):
				continue
			prev[q] = p
			queue.append(q)
		if prev.size() > 1500:
			break
	if not prev.has(to):
		return []
	var out := []
	var c := to
	while c != from:
		out.push_front(c)
		c = int(prev[c])
	return out


## Land steps from every province to the target of the offensive.
var _field_cache := {}


func _arrow_field(a: Dictionary) -> Dictionary:
	var t := int(a["arrow"])
	var nid := int(a["n"])
	var key := "%d:%d:%d" % [int(a["id"]), t, sim.day / 9]
	if _field_cache.has(key):
		return _field_cache[key]
	if _field_cache.size() > 200:
		_field_cache.clear()
	var dist := {t: 0}
	var queue := [t]
	while not queue.is_empty():
		var p: int = queue.pop_front()
		var d: int = dist[p]
		if d >= 80:
			continue
		for q in sim.neighbors_of(p):
			if dist.has(q) or not m().passable(nid, q):
				continue
			dist[q] = d + 1
			queue.append(q)
	_field_cache[key] = dist
	return dist


## The offensive: every division on the line strikes the enemy province next
## to it that leads toward the target, where it has the edge.
func _strike(a: Dictionary, us: Array) -> void:
	var nid := int(a["n"])
	var vs := int(a["vs"])
	var dist := _arrow_field(a)
	var need := PLAYER_ATTACK_RATIO if nid == sim.player else AI_ATTACK_RATIO
	if nid != sim.player and ArmyAI.SMART:
		need = ArmyAI.LOCAL_NEED if ArmyAI.smart(sim) else ArmyAI.LOCAL_NEED_EASY
	var min_org := 0.5 if nid == sim.player else 0.65
	var groups := {}         # enemy province -> [our units next to it]
	for u in us:
		if not _ready(u) or u.has("atk") or not (u["path"] as Array).is_empty():
			continue
		if sim.campaign.org_ratio(u) < min_org or float(u["hp"]) < 40.0:
			continue
		var here := int(u["p"])
		var best := -1
		var bd := 1 << 30
		var dh: int = dist.get(here, 1 << 29)
		for q in sim.neighbors_of(here):
			if not _hostile(nid, sim.controller[q], vs) or not dist.has(q):
				continue
			var dq := int(dist[q])
			if dq < bd and dq <= dh:
				bd = dq
				best = q
		if best < 0:
			continue
		if not groups.has(best):
			groups[best] = []
		groups[best].append(u)
	var struck := false
	var held := []        # [mine, theirs] of the best attack held back for strength
	for q in groups:
		var ours: Array = groups[q]
		var foes := []
		for v in m().units_at(int(q)):
			if _hostile(nid, int(v["n"]), vs) and not m().is_naval(v) and float(v["hp"]) > 5.0:
				foes.append(v)
		var go := ours
		if foes.is_empty():
			# empty ground: one walks in (two where walls need a siege), the rest keep the line
			ours.sort_custom(func(x, y): return m()._power(x, true) > m()._power(y, true))
			var walled := sim.has_building(int(q), "walls") or sim.has_building(int(q), "fort")
			go = ours.slice(0, mini(2 if walled else 1, ours.size()))
		else:
			var ground: float = {"hills": 1.3, "mountains": 1.6, "marsh": 1.3, "forest": 1.15, "jungle": 1.2}.get(m().terrain_key(int(q)), 1.0)
			var dug := 0
			for v in foes:
				dug = maxi(dug, int(v.get("dug", 0)))
			var theirs := _power_of(foes, false) * ground * (1.0 + minf(dug, 30) / 150.0)
			var mine := _power_of(ours, true) * (1.0 + float(a["plan"]) / PLAN_MAX * PLAN_BONUS / 100.0)
			if nid != sim.player and ArmyAI.SMART:
				mine *= ArmyAI.river_factor(ours, int(q))
			if mine < theirs * need:
				if held.is_empty() or mine / maxf(theirs, 0.01) > float(held[0]) / maxf(float(held[1]), 0.01):
					held = [mine, theirs]
				continue
		struck = true
		for u in go:
			u["path"] = [int(q)]
			u["atk"] = int(q)
			u["fsu"] = sim.day + KEEP_DAYS
	_note_wait(a, struck, held)


## The army card's "공세 대기" line: an attack that holds back because the enemy
## is stronger says so (and why) instead of stopping without a word.
func _note_wait(a: Dictionary, struck: bool, held: Array) -> void:
	if struck or held.is_empty():
		a.erase("wait")
		return
	var w := [roundi(float(held[0]) / 10.0), roundi(float(held[1]) / 10.0)]
	var first := not a.has("wait")
	a["wait"] = w
	if first and int(a["n"]) == sim.player:
		sim.notify("%s: %s" % [a["name"], wait_text(a)], "battle", [sim.player])


## "공세 대기: 적이 더 강합니다 (우리 12 : 적 18) — 증원이 필요합니다", or "".
func wait_text(a: Dictionary) -> String:
	if not bool(a.get("go", false)) or not a.has("wait"):
		return ""
	var w: Array = a["wait"]
	return "공세 대기: 적이 더 강합니다 (우리 %d : 적 %d) — 증원이 필요합니다" % [maxi(int(w[0]), 1), maxi(int(w[1]), 1)]


# ------------------------------------------------------------------ the computer

## The computer's war, once a week: an army per front, divisions shared out by
## the danger, an offensive when the edge and the plan are there, a step back
## when the line cannot hold.
func ai_run(n: NationRegistry.Nation) -> void:
	var _pr := Prof.t()
	_ai_run(n)
	Prof.add("fr: ai_run", _pr)


func _ai_run(n: NationRegistry.Nation) -> void:
	var land := []
	for u in m().land_units_of(n.id):
		if not m().is_naval(u) and not u.has("inv"):    # "inv": a sea landing or coast guard (transport.gd)
			land.append(u)
	var enemies := sim.diplomacy.at_war_with_list(n.id)
	var fronts := []
	for e in enemies:
		var info := line_info(n.id, e)
		if not (info["line"] as Array).is_empty():
			fronts.append([e, enemy_near(n.id, e) + 1.0, (info["line"] as Array).size()])
	if fronts.is_empty():
		# peace, or a war across the sea: the old marching rules
		for a in armies_of(n.id):
			a["vs"] = 0
			a["go"] = false
			a["arrow"] = 0
			a["fb"] = false
		sim.ai._move_group(n, land, "ai")
		return
	fronts.sort_custom(func(x, y): return float(x[1]) > float(y[1]))
	fronts = fronts.slice(0, 2)
	# one army per front
	var mine := armies_of(n.id)
	var by_vs := {}
	for a in mine:
		if int(a["vs"]) != 0:
			by_vs[int(a["vs"])] = a
	var want := []
	for f in fronts:
		var e := int(f[0])
		if by_vs.has(e):
			want.append(by_vs[e])
			continue
		var spare := {}
		for a in mine:
			if not want.has(a) and not by_vs.values().has(a):
				spare = a
				break
		if spare.is_empty():
			spare = create(n.id, [])
			mine.append(spare)
		set_front(spare, e)
		want.append(spare)
	# armies with no front left give their men to those that have one
	for a in mine:
		if not want.has(a):
			for u in units_in(a):
				leave(u)
			armies.erase(a)
	# divisions without an army join the front that needs them most
	var power := {}
	for i in want.size():
		power[i] = _power_of(units_in(want[i]), false)
	for u in land:
		if int(u.get("ar", 0)) > 0 and not army(int(u["ar"])).is_empty():
			continue
		if sim.campaign.in_fight(u):
			continue
		var best := 0
		var bs := -INF
		for i in want.size():
			var s := float(fronts[i][1]) / maxf(float(power[i]), 1.0)
			if s > bs:
				bs = s
				best = i
		_join(u, want[best])
		power[best] = float(power[best]) + m()._power(u, false)
	for a in want:
		_pick_general(a)
		_ai_decide(n, a)


func _ai_decide(n: NationRegistry.Nation, a: Dictionary) -> void:
	var vs := int(a["vs"])
	var ours := _power_of(units_in(a), true)
	var theirs := enemy_near(n.id, vs)
	var r := ours / maxf(theirs, 1.0)
	a["ratio"] = snappedf(r, 0.01)
	var idle := not bool(a["go"]) and not bool(a["fb"])
	if idle and ArmyAI.SMART and r >= 1.0 and (int(a["arrow"]) <= 0 or _friendly(n.id, sim.controller[int(a["arrow"])])):
		# aim before striking: the line masses toward the objective while the plan grows
		a["arrow"] = _ai_target(n, vs)
	# an overwhelming army does not sit planning for weeks: it keeps pushing
	var need_plan := 14.0 if r < 2.0 else (6.0 if r < 3.0 else 0.0)
	if sim.day - int(a["dec"]) < (7 if idle and r >= 2.0 else 21):
		return
	if bool(a["fb"]):
		if r > 0.9:
			a["fb"] = false
			a["dec"] = sim.day
		return
	if bool(a["go"]):
		if r < 0.85:
			stop_attack(a)
			a["dec"] = sim.day
		return
	if r < 0.45 and theirs > 5.0:
		set_fallback(a, true)
		a["dec"] = sim.day
		return
	if r >= 1.3 and float(a["plan"]) >= need_plan:
		var t := _ai_target(n, vs)
		if t > 0:
			set_arrow(a, t)
			launch(a)
			a["dec"] = sim.day


## The offensive's aim: the enemy capital if it can be walked to, else the
## richest enemy-held province within a few steps of the line.
func _ai_target(n: NationRegistry.Nation, vs: int) -> int:
	var en := sim.nation(vs)
	var info := line_info(n.id, vs)
	var pocket := _pocket_target(n.id, vs, info)
	if pocket > 0:
		return pocket
	if en != null and en.capital > 0 and _hostile(n.id, sim.controller[en.capital], vs):
		# reachable by land from the line?
		var seen := {}
		var queue := []
		for q in info["across"]:
			seen[q] = 0
			queue.append(q)
		while not queue.is_empty():
			var p: int = queue.pop_front()
			if p == en.capital:
				return p
			if int(seen[p]) >= 25:
				continue
			for q in sim.neighbors_of(p):
				if not seen.has(q) and _hostile(n.id, sim.controller[q], vs):
					seen[q] = int(seen[p]) + 1
					queue.append(q)
	var best := -1
	var bp := -1.0
	var seen := {}
	for q in info["across"]:
		for r in [q] + sim.neighbors_of(q):
			if seen.has(r) or not _hostile(n.id, sim.controller[r], vs):
				continue
			seen[r] = true
			var sc := float(sim.pop[r])
			if ArmyAI.SMART:
				# worth most where it is worth taking and least defended
				var foes := 0.0
				for v in m().units_at(int(r)):
					if _hostile(n.id, int(v["n"]), vs) and not m().is_naval(v):
						foes += m()._power(v, false)
				sc = ArmyAI.value_of(sim, r, vs) / (1.0 + foes * 0.2)
			if sc > bp:
				bp = sc
				best = r
	return best


## A bulge worth cutting off: an enemy-held province near the line with enemy
## divisions in it, already mostly wrapped by our land. Striking at it closes
## the ring, and the troops inside lose their supply (HOI's encirclement).
func _pocket_target(nid: int, vs: int, info: Dictionary) -> int:
	var best := -1
	var bs := 0.0
	var seen := {}
	for q in info["across"]:
		for r in [q] + sim.neighbors_of(q):
			if seen.has(r) or not _hostile(nid, sim.controller[r], vs):
				continue
			seen[r] = true
			var foes := 0
			for v in m().units_at(int(r)):
				if _hostile(nid, int(v["n"]), vs) and not m().is_naval(v):
					foes += 1
			if foes == 0:
				continue
			var land := 0
			var ours := 0
			var open := 0
			for t in sim.neighbors_of(r):
				land += 1
				if _friendly(nid, sim.controller[t]):
					ours += 1
				elif _hostile(nid, sim.controller[t], vs):
					open += 1
			if land < 3 or open == 0:
				continue
			var wrap := float(ours) / float(land)
			if wrap < 0.5:
				continue
			var sc := wrap * float(foes) / float(open)
			if sc > bs:
				bs = sc
				best = r
	return best if bs >= 0.6 else -1


# ------------------------------------------------------------------ save

func to_dict() -> Dictionary:
	return {"armies": armies, "next": _next, "custom": custom}


func load_dict(d: Dictionary) -> void:
	reset()
	armies = d.get("armies", [])
	custom = d.get("custom", [])
	for a in armies:
		for k in ["id", "n", "gen", "vs", "arrow", "dec"]:
			a[k] = int(a.get(k, 0))
		a["plan"] = float(a.get("plan", 0.0))
		a["go"] = bool(a.get("go", false))
		a["fb"] = bool(a.get("fb", false))
		for k in ["seg", "fbl"]:
			if a.has(k):
				var ints := []
				for p in a[k]:
					ints.append(int(p))
				a[k] = ints
	_next = int(d.get("next", 1))
	for u in sim.units:
		for k in ["ar", "fs", "fsu", "atk"]:
			if u.has(k):
				u[k] = int(u[k])


# ------------------------------------------------------------------ templates

## Ready-made army makeups: [name, what it is for, {unit class: count}].
const TEMPLATES := [
	["균형 군단", "창병이 버티고 궁병이 쏘고 기병이 측면을 돕니다. 처음이면 이것", {"spear": 4, "missile": 2, "light_cav": 2}],
	["방어 군단", "언덕과 성을 지키기 좋습니다. 싸고 단단합니다", {"spear": 5, "missile": 3}],
	["기동 군단", "빠르게 돌파하고 도망치는 적을 쫓습니다", {"light_cav": 3, "horse_archer": 2, "spear": 2}],
	["공성 군단", "성벽 있는 도시를 빨리 떨어뜨립니다", {"spear": 3, "missile": 2, "siege": 2}],
	["정예 군단", "비싸지만 가장 강합니다. 중보병과 중기병", {"heavy_inf": 4, "heavy_cav": 2, "missile": 2}],
]


## Classes a player can put in a design, in the order the designer lists them.
const DESIGN_CLASSES := ["spear", "levy", "missile", "heavy_inf", "light_cav", "heavy_cav", "horse_archer", "chariot", "elephant", "siege"]
const DESIGN_MAX := 14     ## divisions in one design

var custom := []           ## the player's own designs: [name, note, {class: count}]


## Ready-made designs first, then the player's own.
func templates() -> Array:
	return TEMPLATES + custom


## Save a design of the player's own; a design of the same name is replaced.
## Returns its index in templates().
func save_design(name: String, want: Dictionary) -> int:
	var clean := {}
	var total := 0
	for cls in want:
		var c := clampi(int(want[cls]), 0, DESIGN_MAX)
		if c > 0 and cls in DESIGN_CLASSES:
			clean[cls] = c
			total += c
	if total == 0:
		return -1
	name = name.strip_edges().left(16)
	if name == "":
		name = "나의 편제 %d" % (custom.size() + 1)
	for i in custom.size():
		if String(custom[i][0]) == name:
			custom[i] = [name, "직접 짠 편제", clean]
			return TEMPLATES.size() + i
	custom.append([name, "직접 짠 편제", clean])
	return TEMPLATES.size() + custom.size() - 1


func delete_design(ti: int) -> void:
	var i := ti - TEMPLATES.size()
	if i >= 0 and i < custom.size():
		custom.remove_at(i)


## A design in plain numbers for the designer: attack, defence, speed, upkeep.
func design_stats(n: NationRegistry.Nation, want: Dictionary) -> Dictionary:
	var att := 0.0
	var dfn := 0.0
	var spd := 99.0
	var cost := 0.0
	var count := 0
	for cls in want:
		var c := int(want[cls])
		if c <= 0:
			continue
		var t := type_for(n, cls)
		if t < 0:
			continue
		var d: Dictionary = sim.rules.units[t]
		att += float(d.get("attack", 1)) * c
		dfn += float(d.get("defense", 1)) * c
		spd = minf(spd, float(d.get("moves", 1)))
		cost += float(d.get("upkeep", 1.0)) * c
		count += c
	return {"attack": att, "defense": dfn, "speed": 0.0 if count == 0 else spd, "cost": cost, "count": count}


## The best unit this nation can raise of a class (or a plain spearman).
func type_for(n: NationRegistry.Nation, cls: String) -> int:
	var best := -1
	var bs := -1.0
	for t in m().best_unit_types(n):
		var d: Dictionary = sim.rules.units[t]
		if String(d.get("class", "")) != cls:
			continue
		var s := float(d.get("attack", 1)) + float(d.get("defense", 1))
		if s > bs:
			bs = s
			best = t
	if best < 0 and cls != "spear":
		return type_for(n, "spear")
	return best


## What the army lacks to match a template: [[type, count]].
func template_gap(a: Dictionary, ti: int) -> Array:
	var n := sim.nation(int(a["n"]))
	var have := {}
	for u in units_in(a):
		var cls := String(m().unit_def(u).get("class", ""))
		have[cls] = int(have.get(cls, 0)) + 1
	for r in sim.recruit_queue:
		if int(r.get("ar", 0)) == int(a["id"]) and int(r["t"]) >= 0:
			var cls2 := String(sim.rules.units[int(r["t"])].get("class", ""))
			have[cls2] = int(have.get(cls2, 0)) + 1
	var out := []
	var want: Dictionary = templates()[ti][2]
	for cls in want:
		var t := type_for(n, cls)
		if t < 0:
			continue
		var real_cls := String(sim.rules.units[t].get("class", ""))
		var miss := int(want[cls]) - int(have.get(real_cls, 0))
		if miss > 0:
			out.append([t, miss])
			have[real_cls] = int(have.get(real_cls, 0)) + miss
	return out


## Fill the army up to the template: the missing units are put in training at
## the capital and join the army when ready. Returns [queued, still missing, why].
func fill_template(a: Dictionary, ti: int) -> Array:
	var n := sim.nation(int(a["n"]))
	a["tmpl"] = String(templates()[ti][0])
	var queued := 0
	var missing := 0
	var why := ""
	for g in template_gap(a, ti):
		for i in int(g[1]):
			var w := m().can_recruit(n, n.capital, int(g[0]))
			if w == "" and m().recruit(n, n.capital, int(g[0])):
				sim.recruit_queue[-1]["ar"] = int(a["id"])
				queued += 1
			else:
				missing += 1
				if why == "":
					why = w
	return [queued, missing, why]
