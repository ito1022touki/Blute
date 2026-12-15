extends RefCounted
## The player's (and anyone's) fleets: ships lying in the same harbor grouped
## into a 함대, moved together along the sea lanes, and given a mission:
##   patrol    (순찰) sit in a sea and go after enemy ships that come into it
##   escort    (호위) stay at the harbor where our army or transports cross
##   blockade  (봉쇄) lie off a chosen enemy port (cuts its trade)
##   attack    (공격) hunt enemy fleets in a sea
## Winter storms hurt ships crossing open sea (coast-hugging lanes are safe).
##
## Kept on the ship itself (saved with the units):
##   fl   fleet id (0 = none)      fm   mission ("" none)
##   fz   mission place (sea zone, or the port for a blockade)
##   fgo  where the mission last sent it (another target = the player moved it)

const MISSIONS := ["patrol", "escort", "blockade", "attack"]
const MISSION_NAME := {"patrol": "순찰", "escort": "호위", "blockade": "봉쇄", "attack": "공격", "": "대기"}
const STORM_CHANCE := 0.025     ## per ship, per day at open sea in winter
const STORM_MONTHS := [11, 0, 1]   ## December to February

static var _told := {}           ## storm key -> true (one notice per storm)


# ------------------------------------------------------------------ sea zones

static func _zones(sim):
	var z = sim.get("sea_zones")
	if z != null and z.has_method("zone_of"):
		return z
	return null


const NONE := -1000000

## The sea a harbor lies in (sim.sea_zones). A harbor outside every sea (or
## with no sea zones) is its own small sea: -pid.
static func zone_of(sim, pid: int) -> int:
	var z = _zones(sim)
	if z != null:
		var k := int(z.zone_of(pid))
		if k >= 0:
			return k
	return -pid


static func zone_label(sim, zone: int) -> String:
	var z = _zones(sim)
	if zone >= 0 and z != null and z.has_method("zone_name"):
		return String(z.zone_name(zone))
	return sim.place_name(-zone) + " 앞바다"


## Harbors of a sea (without zones: the harbor and those one sea leg away).
static func harbors_in(sim, zone: int) -> Array:
	var z = _zones(sim)
	if zone >= 0 and z != null and z.has_method("harbors_in"):
		return z.harbors_in(zone)
	var out: Array = [-zone]
	for q in sim.military.step_targets(0, -zone, true):
		if not (int(q) in out):
			out.append(int(q))
	return out


## A leg a->b crosses open water (not hugging the coast) in an open sea.
static func open_leg(sim, a: int, b: int) -> bool:
	if b in sim.neighbors_of(a):
		return false
	var z = _zones(sim)
	if z != null and z.has_method("is_open_sea") and z.get("loaded"):
		return bool(z.is_open_sea(int(z.zone_of(a)))) or bool(z.is_open_sea(int(z.zone_of(b))))
	return true


# ------------------------------------------------------------------ fleets

static func fleet_name(fid: int) -> String:
	return "제%d함대" % fid


static func ships_of(sim, nid: int, fid: int) -> Array:
	var out := []
	if fid <= 0:
		return out
	for u in sim.units:
		if int(u["n"]) == nid and int(u.get("fl", 0)) == fid and float(u["hp"]) > 5.0:
			out.append(u)
	return out


## Fleet ids of a nation, smallest first.
static func fleets_of(sim, nid: int) -> Array:
	var ids := []
	for u in sim.units:
		if int(u["n"]) == nid and int(u.get("fl", 0)) > 0 and float(u["hp"]) > 5.0 and not (int(u["fl"]) in ids):
			ids.append(int(u["fl"]))
	ids.sort()
	return ids


static func can_group(sim, nid: int, uids: Array) -> String:
	var ships := []
	for uid in uids:
		var u: Dictionary = sim.military.find_unit(int(uid))
		if u.is_empty() or int(u["n"]) != nid or not sim.military.is_naval(u):
			continue
		ships.append(u)
	if ships.is_empty():
		return "배를 먼저 고르세요"
	var p := int(ships[0]["p"])
	for u in ships:
		if int(u["p"]) != p:
			return "같은 항구에 있는 배만 한 함대로 묶을 수 있습니다"
		if not (u["path"] as Array).is_empty():
			return "항해 중인 배는 묶을 수 없습니다. 항구에 닿은 뒤 묶으세요"
	return ""


## Group the picked ships (all in one harbor) into a new fleet. Returns its id (0 = refused).
static func group(sim, nid: int, uids: Array) -> int:
	if can_group(sim, nid, uids) != "":
		return 0
	var fid := 1
	for u in sim.units:
		if int(u["n"]) == nid:
			fid = maxi(fid, int(u.get("fl", 0)) + 1)
	for uid in uids:
		var u: Dictionary = sim.military.find_unit(int(uid))
		if u.is_empty() or int(u["n"]) != nid or not sim.military.is_naval(u):
			continue
		u["fl"] = fid
		_clear_mission(u)
	return fid


static func disband(sim, nid: int, fid: int) -> void:
	for u in ships_of(sim, nid, fid):
		u.erase("fl")
		_clear_mission(u)


static func _clear_mission(u: Dictionary) -> void:
	u.erase("fm")
	u.erase("fz")
	u.erase("fgo")
	u.erase("home_sea")


static func mission_of(sim, nid: int, fid: int) -> String:
	for u in ships_of(sim, nid, fid):
		return String(u.get("fm", ""))
	return ""


## The fleet sails to target along the sea lanes. Returns the days it takes (0 = no way).
static func move(sim, nid: int, fid: int, target: int, keep_mission := false) -> float:
	var days := 0.0
	for u in ships_of(sim, nid, fid):
		if not keep_mission:
			_clear_mission(u)
		if int(u["p"]) == target:
			u["path"] = []
			continue
		if sim.military.order_move(int(u["id"]), target):
			if keep_mission:
				u["fgo"] = target
			if sim.realtime:
				days = maxf(days, sim.campaign.days_to_end(u))
			else:
				days = maxf(days, float((u["path"] as Array).size()))
	return days


## Give the fleet a mission. place: the sea for patrol/attack/escort (0 = the
## sea it lies in), the enemy port for a blockade. Returns "" or why not.
static func set_mission(sim, nid: int, fid: int, kind: String, place := NONE) -> String:
	var ships := ships_of(sim, nid, fid)
	if ships.is_empty():
		return "함대에 배가 없습니다"
	if not (kind in MISSIONS) and kind != "":
		return "모르는 임무입니다"
	var here := int(ships[0]["p"])
	if kind == "blockade":
		if place <= 0:
			return "봉쇄할 적 항구를 고르세요"
		if not sim.diplomacy.at_war_with(nid, sim.controller[place]):
			return "전쟁 중인 나라의 항구만 봉쇄할 수 있습니다"
		if not sim.sea_routes.harbors.has(place):
			return "항구가 없는 땅입니다"
		if sim.military.find_path(nid, here, place, 2500, true).is_empty() and here != place:
			return "그 항구로 가는 바닷길이 없습니다"
	elif kind != "" and place == NONE:
		place = zone_of(sim, here)
	for u in ships:
		_clear_mission(u)
		if kind != "":
			u["fm"] = kind
			u["fz"] = place
			u["home_sea"] = here
	if kind != "":
		_run(sim, nid, fid, ships)
	return ""


## Enemy ports this fleet could blockade (nearest first, at most n).
static func blockade_targets(sim, nid: int, fid: int, most := 8) -> Array:
	var ships := ships_of(sim, nid, fid)
	if ships.is_empty():
		return []
	var here := int(ships[0]["p"])
	if sim.map.get_province(here).is_empty():
		return []
	var c0: Vector2 = sim.map.get_province(here)["center"]
	var cand := []
	for e in sim.diplomacy.at_war_with_list(nid):
		for pid in sim.provinces_of(int(e)):
			if sim.sea_routes.harbors.has(pid) and sim.controller[pid] == int(e):
				var d: float = (sim.map.get_province(pid)["center"] as Vector2).distance_to(c0)
				if d < 700.0:
					cand.append([d, pid])
	cand.sort_custom(func(a, b): return a[0] < b[0])
	var out := []
	for c in cand:
		if out.size() >= most:
			break
		if sim.military.find_path(nid, here, int(c[1]), 1200, true).is_empty():
			continue
		out.append(int(c[1]))
	return out


# ------------------------------------------------------------------ the daily check

static func tick_day(sim) -> void:
	if sim.units.is_empty():
		return
	var winter: bool = sim.realtime and (sim.month_of_year() in STORM_MONTHS)
	for u in sim.units:
		if float(u["hp"]) <= 5.0:
			continue
		if u.has("fm"):
			_clear_mission(u)    # missions are gone (Civ style); an old save's ships just wait
		if winter and u.has("legto") and not (u["path"] as Array).is_empty() and sim.military.is_naval(u):
			_storm(sim, u)


static func _storm(sim, u: Dictionary) -> void:
	var a := int(u["p"])
	var b := int(u["legto"])
	if not open_leg(sim, a, b):
		return
	if sim.rng.randf() >= STORM_CHANCE:
		return
	var dmg: float = sim.rng.randf_range(8.0, 22.0)
	u["hp"] = maxf(float(u["hp"]) - dmg, 1.0)
	var zone := zone_of(sim, a)
	var key := "%d:%d:%d" % [int(sim.month_index()), zone, int(u["n"])]
	sim.set_meta("storm_hits", int(sim.get_meta("storm_hits", 0)) + 1)
	if _told.has(key):
		return
	if _told.size() > 200:
		_told.clear()
	_told[key] = true
	var name: String = sim.military.unit_def(u).get("name", "배")
	sim.notify("폭풍: %s에서 %s 부서졌습니다 (겨울 먼바다는 위험합니다. 해안을 따라가면 안전합니다)" % [zone_label(sim, zone), Simulation.jo(name, "가")],
		"battle", [int(u["n"])], a, "storm")


## One fleet's mission, checked once a day. Cheap: a path is looked for only
## when the fleet lies idle or its target changed.
static func _run(sim, nid: int, fid: int, ships: Array) -> void:
	var lead: Dictionary = ships[0]
	var kind := String(lead.get("fm", ""))
	if kind == "":
		return
	# the player sent it elsewhere by hand: the mission ends
	for u in ships:
		var path: Array = u["path"]
		if not path.is_empty() and u.has("fgo") and int(path[path.size() - 1]) != int(u["fgo"]):
			for v in ships:
				_clear_mission(v)
			if nid == sim.player:
				sim.notify("%s: 직접 내린 명령으로 %s 임무를 멈춥니다" % [fleet_name(fid), MISSION_NAME[kind]], "info", [nid], int(u["p"]))
			return
	var sailing := false
	for u in ships:
		if not (u["path"] as Array).is_empty():
			sailing = true
	var here := int(lead["p"])
	if here <= 0 or sim.map.get_province(here).is_empty():
		return
	var place := int(lead.get("fz", 0))
	var goal := -1
	match kind:
		"blockade":
			if not sim.diplomacy.at_war_with(nid, sim.controller[place]):
				for u in ships:
					_clear_mission(u)
				if nid == sim.player:
					sim.notify("%s: %s 봉쇄를 마칩니다 (더는 적이 아닙니다)" % [fleet_name(fid), sim.place_name(place)], "info", [nid], place)
				return
			goal = place
		"patrol", "attack":
			var foe := _enemy_stack(sim, nid, place, here)
			if foe > 0:
				goal = foe
			elif kind == "patrol":
				goal = _station(sim, nid, place, int(lead.get("home_sea", here)))
		"escort":
			goal = _crossing(sim, nid, place, here)
	if goal <= 0 or (goal == here and not sailing):
		return
	if sailing and int(lead.get("fgo", -1)) == goal:
		return
	move(sim, nid, fid, goal, true)


## The harbor of the sea where enemy ships lie (nearest to ours), or 0.
static func _enemy_stack(sim, nid: int, zone: int, here: int) -> int:
	var best := 0
	var bd := INF
	var c0: Vector2 = sim.map.get_province(here)["center"]
	for h in harbors_in(sim, zone):
		for v in sim.military.ships_at(int(h)):
			if float(v["hp"]) > 5.0 and sim.diplomacy.at_war_with(nid, int(v["n"])):
				var d: float = (sim.map.get_province(int(h))["center"] as Vector2).distance_to(c0)
				if d < bd and sim.military.passable(nid, int(h)):
					bd = d
					best = int(h)
				break
	return best


## Where a patrol waits: the harbor it was given the mission at, if it lies in the sea.
static func _station(sim, nid: int, zone: int, home: int) -> int:
	if zone_of(sim, home) == zone:
		return home
	for h in harbors_in(sim, zone):
		if sim.controller[int(h)] == nid:
			return int(h)
	return home


## The harbor in the sea where our army or transports are about to cross (or 0).
static func _crossing(sim, nid: int, zone: int, here: int) -> int:
	var hs := harbors_in(sim, zone)
	var best := 0
	var bd := INF
	var c0: Vector2 = sim.map.get_province(here)["center"]
	for u in sim.units:
		if int(u["n"]) != nid or float(u["hp"]) <= 5.0:
			continue
		var p := int(u["p"])
		if not (p in hs):
			continue
		var naval: bool = sim.military.is_naval(u)
		var path: Array = u["path"]
		var crossing := false
		if naval:
			crossing = bool(sim.rules.units[int(u["t"])].get("transport", false))
		elif not path.is_empty():
			crossing = not (int(path[0]) in sim.neighbors_of(p))
		if not crossing:
			continue
		var d: float = (sim.map.get_province(p)["center"] as Vector2).distance_to(c0)
		if d < bd:
			bd = d
			best = p
	return best


static func status_text(sim, nid: int, fid: int) -> String:
	var ships := ships_of(sim, nid, fid)
	if ships.is_empty():
		return ""
	return ship_status(sim, ships[0])


## A land army of ours sailing (or about to sail) from or to one of these places.
static func _escorted_army(sim, nid: int, places: Array) -> Dictionary:
	for v in sim.units:
		if int(v["n"]) != nid or float(v["hp"]) <= 5.0 or sim.military.is_naval(v):
			continue
		var path: Array = v["path"]
		if path.is_empty():
			continue
		var a := int(v["p"])
		var b := int(path[0])
		if b in sim.neighbors_of(a):
			continue
		if a in places or b in places:
			return v
	return {}


## What a warship does, read from where it lies (Civ style: no missions to give).
##   next to our army at sea -> 호위 중, at an enemy port -> 봉쇄 중, else 대기 중.
static func ship_status(sim, u: Dictionary) -> String:
	var nid := int(u["n"])
	var p := int(u["p"])
	var path: Array = u["path"]
	if not path.is_empty():
		return "항해 중: %s" % sim.place_name(int(path[path.size() - 1]))
	var places: Array = [p]
	places.append_array(sim.sea_links.get(p, []))
	var army := _escorted_army(sim, nid, places)
	if not army.is_empty():
		return "호위 중: %s" % String(sim.military.unit_def(army).get("name", "군대"))
	var c := int(sim.controller[p])
	if c != nid and c != 0 and sim.diplomacy.at_war_with(nid, c):
		return "봉쇄 중: %s" % sim.place_name(p)
	return "대기 중: %s" % sim.place_name(p)


## Screenshot helper (--fleetdemo=1): a harbour, three ships grouped into a
## fleet on patrol at the nation's port nearest its capital. Returns the fleet id.
static func demo(sim, n) -> int:
	var home: Vector2 = sim.map.get_province(n.capital)["center"]
	var port := 0
	var bd := INF
	for p in sim.provinces_of(n.id):
		if sim.sea_routes.harbors.has(p) and sim.military.step_targets(n.id, p, true).size() > 1:
			var d: float = (sim.map.get_province(p)["center"] as Vector2).distance_to(home)
			if d < bd:
				bd = d
				port = p
	if port <= 0:
		return 0
	sim.buildings[port] |= 1 << int(sim.rules.building_index["harbor"])
	var ids := []
	for id in ["trireme", "trireme", "quinquereme"]:
		for i in sim.rules.units.size():
			if String(sim.rules.units[i]["id"]) == id:
				ids.append(int(sim.military._new_unit(n.id, i, port)["id"]))
				break
	sim.military.mark_dirty()
	var f := group(sim, n.id, ids)
	# no missions any more (Civ style): the fleet just lies in port
	return f


## Screenshot helper (--seademo=1/2): one of our armies halfway over the sea as
## a boat (Civ style) with a warship of ours beside it. Returns [army id, ship id, port].
static func boat_demo(sim, n) -> Array:
	n.techs["sailing"] = true
	var home: Vector2 = sim.map.get_province(n.capital)["center"]
	var best := []
	var bd := INF
	for p in sim.provinces_of(n.id):
		for q in sim.sea_links.get(p, []):
			q = int(q)
			if q in sim.neighbors_of(p) or not sim.sea_routes.has_route(p, q):
				continue
			var d: float = (sim.map.get_province(p)["center"] as Vector2).distance_to(home)
			if sim.nations.owner_of[q] != n.id:
				d *= 0.3     # a crossing to someone else's coast first
			if d < bd:
				bd = d
				best = [p, q]
	if best.is_empty():
		return []
	var port := int(best[0])
	var to := int(best[1])
	var inf := -1
	var ship := -1
	for i in sim.rules.units.size():
		var d: Dictionary = sim.rules.units[i]
		if inf < 0 and not d.get("naval", false) and sim.military.unit_available(n, i) == "":
			inf = i
		if ship < 0 and String(d.get("id", "")) == "trireme":
			ship = i
	if inf < 0 or ship < 0:
		return []
	var a: Dictionary = sim.military._new_unit(n.id, inf, port)
	var days: float = sim.campaign.leg_days(a, port, to)
	a["path"] = [to]
	a["legto"] = to
	a["legn"] = days
	a["leg"] = days * 0.45
	var s: Dictionary = sim.military._new_unit(n.id, ship, port)
	sim.military.mark_dirty()
	return [int(a["id"]), int(s["id"]), port]


## A right-click for picked warships (Civ style): on open water or on a ship
## lying there, the nearest harbor point is the target. Returns pid unchanged
## when no warship is picked or the click is on a coast already.
static func sea_click(sim, at: Vector2, pid: int, picked) -> int:
	var naval := false
	for uid in picked:
		var u: Dictionary = sim.military.find_unit(int(uid))
		if not u.is_empty() and sim.military.is_naval(u):
			naval = true
			break
	if not naval or not sim.sea_routes.loaded:
		return pid
	if pid > 0 and sim.sea_routes.harbors.has(pid):
		var hp: Vector2 = sim.sea_routes.harbors[pid]
		if hp.distance_to(at) < 60.0:
			return pid
	if pid > 0 and sim.map.get_province(pid).get("coastal", false) and not sim.map.get_province(pid).get("sea", false):
		return pid
	var w := float(sim.map.width)
	var best := pid
	var bd := 160.0
	for h in sim.sea_routes.harbors:
		var p: Vector2 = sim.sea_routes.harbors[h]
		var dx := absf(p.x - at.x)
		dx = minf(dx, w - dx)
		var d := Vector2(dx, p.y - at.y).length()
		if d < bd:
			bd = d
			best = int(h)
	return best
