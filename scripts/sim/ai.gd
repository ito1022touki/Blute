class_name AI
extends RefCounted
## Computer players. Simple, readable rules, good enough to make the world move:
## answer crises, make peace when it pays, attack weaker neighbours with a claim,
## build, settle, recruit and march armies at the nearest enemy.

var sim: Simulation
## Tests and screenshots: wars run on without peace talks.
var no_peace := false


func _init(s: Simulation) -> void:
	sim = s


func plan(n: NationRegistry.Nation) -> void:
	if not n.is_alive():
		return
	_crisis(n)
	_upkeep_guard(n)
	_peace(n)
	_war(n)
	_alliances(n)
	_small_realm(n)
	_settle(n)
	_build(n)
	_recruit(n)
	if sim.era_rule("war_mode") == "units":
		_move_units(n)
	else:
		_front_orders(n)


# ------------------------------------------------------------------ real time
# The same choices as plan(), split by how often they are made: armies every
# couple of weeks, money and soldiers once a year, war and peace every ten.

## Every other week: where the armies go.
func operate(n: NationRegistry.Nation) -> void:
	if not n.is_alive():
		return
	if sim.realtime and not sim.civ.on():
		NavalAI.yearly(sim, n, 1)    # top the fleet up before the army spends the chest
		Transport.operate(sim, n)    # sea landings and coast guards take their men first
		sim.fronts.ai_run(n)
		_move_fleet(n)
		return
	_move_units(n)


## Once a year: purse, buildings, settlers, recruits, and whether to make peace.
func yearly(n: NationRegistry.Nation) -> void:
	if not n.is_alive():
		return
	_upkeep_guard(n)
	_peace(n)
	_settle(n)
	_build(n)
	NavalAI.yearly(sim, n)
	_recruit(n)
	if sim.realtime:
		# wars are chosen every year, not every ten: a year of real time is long
		_war(n, 0.5)


## Every ten years: crises, new wars, friends.
func decade(n: NationRegistry.Nation) -> void:
	if not n.is_alive():
		return
	_crisis(n)
	if not sim.realtime:
		_war(n)
	_alliances(n)
	_small_realm(n)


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


## The nation's current ambitions by id (see Legacy), so the AI can chase them.
func _amb(n: NationRegistry.Nation) -> Dictionary:
	var out := {}
	if sim.legacy == null:
		return out
	for a in sim.legacy.data.get(n.id, {}).get("active", []):
		out[String(a["id"])] = a
	return out


## Gold that sits unused: well above what the realm needs to keep in hand.
func _rich(n: NationRegistry.Nation) -> bool:
	return n.gold > 150.0 + n.province_count * 2.0 and float(n.last.get("net", 0.0)) > 0.0


## An army the treasury cannot pay is sent home before it deserts: the dearest
## units go first, in peace when the books are red, in war only when broke.
func _upkeep_guard(n: NationRegistry.Nation) -> void:
	if sim.era_rule("war_mode") != "units" or n.last.is_empty():
		return
	var net := float(n.last.get("net", 0.0))
	var at_war := sim.diplomacy.is_at_war(n.id)
	if net >= 0.0 or (at_war and n.gold > -40.0) or (not at_war and n.gold + net * 8.0 > 0.0):
		return
	var mine := Array(sim.military.units_of(n.id))
	mine.sort_custom(func(a, b): return _upkeep_of(a) > _upkeep_of(b))
	var mult := 1.0 + sim.stat(n, "upkeep")
	for u in mine:
		if net >= 0.3:
			break
		if sim.military.disband(u):
			net += _upkeep_of(u) * mult
	n.last["net"] = net


func _upkeep_of(u: Dictionary) -> float:
	return float(sim.military.unit_def(u)["upkeep"]) * (sim.military.MERC_UPKEEP if u.get("merc", false) else 1.0)


## The enemies we are fighting together field more than we and our allies do.
func _outmatched(n: NationRegistry.Nation) -> bool:
	var foes := 0.0
	for e in sim.diplomacy.at_war_with_list(n.id):
		var en := sim.nation(e)
		if en != null and en.is_alive():
			foes += sim.military.strength(en)
	return foes > strength_with_allies(n.id)


## At war with a full chest and no young men left: buy swords.
func _hire(n: NationRegistry.Nation, net: float) -> void:
	if not sim.diplomacy.is_at_war(n.id):
		return
	# a deep chest pays for swords even when young men are still at hand
	var deep := n.gold > 300.0 + n.province_count * 3.0
	# or the war is going against us and there is coin to spare
	var losing := _outmatched(n) and n.gold > sim.military.merc_cost(n) * 1.2 + 30.0
	if n.manpower >= 6.0 and not deep and not losing:
		return
	for i in (3 if deep else 1):
		var cost := sim.military.merc_cost(n)
		# out of young men, any coin that covers the price goes to swords
		var need := cost + 10.0 if n.manpower < 3.0 else cost * 1.2 + 30.0
		if cost <= 0.0 or n.gold < need or (not deep and sim.rng.randf() > 0.6):
			return
		if sim.military.can_hire_merc(n) != "":
			return
		var t := sim.military.merc_type(n)
		# gold enough for ten turns of their pay stands in for a thin income
		if net - float(sim.rules.units[t]["upkeep"]) * sim.military.MERC_UPKEEP < 0.5 and n.gold < cost * 2.0:
			return
		sim.military.hire_merc(n)
		net -= float(sim.rules.units[t]["upkeep"]) * sim.military.MERC_UPKEEP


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
	if no_peace:
		return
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
		elif length >= 8 and absf(ws) < 15.0 and sim.rng.randf() < (0.03 if sim.realtime else 0.3):
			terms = "white"
		if terms == "":
			continue
		if terms == "demand" and sim.diplomacy.goal_of(w) == "conquest" and length < 10 and sim.diplomacy.demand_provinces(w, n.id).is_empty():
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


## How long the player has been left in peace. A realm untouched for many
## turns starts to look soft to its neighbours, so a quiet reign does not run
## on forever with nothing to defend.
var _pp_turn := -1
var _player_peace := 0


func _player_peace_turns() -> int:
	if sim.turn != _pp_turn:
		_pp_turn = sim.turn
		_player_peace = 0 if sim.player <= 0 or sim.diplomacy.is_at_war(sim.player) else _player_peace + 1
	return _player_peace


## How long the player is left alone at the start: two years, twenty on easy,
## so a newcomer learns to build before the first neighbour comes.
func _player_grace_days() -> int:
	var me := sim.player_nation()
	if me != null:
		for m in me.modifiers:
			if String(m.get("id", "")) == "difficulty" and String(m.get("name", "")).ends_with("쉬움"):
				return 20 * 360
	return 720


func _war(n: NationRegistry.Nation, scale := 1.0) -> void:
	var calm := _player_peace_turns()
	if sim.diplomacy.is_at_war(n.id) or n.stability < 35.0 or n.gold < 0.0 or n.war_exhaustion > 30.0:
		return
	var amb := _amb(n)
	if amb.has("golden_age") and not amb.has("rival"):
		return   # an age of peace is the goal: no wars of choice
	var chance := (0.12 if sim.era == "ancient" else 0.03) * scale
	var near_player := sim.player > 0 and sim.player in sim.neighbor_nations(n.id)
	if near_player and calm > 10 and sim.civ != null and sim.civ.on():
		chance *= 1.0 + minf(float(calm - 10) / 10.0, 1.5)
	for k in ["rival", "expand", "warlord", "homeland"]:
		if amb.has(k):
			chance *= 1.4
	var rival := int(amb["rival"]["target"]) if amb.has("rival") else 0
	var lost := {}
	if amb.has("homeland"):
		for pid in sim.legacy.missing_cores(n):
			lost[sim.nations.owner_of[pid]] = true
	if sim.history.on and not sim.history.active_goals(n).is_empty():
		chance *= 1.8   # history had a war for this realm about now
	if sim.rng.randf() > chance:
		return
	var mine := strength_with_allies(n.id)
	var best := 0
	var best_score := 0.0
	for o in sim.neighbor_nations(n.id):
		if sim.diplomacy.can_declare(n.id, o) != "":
			continue
		if o == sim.player and (sim.day < _player_grace_days() if sim.realtime else sim.turn < 2):
			continue
		# no pile-ons: a realm already fighting two wars is left to them,
		# and one fighting a single war is a tempting but lesser target
		var busy := sim.diplomacy.wars_of(o).size()
		if busy >= 2:
			continue
		var theirs := strength_with_allies(o)
		var ratio := mine / maxf(theirs, 0.1)
		var rel := sim.diplomacy.relation(n.id, o)
		var score := ratio
		var hw := sim.history.war_weight(n, o)
		score *= hw
		var wanted: bool = o == rival or lost.has(o) or hw > 1.5
		if n.claims.has(o) or wanted:
			score *= 1.6
		if wanted:
			score *= 1.5
		if rel > 0.0:
			score *= 0.4
		elif rel < -30.0:
			score *= 1.3
		if busy == 1 and not wanted:
			score *= 0.6
		var need := (0.95 if hw > 1.5 else 1.15) if wanted else 1.5
		if o == sim.player and calm > 10 and sim.civ != null and sim.civ.on():
			# a long peace makes the player's land the tempting one
			need = maxf(1.1, need - float(calm - 10) * 0.02)
			score *= 1.3
		if ratio > need and score > best_score:
			best_score = score
			best = o
	var tempt := 0.2 if best != sim.player or calm <= 10 else 0.45
	if sim.realtime:
		tempt += 0.2   # real time is about the war: a stronger neighbour is more often tempted
	if best != 0 and (n.claims.has(best) or best == rival or lost.has(best) or sim.diplomacy.relation(n.id, best) < -25.0 or sim.rng.randf() < tempt):
		sim.diplomacy.declare_war(n.id, best, war_goal(n, best))


## What the war is for: land when there is a claim, a client kingdom from a much
## weaker neighbour, otherwise tribute or land at a coin toss.
func war_goal(n: NationRegistry.Nation, target: int) -> String:
	if n.claims.has(target):
		return "conquest"
	var t := sim.nation(target)
	var ratio := strength_with_allies(n.id) / maxf(strength_with_allies(target), 0.1)
	if t != null and ratio > 3.0 and t.province_count * 4 <= n.province_count:
		return "client"
	return "tribute" if sim.rng.randf() < 0.45 else "conquest"


func _alliances(n: NationRegistry.Nation) -> void:
	if sim.rng.randf() > 0.1 or sim.diplomacy.allies_of(n.id).size() >= Diplomacy.MAX_ALLIANCES:
		return
	for o in sim.neighbor_nations(n.id):
		if o == sim.player:
			continue
		if sim.diplomacy.alliance_refusal(n.id, o) == "" and sim.diplomacy.alliance_refusal(o, n.id) == "":
			sim.diplomacy.make_alliance(n.id, o)
			return


## A small realm looks for a strong friend when a neighbour glowers, and sells
## its young men when the treasury is thin and someone nearby is at war.
func _small_realm(n: NationRegistry.Nation) -> void:
	var d := sim.diplomacy
	if not d.is_small(n):
		return
	var mine := maxf(sim.military.strength(n), 1.0)
	if not d.is_protected(n.id):
		var threat := 0
		for o in sim.neighbor_nations(n.id):
			var on := sim.nation(o)
			if on != null and sim.military.strength(on) > mine * 2.5 and d.relation(n.id, o) < -15.0:
				threat = o
				break
		if threat != 0:
			var best := 0
			var bs := 0.0
			for o in sim.neighbor_nations(n.id):
				if o == sim.player or o == threat or d.protection_refusal(n.id, o) != "":
					continue
				var s := sim.military.strength(sim.nation(o)) * (1.0 + d.relation(n.id, o) / 100.0)
				if s > bs:
					bs = s
					best = o
			if best != 0:
				d.ask_protection(n.id, best)
				return
	if n.province_count <= 10 and sim.rng.randf() < 0.2:
		for o in sim.neighbor_nations(n.id):
			if o == sim.player or d.union_refusal(n.id, o, true) != "":
				continue
			if float(d.union_odds(n.id, o)[0]) >= 0.4:
				d.propose_union(n.id, o)
				return
	# court a small neighbour facing the same danger, so a league can form later
	if n.gold > 20.0 and sim.rng.randf() < 0.45:
		for o in sim.neighbor_nations(n.id):
			var on := sim.nation(o)
			if o != sim.player and d.is_small(on) and d.relation(n.id, o) > 0.0 and d.relation(n.id, o) < 85.0 and (on.culture == n.culture or d._common_threat(n.id, o) != 0):
				d.improve_relations(n.id, o)
				break
	if n.gold < 40.0 and sim.rng.randf() < 0.35:
		for o in sim.neighbor_nations(n.id):
			if o != sim.player and d.merc_refusal(n.id, o) == "":
				d.send_mercenaries(n.id, o)
				return


# ------------------------------------------------------------------ economy

func _settle(n: NationRegistry.Nation) -> void:
	var amb := _amb(n)
	if sim.era != "ancient" or sim.economy.spendable_gold(n) < (25.0 if amb.has("expand") else 35.0):
		return
	var tries := 2 if _rich(n) or amb.has("expand") else 1
	for i in tries:
		if not _settle_one(n):
			return


func _settle_one(n: NationRegistry.Nation) -> bool:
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
		return sim.economy.settle(n, best)
	return false


const BUILD_ORDER := ["farm", "market", "library", "harbor", "temple", "barracks", "walls", "aqueduct", "road",
	"factory", "rail", "university", "fortress"]


## A rich nation starts one wonder at a time in its capital or a great city.
func _try_wonder(n: NationRegistry.Nation, reserve: float) -> void:
	for q in range(1, sim.build_item.size()):
		var it := sim.build_item[q]
		if it >= 0 and sim.build_by[q] == n.id and sim.rules.buildings[it].get("wonder", false):
			return
	var sites := [n.capital]
	for pid in sim.provinces_of(n.id):
		if pid != n.capital and bool(sim.cities.main_city(pid).get("great", false)):
			sites.append(pid)
	var options := []
	for b in sim.rules.buildings:
		# the computer builds what fits its world; the player may build anything
		if b.get("wonder", false) and n.production > CityWorks.work_of(b) * 0.3 and n.gold > reserve and n.culture in b.get("ai_cultures", [n.culture]):
			options.append(b["id"])
	if options.is_empty() or sim.rng.randf() > 0.35:
		return
	_shuffle_arr(options)
	for bid in options:
		for pid in sites:
			if pid > 0 and sim.economy.can_build(n, pid, bid) == "":
				sim.economy.build(n, pid, bid)
				return


func _shuffle_arr(a: Array) -> void:
	for i in range(a.size() - 1, 0, -1):
		var j := sim.rng.randi() % (i + 1)
		var t = a[i]
		a[i] = a[j]
		a[j] = t


func _build(n: NationRegistry.Nation) -> void:
	var amb := _amb(n)
	var reserve := 30.0 + n.province_count * 0.5
	if amb.has("treasury"):
		reserve *= 1.6
	if amb.has("builder") or amb.has("great_city"):
		reserve *= 0.7
	if n.gold > reserve * 2.5:
		CityWorks.ai_buy(sim, n, reserve * 1.5)
	# a rich realm founds a city now and then, in its most peopled land without one
	if sim.economy.spendable_gold(n) > reserve + (CityFounding.GOLD + CityFounding.PROD / Economy.PROD_PER_GOLD) * 1.2 and sim.rng.randf() < (0.3 if amb.has("great_city") else 0.12):
		var best := -1
		for pid in sim.provinces_of(n.id):
			if CityFounding.can_found(sim, n, pid) == "" and (best < 0 or sim.pop[pid] > sim.pop[best]):
				best = pid
		if best > 0:
			CityFounding.found(sim, n, best)
	if CityWorks.active(sim, n.id) >= CityWorks.ai_cap(sim, n):
		return
	_try_wonder(n, reserve)
	var max_builds := maxi(1, n.province_count / 8)
	if amb.has("builder"):
		max_builds += 1
	if _rich(n):
		max_builds = maxi(max_builds * 3, 3)
	var built := 0
	var provs := Array(sim.provinces_of(n.id))
	provs.sort_custom(func(a, b): return sim.pop[a] > sim.pop[b])
	for pid in provs:
		if built >= max_builds or CityWorks.active(sim, n.id) >= CityWorks.ai_cap(sim, n):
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


## The player's automatic building: the same choices as the computer's, but it
## keeps a larger purse so the player still has gold for their own plans.
func build_for_player(n: NationRegistry.Nation) -> void:
	if n.production < 30.0:
		return
	_build(n)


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
	if sim.civ.on():
		# one unit to a province: a realm cannot field more than its land holds
		var held := 0
		for pid in sim.provinces_of(n.id):
			if sim.controller[pid] == n.id:
				held += 1
		t = minf(t, 1.0 + held * 0.6)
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
	UnitLines.ai_upgrade(sim, n)   # re-arm old units when a better kind opens
	var have := sim.military.units_of(n.id).size()
	# what the queued recruits will cost each turn once they march out
	var mult := 1.0 + sim.stat(n, "upkeep")
	var net := float(n.last.get("net", 0.0))
	for r in sim.recruit_queue:
		if int(r["n"]) == n.id:
			have += 1
			if int(r["t"]) >= 0:
				net -= float(sim.rules.units[int(r["t"])]["upkeep"]) * mult
	if _rich(n):
		target *= 1.3
	# a hoard far past any need turns into soldiers: neighbours feel it
	if n.gold > 500.0 + n.province_count * 3.0:
		target *= 1.3
	target = ArmyAI.threat_target(sim, n, target)
	if have < target:
		_hire(n, net)
	if have >= target or net < 1.0:
		return
	var types := sim.military.best_unit_types(n)
	if types.is_empty():
		return
	# a decade per turn: big realms raise several units at once (more when a war is going badly)
	var batch := clampi(int(ceil((target - have) / 2.0)), 1, ArmyAI.batch_cap(sim, n))
	for i in batch:
		var before := sim.recruit_queue.size()
		if not _recruit_one(n, types):
			return
		if sim.recruit_queue.size() > before:
			var r: Dictionary = sim.recruit_queue[-1]
			net -= float(sim.rules.units[int(r["t"])]["upkeep"]) * mult if int(r["t"]) >= 0 else 0.0
		# keep a little income after paying the new soldiers, unless the chest is deep
		if net < 0.5 and n.gold + net * 10.0 < 0.0:
			return


func _recruit_one(n: NationRegistry.Nation, types: Array) -> bool:
	var pick := _pick_unit(n, types)
	var where := n.capital
	if sim.nations.owner_of[where] != n.id or sim.controller[where] != n.id:
		for pid in sim.provinces_of(n.id):
			if sim.controller[pid] == n.id:
				where = pid
				break
	# a fleet when the enemy sits across the water
	var ship := _ship_type(n)
	if ship >= 0 and _ships_wanted(n):
		var port := _home_port(n)
		if port > 0 and sim.military.can_recruit(n, port, ship) == "":
			return sim.military.recruit(n, port, ship)
	return sim.military.recruit(n, where, pick)


## Keep a mixed army: a battle line, missiles, horse, and something special.
const MIX := {"line": 0.5, "missile": 0.2, "horse": 0.2, "special": 0.1}
const ROLE := {"spear": "line", "heavy_inf": "line", "levy": "line", "missile": "missile",
	"horse_archer": "horse", "light_cav": "horse", "heavy_cav": "horse", "chariot": "special",
	"elephant": "special", "siege": "special"}


func _pick_unit(n: NationRegistry.Nation, types: Array) -> int:
	var have := {"line": 0.0, "missile": 0.0, "horse": 0.0, "special": 0.0}
	var total := 0.0
	for u in sim.military.land_units_of(n.id):
		var r: String = ROLE.get(String(sim.military.unit_def(u).get("class", "")), "line")
		have[r] += 1.0
		total += 1.0
	var poor := float(n.last.get("net", 0.0)) < 4.0 or n.gold < 30.0
	var at_war := sim.diplomacy.is_at_war(n.id)
	var walls := at_war and _enemy_has_walls(n)
	var best := -1
	var bw := -INF
	for t in types:
		var d: Dictionary = sim.rules.units[t]
		var cls := String(d.get("class", ""))
		var role: String = ROLE.get(cls, "line")
		var deficit: float = float(MIX[role]) - (have[role] / maxf(total, 1.0))
		var w := deficit * 10.0 + (float(d["attack"]) + float(d["defense"])) / maxf(float(d["cost_gold"]), 1.0) * 6.0
		if cls == "siege":
			w = 4.0 if walls and have["special"] < 2.0 else -10.0
		if cls == "levy":
			w += 2.0 if poor else -3.0
		if n.culture == "steppe" and cls == "horse_archer":
			w += 3.0
		w += sim.rng.randf_range(-0.6, 0.6)
		if sim.military.can_recruit(n, n.capital, t) != "" and sim.nations.owner_of[n.capital] == n.id:
			w -= 5.0
		if w > bw:
			bw = w
			best = t
	return best if best >= 0 else int(types[0])


func _enemy_has_walls(n: NationRegistry.Nation) -> bool:
	for e in sim.diplomacy.at_war_with_list(n.id):
		var en := sim.nation(e)
		if en != null and sim.has_building(en.capital, "walls"):
			return true
	return false


const NavalAI := preload("res://scripts/sim/naval_ai.gd")
const Transport := preload("res://scripts/sim/transport.gd")


func _ship_type(n: NationRegistry.Nation) -> int:
	for i in sim.rules.units.size():
		if sim.rules.units[i].get("naval", false) and sim.military.unit_available(n, i) == "":
			return i
	return -1


func _ships_wanted(n: NationRegistry.Nation) -> bool:
	if not sim.diplomacy.is_at_war(n.id):
		return false
	var ships := sim.military.units_of(n.id).size() - sim.military.land_units_of(n.id).size()
	if ships >= 1 + sim.military.land_units_of(n.id).size() / 6:
		return false
	var enemies := sim.diplomacy.at_war_with_list(n.id)
	for pid in sim.provinces_of(n.id):
		for q in sim.sea_links.get(pid, []):
			if sim.controller[int(q)] in enemies:
				return true
	return false


func _home_port(n: NationRegistry.Nation) -> int:
	var enemies := sim.diplomacy.at_war_with_list(n.id)
	var fallback := 0
	for pid in sim.provinces_of(n.id):
		if sim.controller[pid] != n.id or not sim.map.get_province(pid).get("coastal", false):
			continue
		if fallback == 0:
			fallback = pid
		for q in sim.sea_links.get(pid, []):
			if sim.controller[int(q)] in enemies:
				return pid
	return fallback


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
	if sim.civ.on():
		sim.civ.ai_act(n)
		return
	_move_group(n, sim.military.land_units_of(n.id), "ai")
	_move_fleet(n)


## The player's armies that were given standing orders (attack or defend) are
## moved by the same rules the computer uses.
func auto_orders(n: NationRegistry.Nation) -> void:
	if sim.era_rule("war_mode") != "units" or sim.civ.on():
		return
	var att := []
	var dfn := []
	for u in sim.military.land_units_of(n.id):
		if int(u.get("ar", 0)) > 0:
			continue     # an army on a front follows its own orders
		match String(u.get("st", "")):
			"attack":
				att.append(u)
			"defend":
				dfn.append(u)
	if not att.is_empty():
		_move_group(n, att, "attack")
	if not dfn.is_empty():
		_move_group(n, dfn, "defend")


func _targets(n: NationRegistry.Nation, mode: String) -> Array:
	var enemies := sim.diplomacy.at_war_with_list(n.id)
	var targets := []
	if enemies.is_empty():
		return targets
	# our own occupied land and enemy units inside our borders first
	for pid in sim.provinces_of(n.id):
		if sim.controller[pid] in enemies:
			targets.append(pid)
	for u in sim.units:
		if int(u["n"]) in enemies and sim.nations.owner_of[int(u["p"])] == n.id and not sim.military.is_naval(u):
			targets.append(int(u["p"]))
	if not targets.is_empty():
		return targets
	if mode == "defend":
		# hold the border where it touches the enemy
		for pid in sim.provinces_of(n.id):
			for q in sim.neighbors_of(pid):
				if sim.controller[q] in enemies:
					targets.append(pid)
					break
		return targets
	# march on the enemy capital and the land around it first
	for e in enemies:
		var en := sim.nation(e)
		if en != null and sim.controller[en.capital] in enemies:
			targets.append(en.capital)
	for e in enemies:
		for pid in sim.provinces_of(e):
			if sim.controller[pid] in enemies:
				targets.append(pid)
	return targets


## A beaten enemy army that fell back next to ours: follow it and finish it
## before it rests (its men have no order left while it is routing).
func _pursuit(nid: int, enemies: Array) -> Array:
	var ours := {}
	for u in sim.military.land_units_of(nid):
		ours[int(u["p"])] = true
	var out := []
	if ours.is_empty():
		return out
	for v in sim.units:
		if not int(v["n"]) in enemies or sim.military.is_naval(v):
			continue
		if not (sim.campaign.routing(v) or sim.campaign.org_ratio(v) < 0.3):
			continue
		var q := int(v["p"])
		if out.has(q):
			continue
		for r in sim.neighbors_of(q):
			if ours.has(int(r)):
				out.append(q)
				break
	return out


func _move_group(n: NationRegistry.Nation, units: Array, mode: String) -> void:
	if units.is_empty():
		return
	var enemies := sim.diplomacy.at_war_with_list(n.id)
	var targets := _targets(n, mode)
	if targets.is_empty():
		# peace: armies abroad come home
		for u in units:
			if sim.nations.owner_of[int(u["p"])] != n.id and (u["path"] as Array).is_empty():
				sim.military.order_move(int(u["id"]), n.capital)
		return
	var dist := _distance_field(n.id, targets)
	# keep the capital safe: enemies two steps away call units home
	var threat := 0
	if mode == "ai" and not enemies.is_empty():
		var near := _distance_field(n.id, [n.capital], 2)
		for v in sim.units:
			if int(v["n"]) in enemies and near.has(int(v["p"])) and not sim.military.is_naval(v):
				threat += 1
	var guards := 0
	if threat > 0:
		var ranked := units.duplicate()
		ranked.sort_custom(func(a, b): return _steps(n, a, n.capital) < _steps(n, b, n.capital))
		for u in ranked:
			if guards >= mini(threat + 1, maxi(units.size() / 2, 1)):
				break
			guards += 1
			u["guard"] = true
			if int(u["p"]) != n.capital:
				sim.military.order_move(int(u["id"]), n.capital)
			else:
				u["path"] = []
	# gather into one strike force before crossing: the rally point is the
	# province next to the targets that already holds most of our men
	var stacks := {}
	for u in units:
		stacks[int(u["p"])] = int(stacks.get(int(u["p"]), 0)) + 1
	var rally := -1
	var rally_n := -1
	for p in stacks:
		if dist.has(p) and int(dist[p]) <= 1 and sim.military.supply_level(n.id, p) >= 1 and int(stacks[p]) > rally_n:
			rally = p
			rally_n = int(stacks[p])
	var want := mini(3, units.size() - guards) if mode != "defend" else 1
	var chase := _pursuit(n.id, enemies) if mode != "defend" else []
	for u in units:
		if bool(u.get("guard", false)):
			u.erase("guard")
			continue
		if not (u["path"] as Array).is_empty() and mode == "ai":
			continue
		var p := int(u["p"])
		# a fresh unit next to a beaten army leaves its siege to finish it
		if not chase.is_empty() and float(u["hp"]) >= 50.0 and sim.campaign.org_ratio(u) >= 0.5 and not sim.campaign.in_fight(u):
			var hit := -1
			for q in sim.neighbors_of(p):
				if int(q) in chase and sim.military.step_targets(n.id, p).has(int(q)):
					hit = int(q)
					break
			if hit >= 0 and (not sim.realtime or _rt_attack_ok(n, u, [hit], enemies)):
				u["path"] = [hit]
				continue
		if float(u["hp"]) < 40.0 and sim.military.supply_level(n.id, p) == 2 and mode != "defend":
			continue
		if not dist.has(p):
			continue
		var d := int(dist[p])
		if mode == "defend" and d == 0:
			u["path"] = []
			continue
		if d <= 1 and mode != "defend" and int(stacks.get(p, 0)) < want and p != rally and rally >= 0:
			sim.military.order_move(int(u["id"]), rally)
			continue
		if d <= 1 and mode != "defend" and int(stacks.get(p, 0)) < want:
			u["path"] = []     # wait for the others to arrive
			continue
		var path := []
		var cur := p
		for i in 4:
			var best := -1
			var bd: int = dist.get(cur, 999)
			for q in sim.military.step_targets(n.id, cur):
				if dist.has(q) and int(dist[q]) < bd:
					bd = int(dist[q])
					best = q
			if best == -1:
				break
			path.append(best)
			cur = best
			if bd == 0:
				break
		if sim.realtime and not path.is_empty() and not _rt_attack_ok(n, u, path, enemies):
			u["path"] = []     # not strong or rested enough: wait for more men
			continue
		u["path"] = path


## Real time: march into an enemy army only when rested and clearly stronger,
## counting the ground and how long the enemy has dug in. A beaten army does
## not throw itself at the same hill every week.
func _rt_attack_ok(n: NationRegistry.Nation, u: Dictionary, path: Array, enemies: Array) -> bool:
	var q := -1
	for step in path:
		for v in sim.units:
			if int(v["p"]) == int(step) and int(v["n"]) in enemies and not sim.military.is_naval(v):
				q = int(step)
				break
		if q >= 0:
			break
	if q < 0:
		return true
	if sim.campaign.org_ratio(u) < 0.7 or sim.campaign.routing(u):
		return false
	var ours := 0.0
	var from := int(path[path.find(q) - 1]) if path.find(q) > 0 else int(u["p"])
	for v in sim.units:
		if int(v["n"]) == n.id and (int(v["p"]) == int(u["p"]) or int(v["p"]) == from) and not sim.military.is_naval(v):
			ours += float(sim.military.unit_def(v)["attack"]) * float(v["hp"]) / 100.0 * (0.5 + 0.5 * sim.campaign.org_ratio(v))
	var theirs := 0.0
	var dug := 0
	for v in sim.units:
		if int(v["p"]) == q and int(v["n"]) in enemies and not sim.military.is_naval(v):
			theirs += float(sim.military.unit_def(v)["defense"]) * float(v["hp"]) / 100.0 * (0.5 + 0.5 * sim.campaign.org_ratio(v))
			dug = maxi(dug, int(v.get("dug", 0)))
	var ground: float = {"hills": 1.3, "mountains": 1.6, "marsh": 1.3}.get(sim.military.terrain_key(q), 1.0)
	theirs *= ground * (1.0 + minf(dug, 60) / 200.0)
	# a desperate defender of its own capital still fights back
	var home := sim.nations.owner_of[q] == n.id
	return ours >= theirs * (1.05 if home else 1.25)


func _steps(n: NationRegistry.Nation, u: Dictionary, to: int) -> int:
	var path := sim.military.find_path(n.id, int(u["p"]), to, 600)
	return path.size() if not path.is_empty() or int(u["p"]) == to else 999


## Ships wait in the port that faces the enemy coast: they escort crossings and blockade.
func _move_fleet(n: NationRegistry.Nation) -> void:
	if sim.era_rule("war_mode") == "units" and not sim.civ.on():
		NavalAI.operate(sim, n)
		return
	var port := _home_port(n)
	if port <= 0:
		return
	for u in sim.military.units_of(n.id):
		if sim.military.is_naval(u) and int(u["p"]) != port and (u["path"] as Array).is_empty():
			sim.military.order_move(int(u["id"]), port)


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
