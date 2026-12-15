class_name Diplomacy
extends RefCounted
## Relations, alliances, claims, wars and peace.
## A war is {id, attackers, defenders, start, battle: {"a": score, "d": score}}.
## attackers[0] and defenders[0] lead their sides and are the only ones who negotiate.

const MAX_ALLIANCES := 3

var sim: Simulation
var surrender: Surrender      ## HOI-style surrender progress (see surrender.gd)


func _init(s: Simulation) -> void:
	sim = s
	surrender = Surrender.new(s)


## 0..100: how close `nid` is to giving up (80 = always capitulates).
func surrender_progress(nid: int) -> float:
	return surrender.surrender_progress(nid)


## What a province is worth in the surrender count (cities by size, capital a lot).
func victory_points(pid: int) -> float:
	return surrender.victory_points(pid)


# ------------------------------------------------------------------ relations

func init_relations() -> void:
	sim.relations.clear()
	for n in sim.alive_nations():
		for o in sim.neighbor_nations(n.id):
			if o < n.id:
				continue
			var m := sim.nation(o)
			sim.relations[sim.pair_key(n.id, o)] = base_relation(n, m) + sim.rng.randf_range(-15.0, 15.0)


func base_relation(a: NationRegistry.Nation, b: NationRegistry.Nation) -> float:
	var r := -10.0
	if a.culture == b.culture:
		r += 15.0
	if a.gov == b.gov:
		r += 10.0
	elif sim.rules.is_elective(a.gov) != sim.rules.is_elective(b.gov):
		r -= 5.0
	if a.claims.has(b.id) or b.claims.has(a.id):
		r -= 25.0
	return r


func relation(a: int, b: int) -> float:
	return float(sim.relations.get(sim.pair_key(a, b), 0.0))


func change_relation(a: int, b: int, amount: float) -> void:
	if a == b:
		return
	var k := sim.pair_key(a, b)
	sim.relations[k] = clampf(float(sim.relations.get(k, 0.0)) + amount, -100.0, 100.0)


func allied(a: int, b: int) -> bool:
	return a != 0 and b != 0 and sim.alliances.has(sim.pair_key(a, b))


func allies_of(nid: int) -> Array:
	var out := []
	for k in sim.alliances:
		var parts: PackedStringArray = k.split(":")
		var a := int(parts[0])
		var b := int(parts[1])
		if a == nid:
			out.append(b)
		elif b == nid:
			out.append(a)
	return out


func make_alliance(a: int, b: int) -> void:
	if a == b or at_war_with(a, b):
		return
	sim.alliances[sim.pair_key(a, b)] = true
	change_relation(a, b, 10.0)
	var na := sim.nation(a)
	var nb := sim.nation(b)
	sim.notify("%s %s 동맹을 맺었습니다" % [Simulation.jo(na.name, "와"), Simulation.jo(nb.name, "가")], "diplomacy", [a, b])


func break_alliance(a: int, b: int) -> void:
	if sim.alliances.erase(sim.pair_key(a, b)):
		change_relation(a, b, -25.0)
		sim.notify("%s %s의 동맹이 깨졌습니다" % [Simulation.jo(sim.nation(a).name, "와"), sim.nation(b).name], "diplomacy", [a, b])


## Would `b` accept an alliance with `a`? Empty string = yes, otherwise the reason.
func alliance_refusal(a: int, b: int) -> String:
	if allied(a, b):
		return "이미 동맹입니다"
	if at_war_with(a, b):
		return "전쟁 중입니다"
	if allies_of(b).size() >= MAX_ALLIANCES:
		return "상대가 동맹을 더 맺지 않습니다"
	var r := relation(a, b)
	var na := sim.nation(a)
	var nb := sim.nation(b)
	var need := 40.0
	if na.gov == nb.gov:
		need -= 15.0
	if _common_enemy(a, b):
		need -= 15.0
	if r < need:
		return "관계가 %d 이상이어야 합니다 (지금 %d)" % [int(need), int(r)]
	return ""


func _common_enemy(a: int, b: int) -> bool:
	for x in at_war_with_list(a):
		if x in at_war_with_list(b):
			return true
	var na := sim.neighbor_nations(a, false)
	for x in sim.neighbor_nations(b, false):
		if na.has(x) and relation(a, x) < -30 and relation(b, x) < -30:
			return true
	return false


## Gift to improve relations (player action).
func improve_relations(a: int, b: int) -> String:
	var n := sim.nation(a)
	var cost := 15.0 + n.province_count * 0.3
	if n.gold < cost:
		return "금 %d가 필요합니다" % int(cost)
	n.gold -= cost
	change_relation(a, b, 15.0)
	return ""


func add_claims(n: NationRegistry.Nation, what: Variant) -> void:
	var targets := []
	if typeof(what) == TYPE_STRING and what == "neighbors":
		targets = sim.neighbor_nations(n.id).keys()
	elif typeof(what) == TYPE_STRING and what == "siblings":
		for o in sim.alive_nations():
			if o.id != n.id and (o.parent == n.id or n.parent == o.id or (n.parent != 0 and o.parent == n.parent) \
					or (o.culture == n.culture and sim.neighbor_nations(n.id).has(o.id))):
				targets.append(o.id)
	elif typeof(what) == TYPE_ARRAY:
		for tag in what:
			var o := sim.nation_by_tag(tag)
			if o != null and o.id != n.id:
				targets.append(o.id)
	for t in targets:
		if not allied(n.id, t):
			n.claims[t] = true
			change_relation(n.id, t, -10.0)


# ------------------------------------------------------------------ wars

## Which war two realms fight, looked up in a table of pairs. Unit moves ask this
## thousands of times a turn, so the table is rebuilt only when a war starts,
## ends or changes sides (touch_wars).
var _pairs := {}
var _pairs_ok := false
var war_ver := 0


func touch_wars() -> void:
	_pairs_ok = false
	war_ver += 1


func war_of(a: int, b: int) -> Dictionary:
	if not _pairs_ok:
		_pairs.clear()
		for w in sim.wars:
			for x in w["attackers"]:
				for y in w["defenders"]:
					var k := _pair_key(int(x), int(y))
					if not _pairs.has(k):
						_pairs[k] = w
		_pairs_ok = true
	return _pairs.get(_pair_key(a, b), {})


static func _pair_key(a: int, b: int) -> int:
	return mini(a, b) * 100000 + maxi(a, b)


func at_war_with(a: int, b: int) -> bool:
	if a == 0 or b == 0 or a == b:
		return false
	return not war_of(a, b).is_empty()


func at_war_with_list(a: int) -> Array:
	var out := []
	for w in sim.wars:
		if a in w["attackers"]:
			out.append_array(w["defenders"])
		elif a in w["defenders"]:
			out.append_array(w["attackers"])
	return out


func is_at_war(a: int) -> bool:
	for w in sim.wars:
		if a in w["attackers"] or a in w["defenders"]:
			return true
	return false


func wars_of(a: int) -> Array:
	var out := []
	for w in sim.wars:
		if a in w["attackers"] or a in w["defenders"]:
			out.append(w)
	return out


func truce_left(a: int, b: int) -> int:
	return maxi(0, int(sim.truces.get(sim.pair_key(a, b), 0)) - sim.turn)


## Empty string = can declare, otherwise the reason (Korean, shown in the UI).
func can_declare(a: int, b: int) -> String:
	var na := sim.nation(a)
	var nb := sim.nation(b)
	if na == null or nb == null or not na.is_alive() or not nb.is_alive() or a == b:
		return "상대가 없습니다"
	if at_war_with(a, b):
		return "이미 전쟁 중입니다"
	if allied(a, b):
		return "동맹국입니다"
	if truce_left(a, b) > 0:
		return "휴전 중입니다 (%s 남음)" % sim.decades_text(truce_left(a, b))
	if not sim.neighbor_nations(a).has(b):
		return "국경이나 바닷길이 닿지 않습니다"
	return ""


const GOALS := {
	"conquest": {"name": "영토 정복", "desc": "점령한 땅을 차지"},
	"tribute": {"name": "조공", "desc": "30년 동안 상대 세금의 4분의 1, 땅은 돌려줌"},
	"client": {"name": "속국 만들기", "desc": "크게 이기면 동맹으로 묶고 50년 동안 세금의 5분의 1"},
}


func goal_of(w: Dictionary) -> String:
	return String(w.get("goal", "conquest"))


func declare_war(a: int, b: int, goal := "conquest") -> bool:
	if can_declare(a, b) != "":
		return false
	var na := sim.nation(a)
	var nb := sim.nation(b)
	if not na.claims.has(b):
		# War without a claim upsets everybody, at home and abroad.
		na.stability = maxf(0.0, na.stability - 8.0)
		for o in sim.neighbor_nations(a):
			change_relation(a, o, -5.0)
	var w := {"id": sim.next_war_id, "attackers": [a], "defenders": [b], "start": sim.turn, "start_day": sim.day,
		"battle": {"a": 0.0, "d": 0.0}, "goal": goal if GOALS.has(goal) else "conquest"}
	sim.next_war_id += 1
	sim.wars.append(w)
	touch_wars()
	change_relation(a, b, -40.0)
	for ally in allies_of(b):
		if ally != a and not (ally in w["defenders"]) and not allied(ally, a):
			w["defenders"].append(ally)
			touch_wars()
	for ally in allies_of(a):
		if ally != b and not (ally in w["attackers"]) and not allied(ally, b) and sim.neighbor_nations(ally).has(b):
			w["attackers"].append(ally)
			touch_wars()
	sim.notify("%s %s에 선전포고했습니다 (목표: %s)" % [Simulation.jo(na.name, "가"), nb.name, GOALS[w["goal"]]["name"]], "war", [a, b] + w["attackers"] + w["defenders"], nb.capital, "war_declared")
	if na.gov != "" and sim.rules.is_elective(na.gov):
		na.war_exhaustion = minf(100.0, na.war_exhaustion + 5.0)
	return true


func side_of(w: Dictionary, nid: int) -> String:
	if nid in w["attackers"]:
		return "a"
	if nid in w["defenders"]:
		return "d"
	return ""


func add_battle_score(winner: int, loser: int, amount: float) -> void:
	var w := war_of(winner, loser)
	if w.is_empty():
		return
	var s := side_of(w, winner)
	w["battle"][s] = minf(20.0, float(w["battle"][s]) + amount * 0.6)


func on_capture(_pid: int, _prev: int, _new: int) -> void:
	pass  # warscore is computed from the map, nothing to store


## Share (0..100) of `side_b`'s land that `side_a` controls, weighted by population, capital counts double.
func _occupied_pct(side_a: Array, side_b: Array) -> float:
	var total := 0.0
	var held := 0.0
	for nid in side_b:
		var n := sim.nation(nid)
		if n == null:
			continue
		for pid in sim.provinces_of(nid):
			var v := 1.0 + sqrt(sim.pop[pid]) * 0.1
			if pid == n.capital:
				v *= 3.0
			total += v
			if sim.controller[pid] in side_a:
				held += v
	return 0.0 if total <= 0.0 else held / total * 100.0


## Warscore from the attackers' point of view, -100..100.
func warscore(w: Dictionary) -> float:
	var s := _occupied_pct(w["attackers"], w["defenders"]) - _occupied_pct(w["defenders"], w["attackers"])
	s += float(w["battle"]["a"]) - float(w["battle"]["d"])
	return clampf(s, -100.0, 100.0)


func warscore_for(w: Dictionary, nid: int) -> float:
	var s := warscore(w)
	return s if side_of(w, nid) == "a" else -s


func best_warscore(nid: int) -> float:
	var best := -100.0
	var any := false
	for w in wars_of(nid):
		best = maxf(best, warscore_for(w, nid))
		any = true
	return best if any else 0.0


func leader(w: Dictionary, nid: int) -> int:
	return int(w["attackers"][0]) if side_of(w, nid) == "a" else int(w["defenders"][0])


func enemy_leader(w: Dictionary, nid: int) -> int:
	return int(w["defenders"][0]) if side_of(w, nid) == "a" else int(w["attackers"][0])


## What the side of `nid` would get with "demand" terms: every occupied province
## it holds, but only up to what the warscore pays for.
func demand_provinces(w: Dictionary, nid: int) -> Array:
	var mine: Array = w["attackers"] if side_of(w, nid) == "a" else w["defenders"]
	var theirs: Array = w["defenders"] if side_of(w, nid) == "a" else w["attackers"]
	var score := warscore_for(w, nid)
	var budget := score / 100.0
	var out := []
	var enemy_total := 0
	for e in theirs:
		enemy_total += sim.provinces_of(e).size()
	var cap := int(ceil(budget * enemy_total * 1.2))
	for e in theirs:
		for pid in sim.provinces_of(e):
			if sim.controller[pid] in mine and pid != sim.nation(e).capital:
				out.append(pid)
	if out.size() > cap:
		# keep the ones nearest to the taker's own land
		out.sort_custom(func(x, y): return _border_score(x, mine) > _border_score(y, mine))
		out.resize(maxi(cap, 0))
	return out


func _border_score(pid: int, mine: Array) -> int:
	var c := 0
	for q in sim.neighbors_of(pid):
		if sim.nations.owner_of[q] in mine:
			c += 1
	return c


## Would the leader of the other side accept these terms from `proposer`?
func peace_acceptable(w: Dictionary, proposer: int, terms: String) -> bool:
	var other := enemy_leader(w, proposer)
	var s := warscore_for(w, other)   # from the accepting side
	var on := sim.nation(other)
	var length := sim.turn - int(w["start"])
	if terms == "white":
		return s < 15.0 or (length >= 4 and s < 30.0) or on.war_exhaustion > 60.0
	if terms == "demand":
		var need := -20.0
		if side_of(w, proposer) == "a":
			need = {"tribute": -10.0, "client": -40.0}.get(goal_of(w), -20.0)
		return s < need or (s < need + 20.0 and on.war_exhaustion > 40.0)
	if terms == "concede":
		return true
	return false


## Ends the whole war. terms: "white", "demand" (proposer takes), "concede" (proposer gives).
func make_peace(w: Dictionary, proposer: int, terms: String) -> void:
	if not (w in sim.wars):
		return
	var taker := 0
	if terms == "demand":
		taker = proposer
	elif terms == "concede":
		taker = enemy_leader(w, proposer)
	var gained := []
	var goal := goal_of(w) if taker != 0 and side_of(w, taker) == "a" else "conquest"
	if taker != 0 and goal == "conquest":
		gained = demand_provinces(w, taker)
		var by_new := {}
		for pid in gained:
			var c := sim.controller[pid]
			if not by_new.has(c):
				by_new[c] = PackedInt32Array()
			by_new[c].append(pid)
		by_new = TidyBorders.tidy(sim, by_new)
		gained = []
		for c in by_new:
			gained.append_array(Array(by_new[c]))
		for c in by_new:
			sim.nations.cause = "peace"
			sim.nations.transfer(by_new[c], c)
	var paid := 0.0
	var extra := ""
	if taker != 0 and goal != "conquest":
		var payer_id := enemy_leader(w, taker)
		var share := 0.25 if goal == "tribute" else 0.2
		var turns := 3 if goal == "tribute" else 5
		sim.tributes.append({"from": payer_id, "to": taker, "share": share, "left": turns})
		extra = ", %s %s" % ["조공" if goal == "tribute" else "속국 조공", sim.decades_text(turns)]
		if goal == "client":
			_end_war(w)
			make_alliance(taker, payer_id)
			extra += ", 속국 동맹"
	elif taker != 0:
		# Reparations: the loser pays more when the winner took little land.
		var payer := sim.nation(enemy_leader(w, taker))
		var share := clampf(warscore_for(w, taker) / 100.0, 0.1, 0.6) * (1.0 if gained.is_empty() else 0.3)
		paid = maxf(0.0, payer.gold) * share
		payer.gold -= paid
		sim.nation(taker).gold += paid
	if w in sim.wars:
		_end_war(w)
	var a := sim.nation(int(w["attackers"][0]))
	var d := sim.nation(int(w["defenders"][0]))
	var label := "백지 평화"
	if taker != 0:
		# name only what was taken: "지역 0개" reads like a mistake
		var got: Array = []
		if not gained.is_empty():
			got.append("지역 %d개" % gained.size())
		if paid >= 1.0:
			got.append("배상금 %d" % int(paid))
		var who := Simulation.jo(sim.nation(taker).name, "가")
		if got.is_empty() and extra != "":
			label = "%s %s 획득" % [who, extra.substr(2)]
		elif got.is_empty():
			label = "%s 이겼지만 얻은 것은 없음" % who
		else:
			label = "%s %s 획득%s" % [who, ", ".join(got), extra]
	sim.notify("%s %s 강화: %s" % [Simulation.jo(a.name, "와"), d.name, label], "peace", w["attackers"] + w["defenders"])
	if taker != 0:
		var loser_side: Array = w["defenders"] if side_of(w, taker) == "a" else w["attackers"]
		sim.legacy.on_peace(taker, loser_side)
		for l in loser_side:
			var ln := sim.nation(l)
			if ln != null:
				ln.stability = maxf(0.0, ln.stability - 6.0)
				ln.claims[taker] = true
		var tn := sim.nation(taker)
		tn.stability = minf(100.0, tn.stability + 5.0)
		tn.discontent = maxf(0.0, tn.discontent - 8.0)
		tn.claims.erase(int(loser_side[0]))


func _end_war(w: Dictionary) -> void:
	sim.wars.erase(w)
	touch_wars()
	var all: Array = w["attackers"] + w["defenders"]
	var truce_turns := int(sim.era_rule("truce_turns"))
	for a in w["attackers"]:
		for d in w["defenders"]:
			sim.truces[sim.pair_key(a, d)] = sim.turn + truce_turns
	# Occupations end: everything goes back to its owner unless another war still holds it.
	for pid in range(1, sim.controller.size()):
		var c := sim.controller[pid]
		var o := sim.nations.owner_of[pid]
		if c == o:
			continue
		if (c in all or o in all) and not at_war_with(c, o):
			sim.controller[pid] = o
			sim.ctrl_ver += 1
			sim.siege[pid] = 0
	# Armies standing where they no longer may go home.
	for u in sim.units:
		var nid := int(u["n"])
		if nid in all and not sim.military.passable(nid, int(u["p"])):
			var n := sim.nation(nid)
			if n != null and n.is_alive():
				u["p"] = n.capital if sim.nations.owner_of[n.capital] == nid else sim.provinces_of(nid)[0]
				u["path"] = []
				if sim.civ != null and sim.civ.on():
					sim.civ.spill(u)   # one to a province: the rest of the way home is the nearest free land
	sim.military.mark_dirty()
	sim.map_changed.emit()


## Separate peace for a side member that is not the leader: it simply leaves the war.
func leave_war(w: Dictionary, nid: int) -> void:
	if nid == leader(w, nid):
		return
	w["attackers"].erase(nid)
	w["defenders"].erase(nid)
	touch_wars()
	for pid in range(1, sim.controller.size()):
		if sim.controller[pid] == nid and not at_war_with(nid, sim.nations.owner_of[pid]):
			sim.controller[pid] = sim.nations.owner_of[pid]
			sim.ctrl_ver += 1
		elif sim.nations.owner_of[pid] == nid and not at_war_with(nid, sim.controller[pid]):
			sim.controller[pid] = nid
			sim.ctrl_ver += 1


## HOI rule: a nation whose surrender progress reaches 80% always capitulates
## (full occupation is 100%, so a fully taken nation goes too and into exile).
func _check_capitulation() -> void:
	surrender.check_all()


func _capitulate(n: NationRegistry.Nation) -> void:
	var by_new := {}
	for pid in sim.provinces_of(n.id):
		var c := sim.controller[pid]
		if not by_new.has(c):
			by_new[c] = PackedInt32Array()
		by_new[c].append(pid)
	by_new = TidyBorders.tidy(sim, by_new, false)    # a fallen realm keeps nothing
	var takers := []
	for c in by_new:
		takers.append(sim.nation(c).name)
	sim.military.remove_units_of(n.id)
	for c in by_new:
		sim.nations.cause = "collapse"
		sim.nations.transfer(by_new[c], c)
		sim.ethnicity.record(n.id, int(c), "conquest")
	sim.notify("%s 무너졌습니다. 땅은 %s에게 넘어갔습니다" % [Simulation.jo(n.name, "가"), ", ".join(takers)], "world", [n.id] + by_new.keys(), n.capital, "collapse")
	for w in sim.wars.duplicate():
		if n.id in w["attackers"] or n.id in w["defenders"]:
			if leader(w, n.id) == n.id:
				_end_war(w)
			else:
				leave_war(w, n.id)
	for k in sim.alliances.keys():
		if k.begins_with("%d:" % n.id) or k.ends_with(":%d" % n.id):
			sim.alliances.erase(k)
	sim.politics.go_into_exile(n)


# ------------------------------------------------------------------ small realms
## A realm of a few provinces cannot win by weight. It lives by its harbour, by
## a strong friend, or by selling its young men to other people's wars.
const SMALL_MAX := 3


func is_small(n: NationRegistry.Nation) -> bool:
	return n != null and n.is_alive() and n.province_count <= SMALL_MAX


func is_protected(nid: int) -> bool:
	var n := sim.nation(nid)
	if n == null:
		return false
	for m in n.modifiers:
		if m.get("id") == "protected":
			return true
	return false


## Harbour dues of a small coastal realm at peace: more partners, more ships.
func entrepot_fee(n: NationRegistry.Nation) -> float:
	if not is_small(n) or is_at_war(n.id):
		return 0.0
	if not sim.map.get_province(n.capital).get("coastal", false):
		return 0.0
	var partners := sim.neighbor_nations(n.id).size()
	return 3.0 + minf(partners, 8) * 0.75


func protection_refusal(a: int, b: int) -> String:
	var na := sim.nation(a)
	var nb := sim.nation(b)
	if not is_small(na):
		return "땅이 %d곳 이하인 작은 나라만 청할 수 있습니다" % SMALL_MAX
	if nb == null or not nb.is_alive() or a == b:
		return "청할 상대가 없습니다"
	if at_war_with(a, b):
		return "전쟁 중입니다"
	if is_protected(a):
		return "이미 다른 나라의 보호를 받고 있습니다"
	var wards := 0
	for tr in sim.tributes:
		if int(tr["to"]) == b and tr.get("kind", "") == "protect":
			wards += 1
	if wards >= 2:
		return "저쪽은 이미 작은 나라 둘을 지키고 있습니다"
	if sim.military.strength(nb) < maxf(sim.military.strength(na) * 2.0, 8.0):
		return "저쪽이 우리를 지켜 줄 만큼 강하지 않습니다"
	var r := relation(a, b)
	if r < -10.0:
		return "관계가 -10 이상이어야 합니다 (지금 %d)" % int(r)
	return ""


## The small realm becomes the strong one's protected friend: an alliance that
## ignores the usual cap, and 15% of its taxes for 10 turns.
func ask_protection(a: int, b: int) -> void:
	var na := sim.nation(a)
	var nb := sim.nation(b)
	sim.alliances[sim.pair_key(a, b)] = true
	change_relation(a, b, 20.0)
	sim.tributes.append({"from": a, "to": b, "share": 0.15, "left": 10, "kind": "protect"})
	sim.add_modifier(na, {"id": "protected", "name": "%s의 보호" % nb.name, "turns": 10, "stats": {}})
	sim.notify("%s %s의 보호를 받기로 했습니다. 100년 동안 세금의 15%%를 바칩니다" % [Simulation.jo(na.name, "가"), nb.name], "diplomacy", [a, b])


func merc_refusal(a: int, b: int) -> String:
	var na := sim.nation(a)
	var nb := sim.nation(b)
	if not is_small(na):
		return "땅이 %d곳 이하인 작은 나라만 용병을 팝니다" % SMALL_MAX
	if nb == null or not nb.is_alive() or a == b:
		return "보낼 상대가 없습니다"
	if not is_at_war(b):
		return "저쪽이 전쟁 중이 아닙니다"
	if at_war_with(a, b):
		return "전쟁 중인 상대입니다"
	if is_at_war(a):
		return "우리가 전쟁 중이라 보낼 병사가 없습니다"
	for m in na.modifiers:
		if m.get("id") == "merc_cd":
			return "지난번 용병이 아직 돌아오지 않았습니다 (%s)" % sim.decades_text(int(m.get("turns", 0)))
	if na.manpower < 6.0:
		return "장정이 6 이상 있어야 합니다 (지금 %d)" % int(na.manpower)
	if relation(a, b) < -10.0:
		return "관계가 -10 이상이어야 합니다"
	return ""


func merc_pay(na: NationRegistry.Nation) -> float:
	return 15.0 + na.manpower * 0.5 * 2.0


## Half the able men go to fight in someone else's war for coin.
func send_mercenaries(a: int, b: int) -> float:
	var na := sim.nation(a)
	var nb := sim.nation(b)
	var men := na.manpower * 0.5
	var pay := merc_pay(na)
	na.manpower -= men
	nb.manpower += men
	na.gold += pay
	nb.gold -= pay * 0.5
	change_relation(a, b, 15.0)
	for e in at_war_with_list(b):
		change_relation(a, e, -8.0)
	sim.add_modifier(na, {"id": "merc_cd", "name": "용병이 나가 있음", "turns": 4, "stats": {}})
	sim.notify("%s %s에 용병 %d명분을 보내고 금 %d를 받았습니다" % [Simulation.jo(na.name, "가"), nb.name, int(men), int(pay)], "diplomacy", [a, b])
	return pay


## Union by treaty: two small neighbours that trust each other, under a common
## threat or bought with gold, become one realm, as the Greek leagues did. It is
## the one way a small realm can grow without a war.
func union_cost(na: NationRegistry.Nation, nb: NationRegistry.Nation) -> float:
	return 25.0 + nb.province_count * 20.0 + sim.total_pop(nb.id) * 0.01


## How likely the other side signs, 0..1, and the reasons, for the tooltip.
func union_odds(a: int, b: int) -> Array:
	var na := sim.nation(a)
	var nb := sim.nation(b)
	var why := []
	var p := (relation(a, b) - 40.0) / 100.0
	why.append("관계 %+d" % int(relation(a, b)))
	var threat := _common_threat(a, b)
	if threat != 0:
		p += 0.3
		why.append("%s 두려움" % sim.nation(threat).name)
	if sim.military.strength(na) > sim.military.strength(nb) * 1.5:
		p += 0.1
		why.append("우리 군이 더 강함")
	if nb.culture == na.culture:
		p += 0.15
		why.append("같은 문화")
	if nb.stability < 35.0:
		p += 0.1
		why.append("저쪽이 흔들림")
	return [clampf(p, 0.0, 0.95), why]


func _common_threat(a: int, b: int) -> int:
	var na := sim.nation(a)
	var nb := sim.nation(b)
	var both := maxf(sim.military.strength(na) + sim.military.strength(nb), 1.0)
	for o in sim.neighbor_nations(b):
		if o == a:
			continue
		var on := sim.nation(o)
		if on != null and sim.military.strength(on) > both * 2.0 and (relation(a, o) < 0.0 or relation(b, o) < 0.0):
			return o
	return 0


func union_refusal(a: int, b: int, ai := false) -> String:
	var na := sim.nation(a)
	var nb := sim.nation(b)
	if nb == null or not nb.is_alive() or a == b:
		return "합칠 상대가 없습니다"
	if not is_small(nb):
		return "땅이 %d곳 이하인 작은 나라와만 합칠 수 있습니다" % SMALL_MAX
	if na.province_count > 12:
		return "우리가 너무 커서 저쪽이 삼켜질까 두려워합니다"
	if not b in sim.neighbor_nations(a):
		return "국경이 맞닿아야 합니다"
	if is_at_war(a) or is_at_war(b):
		return "어느 쪽이든 전쟁 중이면 맺을 수 없습니다"
	if nb.id == sim.player:
		return "플레이어 나라는 합칠 수 없습니다"
	for m in na.modifiers:
		if m.get("id") == "union_cd":
			return "지난 연합 제안 뒤로 %s을 기다려야 합니다" % sim.decades_text(int(m.get("turns", 0)))
	if relation(a, b) < 40.0:
		return "관계가 40 이상이어야 합니다 (지금 %d)" % int(relation(a, b))
	if not ai and na.gold < union_cost(na, nb):
		return "금이 %d 필요합니다" % int(union_cost(na, nb))
	return ""


## Returns true when they signed. Either way the gold for the envoys is spent only on success;
## a refusal costs relation and a wait.
func propose_union(a: int, b: int) -> bool:
	var na := sim.nation(a)
	var nb := sim.nation(b)
	var odds: float = union_odds(a, b)[0]
	sim.add_modifier(na, {"id": "union_cd", "name": "연합 제안을 기다림", "turns": 3, "stats": {}})
	if sim.rng.randf() >= odds:
		change_relation(a, b, -10.0)
		sim.notify("%s %s의 연합 제안을 거절했습니다" % [Simulation.jo(nb.name, "가"), na.name], "diplomacy", [a, b])
		return false
	na.gold -= minf(union_cost(na, nb), maxf(na.gold, 0.0))
	var pids := PackedInt32Array(sim.provinces_of(b))
	sim.military.remove_units_of(b)
	for k in sim.alliances.keys():
		if k.begins_with("%d:" % b) or k.ends_with(":%d" % b):
			sim.alliances.erase(k)
	var keep := []
	for tr in sim.tributes:
		if int(tr["from"]) != b and int(tr["to"]) != b:
			keep.append(tr)
	sim.tributes = keep
	na.manpower += nb.manpower
	na.gold += maxf(nb.gold, 0.0)
	sim.nations.cause = "union"
	sim.nations.transfer(pids, a)
	sim.ethnicity.record(b, a, "union")
	nb.history.append({"turn": sim.turn, "year": sim.years_label(), "text": "%s 하나가 됨" % Simulation.jo(na.name, "와")})
	na.history.append({"turn": sim.turn, "year": sim.years_label(), "text": "%s 연합해 받아들임" % Simulation.jo(nb.name, "와")})
	sim.legacy.on_union(a)
	sim.add_modifier(na, {"id": "union_settling", "name": "연합 뒤 자리 잡는 중", "turns": 4, "stats": {"stability": -1.0}})
	sim.notify("%s %s 하나의 나라가 되었습니다. 지역 %d곳이 늘었습니다" % [Simulation.jo(na.name, "와"), Simulation.jo(nb.name, "가"), pids.size()], "world", [a, b], nb.capital, "union")
	return true


# ------------------------------------------------------------------ turn

func tribute_paid(nid: int) -> float:
	var t := 0.0
	for tr in sim.tributes:
		if int(tr["from"]) == nid:
			var n := sim.nation(nid)
			if n != null:
				t += float(n.last.get("tax", 0.0)) * float(tr["share"])
	return t


func _pay_tributes() -> void:
	var keep := []
	for tr in sim.tributes:
		var a := sim.nation(int(tr["from"]))
		var b := sim.nation(int(tr["to"]))
		if a == null or b == null or not a.is_alive() or not b.is_alive():
			continue
		var amt := maxf(0.0, float(a.last.get("tax", 0.0)) * float(tr["share"]))
		a.gold -= amt
		b.gold += amt
		tr["left"] = int(tr["left"]) - 1
		if int(tr["left"]) > 0:
			keep.append(tr)
	sim.tributes = keep


## What the player's neighbours are doing that opens a chance or a danger:
## a realm torn by civil war or revolution, one busy fighting elsewhere with its
## border thin, or a strong neighbour that hates us. One such word every few turns.
var _watch_cd := {}
var _watch_last := -10
var _watch_seen := {}


func watch_player() -> void:
	var me := sim.player_nation()
	if me == null or not me.is_alive() or sim.turn - _watch_last < 5:
		return
	var mine := sim.ai.strength_with_allies(me.id)
	var troubled := {}
	for l in sim.log_lines:
		if int(l.get("turn", -1)) == sim.turn and String(l.get("tag", "")) in ["civil_war", "revolution", "coup", "collapse"]:
			for a in l.get("about", []):
				troubled[int(a)] = String(l["tag"])
	var best := {}
	for k in sim.neighbor_nations(me.id).keys():
		var o := sim.nation(int(k))
		if o == null or not o.is_alive() or int(_watch_cd.get(o.id, -99)) > sim.turn:
			continue
		var theirs := sim.ai.strength_with_allies(o.id)
		var ratio := mine / maxf(theirs, 0.1)
		var free := can_declare(me.id, o.id) == ""
		var pick := {}
		if free and troubled.has(o.id) and ratio > 0.7:
			pick = {"w": 3.0, "tag": "opportunity", "text": "%s %s 흔들립니다. 군대가 둘로 갈라진 지금이 칠 때일지 모릅니다 (우리 힘 %.1f배)" % [Simulation.jo(o.name, "가"),
				{"civil_war": "내전으로", "revolution": "혁명으로", "coup": "쿠데타로", "collapse": "무너지며"}[troubled[o.id]], ratio]}
		elif free and is_at_war(o.id) and ratio > 1.1 and relation(me.id, o.id) < 20.0:
			var foes := at_war_with_list(o.id)
			var foe := sim.nation(int(foes[0])) if not foes.is_empty() else null
			# One heads-up per war: the same pair is not news the second time.
			var wkey := "%d-%d" % [o.id, foe.id if foe != null else -1]
			if _watch_seen.has(wkey):
				continue
			pick = {"key": wkey, "w": 2.0, "tag": "opportunity", "text": "%s %s 싸우느라 우리 쪽 국경이 비었습니다. 지금 선전포고하면 두 곳에서 싸우게 됩니다 (우리 힘 %.1f배)" % [Simulation.jo(o.name, "는"), Simulation.jo(foe.name if foe != null else "다른 나라", "와"), ratio]}
		elif not at_war_with(me.id, o.id) and ratio < 0.67 and relation(me.id, o.id) < -20.0:
			pick = {"w": 1.5, "tag": "threat", "text": "%s 군대가 우리보다 %.1f배 강하고, 우리를 적대합니다. 동맹을 찾거나 국경에 성벽을 쌓을 때입니다" % [o.name + "의", 1.0 / maxf(ratio, 0.01)]}
		if not pick.is_empty() and float(pick["w"]) > float(best.get("w", 0.0)):
			pick["nid"] = o.id
			best = pick
	if best.is_empty():
		return
	var o := sim.nation(int(best["nid"]))
	_watch_cd[o.id] = sim.turn + 8
	_watch_last = sim.turn
	if best.has("key"):
		_watch_seen[best["key"]] = true
	sim.notify(best["text"], "diplomacy", [me.id, o.id], o.capital, best["tag"])


## Real time: a beaten nation gives up without waiting for the ten-year step.
func monthly() -> void:
	_check_capitulation()


func process_turn() -> void:
	_check_capitulation()
	_pay_tributes()
	var at_war := {}
	for w in sim.wars:
		for nid in w["attackers"] + w["defenders"]:
			at_war[nid] = true
	for n in sim.alive_nations():
		if at_war.has(n.id):
			var mult := 1.0 + sim.stat(n, "war_exhaustion")
			n.war_exhaustion = minf(100.0, n.war_exhaustion + 1.5 * mult)
		else:
			n.war_exhaustion = maxf(0.0, n.war_exhaustion - 4.0)
	# Relations drift back toward their natural level.
	for k in sim.relations.keys():
		var parts: PackedStringArray = k.split(":")
		var a := sim.nation(int(parts[0]))
		var b := sim.nation(int(parts[1]))
		if a == null or b == null or not a.is_alive() or not b.is_alive():
			sim.relations.erase(k)
			continue
		var target := -60.0 if at_war_with(a.id, b.id) else base_relation(a, b)
		if allied(a.id, b.id):
			target += 30.0
		sim.relations[k] = float(sim.relations[k]) + (target - float(sim.relations[k])) * 0.08
	# Alliances fall apart when relations sour.
	for k in sim.alliances.keys():
		var parts2: PackedStringArray = k.split(":")
		var a2 := int(parts2[0])
		var b2 := int(parts2[1])
		var na := sim.nation(a2)
		var nb := sim.nation(b2)
		if na == null or nb == null or not na.is_alive() or not nb.is_alive():
			sim.alliances.erase(k)
		elif relation(a2, b2) < -10.0:
			break_alliance(a2, b2)
	# Wars that nobody fights any more (a leader vanished) end.
	for w in sim.wars.duplicate():
		var la := sim.nation(int(w["attackers"][0]))
		var ld := sim.nation(int(w["defenders"][0]))
		if la == null or ld == null or not la.is_alive() or not ld.is_alive():
			_end_war(w)
	for k in sim.truces.keys():
		if int(sim.truces[k]) <= sim.turn:
			sim.truces.erase(k)
