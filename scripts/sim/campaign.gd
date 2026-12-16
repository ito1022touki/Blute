class_name Campaign
extends RefCounted
## Real-time war, the way the game is played: time runs in days. Armies march
## along their paths a few days per province, battles last days and are lost
## when a side's organisation breaks, sieges take months, soldiers train for
## weeks. The maths of a fight (unit roles, terrain, generals, flanks) is the
## same as Military.battle; here it runs one round a day.
##
## A unit gains these fields in real time:
##   org   organisation, 0..max_org(u); a side whose order breaks gives way
##   leg   days marched towards path[0]; legn days that step takes; legto its target
##   bt    id of the fight it attacks in (0 = none); it waits at its own province
##   rt    days left routing (no attacks, no fights joined)
##   rv    [from_pid, days_total, days_done]: on the map it is still walking back
##   dug   days spent standing still (digging in)

var sim: Simulation

## Fights going on now: {id, pid, an, dn, day0, days, a_loss, d_loss, notes, mods_a, mods_d, ...}
var fights: Array = []
var _next_fight := 1
## Siege progress in fractional levels, province id -> float (sim.siege holds the whole levels).
var siege_prog := {}

const KM_PER_PX := 4.887
const BASE_KM_PER_DAY := 5.0      ## times a unit's "moves": 4 -> 20 km a day
const MIN_LEG := 2.0
const MAX_LEG := 40.0
const TRAIN_WEEKS := {"levy": 3, "spear": 6, "missile": 6, "heavy_inf": 10, "light_cav": 8,
	"heavy_cav": 10, "horse_archer": 9, "chariot": 9, "elephant": 14, "siege": 8, "ship": 10}
const SIEGE_WEEKS_PER_LEVEL := 6.0
const WINTER_MONTHS := [11, 0, 1]


func _init(s: Simulation) -> void:
	sim = s


func reset() -> void:
	fights.clear()
	_next_fight = 1
	siege_prog.clear()


func m() -> Military:
	return sim.military


# ------------------------------------------------------------------ units

func max_org(u: Dictionary) -> float:
	var d := m().unit_def(u)
	var o := 30.0 + 30.0 * float(d.get("morale", 1.0)) + 4.0 * int(u.get("lvl", 0))
	var n := sim.nation(int(u["n"]))
	if n != null:
		o *= 1.0 + sim.stat(n, "discipline")
	return o


func org(u: Dictionary) -> float:
	if not u.has("org"):
		u["org"] = max_org(u)
	return float(u["org"])


func org_ratio(u: Dictionary) -> float:
	return clampf(org(u) / maxf(max_org(u), 1.0), 0.0, 1.0)


func in_fight(u: Dictionary) -> bool:
	return int(u.get("bt", 0)) > 0


func routing(u: Dictionary) -> bool:
	return int(u.get("rt", 0)) > 0


## Days one step takes for this unit: distance, ground, roads and the unit's pace.
func leg_days(u: Dictionary, from: int, to: int) -> float:
	var a: Vector2 = sim.map.get_province(from)["center"]
	var b: Vector2 = sim.map.get_province(to)["center"]
	var dx := absf(b.x - a.x)
	dx = minf(dx, float(sim.map.width) - dx)
	var lat := deg_to_rad(84.0 - (a.y + b.y) * 0.5 * 0.0439453125)
	var km := Vector2(dx * cos(lat), b.y - a.y).length() * KM_PER_PX
	var d := m().unit_def(u)
	var speed := BASE_KM_PER_DAY * float(d.get("moves", 4))
	if m().is_naval(u):
		return clampf(km / 60.0, 1.0, 12.0)
	if not (to in sim.neighbors_of(from)):
		# a sea crossing: boats gathered, men loaded and landed (quick with our ships in the harbor)
		return Transport.lane_days(sim, int(u["n"]), from, to)
	var t := sim.economy.province_terrain(to)
	var days := km / speed * (1.0 + (float(t.get("move", 1)) - 1.0) * 0.5)
	var nid := int(u["n"])
	if sim.has_building(to, "road") and sim.controller[to] == nid:
		days *= 0.65
	var n := sim.nation(nid)
	if n != null and n.techs.has("logistics"):
		days *= 0.9
	days *= BattleTactics.march_mult(sim, u)
	return clampf(days, MIN_LEG, MAX_LEG)


## Days until a marching unit reaches the end of its road (rough: the legs
## ahead are timed from here, not counting fights on the way).
func days_to_end(u: Dictionary) -> float:
	var path: Array = u.get("path", [])
	if path.is_empty():
		return 0.0
	var total := 0.0
	var from := int(u["p"])
	for i in path.size():
		var q := int(path[i])
		if i == 0 and int(u.get("legto", -1)) == q:
			total += maxf(float(u.get("legn", 1.0)) - float(u.get("leg", 0.0)), 0.0)
		else:
			total += leg_days(u, from, q)
		from = q
	return total


## Where a unit stands on the map now, between provinces while it marches.
## frac is the part of the current day already gone (for smooth drawing).
func visual_pos(u: Dictionary, frac := 0.0) -> Vector2:
	if sim.sea_routes.loaded and m().is_naval(u):
		return _ship_pos(u, frac)
	var p := int(u["p"])
	var here: Vector2 = sim.map.get_province(p)["center"]
	var rv = u.get("rv")
	if rv is Array and (rv as Array).size() == 3:
		var from: Vector2 = sim.map.get_province(int(rv[0]))["center"]
		var t := clampf((float(rv[2]) + frac) / maxf(float(rv[1]), 0.1), 0.0, 1.0)
		return _wrap_lerp(from, here, _ease(t))
	var path: Array = u.get("path", [])
	if path.is_empty():
		return here
	var to := int(path[0])
	if int(u.get("legto", -1)) != to:
		return here
	var there: Vector2 = sim.map.get_province(to)["center"]
	if in_fight(u):
		# pressed against the enemy line, a third of the way over
		return _wrap_lerp(here, there, 0.2)
	var t2 := clampf((float(u.get("leg", 0.0)) + frac) / maxf(float(u.get("legn", 1.0)), 0.1), 0.0, 1.0)
	if sim.sea_routes.loaded and sim.sea_routes.has_route(p, to) and not (to in sim.neighbors_of(p)):
		# embarked (Civ style): the army is a boat on the sea lane, not on land
		return _lane_point(p, to, t2, _wrap_lerp(here, there, t2))
	return _wrap_lerp(here, there, t2)


## A land army on a sea leg right now: drawn as a boat on the water.
func embarked(u: Dictionary) -> bool:
	if m().is_naval(u):
		return false
	var path: Array = u.get("path", [])
	if path.is_empty():
		return false
	var to := int(path[0])
	return int(u.get("legto", -1)) == to and not (to in sim.neighbors_of(int(u["p"])))


## A ship's place: at its harbor, or along the water lane while it sails
## (drawing only; the timing is the same as on land).
func _ship_pos(u: Dictionary, frac: float) -> Vector2:
	var p := int(u["p"])
	var here: Vector2 = sim.sea_routes.harbor(p, sim.map.get_province(p)["center"])
	var rv = u.get("rv")
	if rv is Array and (rv as Array).size() == 3:
		var t := clampf((float(rv[2]) + frac) / maxf(float(rv[1]), 0.1), 0.0, 1.0)
		return _lane_point(int(rv[0]), p, _ease(t), here)
	var path: Array = u.get("path", [])
	if path.is_empty():
		return here
	var to := int(path[0])
	if int(u.get("legto", -1)) != to:
		return here
	if in_fight(u):
		return _lane_point(p, to, 0.2, here)
	var t2 := clampf((float(u.get("leg", 0.0)) + frac) / maxf(float(u.get("legn", 1.0)), 0.1), 0.0, 1.0)
	return _lane_point(p, to, t2, here)


## Point on the lane a->b, shifted by a whole map width if needed so it sits next to a's harbor.
func _lane_point(a: int, b: int, t: float, fallback: Vector2) -> Vector2:
	if not sim.sea_routes.has_route(a, b):
		return fallback
	var start: Vector2 = sim.sea_routes.harbor(a, fallback)
	var pt := sim.sea_routes.point_on(a, b, t, fallback)
	return pt + (start - sim.sea_routes.lane_start(a, b, start))


func _ease(t: float) -> float:
	return t * t * (3.0 - 2.0 * t)


func _wrap_lerp(a: Vector2, b: Vector2, t: float) -> Vector2:
	var w := float(sim.map.width)
	var bx := b.x
	if bx - a.x > w * 0.5:
		bx -= w
	elif a.x - bx > w * 0.5:
		bx += w
	return a.lerp(Vector2(bx, b.y), t)


# ------------------------------------------------------------------ the day

func tick_day() -> void:
	var moved := false
	var order := sim.units.duplicate()
	for u in order:
		if float(u["hp"]) <= 5.0:
			continue
		if u.has("rv"):
			var rv: Array = u["rv"]
			rv[2] = float(rv[2]) + 1.0
			if float(rv[2]) >= float(rv[1]):
				u.erase("rv")
		if routing(u):
			u["rt"] = int(u["rt"]) - 1
			if int(u["rt"]) <= 0:
				u.erase("rt")
		if in_fight(u):
			continue
		var path: Array = u["path"]
		if path.is_empty():
			u["dug"] = mini(int(u.get("dug", 0)) + 1, 60)
			continue
		u["dug"] = 0
		var to := int(path[0])
		if int(u.get("legto", -1)) != to:
			if int(u["n"]) != sim.player and Transport.unsafe_crossing(sim, u, int(u["p"]), to):
				_stop(u)     # the computer does not sail past an enemy fleet without an escort
				continue
			u["legto"] = to
			u["leg"] = 0.0
			u["legn"] = _group_leg_days(u, int(u["p"]), to)
		u["leg"] = float(u["leg"]) + 1.0
		if float(u["leg"]) >= float(u["legn"]):
			if _arrive(u):
				moved = true
	var _pf := Prof.t()
	for f in fights.duplicate():
		_fight_day(f)
		moved = true
	Prof.add("cp: fights", _pf)
	if moved:
		_pf = Prof.t()
		m()._remove_dead()
		sim.units_changed.emit()
		Prof.add("cp: units_changed", _pf)


## A stack ordered together (same "grp", see Military.order_group) keeps
## together: every member takes the slowest member's days for the same step,
## so the cavalry does not ride ahead into a battle alone.
func _group_leg_days(u: Dictionary, from: int, to: int) -> float:
	var days := leg_days(u, from, to)
	var g := int(u.get("grp", 0))
	if g == 0:
		return days
	for v in m().units_at(from):
		if v == u or int(v.get("grp", 0)) != g or int(v["n"]) != int(u["n"]):
			continue
		var vp: Array = v["path"]
		if vp.is_empty() or int(vp[0]) != to:
			continue
		days = maxf(days, leg_days(v, from, to))
	return days


## The unit reached the end of a step. Returns true when anything changed.
func _arrive(u: Dictionary) -> bool:
	var nid := int(u["n"])
	var cur := int(u["p"])
	var nxt := int(u["path"][0])
	var naval := m().is_naval(u)
	if not m().passable(nid, nxt) or not (nxt in m().step_targets(nid, cur, naval)):
		_stop(u)
		return true
	if naval:
		var foes := []
		for v in m().ships_at(nxt):
			if sim.diplomacy.at_war_with(nid, int(v["n"])):
				foes.append(v)
		if not m().enemy_units_at(nid, nxt).is_empty():
			_stop(u)
			return true
		if not foes.is_empty() and not m()._sea_battle([u], foes, nxt):
			_stop(u)
			return true
		_step(u, nxt)
		return true
	var sea := not (nxt in sim.neighbors_of(cur))
	if sea:
		if m()._sea_crossing_blocked(u, cur, nxt):
			_stop(u)
			return true
		u["landed"] = true
		sim.set_meta("sea_crossings", int(sim.get_meta("sea_crossings", 0)) + 1)
	var enemies := m().enemy_units_at(nid, nxt)
	if not enemies.is_empty():
		if routing(u):
			_stop(u)
			return true
		# a computer army that finds the enemy stronger or dug in by the time it
		# arrives waits instead of walking into a lost battle
		if nid != sim.player and fight_at(nxt).is_empty() and not u.has("atk"):
			var foes := []
			for v in enemies:
				if not (int(v["n"]) in foes):
					foes.append(int(v["n"]))
			if not sim.ai._rt_attack_ok(sim.nation(nid), u, u["path"], foes):
				_stop(u)
				return true
		_attack(u, nxt)
		return true
	_step(u, nxt)
	u.erase("landed")
	if m()._must_stop_for_siege(nid, nxt):
		u["path"] = []
	return true


func _step(u: Dictionary, to: int) -> void:
	var from := int(u["p"])
	(u["path"] as Array).pop_front()
	u["leg"] = 0.0
	u.erase("legto")
	m()._enter(u, to)
	m().moved(u, from, to)


func _stop(u: Dictionary) -> void:
	u["path"] = []
	u["leg"] = 0.0
	u.erase("legto")


## Hold a unit where it is (the player's stop order, or the start of a defence).
func halt(u: Dictionary) -> void:
	if in_fight(u):
		_leave_fight(u)
	_stop(u)


# ------------------------------------------------------------------ fights

func fight_at(pid: int) -> Dictionary:
	for f in fights:
		if int(f["pid"]) == pid:
			return f
	return {}


func fight_by_id(fid: int) -> Dictionary:
	for f in fights:
		if int(f["id"]) == fid:
			return f
	return {}


func _attack(u: Dictionary, pid: int) -> void:
	var nid := int(u["n"])
	var f := fight_at(pid)
	if not f.is_empty():
		var an := int(f["an"])
		if an == nid or sim.diplomacy.allied(an, nid) or not sim.diplomacy.at_war_with(nid, int(f["dn"])):
			u["bt"] = int(f["id"])
			_note_origin(f, int(u["p"]))
			return
	var dn := int(m().enemy_units_at(nid, pid)[0]["n"])
	f = {"id": _next_fight, "pid": pid, "an": nid, "dn": dn, "day0": sim.day, "days": 0,
		"a_loss": 0.0, "d_loss": 0.0, "notes": [], "from": [int(u["p"])], "a_hp0": 0.0, "d_hp0": 0.0,
		"a_types": {}, "d_types": {}, "mods_a": [], "mods_d": [], "phase": "", "odds": 0.5,
		"a_org": 1.0, "d_org": 1.0, "a_n": 0, "d_n": 0, "an_name": "", "dn_name": ""}
	_next_fight += 1
	fights.append(f)
	u["bt"] = int(f["id"])
	BattleTactics.ai_pick(sim, f)
	var an_n := sim.nation(nid)
	var dn_n := sim.nation(dn)
	f["an_name"] = an_n.name if an_n else ""
	f["dn_name"] = dn_n.name if dn_n else ""
	if nid == sim.player or dn == sim.player or (sim.is_major(nid) and sim.is_major(dn)):
		sim.notify("%s 전투가 시작되었습니다: %s 대 %s" % [sim.place_name(pid), f["an_name"], f["dn_name"]],
			"battle", [nid, dn], pid, "battle_start")


func _note_origin(f: Dictionary, from: int) -> void:
	var fr: Array = f["from"]
	if not (from in fr):
		fr.append(from)


func attackers_of(f: Dictionary) -> Array:
	var out := []
	var fid := int(f["id"])
	for u in sim.units:
		if int(u.get("bt", 0)) == fid and float(u["hp"]) > 5.0:
			out.append(u)
	return out


func defenders_of(f: Dictionary) -> Array:
	var an := int(f["an"])
	var out := []
	for v in m().units_at(int(f["pid"])):
		if float(v["hp"]) > 5.0 and not m().is_naval(v) and sim.diplomacy.at_war_with(an, int(v["n"])):
			out.append(v)
	return out


func _leave_fight(u: Dictionary) -> void:
	u["bt"] = 0
	u.erase("bt")
	u.erase("fbo")


## Front line first: the strongest, best ordered units fill the width; the rest wait behind.
func _front(units: Array, width: int, attacking: bool) -> Array:
	var s := units.duplicate()
	s.sort_custom(func(a, b): return m()._power(a, attacking) * (0.3 + org_ratio(a)) > m()._power(b, attacking) * (0.3 + org_ratio(b)))
	return s.slice(0, width)


func _fight_day(f: Dictionary) -> void:
	var pid := int(f["pid"])
	var att := attackers_of(f)
	var dfn := defenders_of(f)
	# units that left (new orders, rout) drop out
	for u in att.duplicate():
		var path: Array = u["path"]
		if path.is_empty() or int(path[0]) != pid or routing(u):
			_leave_fight(u)
			att.erase(u)
	if att.is_empty():
		_end_fight(f, false, att, dfn)
		return
	if dfn.is_empty():
		_end_fight(f, true, att, dfn)
		return
	var an := sim.nation(int(f["an"]))
	var dn := sim.nation(int(dfn[0]["n"]))
	if an == null or dn == null:
		_end_fight(f, dn == null, att, dfn)
		return
	f["dn"] = dn.id
	var day := int(f["days"])
	var terr := m().terrain_key(pid)
	var width := int(Military.WIDTH.get(terr, 4))
	var dirs := (f["from"] as Array).size()
	var a_width := width + mini(dirs - 1, 2)      # striking from several sides puts more men in the line
	var fa := _front(att, a_width, true)
	var fd := _front(dfn, width, false)
	var from := int(att[0]["p"])
	var ag := sim.fronts.general_for(fa[0], an.id, from)
	var dg := sim.fronts.general_for(fd[0], dn.id, pid)
	var A := m()._side(fa, an, ag, true, terr)
	var D := m()._side(fd, dn, dg, false, terr)
	m()._common_mods(A, an, ag, from)
	m()._common_mods(D, dn, dg, pid)
	if sim.officers.has_trait(ag, "aggressive"):
		m()._mod(A, "맹장의 돌격", 15.0)
	if sim.officers.has_trait(dg, "cautious"):
		m()._mod(D, "신중한 장군의 방어", 15.0)
	var tdef := float(sim.economy.province_terrain(pid).get("defense", 1.0))
	m()._mod(D, "지형: %s" % Military.TERRAIN_NAME.get(terr, terr), (tdef - 1.0) * 100.0)
	if sim.controller[pid] == dn.id or sim.diplomacy.allied(dn.id, sim.controller[pid]):
		var bd := sim.building_stat(pid, "defense")
		if bd > 0.0:
			m()._mod(D, "성벽과 요새", bd * 100.0)
	var dug := 0
	for v in fd:
		dug = maxi(dug, int(v.get("dug", 0)))
	if dug >= 3:
		m()._mod(D, "진지를 굳힘 (%d일)" % dug, minf(dug / 3.0 * 2.0, 20.0))
	var pb := sim.fronts.plan_bonus(fa)
	if pb > 0.0:
		m()._mod(A, "준비된 공세 계획", pb)
	if dirs > 1:
		m()._mod(A, "%d방향에서 협공" % dirs, minf((dirs - 1) * 10.0, 25.0))
	for a in fa:
		if bool(a.get("landed", false)):
			m()._mod(A, "바다에서 상륙하며 싸움", -20.0)
			break
	# a great river between the attackers and the place: the share of the front that wades it
	var wet := 0
	for a in fa:
		if Rivers.between(int(a["p"]), pid):
			wet += 1
	if wet > 0:
		m()._mod(A, Rivers.LABEL, -Rivers.ATTACK_PENALTY * 100.0 * float(wet) / float(fa.size()))
	if m().supply_level(dn.id, pid) == 0:
		m()._mod(D, "포위되어 보급이 끊김", -15.0)
	if sim.officers.has_trait(ag, "horse"):
		A["flank"] = float(A["flank"]) * 1.3
	if sim.officers.has_trait(dg, "horse"):
		D["flank"] = float(D["flank"]) * 1.3
	var a_lm := BattleTactics.side_mods(sim, f, true, A, fa)
	var d_lm := BattleTactics.side_mods(sim, f, false, D, fd)
	# flanks: horse against spears
	var af := float(A["flank"]) - float(D["spear"]) * 1.6
	var df := float(D["flank"]) - float(A["spear"]) * 1.6
	var a_flank := 0.0
	var d_flank := 0.0
	if af > df * 1.2 + 1.0:
		a_flank = clampf((af - df) / maxf(float(A["melee"]), 1.0), 0.05, 0.35)
		m()._mod(A, "기병이 측면을 돌았음", a_flank * 100.0)
	elif df > af * 1.2 + 1.0:
		d_flank = clampf((df - af) / maxf(float(D["melee"]), 1.0), 0.05, 0.35)
		m()._mod(D, "기병이 측면을 돌았음", d_flank * 100.0)
	if float(D["spear"]) > 0.5 and float(A["flank"]) > 1.0:
		A["mods"].append(["창병 대형에 기병이 막힘", -int(clampf(float(D["spear"]) * 6.0, 5.0, 25.0))])
	# the phase of the battle: missiles first, then the lines meet
	var phase := "skirmish" if day < 2 else "clash"
	var rw := 1.0 if phase == "skirmish" else 0.35
	var a_shock := float(A["shock"]) if day < 2 else 0.0
	var d_shock := float(D["shock"]) * 0.6 if day < 2 else 0.0
	if day == 0:
		for side in [[A, float(D["ranged"])], [D, float(A["ranged"])]]:
			var me: Dictionary = side[0]
			if int(me["elephants"]) > 0 and float(side[1]) > 7.0 and sim.rng.randf() < 0.35:
				me["shock"] = 0.0
				me["mods"].append(["화살에 놀란 코끼리가 아군을 짓밟음", -15])
				(f["notes"] as Array).append("%s 코끼리가 날뛰었습니다" % String(me["name"]))
				if me == A:
					a_shock = 0.0
				else:
					d_shock = 0.0
		if a_flank > 0.0:
			(f["notes"] as Array).append("%s 기병이 측면을 돌았습니다" % an.name)
		elif d_flank > 0.0:
			(f["notes"] as Array).append("%s 기병이 측면을 돌았습니다" % dn.name)
	# the day's blows, division against division (HoiCombat)
	var day_a := _blows(fa, fd, A, D, a_flank, rw, a_shock > 0.0, terr, true, a_lm, d_lm)
	var day_d := _blows(fd, fa, D, A, d_flank, rw, d_shock > 0.0, terr, false, d_lm, a_lm)
	f["d_loss"] = float(f["d_loss"]) + float(day_a["hp"])
	f["a_loss"] = float(f["a_loss"]) + float(day_d["hp"])
	var r := float(day_a["hits"]) / maxf(float(day_d["hits"]), 0.05)
	f["odds"] = snappedf(clampf(r / (1.0 + r), 0.0, 1.0), 0.01)
	f["hoi"] = {"a_att": snappedf(float(day_a["att"]), 0.1), "a_brk": snappedf(float(day_d["parry"]), 0.1),
		"d_att": snappedf(float(day_d["att"]), 0.1), "d_def": snappedf(float(day_a["parry"]), 0.1),
		"a_hits": snappedf(float(day_a["hits"]), 0.1), "d_hits": snappedf(float(day_d["hits"]), 0.1),
		"a_line": fa.size(), "d_line": fd.size(), "a_res": att.size() - fa.size(), "d_res": dfn.size() - fd.size()}
	# a division whose order is gone leaves the fight on its own; the last ones end it below
	_drop_spent(att, true)
	_drop_spent(dfn, false)
	att = attackers_of(f)
	dfn = defenders_of(f)
	for u in att.duplicate():
		var path2: Array = u["path"]
		if path2.is_empty() or int(path2[0]) != pid or routing(u):
			att.erase(u)
	if att.is_empty() or dfn.is_empty():
		f["days"] = day + 1
		_end_fight(f, dfn.is_empty() and not att.is_empty(), att, dfn, A, D, ag, dg)
		return
	f["days"] = day + 1
	f["phase"] = phase
	f["mods_a"] = A["mods"]
	f["mods_d"] = D["mods"]
	f["a_types"] = A["types"]
	f["d_types"] = D["types"]
	f["a_n"] = att.size()
	f["d_n"] = dfn.size()
	f["a_gen"] = A["gen"]
	f["d_gen"] = D["gen"]
	f["width"] = width
	f["a_org"] = snappedf(_side_org(att), 0.01)
	f["d_org"] = snappedf(_side_org(dfn), 0.01)
	f["a_str"] = snappedf(_side_hp(att), 0.01)
	f["d_str"] = snappedf(_side_hp(dfn), 0.01)
	# a side whose order is gone gives way
	var a_broken := _all_spent(att)
	var d_broken := _all_spent(dfn)
	if d_broken and (not a_broken or float(f["d_org"]) <= float(f["a_org"])):
		_end_fight(f, true, att, dfn, A, D, ag, dg)
	elif a_broken:
		_end_fight(f, false, att, dfn, A, D, ag, dg)
	elif int(f["days"]) > 120:
		_end_fight(f, false, att, dfn, A, D, ag, dg)    # a stalemate: the attack is called off


## One side's blows for the day: each division in its line strikes a division
## of the other line, picked at random; what lands is worked out by HoiCombat.
## Returns what it did: {att, parry (what the other side could parry), hits, hp}.
func _blows(line: Array, foes: Array, S: Dictionary, F: Dictionary, flank: float, rw: float, early: bool,
		terr: String, me_attacking: bool, my_lm: float, foe_lm: float) -> Dictionary:
	var out := {"att": 0.0, "parry": 0.0, "hits": 0.0, "hp": 0.0}
	if line.is_empty() or foes.is_empty():
		return out
	var shots := {}
	for u in line:
		var st := HoiCombat.stats(m().unit_def(u), float(u["hp"]), terr, rw, early)
		var a := float(st["att"]) * float(S["mult"]) * (1.0 + flank) * m()._roll()
		out["att"] += a
		var t: Dictionary = foes[sim.rng.randi() % foes.size()]
		var key := foes.find(t)
		shots[key] = float(shots.get(key, 0.0)) + a
	var pm := HoiCombat.parry_mult(float(F["mult"]))
	for i in foes.size():
		var t: Dictionary = foes[i]
		var st := HoiCombat.stats(m().unit_def(t), float(t["hp"]), terr, rw, false)
		var parry := float(st["brk"] if not me_attacking else st["def"]) * pm
		out["parry"] += parry
		if not shots.has(i):
			continue
		var h := HoiCombat.hits(float(shots[i]), parry)
		out["hits"] += h
		var hp := minf(minf(h * HoiCombat.HP_PER_HIT * foe_lm * sim.rng.randf_range(0.8, 1.2), HoiCombat.MAX_HP_DAY), float(t["hp"]))
		var o := minf(h * HoiCombat.ORG_PER_HIT * foe_lm / maxf(float(F["morale_mult"]), 0.5) * sim.rng.randf_range(0.8, 1.2), HoiCombat.MAX_ORG_DAY)
		t["hp"] = float(t["hp"]) - hp
		m()._casualties(t, hp)
		t["org"] = maxf(0.0, org(t) - o)
		out["hp"] += hp
	out["hp"] = float(out["hp"]) / maxf(foes.size(), 1.0)
	return out


## Divisions out of order leave the battle while others of their side still
## stand: a defender falls back a province, an attacker stops and waits.
func _drop_spent(units: Array, attacking: bool) -> void:
	var standing := 0
	for u in units:
		if not _spent(u):
			standing += 1
	if standing == 0:
		return
	for u in units:
		if not _spent(u):
			continue
		if attacking:
			_leave_fight(u)
			_stop(u)
			u.erase("landed")
		elif float(u["hp"]) > 5.0:
			retreat(u)
		else:
			u["hp"] = 0.0


func _spent(u: Dictionary) -> bool:
	return org(u) <= max_org(u) * HoiCombat.GONE or float(u["hp"]) <= 12.0


func _side_org(units: Array) -> float:
	var o := 0.0
	var mx := 0.0
	for u in units:
		o += org(u)
		mx += max_org(u)
	return o / maxf(mx, 1.0)


func _side_hp(units: Array) -> float:
	var h := 0.0
	for u in units:
		h += float(u["hp"])
	return h / maxf(units.size() * 100.0, 1.0)


func _all_spent(units: Array) -> bool:
	for u in units:
		if not _spent(u):
			return false
	return true


## Daily losses to the units in the line. Returns the average hp lost.
func _hurt(units: Array, hp: float, o: float) -> float:
	var total := 0.0
	for u in units:
		var dmg := minf(hp * sim.rng.randf_range(0.8, 1.2), float(u["hp"]))
		u["hp"] = float(u["hp"]) - dmg
		m()._casualties(u, dmg)
		u["org"] = maxf(0.0, org(u) - o * sim.rng.randf_range(0.8, 1.2))
		total += dmg
	return total / maxf(units.size(), 1.0)


func _end_fight(f: Dictionary, att_won: bool, att: Array, dfn: Array, A := {}, D := {}, ag := {}, dg := {}) -> void:
	fights.erase(f)
	var pid := int(f["pid"])
	var an := sim.nation(int(f["an"]))
	var dn := sim.nation(int(f["dn"]))
	var fought := int(f["days"]) > 0 and an != null and dn != null
	# pursuit: the side that broke is cut down as it runs
	var winners: Array = att if att_won else dfn
	var losers: Array = dfn if att_won else att
	var pursuit := 0.0
	for u in winners:
		pursuit += float(m().unit_def(u).get("pursuit", 0)) * float(u["hp"]) / 100.0
	var chase := clampf(3.0 + pursuit / maxf(losers.size(), 1.0) * 3.0, 2.0, 30.0)
	var loser_g: Dictionary = dg if att_won else ag
	var winner_g: Dictionary = ag if att_won else dg
	if sim.officers.has_trait(loser_g, "cautious"):
		chase *= 0.5
	if sim.officers.has_trait(winner_g, "aggressive"):
		chase *= 1.3
	var lp := 0.0
	if fought and not losers.is_empty():
		lp = m()._hit(losers, chase)
		if att_won:
			f["d_loss"] = float(f["d_loss"]) + lp
		else:
			f["a_loss"] = float(f["a_loss"]) + lp
	if att_won:
		for v in dfn:
			if float(v["hp"]) > 5.0:
				retreat(v)
		# the victors march in
		for u in att:
			_leave_fight(u)
			if float(u["hp"]) > 5.0 and not (u["path"] as Array).is_empty() and int(u["path"][0]) == pid:
				_step(u, pid)
				u.erase("landed")
				if m()._must_stop_for_siege(int(u["n"]), pid):
					u["path"] = []
	else:
		for u in att:
			_leave_fight(u)
			_stop(u)
			u.erase("landed")
			if float(u["hp"]) > 5.0 and org(u) < max_org(u) * 0.1:
				u["rt"] = 10
	m().mark_dirty()
	if not fought:
		return
	BattleTactics.on_won(sim, winners, losers, pid)
	m()._battle_result(an, dn, att_won)
	var big := int(f.get("a_n", 0)) + int(f.get("d_n", 0)) >= 6
	var gmsgs := []
	for pair in [[ag, att_won], [dg, not att_won]]:
		var msg := sim.officers.after_battle(pair[0], pair[1], big)
		if msg != "":
			gmsgs.append(msg)
	var terr := m().terrain_key(pid)
	var place: String = sim.place_name(pid)
	var days := int(f["days"])
	var phases := [
		{"name": "첫 이틀: 화살과 돌격", "a": 0.0, "d": 0.0, "note": ", ".join(f["notes"])},
		{"name": "격돌 %d일" % maxi(days - 2, 0), "a": float(f["a_loss"]) - (0.0 if att_won else lp), "d": float(f["d_loss"]) - (lp if att_won else 0.0), "note": ""},
		{"name": "추격", "a": 0.0 if att_won else lp, "d": lp if att_won else 0.0,
			"note": ("%s 군이 무너져 달아났습니다" % dn.name) if att_won else ("%s 군이 물러났습니다" % an.name)},
	]
	var rep := {
		"id": sim.next_battle_id, "turn": sim.turn, "year": sim.years_label(), "pid": pid, "place": place,
		"terrain": Military.TERRAIN_NAME.get(terr, terr), "width": int(f.get("width", 4)), "winner": "a" if att_won else "d",
		"days": days, "realtime": true,
		"a": {"nid": an.id, "name": an.name, "gen": String(f.get("a_gen", "")), "types": f.get("a_types", {}), "count": int(f.get("a_n", 0)),
			"loss": snappedf(float(f["a_loss"]), 0.1), "morale": snappedf(float(f.get("a_org", 0.0)) * 100.0, 0.1), "mods": f.get("mods_a", [])},
		"d": {"nid": dn.id, "name": dn.name, "gen": String(f.get("d_gen", "")), "types": f.get("d_types", {}), "count": int(f.get("d_n", 0)),
			"loss": snappedf(float(f["d_loss"]), 0.1), "morale": snappedf(float(f.get("d_org", 0.0)) * 100.0, 0.1), "mods": f.get("mods_d", [])},
		"phases": phases, "notes": gmsgs, "why": why_won(f, att_won),
	}
	sim.next_battle_id += 1
	sim.battles.append(rep)
	while sim.battles.size() > Military.MAX_BATTLES:
		sim.battles.pop_front()
	var winner_name := an.name if att_won else dn.name
	sim.notify("%s 전투 (%d일): %s 승리" % [place, days, winner_name], "battle", [an.id, dn.id], pid, "battle")
	for msg in gmsgs:
		sim.notify(msg, "battle", [an.id, dn.id], pid)


## The one or two things that decided a battle, in plain words, for the summary card.
func why_won(f: Dictionary, att_won: bool) -> String:
	var mine: Array = f.get("mods_a" if att_won else "mods_d", [])
	var theirs: Array = f.get("mods_d" if att_won else "mods_a", [])
	var best := []
	for x in mine:
		if int(x[1]) > 0:
			best.append([String(x[0]), int(x[1])])
	for x in theirs:
		if int(x[1]) < 0:
			best.append(["상대: " + String(x[0]), -int(x[1])])
	best.sort_custom(func(a, b): return int(a[1]) > int(b[1]))
	var out := []
	for i in mini(2, best.size()):
		out.append(String(best[i][0]))
	var hp_w := float(f.get("a_str" if att_won else "d_str", 0.0))
	var hp_l := float(f.get("d_str" if att_won else "a_str", 0.0))
	if out.is_empty():
		out.append("병력 %d 대 %d" % [int(f.get("a_n" if att_won else "d_n", 0)), int(f.get("d_n" if att_won else "a_n", 0))])
	elif hp_w > hp_l + 0.25:
		out.append("병력이 더 많았음")
	return ", ".join(out)


## A beaten unit falls back to a friendly neighbour, marching (it shows on the map),
## its order gone. With nowhere to go it is lost.
func retreat(v: Dictionary) -> void:
	var nid := int(v["n"])
	var from := int(v["p"])
	var options := []
	for q in sim.neighbors_of(from):
		var c := sim.controller[q]
		if (c == nid or sim.diplomacy.allied(nid, c) or c == 0) and m().enemy_units_at(nid, q).is_empty() and fight_at(q).is_empty():
			options.append(q)
	if options.is_empty() or float(v["hp"]) < 15.0:
		v["hp"] = 0.0
		return
	# toward home: the option with the best supply
	options.sort_custom(func(a, b): return m().supply_level(nid, a) > m().supply_level(nid, b))
	var to := int(options[0])
	v["p"] = to
	v["path"] = []
	v["dug"] = 0
	v["org"] = 0.0
	v["rt"] = 12
	v["rv"] = [from, maxf(leg_days(v, from, to) * 0.6, 1.5), 0.0]
	v.erase("legto")
	m().mark_dirty()


# ------------------------------------------------------------------ the week

func tick_week() -> void:
	tick_week_part(-1)
	_sieges()
	_training()


## One day's share of the week's upkeep: the divisions whose day this is
## (part = day of the week), or all of them (part = -1). Each division still
## eats, heals and suffers once a week, but not all on the same day.
func tick_week_part(part: int) -> void:
	var winter := (sim.day / 30) % 12 in WINTER_MONTHS
	for u in sim.units:
		if float(u["hp"]) <= 5.0:
			continue
		if part >= 0 and int(u["id"]) % 7 != part:
			continue
		var nid := int(u["n"])
		var pid := int(u["p"])
		var _ps := Prof.t()
		var lvl := m().supply_level(nid, pid)
		Prof.add("cp: supply_level", _ps)
		# order returns while the men rest and eat
		if not in_fight(u):
			var regen: float = [0.04, 0.10, 0.22][lvl] * max_org(u)
			if not (u["path"] as Array).is_empty():
				regen *= 0.5
			u["org"] = minf(max_org(u), org(u) + regen)
		if m().is_naval(u):
			continue
		# hunger, heat and cold
		var a: Array = m().attrition(u)
		var lost := 0.0
		var home := lvl == 2 and not sim.diplomacy.is_at_war(nid)
		for p in a[1]:
			var label := String(p[0])
			if label == "혹독한 겨울" and not winter:
				continue
			# quartered at home in peace, only too many mouths in one place hurts
			if home and not label.begins_with("땅이 먹일") and float(p[1]) > 0.0:
				continue
			lost += float(p[1])
		lost = maxf(lost, 0.0) / 8.0
		u["att"] = snappedf(lost, 0.1)
		if lost > 0.0:
			u["hp"] = float(u["hp"]) - lost
			m()._casualties(u, lost)
		# reinforcements from home, paid in young men
		if in_fight(u) or float(u["hp"]) >= 100.0:
			continue
		var n := sim.nation(nid)
		if n == null:
			continue
		var heal := 4.0 if lvl == 2 else (1.5 if lvl == 1 else 0.0)
		heal = minf(heal, 100.0 - float(u["hp"]))
		var men := heal / 100.0 * float(m().unit_def(u).get("manpower", 1.0)) * 0.5   # many come back from the wounded
		if heal > 0.0 and n.manpower >= men:
			n.manpower -= men
			u["hp"] = float(u["hp"]) + heal
	m()._remove_dead()


func _sieges() -> void:
	var besieged := {}
	var by := {}
	for u in sim.units:
		if m().is_naval(u) or in_fight(u) or routing(u):
			continue
		var pid := int(u["p"])
		var nid := int(u["n"])
		var c := sim.controller[pid]
		if c == 0 or c == nid or not sim.diplomacy.at_war_with(nid, c):
			continue
		if not m().enemy_units_at(nid, pid).is_empty():
			continue
		var bonus := 1.0 + float(m().unit_def(u).get("siege", 0))
		var g := sim.officers.commander(nid, pid)
		if sim.officers.has_trait(g, "siege"):
			bonus += 1.0
		if bonus > float(besieged.get(pid, 0.0)):
			besieged[pid] = bonus
			by[pid] = nid
	for pid in besieged:
		var nid: int = by[pid]
		var walled := sim.has_building(pid, "walls") or sim.has_building(pid, "fort")
		if not walled:
			m().capture(pid, nid)
			siege_prog.erase(pid)
			continue
		var prog := float(besieged[pid])
		if m()._blockaded(nid, pid):
			prog += 1.0
		siege_prog[pid] = float(siege_prog.get(pid, 0.0)) + prog / SIEGE_WEEKS_PER_LEVEL
		sim.siege[pid] = int(siege_prog[pid])
		sim.pop[pid] = maxf(0.3, sim.pop[pid] * 0.996)   # hunger inside the walls
		if sim.siege[pid] >= m().siege_need(pid):
			m().capture(pid, nid)
			siege_prog.erase(pid)
			sim.siege[pid] = 0
		elif nid != sim.player and m().assault_odds(nid, pid) > 1.35 and sim.rng.randf() < 0.12:
			m().assault(nid, pid)
	for pid in siege_prog.keys():
		if not besieged.has(pid):
			siege_prog.erase(pid)
			sim.siege[pid] = 0
	for u in sim.units:
		u.erase("assaulted")


## Weeks to raise and drill this kind of unit.
func train_weeks(t: int) -> int:
	if t < 0:
		return 8
	var d: Dictionary = sim.rules.units[t]
	var cls := "ship" if d.get("naval", false) else String(d.get("class", "spear"))
	return int(TRAIN_WEEKS.get(cls, 6))


## One unit trains at a time in each province; the rest wait their turn.
func _training() -> void:
	var busy := {}
	var keep := []
	var spawned := false
	for r in sim.recruit_queue:
		var key := "%d:%d" % [int(r["n"]), int(r["p"])]
		if busy.has(key):
			keep.append(r)
			continue
		busy[key] = true
		r["left"] = int(r["left"]) - 1
		if int(r["left"]) > 0:
			keep.append(r)
			continue
		var n := sim.nation(int(r["n"]))
		if n == null or not n.is_alive():
			continue
		var pid := int(r["p"])
		if sim.nations.owner_of[pid] != n.id or sim.controller[pid] != n.id:
			pid = n.capital
		var u := m()._new_unit(n.id, int(r["t"]), pid)
		u["org"] = max_org(u) * 0.6
		if int(r.get("ar", 0)) > 0 and not sim.fronts.army(int(r["ar"])).is_empty():
			u["ar"] = int(r["ar"])
		spawned = true
		if n.id == sim.player:
			sim.notify("%s에서 %s 훈련을 마쳤습니다" % [sim.place_name(pid), m().unit_def(u)["name"]], "info", [n.id], pid, "trained")
	sim.recruit_queue = keep
	if spawned:
		sim.units_changed.emit()


## Gold to finish a queued recruit next week: half its price for every
## remaining month, at least a quarter of the price.
func rush_cost(r: Dictionary) -> float:
	var t := int(r["t"])
	var price := float(sim.rules.units[t]["cost_gold"]) if t >= 0 else float(sim.rules.division["cost_gold"])
	return maxf(price * 0.25, price * 0.5 * float(int(r["left"]) - 1) / 4.0)


func rush(r: Dictionary) -> bool:
	var n := sim.nation(int(r["n"]))
	if n == null or int(r["left"]) <= 1:
		return false
	var c := rush_cost(r)
	if n.gold < c:
		return false
	n.gold -= c
	r["left"] = 1
	# move it to the front of its province's line, so it really is next
	sim.recruit_queue.erase(r)
	sim.recruit_queue.push_front(r)
	return true


## Weeks until a queued recruit is ready, counting those ahead of it in the same place.
func weeks_until(r: Dictionary) -> int:
	var total := 0
	for q in sim.recruit_queue:
		if int(q["n"]) == int(r["n"]) and int(q["p"]) == int(r["p"]):
			total += int(q["left"])
		if is_same(q, r):
			break
	return total


# ------------------------------------------------------------------ save

func to_dict() -> Dictionary:
	var sp := {}
	for k in siege_prog:
		sp[str(k)] = siege_prog[k]
	return {"fights": fights, "next": _next_fight, "siege": sp}


func load_dict(d: Dictionary) -> void:
	reset()
	fights = d.get("fights", [])
	for f in fights:
		for k in ["id", "pid", "an", "dn", "day0", "days", "a_n", "d_n", "width"]:
			if f.has(k):
				f[k] = int(f[k])
		f["from"] = (f.get("from", []) as Array).map(func(x): return int(x))
	_next_fight = int(d.get("next", 1))
	var sp: Dictionary = d.get("siege", {})
	for k in sp:
		siege_prog[int(k)] = float(sp[k])


const Transport := preload("res://scripts/sim/transport.gd")
