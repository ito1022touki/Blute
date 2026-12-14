class_name Military
extends RefCounted
## Armies. Ancient era: units moved by hand between provinces, battles and sieges.
## Modern era: each nation has a pool of divisions that push along every front.

var sim: Simulation
var _at := {}            ## province id -> Array of unit dicts (rebuilt when dirty)
var _at_dirty := true


func _init(s: Simulation) -> void:
	sim = s


# ------------------------------------------------------------------ helpers

func unit_def(u: Dictionary) -> Dictionary:
	return sim.rules.units[int(u["t"])]


func mark_dirty() -> void:
	_at_dirty = true


func units_at(pid: int) -> Array:
	if _at_dirty:
		_at.clear()
		for u in sim.units:
			var p := int(u["p"])
			if not _at.has(p):
				_at[p] = []
			_at[p].append(u)
		_at_dirty = false
	return _at.get(pid, [])


func units_of(nid: int) -> Array:
	var out := []
	for u in sim.units:
		if int(u["n"]) == nid:
			out.append(u)
	return out


func find_unit(uid: int) -> Dictionary:
	for u in sim.units:
		if int(u["id"]) == uid:
			return u
	return {}


func strength(n: NationRegistry.Nation) -> float:
	if sim.era_rule("war_mode") == "fronts":
		return n.divisions * (1.0 + sim.stat(n, "combat"))
	var s := 0.0
	for u in sim.units:
		if int(u["n"]) == n.id:
			var d := unit_def(u)
			s += (float(d["attack"]) + float(d["defense"])) * 0.5 * float(u["hp"]) / 100.0
	return s * (1.0 + sim.stat(n, "combat"))


func upkeep(n: NationRegistry.Nation) -> float:
	var mult := 1.0 + sim.stat(n, "upkeep")
	if sim.era_rule("war_mode") == "fronts":
		return n.divisions * float(sim.rules.division["upkeep"]) * mult
	var total := 0.0
	for u in sim.units:
		if int(u["n"]) == n.id:
			total += float(unit_def(u)["upkeep"])
	return total * mult


func best_unit_types(n: NationRegistry.Nation) -> Array:
	var out := []
	for i in sim.rules.units.size():
		var d: Dictionary = sim.rules.units[i]
		if d.get("era") != "ancient":
			continue
		if d.has("requires_tech") and not n.techs.has(d["requires_tech"]):
			continue
		out.append(i)
	return out


func _new_unit(nid: int, t: int, pid: int) -> Dictionary:
	var u := {"id": sim.next_unit_id, "n": nid, "t": t, "p": pid, "hp": 100.0, "mv": 0.0, "path": []}
	sim.next_unit_id += 1
	sim.units.append(u)
	_at_dirty = true
	return u


func spawn_units(n: NationRegistry.Nation, count: int) -> void:
	if count <= 0 or not n.is_alive():
		return
	if sim.era_rule("war_mode") == "fronts":
		n.divisions += count * 2.0
		return
	var types := best_unit_types(n)
	if types.is_empty():
		return
	var pid := n.capital if sim.nations.owner_of[n.capital] == n.id else sim.provinces_of(n.id)[0]
	for i in count:
		# strongest available, alternating with the best defender
		var best: int = types[0]
		for t in types:
			var d: Dictionary = sim.rules.units[t]
			var bd: Dictionary = sim.rules.units[best]
			var score := float(d["attack"]) + float(d["defense"]) if i % 2 == 0 else float(d["defense"])
			var bscore := float(bd["attack"]) + float(bd["defense"]) if i % 2 == 0 else float(bd["defense"])
			if score > bscore and not d.has("siege"):
				best = t
		_new_unit(n.id, best, pid)
	sim.units_changed.emit()


func spawn_starting_armies() -> void:
	for n in sim.alive_nations():
		var count := clampi(1 + n.province_count / 8, 1, 12)
		var types := best_unit_types(n)
		for i in count:
			var t: int = types[i % mini(types.size(), 2)]
			_new_unit(n.id, t, n.capital)


func spawn_starting_divisions() -> void:
	for n in sim.alive_nations():
		n.divisions = clampf(sqrt(sim.total_pop(n.id)) / 7.0, 2.0, 80.0)


func desertion(n: NationRegistry.Nation) -> void:
	if sim.era_rule("war_mode") == "fronts":
		n.divisions *= 0.96
		return
	for u in sim.units:
		if int(u["n"]) == n.id:
			u["hp"] = float(u["hp"]) - 8.0
	_remove_dead()


func _remove_dead() -> void:
	var keep := []
	for u in sim.units:
		if float(u["hp"]) > 5.0:
			keep.append(u)
	if keep.size() != sim.units.size():
		sim.units = keep
		_at_dirty = true


func remove_units_of(nid: int) -> void:
	var keep := []
	for u in sim.units:
		if int(u["n"]) != nid:
			keep.append(u)
	sim.units = keep
	_at_dirty = true


# ------------------------------------------------------------------ recruiting

func recruit_cost(n: NationRegistry.Nation, t: int) -> Dictionary:
	if t < 0:
		var d: Dictionary = sim.rules.division
		return {"gold": float(d["cost_gold"]), "production": float(d["cost_prod"]), "manpower": float(d["manpower"])}
	var u: Dictionary = sim.rules.units[t]
	return {"gold": float(u["cost_gold"]), "production": float(u["cost_prod"]), "manpower": float(u["manpower"])}


func can_recruit(n: NationRegistry.Nation, pid: int, t: int) -> String:
	if t >= 0:
		if sim.era_rule("war_mode") != "units":
			return "이 시대에는 사단을 편성합니다"
		var d: Dictionary = sim.rules.units[t]
		if d.has("requires_tech") and not n.techs.has(d["requires_tech"]):
			return "%s 연구가 필요합니다" % sim.rules.tech(d["requires_tech"]).get("name", "")
		if sim.nations.owner_of[pid] != n.id or sim.controller[pid] != n.id:
			return "내 땅에서만 모집할 수 있습니다"
	var c := recruit_cost(n, t)
	if n.gold < c["gold"] or n.production < c["production"] or n.manpower < c["manpower"]:
		return "금 %d, 생산 %d, 인력 %d가 필요합니다" % [int(c["gold"]), int(c["production"]), int(c["manpower"])]
	return ""


func recruit(n: NationRegistry.Nation, pid: int, t: int) -> bool:
	if can_recruit(n, pid, t) != "":
		return false
	var c := recruit_cost(n, t)
	n.gold -= c["gold"]
	n.production -= c["production"]
	n.manpower -= c["manpower"]
	var left := 1 if t >= 0 else 2
	sim.recruit_queue.append({"n": n.id, "p": pid, "t": t, "left": left})
	return true


func process_recruits() -> void:
	var keep := []
	for r in sim.recruit_queue:
		r["left"] = int(r["left"]) - 1
		if int(r["left"]) > 0:
			keep.append(r)
			continue
		var n := sim.nation(int(r["n"]))
		if n == null or not n.is_alive():
			continue
		if int(r["t"]) < 0:
			n.divisions += 1.0
			continue
		var pid := int(r["p"])
		if sim.nations.owner_of[pid] != n.id or sim.controller[pid] != n.id:
			pid = n.capital
		_new_unit(n.id, int(r["t"]), pid)
	sim.recruit_queue = keep
	sim.units_changed.emit()


# ------------------------------------------------------------------ movement

## Can this nation's army enter the province?
func passable(nid: int, pid: int) -> bool:
	var o := sim.nations.owner_of[pid]
	var c := sim.controller[pid]
	if o == 0 or o == nid or c == nid:
		return true
	if sim.diplomacy.allied(nid, o) or sim.diplomacy.at_war_with(nid, o) or sim.diplomacy.at_war_with(nid, c):
		return true
	return false


func move_cost(nid: int, from: int, to: int) -> float:
	if not (to in sim.neighbors_of(from)):
		return 99.0  # sea crossing: uses the whole turn
	var t := sim.economy.province_terrain(to)
	var c := float(t.get("move", 1))
	if sim.has_building(to, "road") and sim.controller[to] == nid:
		c -= 1.0
	return maxf(c, 1.0)


func step_targets(nid: int, pid: int) -> Array:
	var out: Array = sim.neighbors_of(pid).duplicate()
	var n := sim.nation(nid)
	if n != null and n.techs.has("sailing") and sim.sea_links.has(pid):
		out.append_array(sim.sea_links[pid])
	return out


## Cheapest path (Dijkstra) from a unit's province to target, or [] if none.
func find_path(nid: int, from: int, target: int, max_nodes := 2500) -> Array:
	if from == target or not passable(nid, target):
		return []
	var dist := {from: 0.0}
	var prev := {}
	var open := [[0.0, from]]
	var visited := 0
	while not open.is_empty():
		# small open lists: linear pop of the minimum is fine
		var bi := 0
		for i in open.size():
			if open[i][0] < open[bi][0]:
				bi = i
		var cur: Array = open[bi]
		open.remove_at(bi)
		var p := int(cur[1])
		if p == target:
			break
		visited += 1
		if visited > max_nodes:
			return []
		for q in step_targets(nid, p):
			if not passable(nid, q):
				continue
			var c := move_cost(nid, p, q)
			if c >= 99.0:
				c = 4.0
			var nd: float = cur[0] + c
			if nd < float(dist.get(q, INF)):
				dist[q] = nd
				prev[q] = p
				open.append([nd, q])
	if not prev.has(target):
		return []
	var path := []
	var at := target
	while at != from:
		path.push_front(at)
		at = int(prev[at])
	return path


func order_move(uid: int, target: int) -> bool:
	var u := find_unit(uid)
	if u.is_empty():
		return false
	var path := find_path(int(u["n"]), int(u["p"]), target)
	u["path"] = path
	return not path.is_empty()


func resolve_movement() -> void:
	if sim.era_rule("war_mode") == "fronts":
		resolve_fronts()
		return
	# refill moves
	for u in sim.units:
		var d := unit_def(u)
		var extra := 1.0 if sim.nation(int(u["n"])) and sim.nation(int(u["n"])).techs.has("logistics") else 0.0
		u["mv"] = float(d["moves"]) + extra
	var order := sim.units.duplicate()
	_shuffle(order)
	for u in order:
		if float(u["hp"]) <= 5.0:
			continue
		_advance(u)
	_remove_dead()
	_heal()
	sim.units_changed.emit()


func _advance(u: Dictionary) -> void:
	var nid := int(u["n"])
	var full: float = float(unit_def(u)["moves"])
	while not (u["path"] as Array).is_empty() and float(u["mv"]) > 0.0:
		var nxt := int(u["path"][0])
		var cur := int(u["p"])
		if not passable(nid, nxt) or not (nxt in step_targets(nid, cur)):
			u["path"] = []
			return
		var cost := move_cost(nid, cur, nxt)
		if cost >= 99.0:
			if float(u["mv"]) < full:
				return
			cost = float(u["mv"])
		elif float(u["mv"]) < cost and float(u["mv"]) < full:
			return
		var enemies := enemy_units_at(nid, nxt)
		if not enemies.is_empty():
			# everyone standing here and heading the same way attacks together
			var group := [u]
			for v in units_at(cur):
				if v != u and int(v["n"]) == nid and float(v["mv"]) > 0.0 and float(v["hp"]) > 5.0 \
						and not (v["path"] as Array).is_empty() and int(v["path"][0]) == nxt:
					group.append(v)
			var won := battle(group, nxt, enemies)
			for v in group:
				v["mv"] = 0.0
				if not won:
					v["path"] = []
			if not won:
				return
			for v in group:
				if v != u and float(v["hp"]) > 5.0:
					_enter(v, nxt)
					(v["path"] as Array).pop_front()
		_enter(u, nxt)
		u["mv"] = float(u["mv"]) - cost
		(u["path"] as Array).pop_front()
		if _must_stop_for_siege(nid, nxt):
			u["mv"] = 0.0
			return


func _enter(u: Dictionary, pid: int) -> void:
	u["p"] = pid
	_at_dirty = true
	var nid := int(u["n"])
	var o := sim.nations.owner_of[pid]
	var c := sim.controller[pid]
	if o == 0:
		return
	if sim.diplomacy.at_war_with(nid, c) and not sim.has_building(pid, "walls"):
		capture(pid, nid)
	elif c != o and (o == nid or sim.diplomacy.allied(nid, o)) and sim.diplomacy.at_war_with(nid, c):
		capture(pid, nid)


func _must_stop_for_siege(nid: int, pid: int) -> bool:
	return sim.has_building(pid, "walls") and sim.diplomacy.at_war_with(nid, sim.controller[pid])


func enemy_units_at(nid: int, pid: int) -> Array:
	var out := []
	for v in units_at(pid):
		if sim.diplomacy.at_war_with(nid, int(v["n"])):
			out.append(v)
	return out


## Province changes hands in war. If it belongs to the capturer's side it is liberated.
func capture(pid: int, nid: int) -> void:
	var o := sim.nations.owner_of[pid]
	var new_c := nid
	if o == nid or sim.diplomacy.allied(nid, o):
		new_c = o
	var prev := sim.controller[pid]
	if prev == new_c:
		return
	sim.controller[pid] = new_c
	sim.siege[pid] = 0
	var on := sim.nation(o)
	if on != null and pid == on.capital and new_c != o:
		on.war_exhaustion = minf(100.0, on.war_exhaustion + 10.0)
		on.stability = maxf(0.0, on.stability - 5.0)
	sim.diplomacy.on_capture(pid, prev, new_c)
	sim.cities.on_capture(pid, prev, new_c)
	sim.map_changed.emit()


func battle(attackers: Array, pid: int, defenders: Array) -> bool:
	var an := sim.nation(int(attackers[0]["n"]))
	var dn := sim.nation(int(defenders[0]["n"]))
	var anti_cav := false
	for v in defenders:
		if unit_def(v).has("anti_cavalry"):
			anti_cav = true
	var a_pow := 0.0
	for a in attackers:
		var ad := unit_def(a)
		var p := float(ad["attack"]) * float(a["hp"]) / 100.0
		if ad.get("cavalry", false) and anti_cav:
			p *= 0.7
		a_pow += p
	a_pow *= (1.0 + sim.stat(an, "combat")) * sim.rng.randf_range(0.85, 1.15)
	var t := sim.economy.province_terrain(pid)
	var d_mult := float(t.get("defense", 1.0)) * (1.0 + sim.stat(dn, "combat") + sim.stat(dn, "defense"))
	if sim.controller[pid] == dn.id or sim.diplomacy.allied(dn.id, sim.controller[pid]):
		d_mult *= 1.0 + sim.building_stat(pid, "defense")
	var d_pow := 0.0
	for v in defenders:
		d_pow += float(unit_def(v)["defense"]) * float(v["hp"]) / 100.0
	d_pow *= d_mult * sim.rng.randf_range(0.85, 1.15)
	var ratio := a_pow / maxf(d_pow, 0.01)
	var dmg_def := clampf(30.0 * ratio, 6.0, 80.0)
	var dmg_att := clampf(30.0 / ratio, 6.0, 80.0)
	for a in attackers:
		a["hp"] = float(a["hp"]) - dmg_att
	for v in defenders:
		v["hp"] = float(v["hp"]) - dmg_def
	var won := ratio > 1.0
	_battle_result(an, dn, won)
	if won:
		for v in defenders:
			_retreat(v)
	_remove_dead()
	var name: String = sim.map.get_province(pid).get("name", "")
	sim.notify("%s 전투: %s %s" % [name, an.name, "승리" if won else "패배"], "battle", [an.id, dn.id], pid, "battle")
	return won


func _battle_result(winner_side: NationRegistry.Nation, loser_side: NationRegistry.Nation, att_won: bool) -> void:
	var w := winner_side if att_won else loser_side
	var l := loser_side if att_won else winner_side
	w.last["battles"] = int(w.last.get("battles", 0)) + 1
	l.last["battles"] = int(l.last.get("battles", 0)) - 1
	w.discontent = maxf(0.0, w.discontent - 2.0)
	l.discontent = minf(100.0, l.discontent + 3.0)
	l.war_exhaustion = minf(100.0, l.war_exhaustion + 2.0)
	sim.diplomacy.add_battle_score(w.id, l.id, 3.0)


func _retreat(v: Dictionary) -> void:
	var nid := int(v["n"])
	var options := []
	for q in sim.neighbors_of(int(v["p"])):
		var c := sim.controller[q]
		if (c == nid or sim.diplomacy.allied(nid, c)) and enemy_units_at(nid, q).is_empty():
			options.append(q)
	if options.is_empty() or float(v["hp"]) < 15.0:
		v["hp"] = 0.0
		return
	v["p"] = options[sim.rng.randi() % options.size()]
	v["path"] = []
	_at_dirty = true


func _heal() -> void:
	for u in sim.units:
		var c := sim.controller[int(u["p"])]
		var nid := int(u["n"])
		var amt := 15.0 if c == nid or sim.diplomacy.allied(nid, c) else 4.0
		u["hp"] = minf(100.0, float(u["hp"]) + amt)


func resolve_sieges() -> void:
	if sim.era_rule("war_mode") != "units":
		return
	var besieged := {}
	for u in sim.units:
		var pid := int(u["p"])
		var nid := int(u["n"])
		var c := sim.controller[pid]
		if c == 0 or c == nid or not sim.diplomacy.at_war_with(nid, c):
			continue
		if not enemy_units_at(nid, pid).is_empty():
			continue
		var bonus := 1 + int(unit_def(u).get("siege", 0))
		besieged[pid] = maxi(int(besieged.get(pid, 0)), bonus)
		if not besieged.has(-pid):
			besieged[-pid] = nid
	for pid in besieged:
		if pid < 0:
			continue
		sim.siege[pid] += int(besieged[pid])
		var need := 2 + int(sim.building_stat(pid, "siege"))
		if not sim.has_building(pid, "walls") or sim.siege[pid] >= need:
			capture(pid, int(besieged[-pid]))
	for pid in range(1, sim.siege.size()):
		if sim.siege[pid] > 0 and not besieged.has(pid):
			sim.siege[pid] = 0


# ------------------------------------------------------------------ fronts (modern)

## Every border between enemies is a front. Divisions spread over a nation's
## front provinces; where one side is clearly stronger the line moves.
func resolve_fronts() -> void:
	if sim.wars.is_empty():
		return
	var owner_of := sim.nations.owner_of
	var front_count := {}
	var edges := []
	for pid in range(1, owner_of.size()):
		var a := sim.controller[pid]
		if a == 0:
			continue
		var is_front := false
		for q in sim.neighbors_of(pid):
			var b := sim.controller[q]
			if b != 0 and b != a and sim.diplomacy.at_war_with(a, b):
				is_front = true
				edges.append([pid, q])
		if is_front:
			var w := 1.0
			var an := sim.nation(a)
			if an != null and an.focus_target != 0:
				for q in sim.neighbors_of(pid):
					if sim.controller[q] == an.focus_target or owner_of[q] == an.focus_target:
						w = 2.0
						break
			front_count[a] = float(front_count.get(a, 0.0)) + w
	_shuffle(edges)
	var flipped := {}
	var losses := {}
	for e in edges:
		var p: int = e[0]
		var q: int = e[1]
		if flipped.has(p) or flipped.has(q):
			continue
		var a := sim.controller[p]
		var b := sim.controller[q]
		if a == b or not sim.diplomacy.at_war_with(a, b):
			continue
		var an := sim.nation(a)
		var bn := sim.nation(b)
		if an == null or bn == null:
			continue
		var da := an.divisions / maxf(float(front_count.get(a, 1.0)), 1.0)
		var db := bn.divisions / maxf(float(front_count.get(b, 1.0)), 1.0)
		if an.focus_target == b or an.focus_target == owner_of[q]:
			da *= 2.0
		var off := {"offensive": 1.25, "balanced": 1.0, "defensive": 0.6}
		var dfn := {"offensive": 0.9, "balanced": 1.0, "defensive": 1.3}
		var atk := da * (1.0 + sim.stat(an, "combat")) * float(off.get(an.stance, 1.0))
		var t := sim.economy.province_terrain(q)
		var dfd := db * (1.0 + sim.stat(bn, "combat")) * float(t.get("defense", 1.0)) \
			* (1.0 + sim.building_stat(q, "defense")) * float(dfn.get(bn.stance, 1.0))
		var ratio := atk / maxf(dfd, 0.05)
		if ratio > 1.15 and sim.rng.randf() < clampf((ratio - 1.0) * 0.45, 0.0, 0.6):
			capture(q, a)
			flipped[q] = true
			losses[b] = float(losses.get(b, 0.0)) + 0.06 * minf(db, 3.0)
			losses[a] = float(losses.get(a, 0.0)) + 0.03 * minf(da, 3.0)
			sim.diplomacy.add_battle_score(a, b, 1.0)
		else:
			losses[a] = float(losses.get(a, 0.0)) + 0.01 * minf(da, 3.0)
			losses[b] = float(losses.get(b, 0.0)) + 0.01 * minf(db, 3.0)
	for nid in losses:
		var n := sim.nation(nid)
		if n != null:
			n.divisions = maxf(0.0, n.divisions - float(losses[nid]))
			n.war_exhaustion = minf(100.0, n.war_exhaustion + float(losses[nid]) * 2.0)


func _shuffle(arr: Array) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j := sim.rng.randi() % (i + 1)
		var tmp = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp
