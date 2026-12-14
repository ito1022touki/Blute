class_name AI
extends RefCounted
## Computer players. Simple, readable rules, good enough to make the world move:
## answer crises, make peace when it pays, attack weaker neighbours with a claim,
## build, settle, recruit and march armies at the nearest enemy.

var sim: Simulation


func _init(s: Simulation) -> void:
	sim = s


func plan(n: NationRegistry.Nation) -> void:
	if not n.is_alive():
		return
	_crisis(n)
	_peace(n)
	_war(n)
	_alliances(n)
	_settle(n)
	_build(n)
	_recruit(n)
	if sim.era_rule("war_mode") == "units":
		_move_units(n)
	else:
		_front_orders(n)


# ------------------------------------------------------------------ choices used by other systems

func pick_tech(n: NationRegistry.Nation, opts: Array) -> String:
	var at_war := sim.diplomacy.is_at_war(n.id)
	var best := ""
	var bw := -1.0
	for tid in opts:
		var t := sim.rules.tech(tid)
		var stats: Dictionary = t.get("stats", {})
		var w := 100.0 / maxf(float(t.get("cost", 100)), 1.0)
		if stats.has("combat") and at_war:
			w *= 2.0
		if stats.has("tax") or stats.has("research"):
			w *= 1.4
		w *= sim.rng.randf_range(0.7, 1.3)
		if w > bw:
			bw = w
			best = tid
	return best


func pick_route_node(n: NationRegistry.Nation) -> void:
	var nodes: Array = sim.politics.available_nodes(n)
	if nodes.is_empty():
		return
	var best: Dictionary = nodes[0]
	var bw := -1.0
	for node in nodes:
		var w := float(node.get("ai_weight", 1.0)) * sim.rng.randf_range(0.5, 1.5)
		var to: String = str(node.get("effects", {}).get("set_gov", ""))
		if to != "":
			# changing the system only when that side is already strong
			var target: String = n.previous_gov if to == "previous" else to
			if float(n.support.get(target, 0.0)) < 30.0:
				w *= 0.1
		if w > bw:
			bw = w
			best = node
	sim.politics.start_node(n, best["id"])


func strength_with_allies(nid: int) -> float:
	var n := sim.nation(nid)
	var s := sim.military.strength(n)
	for a in sim.diplomacy.allies_of(nid):
		var an := sim.nation(a)
		if an != null and an.is_alive():
			s += sim.military.strength(an) * 0.5
	return s


# ------------------------------------------------------------------ politics

func _crisis(n: NationRegistry.Nation) -> void:
	if n.response_cooldown > 0:
		return
	var r: Dictionary = sim.politics.risks(n)
	var worst := ""
	var wv := 0.0
	for k in r:
		if float(r[k]) > wv:
			wv = float(r[k])
			worst = k
	if wv < 55.0:
		return
	var choices: Array = []
	match worst:
		Politics.REVOLUTION:
			choices = ["reform", "concede", "repress", "foreign_aid", "propaganda"]
		Politics.COUP:
			choices = ["pay_army", "reform"]
		Politics.CIVIL_WAR:
			choices = ["reform", "concede", "propaganda", "foreign_aid"]
	for c in choices:
		if sim.politics.can_respond(n, c) == "" and n.gold - sim.politics.response_cost(n, c) > 5.0:
			sim.politics.respond(n, c)
			return


# ------------------------------------------------------------------ diplomacy

func _peace(n: NationRegistry.Nation) -> void:
	for w in sim.diplomacy.wars_of(n.id):
		if sim.diplomacy.leader(w, n.id) != n.id:
			continue
		var other: int = int(w["defenders"][0]) if sim.diplomacy.side_of(w, n.id) == "a" else int(w["attackers"][0])
		var ws := sim.diplomacy.warscore_for(w, n.id)
		var length := sim.turn - int(w["start"])
		var terms := ""
		if ws >= 35.0 or (ws >= 20.0 and length >= 6):
			terms = "demand"
		elif ws <= -45.0 or (ws < -15.0 and n.war_exhaustion > 60.0):
			terms = "concede"
		elif length >= 8 and absf(ws) < 15.0 and sim.rng.randf() < 0.3:
			terms = "white"
		if terms == "":
			continue
		if terms == "demand" and length < 10 and sim.diplomacy.demand_provinces(w, n.id).is_empty():
			continue   # nothing taken yet: keep fighting for a while
		if other == sim.player:
			_offer_player(w, n.id, terms)
		elif sim.diplomacy.peace_acceptable(w, n.id, terms):
			sim.diplomacy.make_peace(w, n.id, terms)
			return


func _offer_player(w: Dictionary, from: int, terms: String) -> void:
	for o in sim.pending_peace:
		if int(o["war"]) == int(w["id"]):
			return
	var offer := {"war": w["id"], "from": from, "terms": terms, "turn": sim.turn,
		"provinces": sim.diplomacy.demand_provinces(w, from if terms == "demand" else sim.player).size() if terms != "white" else 0}
	sim.pending_peace.append(offer)
	sim.peace_offered.emit(offer)


func _war(n: NationRegistry.Nation) -> void:
	if sim.diplomacy.is_at_war(n.id) or n.stability < 35.0 or n.gold < 0.0 or n.war_exhaustion > 30.0:
		return
	var chance := 0.12 if sim.era == "ancient" else 0.03
	if sim.rng.randf() > chance:
		return
	var mine := strength_with_allies(n.id)
	var best := 0
	var best_score := 0.0
	for o in sim.neighbor_nations(n.id):
		if sim.diplomacy.can_declare(n.id, o) != "":
			continue
		if o == sim.player and sim.turn < 2:
			continue
		var theirs := strength_with_allies(o)
		var ratio := mine / maxf(theirs, 0.1)
		var rel := sim.diplomacy.relation(n.id, o)
		var score := ratio
		if n.claims.has(o):
			score *= 1.6
		if rel > 0.0:
			score *= 0.4
		elif rel < -30.0:
			score *= 1.3
		if ratio > 1.5 and score > best_score:
			best_score = score
			best = o
	if best != 0 and (n.claims.has(best) or sim.diplomacy.relation(n.id, best) < -25.0 or sim.rng.randf() < 0.2):
		sim.diplomacy.declare_war(n.id, best)


func _alliances(n: NationRegistry.Nation) -> void:
	if sim.rng.randf() > 0.1 or sim.diplomacy.allies_of(n.id).size() >= Diplomacy.MAX_ALLIANCES:
		return
	for o in sim.neighbor_nations(n.id):
		if o == sim.player:
			continue
		if sim.diplomacy.alliance_refusal(n.id, o) == "" and sim.diplomacy.alliance_refusal(o, n.id) == "":
			sim.diplomacy.make_alliance(n.id, o)
			return


# ------------------------------------------------------------------ economy

func _settle(n: NationRegistry.Nation) -> void:
	if sim.era != "ancient" or n.gold < 35.0:
		return
	var best := 0
	var bv := 0.0
	var seen := {}
	for pid in sim.provinces_of(n.id):
		for q in sim.neighbors_of(pid):
			if seen.has(q) or sim.nations.owner_of[q] != 0 or sim.build_item[q] != -1:
				continue
			seen[q] = true
			var v := sim.pop_cap[q] + sim.pop[q] * 2.0
			if v > bv:
				bv = v
				best = q
	if best != 0 and sim.economy.can_settle(n, best) == "":
		sim.economy.settle(n, best)


const BUILD_ORDER := ["farm", "market", "library", "harbor", "temple", "barracks", "walls", "aqueduct", "road",
	"factory", "rail", "university", "fortress"]


func _build(n: NationRegistry.Nation) -> void:
	var reserve := 30.0 + n.province_count * 0.5
	if n.gold < reserve:
		return
	var max_builds := maxi(1, n.province_count / 8)
	var built := 0
	var provs := Array(sim.provinces_of(n.id))
	provs.sort_custom(func(a, b): return sim.pop[a] > sim.pop[b])
	for pid in provs:
		if built >= max_builds or n.gold < reserve:
			return
		if sim.build_item[pid] != -1 or sim.controller[pid] != n.id:
			continue
		for bid in BUILD_ORDER:
			if bid == "walls" and not _is_border(n.id, pid) and pid != n.capital:
				continue
			if bid == "temple" and n.stability > 55.0:
				continue
			if bid in ["road", "barracks"] and sim.rng.randf() < 0.5:
				continue
			if sim.economy.can_build(n, pid, bid) == "":
				sim.economy.build(n, pid, bid)
				built += 1
				break


func _is_border(nid: int, pid: int) -> bool:
	for q in sim.neighbors_of(pid):
		var o := sim.nations.owner_of[q]
		if o != 0 and o != nid:
			return true
	return false


func army_target(n: NationRegistry.Nation) -> float:
	var pk := sim.total_pop(n.id)
	var t := clampf(2.0 + sqrt(pk) / 12.0, 2.0, 30.0)
	if sim.era == "modern":
		t = clampf(sqrt(pk) / 6.0, 2.0, 120.0)
	if sim.diplomacy.is_at_war(n.id):
		t *= 1.5
	return t


func _recruit(n: NationRegistry.Nation) -> void:
	var target := army_target(n)
	if sim.era_rule("war_mode") == "fronts":
		var queued := 0
		for r in sim.recruit_queue:
			if int(r["n"]) == n.id:
				queued += 1
		if n.divisions + queued < target and n.gold > 15.0 and float(n.last.get("net", 0.0)) > 0.5:
			sim.military.recruit(n, n.capital, -1)
		return
	var have := sim.military.units_of(n.id).size()
	for r in sim.recruit_queue:
		if int(r["n"]) == n.id:
			have += 1
	if have >= target or float(n.last.get("net", 0.0)) < 1.0:
		return
	var types := sim.military.best_unit_types(n)
	if types.is_empty():
		return
	# alternate attackers and defenders, add siege engines in long wars
	var pick: int = types[sim.rng.randi() % types.size()]
	var best_att: int = types[0]
	for t in types:
		var d: Dictionary = sim.rules.units[t]
		if not d.has("siege") and float(d["attack"]) > float(sim.rules.units[best_att]["attack"]):
			best_att = t
	if sim.rng.randf() < 0.6:
		pick = best_att
	var where := n.capital
	if sim.nations.owner_of[where] != n.id or sim.controller[where] != n.id:
		for pid in sim.provinces_of(n.id):
			if sim.controller[pid] == n.id:
				where = pid
				break
	sim.military.recruit(n, where, pick)


# ------------------------------------------------------------------ armies

## Multi-source BFS from every province the nation wants to reach; units then walk downhill.
func _distance_field(nid: int, targets: Array, max_steps := 30) -> Dictionary:
	var dist := {}
	var queue := []
	for t in targets:
		dist[t] = 0
		queue.append(t)
	var n := sim.nation(nid)
	var sea := n != null and n.techs.has("sailing")
	while not queue.is_empty():
		var p: int = queue.pop_front()
		var d: int = dist[p]
		if d >= max_steps:
			continue
		var nb: Array = sim.neighbors_of(p)
		if sea and sim.sea_links.has(p):
			nb = nb + sim.sea_links[p]
		for q in nb:
			if dist.has(q) or not sim.military.passable(nid, q):
				continue
			dist[q] = d + 1
			queue.append(q)
	return dist


func _move_units(n: NationRegistry.Nation) -> void:
	var units := sim.military.units_of(n.id)
	if units.is_empty():
		return
	var enemies := sim.diplomacy.at_war_with_list(n.id)
	var targets := []
	if not enemies.is_empty():
		# our own occupied land and enemy units inside our borders first, then enemy land
		for pid in sim.provinces_of(n.id):
			if sim.controller[pid] in enemies:
				targets.append(pid)
		for u in sim.units:
			if int(u["n"]) in enemies and sim.nations.owner_of[int(u["p"])] == n.id:
				targets.append(int(u["p"]))
		if targets.is_empty():
			for e in enemies:
				for pid in sim.provinces_of(e):
					if sim.controller[pid] in enemies:
						targets.append(pid)
	else:
		for u in units:
			if sim.nations.owner_of[int(u["p"])] != n.id:
				targets = [n.capital]
				break
	if targets.is_empty():
		return
	var dist := _distance_field(n.id, targets)
	var defenders_left := 1 if not enemies.is_empty() else 0
	for u in units:
		if not (u["path"] as Array).is_empty():
			continue
		var p := int(u["p"])
		if defenders_left > 0 and p == n.capital:
			defenders_left -= 1
			continue
		if float(u["hp"]) < 40.0 and sim.controller[p] == n.id:
			continue
		if not dist.has(p):
			continue
		var path := []
		var cur := p
		for i in 4:
			var best := -1
			var bd: int = dist.get(cur, 999)
			var nb: Array = sim.military.step_targets(n.id, cur)
			for q in nb:
				if dist.has(q) and int(dist[q]) < bd:
					bd = int(dist[q])
					best = q
			if best == -1:
				break
			path.append(best)
			cur = best
			if bd == 0:
				break
		u["path"] = path


func _front_orders(n: NationRegistry.Nation) -> void:
	var enemies := sim.diplomacy.at_war_with_list(n.id)
	if enemies.is_empty():
		n.focus_target = 0
		n.stance = "balanced"
		return
	var mine := sim.military.strength(n)
	var weakest := 0
	var ws := INF
	var total := 0.0
	for e in enemies:
		var en := sim.nation(e)
		if en == null or not en.is_alive():
			continue
		var s := sim.military.strength(en)
		total += s
		if s < ws:
			ws = s
			weakest = e
	n.focus_target = weakest
	var ratio := mine / maxf(total, 0.1)
	n.stance = "offensive" if ratio > 1.3 else ("defensive" if ratio < 0.75 else "balanced")
