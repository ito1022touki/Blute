class_name Politics
extends RefCounted
## Ideology support, stability, elections, crises (revolution, coup, civil war),
## exile and revival, events, national routes and the era transition.

const REVOLUTION := "revolution"
const COUP := "coup"
const CIVIL_WAR := "civil_war"

var sim: Simulation


func _init(s: Simulation) -> void:
	sim = s


# ------------------------------------------------------------------ support

func normalize_support(n: NationRegistry.Nation) -> void:
	var ideos: Array = sim.rules.era_ideologies(sim.era)
	var total := 0.0
	var clean := {}
	for k in ideos:
		var v := maxf(float(n.support.get(k, 0.0)), 0.5)
		var req: String = sim.rules.ideologies.get(k, {}).get("requires_tech", "")
		if req != "" and not n.techs.has(req) and n.gov != k:
			v = minf(v, 3.0)
		clean[k] = v
		total += v
	for k in clean:
		clean[k] = clean[k] / total * 100.0
	n.support = clean


func shift_support(n: NationRegistry.Nation, ideo: String, amount: float) -> void:
	if not n.support.has(ideo):
		return
	n.support[ideo] = maxf(0.5, float(n.support[ideo]) + amount)
	normalize_support(n)


func rival(n: NationRegistry.Nation) -> String:
	var best := ""
	var bv := -1.0
	for k in n.support:
		if k != n.gov and float(n.support[k]) > bv:
			bv = float(n.support[k])
			best = k
	return best


func resolve_ideology(n: NationRegistry.Nation, key: String) -> String:
	if key == "ruling":
		return n.gov
	if key == "rival":
		return rival(n)
	return key


func default_route_set(n: NationRegistry.Nation) -> String:
	if sim.era == "modern":
		return "modern:generic"
	if sim.rules.routes.has(n.tag):
		return n.tag
	var c := "culture:" + n.culture
	if sim.rules.routes.has(c):
		return c
	return "generic"


# ------------------------------------------------------------------ risk gauges

## The three crisis gauges, 0..100. Shown to the player so crises are seen coming.
func risks(n: NationRegistry.Nation) -> Dictionary:
	var ruling := float(n.support.get(n.gov, 0.0))
	var rv := float(n.support.get(rival(n), 0.0))
	var elective := sim.rules.is_elective(n.gov)
	var rev := (rv - ruling + 25.0) * 0.9 + (50.0 - n.stability) * 0.9 + n.war_exhaustion * 0.3
	if elective:
		rev *= 0.5   # opposition can win at the ballot box instead
	var coup := n.discontent * 1.0 + (50.0 - n.stability) * 0.5 - 15.0
	if sim.era == "ancient":
		coup += sim.officers.coup_pressure(n)
	if n.junta:
		coup -= 15.0
	var cw := 0.0
	if n.province_count >= 6:
		cw = (30.0 - absf(ruling - rv)) * 0.6 + (50.0 - n.stability) * 1.3 + minf(n.province_count / 4.0, 45.0)
		cw += n.war_exhaustion * 0.2
	return {
		REVOLUTION: clampf(rev, 0.0, 100.0),
		COUP: clampf(coup, 0.0, 100.0),
		CIVIL_WAR: clampf(cw, 0.0, 100.0),
	}


func stability_target(n: NationRegistry.Nation) -> float:
	return stability_breakdown(n)[0]


## Where stability is heading, and every reason why: [target, [[label, change], ...]].
func stability_breakdown(n: NationRegistry.Nation) -> Array:
	var parts := []
	var add := func(label: String, v: float):
		if absf(v) >= 0.05:
			parts.append([label, v])
	add.call("기본", 46.0)
	add.call("기술, 이념, 효과", sim.stat(n, "stability"))
	add.call("신전 같은 건물", float(n.last.get("building_stability", 0.0)))
	add.call("집권 세력 지지율", (float(n.support.get(n.gov, 0.0)) - 40.0) * 0.35)
	add.call("전쟁 피로", -n.war_exhaustion * 0.25)
	if n.gold < 0.0:
		add.call("국고 빚", -10.0)
	var provs := sim.provinces_of(n.id)
	var occ := 0
	for pid in provs:
		if sim.controller[pid] != n.id:
			occ += 1
	if provs.size() > 0:
		add.call("점령당한 땅", -float(occ) / provs.size() * 30.0)
	add.call("군 불만", -maxf(0.0, n.discontent - 50.0) * 0.2)
	add.call("넓은 영토", -maxf(0.0, provs.size() - 40.0) * 0.08)
	var food := float(n.last.get("food_ratio", 1.0))
	if food < 1.0:
		add.call("식량 부족", -(1.0 - food) * 45.0)
	elif food > 1.2:
		add.call("넉넉한 곡식", minf((food - 1.2) * 10.0, 3.0))
	var ti := float(n.last.get("trade_index", 1.0))
	add.call("교역 경기", clampf((ti - 1.0) * 6.0, -4.0, 4.0))
	var t := 0.0
	for pr in parts:
		t += pr[1]
	return [clampf(t, 0.0, 100.0), parts]


# ------------------------------------------------------------------ turn

func process_turn() -> void:
	_auto_resolve_player_events()
	for n in sim.nations.nations.values():
		if n.exiled:
			_exile_turn(n)
	for n in sim.alive_nations():
		_nation_turn(n)
	_check_era_end()


## Real time: the ten-year steps that touch the whole world (exiles, the end of the era).
func world_turn() -> void:
	for n in sim.nations.nations.values():
		if n.exiled:
			_exile_turn(n)
	_check_era_end()


## Real time: one nation's ten-year political step, on its own month.
func nation_review(n: NationRegistry.Nation) -> void:
	_nation_turn(n)


func _nation_turn(n: NationRegistry.Nation) -> void:
	for f in ["derail_cooldown", "big_event_cooldown", "response_cooldown"]:
		n.set(f, maxi(0, int(n.get(f)) - 1))
	# stability and army mood
	var target := stability_target(n)
	n.stability = clampf(n.stability + (target - n.stability) * 0.2, 0.0, 100.0)
	var d_target := 20.0 + n.war_exhaustion * 0.3 - sim.stat(n, "discipline") * 100.0
	if n.gold < 0.0:
		d_target += 25.0
	var b := int(n.last.get("battles", 0))
	d_target -= b * 3.0
	n.last["battles"] = 0
	n.discontent = clampf(n.discontent + (d_target - n.discontent) * 0.12, 0.0, 100.0)
	_drift(n)
	_election(n)
	if not sim.realtime:
		_routes(n)    # real time: every month, see route_month()
	_events(n)
	_crises(n)


func _drift(n: NationRegistry.Nation) -> void:
	var r := rival(n)
	var delta := {}
	for k in n.support:
		delta[k] = sim.rng.randf_range(-1.2, 1.2) + sim.stat(n, "support:" + k)
		# new ideas spread once the knowledge behind them is known
		var req: String = sim.rules.ideologies.get(k, {}).get("requires_tech", "")
		if req != "" and n.techs.has(req) and k != n.gov:
			delta[k] += 0.4
	# Rulers wear out: the longer and more dominant, the more people tire of them.
	var ruling := float(n.support.get(n.gov, 0.0))
	delta[n.gov] += (n.stability - 55.0) * 0.04 + sim.stat(n, "support:ruling") - maxf(0.0, ruling - 35.0) * 0.06
	delta[r] += maxf(0.0, ruling - 35.0) * 0.03
	if n.war_exhaustion > 30.0:
		delta[r] += (n.war_exhaustion - 30.0) * 0.04
	if n.gold < 0.0:
		delta[r] += 1.0
	# Hunger and a collapsing trade turn people against those in power; good years help them.
	var food := float(n.last.get("food_ratio", 1.0))
	if food < 1.0:
		delta[r] += (1.0 - food) * 6.0
		delta[n.gov] -= (1.0 - food) * 4.0
	var ti := float(n.last.get("trade_index", 1.0))
	delta[n.gov] += clampf((ti - 1.0) * 0.8, -0.6, 0.6)
	# buildings like temples lean people toward an ideology
	for pid in sim.provinces_of(n.id):
		var t := sim.building_stat(pid, "support:theocracy")
		if t != 0.0 and delta.has("theocracy"):
			delta["theocracy"] += t / maxf(n.province_count, 1) * 3.0
	# neighbours spread their ideas, stronger neighbours more
	var my_pop := maxf(sim.total_pop(n.id), 1.0)
	for o in sim.neighbor_nations(n.id, false):
		var on := sim.nation(o)
		if on != null and delta.has(on.gov):
			delta[on.gov] += clampf(sim.total_pop(o) / my_pop, 0.0, 3.0) * 0.12
	for k in delta:
		n.support[k] = float(n.support[k]) + float(delta[k])
	normalize_support(n)


func _election(n: NationRegistry.Nation) -> void:
	if not sim.rules.is_elective(n.gov):
		return
	var interval := int(sim.era_rule("election_interval"))
	if (sim.turn + n.id) % interval != 0:
		return
	var top := n.gov
	for k in n.support:
		if float(n.support[k]) > float(n.support[top]):
			top = k
	if top != n.gov and float(n.support[top]) > 45.0:
		sim.notify("%s 선거: %s 세력이 집권했습니다" % [n.name, sim.rules.ideology_name(top)], "politics", [n.id], n.capital, "election")
		change_government(n, top, "election")
	else:
		n.stability = minf(100.0, n.stability + 3.0)
		if n.id == sim.player:
			# kept in the chronicle, but not worth a notice each time
			sim.notify("선거에서 %s 세력이 다시 이겼습니다" % sim.rules.ideology_name(n.gov), "info", [n.id])


func _crises(n: NationRegistry.Nation) -> void:
	if n.big_event_cooldown > 0:
		return
	var r := risks(n)
	var worst := ""
	var wv := 0.0
	for k in r:
		if float(r[k]) > wv:
			wv = float(r[k])
			worst = k
	if wv < 65.0:
		return
	if sim.rng.randf() > (wv - 55.0) / 45.0:
		return
	n.big_event_cooldown = int(sim.era_rule("big_event_cooldown"))
	match worst:
		REVOLUTION:
			var to := rival(n)
			sim.notify("%s에서 혁명이 일어나 %s 들어섰습니다" % [n.name, Simulation.jo(sim.rules.ideology_name(to), "가")], "world", [n.id], n.capital, "revolution")
			change_government(n, to, REVOLUTION)
			n.stability = 35.0
			n.discontent = maxf(0.0, n.discontent - 10.0)
		COUP:
			_coup(n)
		CIVIL_WAR:
			start_civil_war(n)


func _coup(n: NationRegistry.Nation) -> void:
	var to := "authoritarian" if sim.era == "modern" else "monarchy"
	sim.notify("%s에서 군부가 쿠데타를 일으켰습니다" % n.name, "world", [n.id], n.capital, "coup")
	change_government(n, to, COUP)
	n.junta = true
	n.discontent = 10.0
	n.stability = 40.0
	_set_route(n, "hidden:junta")


## A famous general takes the throne: he becomes the new ruler and leaves the field.
func general_coup(n: NationRegistry.Nation, g: Dictionary) -> void:
	change_government(n, "monarchy", COUP)
	n.junta = true
	n.discontent = 5.0
	n.stability = 38.0
	n.big_event_cooldown = int(sim.era_rule("big_event_cooldown"))
	n.history.append({"turn": sim.turn, "year": sim.years_label(), "text": "쿠데타: 장군 %s 왕위에 오름" % Simulation.jo(String(g["name"]), "이")})
	sim.generals.erase(g)
	sim.rulers.on_government_change(n, g)


# ------------------------------------------------------------------ government change

## Every change of government knocks the nation off its route (forced derailing):
## the node in progress is lost and only the older half of what was done survives.
func change_government(n: NationRegistry.Nation, to: String, reason: String) -> void:
	if to == n.gov or to == "":
		return
	n.previous_gov = n.gov
	n.gov = to
	n.junta = false
	shift_support(n, to, 10.0)
	_derail(n, reason)
	n.history.append({"turn": sim.turn, "year": sim.years_label(), "text": "%s: %s" % [_reason_name(reason), sim.rules.ideology_name(to)]})
	if sim.rulers != null:
		sim.rulers.on_government_change(n)
	sim.invalidate_stats(n)


func _reason_name(r: String) -> String:
	return {"election": "선거", REVOLUTION: "혁명", COUP: "쿠데타", CIVIL_WAR: "내전", "choice": "체제 전환"}.get(r, r)


func _derail(n: NationRegistry.Nation, reason: String) -> void:
	if reason == "choice" or reason == "election":
		# Peaceful change: only the node in progress is lost.
		n.route_node = ""
		n.route_progress = 0
		return
	var lost := []
	var keep_count := n.route_done.size() / 2
	for i in range(keep_count, n.route_done.size()):
		lost.append(n.route_done[i])
	n.route_done.resize(keep_count)
	for node_id in lost:
		var node := _find_node(node_id)
		var mid: String = node.get("effects", {}).get("modifier", {}).get("id", "")
		if mid != "":
			for i in range(n.modifiers.size() - 1, -1, -1):
				if n.modifiers[i].get("id") == mid:
					n.modifiers.remove_at(i)
	n.route_node = ""
	n.route_progress = 0
	n.derail_count += 1
	n.derail_cooldown = int(sim.era_rule("derail_cooldown"))
	n.route_set = default_route_set(n)
	n.stability = maxf(0.0, n.stability - 5.0)
	if not lost.is_empty() and n.id == sim.player:
		sim.notify("국가 노선이 꺾였습니다. 업적 %d개를 잃었습니다" % lost.size(), "route", [n.id])
	sim.invalidate_stats(n)


func _find_node(node_id: String) -> Dictionary:
	for key in sim.rules.routes:
		var rs: Dictionary = sim.rules.routes[key]
		if rs["by_id"].has(node_id):
			return rs["by_id"][node_id]
	return {}


# ------------------------------------------------------------------ civil war

func start_civil_war(n: NationRegistry.Nation) -> int:
	var provs := sim.provinces_of(n.id)
	if provs.size() < 4:
		return 0
	var side := rival(n)
	# The rebels hold the far side of the country, grown outward from its most distant province.
	var dist := _distances(n.id, n.capital)
	var far := provs[0]
	for pid in provs:
		if int(dist.get(pid, 0)) > int(dist.get(far, 0)):
			far = pid
	var want := maxi(2, int(provs.size() * clampf(float(n.support.get(side, 30.0)) / 100.0, 0.25, 0.5)))
	var region := PackedInt32Array()
	var seen := {far: true}
	var queue := [far]
	while not queue.is_empty() and region.size() < want:
		var p: int = queue.pop_front()
		if p == n.capital:
			continue
		region.append(p)
		for q in sim.neighbors_of(p):
			if not seen.has(q) and sim.nations.owner_of[q] == n.id:
				seen[q] = true
				queue.append(q)
	if region.is_empty():
		return 0
	var adj: String = sim.rules.ideologies.get(side, {}).get("adjective", "반란")
	var nname := "%s %s" % [adj, n.name]
	var col := n.color.lerp(Color(sim.rules.ideologies.get(side, {}).get("color", "#777777")), 0.55)
	var pop_before := sim.total_pop(n.id)
	sim.nations.cause = "revolt"
	var new_id := sim.nations.split_off(region, "%s%d" % [n.tag, sim.nations._next_id], nname, col)
	var r := sim.nation(new_id)
	r.name_en = n.name_en
	r.culture = n.culture
	r.gov = side
	r.previous_gov = n.gov
	r.support = n.support.duplicate()
	r.parent = n.id
	r.founded_turn = sim.turn
	sim.ethnicity.record(n.id, new_id, "split")
	r.techs = n.techs.duplicate()
	r.stability = 45.0
	r.discontent = 25.0
	r.capital = region[0]
	for pid in region:
		sim.controller[pid] = new_id
		sim.ctrl_ver += 1
		if sim.pop[pid] > sim.pop[r.capital]:
			r.capital = pid
	shift_support(r, side, 20.0)
	var share := sim.total_pop(new_id) / maxf(pop_before, 1.0)
	r.gold = n.gold * share
	n.gold -= r.gold
	r.manpower = n.manpower * share
	n.manpower -= r.manpower
	r.divisions = n.divisions * share
	n.divisions -= r.divisions
	# soldiers standing in the rebel lands go over
	for u in sim.units:
		if int(u["n"]) == n.id and sim.nations.owner_of[int(u["p"])] == new_id:
			u["n"] = new_id
			u["path"] = []
	sim.military.mark_dirty()
	if sim.era == "ancient":
		sim.military.spawn_units(r, maxi(1, region.size() / 6))
	r.route_set = "hidden:reunification"
	r.claims[n.id] = true
	n.claims[new_id] = true
	r.last = sim.economy.income(r)
	n.stability = maxf(0.0, n.stability - 10.0)
	n.history.append({"turn": sim.turn, "year": sim.years_label(), "text": "내전: %s 분리" % nname})
	sim.diplomacy.declare_war(new_id, n.id)
	sim.notify("%s에서 내전이 일어났습니다. %s %d개 지역을 차지했습니다" % [n.name, Simulation.jo(nname, "가"), region.size()], "world", [n.id, new_id], region[0] if region.size() > 0 else n.capital, "civil_war")
	sim.civil_war_started.emit(n.id, new_id)
	sim.map_changed.emit()
	return new_id


func _distances(nid: int, from: int) -> Dictionary:
	var dist := {from: 0}
	var queue := [from]
	while not queue.is_empty():
		var p: int = queue.pop_front()
		for q in sim.neighbors_of(p):
			if not dist.has(q) and sim.nations.owner_of[q] == nid:
				dist[q] = int(dist[p]) + 1
				queue.append(q)
	return dist


# ------------------------------------------------------------------ exile and revival

func go_into_exile(n: NationRegistry.Nation) -> void:
	n.exiled = true
	n.route_node = ""
	n.route_progress = 0
	n.route_set = "hidden:exile"
	n.divisions = 0.0
	n.history.append({"turn": sim.turn, "year": sim.years_label(), "text": "망명"})


## An exiled court with gold can send it home to its supporters: each gift
## makes a rising likelier, up to three. Without it, a full treasury in exile
## was gold with nothing to buy.
const EXILE_FUND_MAX := 3

func exile_fund_level(n: NationRegistry.Nation) -> int:
	for m in n.modifiers:
		if m.get("id") == "exile_fund":
			return int(m.get("level", 0))
	return 0


func exile_fund_cost(n: NationRegistry.Nation) -> float:
	return 120.0 * float(exile_fund_level(n) + 1)


## "" when the gift can be sent, else why not.
func can_fund_exile(n: NationRegistry.Nation) -> String:
	if not n.exiled:
		return "망명 중일 때만 보낼 수 있습니다"
	if exile_fund_level(n) >= EXILE_FUND_MAX:
		return "지지자들이 이미 충분히 준비했습니다"
	if n.gold < exile_fund_cost(n):
		return "금 %d가 필요합니다" % int(exile_fund_cost(n))
	return ""


func fund_exile(n: NationRegistry.Nation) -> bool:
	if can_fund_exile(n) != "":
		return false
	n.gold -= exile_fund_cost(n)
	var lv := exile_fund_level(n) + 1
	sim.add_modifier(n, {"id": "exile_fund", "name": "옛 땅의 지지자 (%d/%d)" % [lv, EXILE_FUND_MAX],
		"turns": 0, "level": lv, "stats": {"revive": 0.2 * lv}})
	return true


## The chance each turn that the exiles rise again (when the holder wavers).
func revival_chance(n: NationRegistry.Nation) -> float:
	return 0.01 + sim.stat(n, "revive") * 0.3


func _exile_turn(n: NationRegistry.Nation) -> void:
	if not sim.realtime:
		_routes(n)
	var chance := revival_chance(n)
	if sim.rng.randf() > chance:
		return
	# find who holds most of our homeland
	var held := {}
	for pid in range(1, sim.core.size()):
		if sim.core[pid] == n.id:
			var o := sim.nations.owner_of[pid]
			if o != 0:
				held[o] = int(held.get(o, 0)) + 1
	var holder := 0
	for o in held:
		if holder == 0 or int(held[o]) > int(held[holder]):
			holder = o
	if holder == 0:
		return
	var hn := sim.nation(holder)
	if hn.stability > 55.0 and not sim.diplomacy.is_at_war(holder) and sim.rng.randf() < 0.7:
		return
	var region := PackedInt32Array()
	for pid in range(1, sim.core.size()):
		if sim.core[pid] == n.id and sim.nations.owner_of[pid] == holder and pid != hn.capital:
			region.append(pid)
	if region.is_empty():
		return
	sim.nations.cause = "revival"
	sim.nations.transfer(region, n.id)
	n.exiled = false
	sim.ethnicity.record(holder, n.id, "restore")
	for i in range(n.modifiers.size() - 1, -1, -1):
		if n.modifiers[i].get("id") == "exile_fund":
			n.modifiers.remove_at(i)
	sim.invalidate_stats(n)
	n.capital = region[0]
	for pid in region:
		sim.controller[pid] = n.id
		sim.ctrl_ver += 1
		if sim.pop[pid] > sim.pop[n.capital]:
			n.capital = pid
	n.stability = 45.0
	n.gold = maxf(n.gold, 20.0)
	n.claims[holder] = true
	n.route_set = default_route_set(n)
	n.history.append({"turn": sim.turn, "year": sim.years_label(), "text": "독립 회복"})
	if sim.era == "ancient":
		sim.military.spawn_units(n, maxi(2, region.size() / 4))
	else:
		n.divisions = maxf(3.0, sqrt(sim.total_pop(n.id)) / 8.0)
	sim.diplomacy.declare_war(n.id, holder)
	sim.notify("%s %s에 맞서 다시 일어섰습니다" % [Simulation.jo(n.name, "가"), hn.name], "world", [n.id, holder])
	sim.map_changed.emit()


# ------------------------------------------------------------------ routes

func route_nodes(set_key: String) -> Array:
	return sim.rules.routes.get(set_key, {}).get("nodes", [])


func node_available(n: NationRegistry.Nation, node: Dictionary) -> bool:
	if node.get("repeatable", false):
		return n.route_node != node["id"]
	if node["id"] in n.route_done:
		return false
	for r in node.get("requires_all", []):
		if not (r in n.route_done):
			return false
	var any: Array = node.get("requires_any", [])
	if not any.is_empty():
		var ok := false
		for r in any:
			if r in n.route_done:
				ok = true
		if not ok:
			return false
	for x in node.get("excludes", []):
		if x in n.route_done:
			return false
	return sim.check_conditions(n, node.get("conditions", {}))


func available_nodes(n: NationRegistry.Nation) -> Array:
	var out := []
	for node in route_nodes(n.route_set):
		if node_available(n, node):
			out.append(node)
	return out


func start_node(n: NationRegistry.Nation, node_id: String) -> bool:
	var node: Dictionary = sim.rules.route_node(n.route_set, node_id)
	if node.is_empty() or not node_available(n, node) or n.route_node != "":
		return false
	n.route_node = node_id
	n.route_progress = 0
	return true


## Leaving a route by choice is only possible right after a branch node.
func can_switch_route(n: NationRegistry.Nation) -> bool:
	if n.route_done.is_empty() or n.route_node != "" or n.derail_cooldown > 0:
		return false
	var last := _find_node(n.route_done[-1])
	return bool(last.get("branch", false))


func switchable_sets(n: NationRegistry.Nation) -> Array:
	var out := []
	for k in [n.tag, "culture:" + n.culture, "generic", "modern:generic"]:
		if k != n.route_set and sim.rules.routes.has(k) and not out.has(k):
			if (sim.era == "modern") == k.begins_with("modern:"):
				out.append(k)
	return out


func switch_route(n: NationRegistry.Nation, set_key: String) -> bool:
	if not can_switch_route(n) or not (set_key in switchable_sets(n)):
		return false
	_set_route(n, set_key)
	n.derail_cooldown = int(sim.era_rule("derail_cooldown"))
	return true


func _set_route(n: NationRegistry.Nation, set_key: String) -> void:
	n.route_set = set_key
	n.route_node = ""
	n.route_progress = 0


## Starts the first 노선 step the player queued on the 노선 page, if it can start now.
func start_queued_node(n: NationRegistry.Nation) -> bool:
	var q: Array = sim.pick_queue["route"]
	while not q.is_empty():
		var id: String = q[0]
		var node: Dictionary = sim.rules.route_node(n.route_set, id)
		if node.is_empty() or id in n.route_done:
			q.pop_front()
			continue
		if node_available(n, node) and n.route_node == "":
			q.pop_front()
			return start_node(n, id)
		return false
	return false


## Real time counts a 노선 step in months: one old ten-year turn of a step is a year now,
## so steps take one to three years and the bar moves every month.
const RT_ROUTE_MONTHS := 12


## How many progress steps a 노선 step needs: months in real time, turns otherwise.
func route_len(node: Dictionary, n: NationRegistry.Nation = null) -> int:
	var t := int(node.get("turns", 1))
	var times := times_done(n, node)
	if sim.realtime:
		# a repeatable step takes half a year longer each time (at most four years)
		return mini(maxi(t * RT_ROUTE_MONTHS, 4) + 6 * times, 48) if times > 0 else maxi(t * RT_ROUTE_MONTHS, 4)
	return t + times / 2


## How many times a repeatable 노선 step was finished (0 for ordinary steps).
func times_done(n: NationRegistry.Nation, node: Dictionary) -> int:
	if n == null or not node.get("repeatable", false):
		return 0
	return n.route_done.count(node.get("id", ""))


## The set a nation moves to once every other 노선 is finished: small lasting
## bonuses that can be taken again and again, so the slot never runs dry.
const REPEAT_SET := "era:repeat"


## 0..1 of the nation's 노선 step under way.
func route_fraction(n: NationRegistry.Nation) -> float:
	if n.route_node == "":
		return 0.0
	var node: Dictionary = sim.rules.route_node(n.route_set, n.route_node)
	return clampf(float(n.route_progress) / maxf(float(route_len(node, n)), 1.0), 0.0, 1.0)


## Time left on a 노선 step in the top bar's words ("1년 3개월" in real time).
func route_left_text(n: NationRegistry.Nation, node: Dictionary) -> String:
	var left := route_len(node, n)
	if String(node.get("id", "")) == n.route_node:
		left -= n.route_progress
	left = maxi(left, 0)
	if sim.realtime:
		return SkillTreeScreen.months_text(sim, left)
	return sim.decades_text(left)


## Real time, every month: 노선 steps move on. A nation with no step tries to pick one
## every few months (cheap), the player's queue is checked every month.
func route_month(n: NationRegistry.Nation, mi: int) -> void:
	if n.route_node == "" and n.id != sim.player and (mi + n.id) % 4 != 0:
		return
	_routes(n)


func _routes(n: NationRegistry.Nation) -> void:
	if n.route_node == "":
		if available_nodes(n).is_empty():
			_next_set(n)
		if n.id == sim.player and not n.exiled and start_queued_node(n):
			return
		if n.id != sim.player or n.exiled or sim.player_auto_pick:
			sim.ai.pick_route_node(n)
		return
	var node: Dictionary = sim.rules.route_node(n.route_set, n.route_node)
	if node.is_empty():
		n.route_node = ""
		return
	n.route_progress += 1
	if n.route_progress >= route_len(node, n):
		n.route_done.append(n.route_node)
		n.route_node = ""
		n.route_progress = 0
		var fx: Dictionary = node.get("effects", {})
		var times := times_done(n, node)
		if times > 1 and fx.has("modifier"):
			# repeatable: the same lasting bonus grows by one step each time
			fx = fx.duplicate(true)
			var st: Dictionary = fx["modifier"].get("stats", {})
			for k in st:
				st[k] = float(st[k]) * times
			fx["modifier"]["name"] = "%s %d단계" % [fx["modifier"].get("name", ""), times]
		sim.apply_effects(n, fx)
		sim.notify("%s 노선 완료: %s" % [n.name, node.get("name", "")], "route", [n.id])
		if n.id == sim.player:
			_routes(n)      # the queued (or auto-picked) next step starts now, not a month later


func _next_set(n: NationRegistry.Nation) -> void:
	if n.exiled:
		return
	var options := [default_route_set(n), "culture:" + n.culture, "generic"]
	if sim.era == "modern":
		options = ["modern:generic"]
	for k in options:
		if k == n.route_set or not sim.rules.routes.has(k):
			continue
		for node in route_nodes(k):
			if node_available(n, node):
				_set_route(n, k)
				return
	# every tree is finished: the repeatable set, so there is always a next step
	if n.route_set != REPEAT_SET and sim.rules.routes.has(REPEAT_SET):
		_set_route(n, REPEAT_SET)
		if n.id == sim.player:
			sim.notify("모든 노선을 마쳤습니다. 이제 '시대의 과제'를 되풀이해 나라를 조금씩 키울 수 있습니다.", "route", [n.id])


# ------------------------------------------------------------------ events

var _last_player_event := 0
const REPEAT_GAP := 15      ## turns before the player can meet the same random event again


func _events(n: NationRegistry.Nation) -> void:
	if n.id == sim.player:
		for pe in sim.pending_events:
			if int(pe["nation"]) == n.id:
				return
	var candidates := []
	for ev in sim.rules.events:
		if not (sim.era in ev.get("era", [])):
			continue
		if not sim.check_conditions(n, ev.get("conditions", {})):
			continue
		# the player does not meet the same story twice in a short span
		if n.id == sim.player and sim.turn - int(sim.events_seen.get(ev["id"], -99)) < REPEAT_GAP:
			continue
		candidates.append(ev)
	sim.military._shuffle(candidates)
	# A drama floor for the player: after three quiet turns, events come twice as often.
	var boost := 2.0 if n.id == sim.player and sim.turn - _last_player_event >= 3 else 1.0
	for ev in candidates:
		if sim.rng.randf() < boost / maxf(float(ev.get("mtth", 30)), 1.0):
			fire_event(n, ev)
			return


func fire_event(n: NationRegistry.Nation, ev: Dictionary, vars: Dictionary = {}) -> void:
	if n.id == sim.player:
		if vars.is_empty() and not n.ruler.is_empty():
			vars = {"ruler": sim.rulers.display_name(n), "title": sim.rulers.title_of(n), "old": ""}
		_last_player_event = sim.turn
		sim.events_seen[String(ev["id"])] = sim.turn
		sim.pending_events.append({"id": ev["id"], "nation": n.id, "turn": sim.turn, "vars": vars})
		sim.event_fired.emit(n.id, ev)
		return
	var opts: Array = ev.get("options", [])
	if opts.is_empty():
		return
	var total := 0.0
	for o in opts:
		total += float(o.get("ai", 1.0))
	var pick := sim.rng.randf() * total
	for o in opts:
		pick -= float(o.get("ai", 1.0))
		if pick <= 0.0:
			sim.apply_effects(n, o.get("effects", {}))
			return


func event_by_id(eid: String) -> Dictionary:
	for ev in sim.rules.events:
		if ev["id"] == eid:
			return ev
	return {}


func choose_event_option(index_in_pending: int, option: int) -> void:
	if index_in_pending < 0 or index_in_pending >= sim.pending_events.size():
		return
	var pe: Dictionary = sim.pending_events[index_in_pending]
	sim.pending_events.remove_at(index_in_pending)
	var ev := event_by_id(pe["id"])
	var n := sim.nation(int(pe["nation"]))
	if ev.is_empty() or n == null:
		return
	var opts: Array = ev.get("options", [])
	if option >= 0 and option < opts.size():
		sim.apply_effects(n, opts[option].get("effects", {}))


func _auto_resolve_player_events() -> void:
	while not sim.pending_events.is_empty():
		choose_event_option(0, 0)


# ------------------------------------------------------------------ crisis responses

func response_cost(n: NationRegistry.Nation, key: String) -> float:
	var r: Dictionary = sim.rules.responses.get(key, {})
	return float(r.get("cost_gold", 0.0)) * (1.0 + n.province_count / 40.0)


func patron_for(n: NationRegistry.Nation) -> NationRegistry.Nation:
	var best: NationRegistry.Nation = null
	var bs := 0.0
	for o in sim.alive_nations():
		if o.id == n.id or sim.diplomacy.at_war_with(n.id, o.id):
			continue
		if not (sim.diplomacy.allied(n.id, o.id) or (o.gov == n.gov and sim.diplomacy.relation(n.id, o.id) > 10.0)):
			continue
		var s := sim.total_pop(o.id)
		if s > bs and s > sim.total_pop(n.id):
			bs = s
			best = o
	return best


func can_respond(n: NationRegistry.Nation, key: String) -> String:
	var r: Dictionary = sim.rules.responses.get(key, {})
	if r.is_empty():
		return "알 수 없는 대응입니다"
	if n.response_cooldown > 0:
		return "%s 뒤에 다시 쓸 수 있습니다" % sim.decades_text(n.response_cooldown)
	if r.get("needs_patron", false) and patron_for(n) == null:
		return "도와줄 동맹이나 같은 이념의 큰 나라가 없습니다"
	var cost := response_cost(n, key)
	if n.gold < cost:
		return "금 %d가 필요합니다" % int(cost)
	return ""


func respond(n: NationRegistry.Nation, key: String) -> bool:
	if can_respond(n, key) != "":
		return false
	var r: Dictionary = sim.rules.responses[key]
	n.gold -= response_cost(n, key)
	var eff: Dictionary = r.get("effects", {}).duplicate(true)
	var rv := rival(n)
	if eff.has("rival_support"):
		shift_support(n, rv, float(eff["rival_support"]))
		eff.erase("rival_support")
	if eff.has("ruling_support"):
		shift_support(n, n.gov, float(eff["ruling_support"]))
		eff.erase("ruling_support")
	if eff.has("patron_support"):
		var p := patron_for(n)
		if p != null:
			shift_support(n, p.gov, float(eff["patron_support"]))
			sim.diplomacy.change_relation(n.id, p.id, 10.0)
		eff.erase("patron_support")
	sim.apply_effects(n, eff)
	n.response_cooldown = int(sim.era_rule("response_cooldown"))
	return true


# ------------------------------------------------------------------ era transition

const ANCIENT_END_YEAR := 500.0


func _check_era_end() -> void:
	if sim.era == "ancient" and sim.year >= ANCIENT_END_YEAR:
		transition_to_modern()


## Skip the middle eras: ancient borders carry over into 1936 with modern rules.
func transition_to_modern() -> void:
	if sim.era != "ancient":
		return
	var tr: Dictionary = sim.rules.transition
	var imap: Dictionary = tr.get("ideology_map", {})
	for w in sim.wars.duplicate():
		sim.diplomacy._end_war(w)
	sim.truces.clear()
	var per_unit := float(tr.get("divisions_per_unit", 1.0))
	var div_count := {}
	for u in sim.units:
		div_count[int(u["n"])] = float(div_count.get(int(u["n"]), 0.0)) + per_unit
	sim.units.clear()
	sim.recruit_queue.clear()
	sim.military.mark_dirty()
	sim.era = "modern"
	sim.year = float(sim.rules.eras["modern"].get("start_year", 1936))
	var scale := float(tr.get("population_scale", 9.0))
	for pid in range(1, sim.pop.size()):
		sim.pop[pid] *= scale
		sim.pop_cap[pid] = sim.economy.base_cap(pid) * scale
		if sim.build_item[pid] >= 0:
			sim.build_item[pid] = -1
	# Ancient towns give way to the cities of the modern map.
	sim.cities.load_era("modern")
	sim.cities.init_urban()
	sim.economy.init_fertility()
	for n in sim.nations.nations.values():
		var sup := {}
		for k in n.support:
			var to: String = imap.get(k, "authoritarian")
			sup[to] = float(sup.get(to, 0.0)) + float(n.support[k])
		for k in sim.rules.era_ideologies("modern"):
			if not sup.has(k):
				sup[k] = 4.0
		n.support = sup
		n.gov = imap.get(n.gov, "authoritarian")
		n.previous_gov = ""
		normalize_support(n)
		n.techs["industry"] = true
		n.research_tech = ""
		n.route_set = "modern:generic"
		n.route_node = ""
		n.route_progress = 0
		n.divisions = maxf(float(div_count.get(n.id, 0.0)), clampf(sqrt(sim.total_pop(n.id)) / 9.0, 1.0, 60.0))
		n.big_event_cooldown = 8
		sim.invalidate_stats(n)
	sim.notify("시대가 바뀌었습니다: 현대 (%s)" % sim.years_label(), "world", [])
	sim.map_changed.emit()
	sim.units_changed.emit()
