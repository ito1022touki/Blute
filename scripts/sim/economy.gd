class_name Economy
extends RefCounted
## Income, population growth, construction, settling and research.

const START_TECHS := {
	"mediterranean": ["bronze", "agriculture", "writing", "masonry", "currency", "sailing"],
	"middle_east": ["bronze", "agriculture", "writing", "masonry", "currency"],
	"east_asia": ["bronze", "agriculture", "writing", "masonry"],
	"south_asia": ["bronze", "agriculture", "writing", "masonry"],
	"steppe": ["bronze", "horseback"],
	"european_tribal": ["bronze", "agriculture"],
	"african": ["agriculture"],
	"american": ["agriculture"],
	"generic": [],
}

var sim: Simulation
var settle_queue: Array = []     ## [nation id, pid] waiting to be settled, in order (SettleQueue)


func _init(s: Simulation) -> void:
	sim = s


func base_cap(pid: int) -> float:
	var p := sim.map.get_province(pid)
	var t: Dictionary = sim.rules.terrain.get(p.get("terrain", "plains"), {})
	var cap := float(p.get("area_km2", 1000.0)) / 1000.0 * float(t.get("cap", 5.0))
	if p.get("coastal", false):
		cap *= 1.2
	return maxf(cap, sim.pop[pid] * 1.4 + 2.0)


func init_nation(n: NationRegistry.Nation) -> void:
	if sim.era == "ancient":
		for t in START_TECHS.get(n.culture, []):
			n.techs[t] = true
		if n.gov == "republic":
			for t in ["philosophy", "law", "political_theory"]:
				n.techs[t] = true
		if n.gov == "theocracy":
			for t in ["writing", "philosophy", "theology"]:
				n.techs[t] = true
	else:
		n.techs["industry"] = true
		if n.gov == "democracy":
			n.techs["mass_education"] = true
	var inc := income(n)
	n.gold = 20.0 + inc["tax"] * 3.0
	n.manpower = 8.0 + inc["manpower"] * 4.0
	n.production = 15.0 + inc["production"] * 3.0
	n.last = inc


func province_terrain(pid: int) -> Dictionary:
	return sim.rules.terrain.get(sim.map.get_province(pid).get("terrain", "plains"), {})


func stab_factor(n: NationRegistry.Nation) -> float:
	return 0.6 + n.stability / 250.0


## Food a farming thousand grows on this land. Terrain sets it, but never below what
## fed the province's people when the scenario starts: the starting populations are
## historical, so whatever fed them (oases, irrigation, fishing) is assumed to exist.
func fertility(pid: int) -> float:
	if sim.fertility.size() > pid and sim.fertility[pid] > 0.0:
		return sim.fertility[pid]
	return float(province_terrain(pid).get("food", 1.0))


func init_fertility() -> void:
	sim.fertility = PackedFloat32Array()
	sim.fertility.resize(sim.pop.size())
	var k := 0.55 * (3.2 if sim.era == "modern" else 1.0)
	for pid in range(1, sim.pop.size()):
		var p: float = sim.pop[pid]
		var r := maxf(p - sim.urban[pid], 0.01)
		var needed := p * 1.08 / (r * k)
		sim.fertility[pid] = maxf(float(province_terrain(pid).get("food", 1.0)), needed)


## How well the realm trades: peace, coasts, markets and know-how. 1.0 is ordinary.
## Returns [index, parts] where parts lists [label, change].
func trade_breakdown(n: NationRegistry.Nation) -> Array:
	var parts := []
	var provs := sim.provinces_of(n.id)
	var coast := 0
	var bld := 0.0
	for pid in provs:
		if sim.map.get_province(pid).get("coastal", false):
			coast += 1
		bld += sim.building_stat(pid, "trade")
	var cnt := maxf(provs.size(), 1)
	var idx := 1.0
	var c := 0.5 * coast / cnt
	if c > 0.001:
		parts.append(["바다로 열린 땅", c])
	var b := bld / cnt + sim.stat(n, "trade")
	if absf(b) > 0.001:
		parts.append(["시장, 항구, 기술", b])
	var partners := 0
	for o in sim.neighbor_nations(n.id):
		if not sim.diplomacy.at_war_with(n.id, o):
			partners += 1
	var pa := minf(partners, 6) * 0.04
	if pa > 0.0:
		parts.append(["평화로운 이웃 %d" % partners, pa])
	idx += c + b + pa
	var wars := sim.diplomacy.wars_of(n.id).size()
	if wars > 0:
		var wf := maxf(0.5, pow(0.85, wars))
		parts.append(["전쟁 %d개" % wars, idx * (wf - 1.0)])
		idx *= wf
	return [idx, parts]


func trade_index(n: NationRegistry.Nation) -> float:
	if n == null:
		return 1.0
	if n.last.has("trade_index") and int(n.last.get("turn", -1)) == sim.turn:
		return float(n.last["trade_index"])
	return float(trade_breakdown(n)[0])


## One province's yearly figures for its owner (0 if it is occupied).
## Towns pay most of the tax and do the research; the countryside grows the food,
## does the heavy work and fills the ranks.
const BLOCKADE_KEEP := 0.6    ## share of tax and production left while an enemy fleet blockades the harbor


func province_yield(pid: int, n: NationRegistry.Nation, ti := -1.0) -> Dictionary:
	var t := province_terrain(pid)
	var p: float = sim.pop[pid]
	var u: float = minf(sim.urban[pid], p) if sim.urban.size() > pid else 0.0
	var r := maxf(p - u, 0.0)
	var occupied := sim.controller[pid] != n.id
	var f := 0.0 if occupied else 1.0
	if ti < 0.0:
		ti = trade_index(n)
	var modern := sim.era == "modern"
	var k_tax := 0.22 if modern else 0.8
	var k_prod := 0.35 if modern else 1.0
	var k_mp := 0.12 if modern else 1.0
	var tax_base := 0.25 * k_tax
	var tax_rural := sqrt(r) * 0.07 * k_tax
	var tax_town := sqrt(u) * 0.17 * ti * k_tax
	var tax_mult := 1.0 + sim.building_stat(pid, "tax") + sim.stat(n, "tax")
	var tp := float(t.get("production", 1.0))
	var prod_base := tp * 0.4 * k_prod
	var prod_rural := tp * sqrt(r) * 0.055 * k_prod
	var prod_town := sqrt(u) * 0.06 * k_prod
	var prod_mult := 1.0 + sim.building_stat(pid, "production") + sim.stat(n, "production")
	var mp_rural := r * 0.00045 * k_mp
	var mp_town := u * 0.0002 * k_mp
	var mp_mult := 1.0 + sim.building_stat(pid, "manpower") + sim.stat(n, "manpower")
	var food_mult := 1.0 + sim.building_stat(pid, "food") + sim.stat(n, "food")
	if Rivers.on_river(pid):
		food_mult += Rivers.FOOD_BONUS
	var food := r * 0.55 * fertility(pid) * food_mult * (3.2 if modern else 1.0)
	if occupied:
		food *= 0.3
	var river_food := food * Rivers.FOOD_BONUS / food_mult if Rivers.on_river(pid) else 0.0
	# an enemy fleet at the harbor cuts the sea trade: a quarter of tax and production
	var blockade := not occupied and sim.military != null and sim.military.harbor_blockaded(pid)
	var bk := BLOCKADE_KEEP if blockade else 1.0
	return {
		"tax": (tax_base + tax_rural + tax_town) * tax_mult * f * bk,
		"production": (prod_base + prod_rural + prod_town) * prod_mult * f * bk,
		"blockade": blockade,
		"manpower": (mp_rural + mp_town) * mp_mult * f,
		"food": food, "need": p, "urban": u, "river_food": river_food,
		# pieces for the breakdown tooltips
		"tax_base": tax_base * f, "tax_rural": tax_rural * f, "tax_town": tax_town * f, "tax_mult": tax_mult,
		"prod_base": prod_base * f, "prod_rural": prod_rural * f, "prod_town": prod_town * f, "prod_mult": prod_mult,
		"mp_rural": mp_rural * f, "mp_town": mp_town * f, "mp_mult": mp_mult,
		"occupied": occupied,
	}


## The realm's yearly accounts. With detail, also why each number is what it is:
## result["parts"][key] = Array of [label, amount] that add up to the number.
func income(n: NationRegistry.Nation, detail := false) -> Dictionary:
	var acc := {}
	for k in ["tax", "production", "manpower", "food", "need", "urban", "tax_base", "tax_rural", "tax_town",
			"prod_base", "prod_rural", "prod_town", "mp_rural", "mp_town", "river_food"]:
		acc[k] = 0.0
	var tax_bonus := 0.0
	var prod_bonus := 0.0
	var mp_bonus := 0.0
	var tpop := 0.0
	var libs := 0.0
	var stability_b := 0.0
	var occ := 0
	var occ_tax := 0.0
	var tb := trade_breakdown(n)
	var ti: float = tb[0]
	var provs := sim.provinces_of(n.id)
	for pid in provs:
		var y := province_yield(pid, n, ti)
		for k in acc:
			acc[k] += float(y[k])
		tax_bonus += (y["tax_base"] + y["tax_rural"] + y["tax_town"]) * (y["tax_mult"] - 1.0)
		prod_bonus += (y["prod_base"] + y["prod_rural"] + y["prod_town"]) * (y["prod_mult"] - 1.0)
		mp_bonus += (y["mp_rural"] + y["mp_town"]) * (y["mp_mult"] - 1.0)
		if y["occupied"]:
			occ += 1
		tpop += sim.pop[pid]
		libs += sim.building_stat(pid, "research")
		stability_b += sim.building_stat(pid, "stability")
	var sf := stab_factor(n)
	var tax: float = acc["tax"] * sf
	var fee := sim.diplomacy.entrepot_fee(n) if sim.diplomacy != null else 0.0
	tax += fee
	var count := maxf(provs.size(), 1)
	var army_food := sim.military.food_upkeep(n) if sim.era_rule("war_mode") == "units" else 0.0
	acc["need"] += army_food
	var food_ratio: float = acc["food"] / maxf(acc["need"], 0.001)
	var r_base := 2.0
	var r_town := sqrt(acc["urban"]) * 0.55
	var r_pop := sqrt(tpop) * 0.08
	var r_mult := 1.0 + sim.stat(n, "research") + libs / count * 0.5
	var k_res := 0.16 if sim.era == "modern" else 1.0
	var research := (r_base + r_town + r_pop) * r_mult * k_res
	var upkeep := sim.military.upkeep(n)
	var out := {
		"tax": tax, "production": acc["production"], "manpower": acc["manpower"], "research": research,
		"upkeep": upkeep, "net": tax - upkeep, "pop": tpop, "urban": acc["urban"],
		"building_stability": stability_b / count * 8.0, "food_ratio": snappedf(food_ratio, 0.001), "trade_index": snappedf(ti, 0.001),
		"turn": sim.turn, "battles": int(n.last.get("battles", 0)),
	}
	if detail:
		var parts := {}
		parts["tax"] = [["기본", acc["tax_base"]], ["농촌", acc["tax_rural"]], ["도시 (교역 ×%.2f)" % ti, acc["tax_town"]],
			["건물, 기술, 이념", tax_bonus], ["안정도 ×%.2f" % sf, acc["tax"] * (sf - 1.0)]]
		if fee > 0.0:
			parts["tax"].append(["중계 무역 (작은 항구 나라)", fee])
		parts["net"] = [["세금", tax], ["군대 유지비", -upkeep]]
		var tr_out := sim.diplomacy.tribute_paid(n.id)
		if tr_out > 0.0:
			parts["net"].append(["바치는 조공", -tr_out])
		parts["production"] = [["기본 (지형)", acc["prod_base"]], ["농촌", acc["prod_rural"]], ["도시 공방", acc["prod_town"]],
			["건물, 기술, 이념", prod_bonus]]
		parts["manpower"] = [["농촌 장정", acc["mp_rural"]], ["도시 장정", acc["mp_town"]], ["건물, 기술, 이념", mp_bonus]]
		parts["research"] = [["기본", r_base * k_res], ["도시 인구", r_town * k_res], ["전체 인구", r_pop * k_res],
			["도서관, 기술", (r_base + r_town + r_pop) * (r_mult - 1.0) * k_res]]
		parts["food"] = [["생산", acc["food"] - acc["river_food"]], ["백성이 먹는 양", -(acc["need"] - army_food)], ["군량 (병사와 말)", -army_food]]
		if acc["river_food"] > 0.0:
			parts["food"].insert(1, ["강가의 기름진 땅 (+%d%%)" % int(Rivers.FOOD_BONUS * 100.0), acc["river_food"]])
		parts["trade"] = [["기본", 1.0]] + tb[1]
		if occ > 0:
			parts["tax"].append(["점령당한 땅 %d곳 (거두지 못함)" % occ, 0.0])
		out["parts"] = parts
	return out


## Construction steps: months in real time (four to an old turn), turns otherwise.
func build_time(b: Dictionary) -> int:
	return int(b.get("turns", 1)) * (4 if sim.realtime else 1)


## What part of a ten-year yield arrives in one year of real time (1 in turns),
## so the screen can show yields per year.
func per_year(kind := "gold") -> float:
	if not sim.realtime:
		return 1.0
	match kind:
		"manpower":
			return 12.0 * MONTH * RT_MANPOWER
		"research":
			return 12.0 * MONTH * RT_RESEARCH
	return 12.0 * MONTH * RT_GOLD


## Steps (months in real time, turns otherwise) until `need` is met at a
## ten-year yield of `per_turn`.
## For research in real time pass the tech's full `cost` so the catch-up floor counts.
func steps_to(need: float, per_turn: float, kind := "research", cost := 0.0) -> int:
	if need <= 0.0:
		return 0
	if not sim.realtime:
		return 999 if per_turn <= 0.0 else ceili(need / per_turn)
	var per_month := per_turn * per_year(kind) / 12.0
	if kind == "research" and cost > 0.0:
		per_month = maxf(per_month, cost / RT_TECH_MAX_MONTHS)
	if per_month <= 0.0:
		return 999
	return ceili(need / per_month)


## "8개월" in real time, "2턴" in turns.
func time_text(steps: int) -> String:
	if not sim.realtime:
		return "%d턴" % steps
	if steps >= 24 and steps % 12 == 0:
		return "%d년" % (steps / 12)
	return "%d개월" % steps


# ------------------------------------------------------------------ real time

const MONTH := 1.0 / 120.0      ## a month is a hundred-and-twentieth of an old ten-year turn
## In real time wars are fought in months, not decades, so the purse fills faster
## than a hundred-and-twentieth of a turn's income a month: a year of real time
## brings 0.6 of an old turn's money, the young men come of age faster still,
## and learning moves at 0.4 of a turn a year. Costs stay as they were.
const RT_GOLD := 6.0
const RT_MANPOWER := 10.0
const RT_RESEARCH := 8.0
## Production stands in for missing gold: every gold short is paid with this
## much production (buildings, recruits, settling). Without it a small realm
## earned 5-10 gold a year while its workshops filled to the brim unused.
const PROD_PER_GOLD := 2.0


## And the other way: production missing is bought with gold, one for one.
const GOLD_PER_PROD := 1.0


func can_pay(n: NationRegistry.Nation, gold: float, prod: float) -> bool:
	var g := maxf(n.gold, 0.0)
	var p := maxf(n.production, 0.0)
	var short_g := maxf(gold - g, 0.0)
	var short_p := maxf(prod - p, 0.0)
	if short_g > 0.0 and short_p > 0.0:
		return false
	if short_g > 0.0:
		return p - prod >= short_g * PROD_PER_GOLD
	if short_p > 0.0:
		return g - gold >= short_p * GOLD_PER_PROD
	return true


## Takes the cost: each part from its own purse first, the other covering what is missing.
func pay(n: NationRegistry.Nation, gold: float, prod: float) -> void:
	var from_gold := clampf(n.gold, 0.0, gold)
	var from_prod := clampf(n.production, 0.0, prod)
	n.gold -= from_gold + (prod - from_prod) * GOLD_PER_PROD
	n.production -= from_prod + (gold - from_gold) * PROD_PER_GOLD


## Gold the realm can lay out, counting its production at the stand-in rate.
func spendable_gold(n: NationRegistry.Nation) -> float:
	return maxf(n.gold, 0.0) + maxf(n.production, 0.0) / PROD_PER_GOLD


static func need_text(gold: float, prod: float, extra := "") -> String:
	return "금 %d, 생산 %d%s가 필요합니다 (금이 모자라면 생산 %d로 금 1을, 생산이 모자라면 금으로 대신합니다)" % [int(gold), int(prod), extra, int(PROD_PER_GOLD)]


## Catch-up floor (QA #4): in real time no nation, however small or backward,
## spends more than about this many months on one tech.
const RT_TECH_MAX_MONTHS := 54.0


## Every month: taxes, upkeep, workshops, young men and research come in a month's worth.
func process_month() -> void:
	process_month_part(-1)


## One day's share of the month: the nations whose turn falls on this day of
## the month (part = day of month), or all of them (part = -1). Spread so no
## single day of real time carries every nation's books.
func process_month_part(part: int) -> void:
	for n in sim.alive_nations():
		if part >= 0 and n.id % Simulation.DAYS_PER_MONTH != part:
			continue
		var _pi := Prof.t()
		var inc := income(n)
		Prof.add("ec: income", _pi)
		n.gold += (inc["tax"] - inc["upkeep"]) * MONTH * RT_GOLD
		var p_add: float = inc["production"] * MONTH * RT_GOLD
		var pledge: float = p_add * NationProjects.share(sim, n.id)
		p_add -= pledge
		var p_more: float = n.production + p_add
		n.production = minf(p_more, 40.0 + inc["production"] * 6.0)
		# only this month's production can spill: a stock already above the limit
		# (the realm shrank) is cut as before, not poured into the project
		var spill: float = clampf(p_more - n.production, 0.0, p_add)
		var mp_cap: float = 10.0 + inc["manpower"] * 10.0
		n.manpower = minf(n.manpower + inc["manpower"] * MONTH * RT_MANPOWER, mp_cap)
		n.last = inc
		if spill + pledge > 0.0:
			NationProjects.spend(sim, n, spill + pledge)      # what the full stock cannot hold builds something
		if n.gold < 0.0:
			n.discontent = minf(100.0, n.discontent + 4.0 / 12.0)
			if sim.rng.randf() < 1.0 / 6.0:
				sim.military.desertion(n)
			if n.gold < -100.0:
				n.gold = -100.0
		_research(n, research_month(n, inc["research"]))
	if part <= 0:
		var _pk := Prof.t()
		_construction()
		Prof.add("ec: construction", _pk)


## A nation's own yearly review (on its month): nothing yet beyond the AI's.
func yearly(_n: NationRegistry.Nation) -> void:
	pass


## Once a year: people are born, die, move.
func process_year() -> void:
	_growth(0.1)


## Every ten years: town shares settle, timed effects wear off.
func process_decade() -> void:
	for n in sim.alive_nations():
		_tick_modifiers(n)
	sim.cities.process_turn()


func process_turn() -> void:
	for n in sim.alive_nations():
		_nation_turn(n)
	_construction()
	sim.military.process_recruits()
	_growth()
	sim.cities.process_turn()


func _nation_turn(n: NationRegistry.Nation) -> void:
	var inc := income(n)
	n.gold += inc["tax"] - inc["upkeep"]
	n.production = minf(n.production + inc["production"], 40.0 + inc["production"] * 6.0)
	var mp_cap: float = 10.0 + inc["manpower"] * 10.0
	n.manpower = minf(n.manpower + inc["manpower"], mp_cap)
	n.last = inc
	if n.gold < 0.0:
		# Unpaid armies desert and grumble.
		n.discontent = minf(100.0, n.discontent + 4.0)
		sim.military.desertion(n)
		if n.gold < -100.0:
			n.gold = -100.0
	_research(n, inc["research"])
	_tick_modifiers(n)


## One month's research points in real time: the nation's own learning, but never
## less than a share that finishes the tech at hand within RT_TECH_MAX_MONTHS.
func research_month(n: NationRegistry.Nation, per_turn: float) -> float:
	var pts := per_turn * MONTH * RT_RESEARCH
	var tid := n.research_tech
	var cost := tech_cost(n, tid) if tid != "" and not sim.rules.tech(tid).is_empty() else 100.0
	return maxf(pts, cost / RT_TECH_MAX_MONTHS)


func _research(n: NationRegistry.Nation, points: float) -> void:
	if n.research_tech == "" or n.techs.has(n.research_tech) or not can_research(n, n.research_tech):
		n.research_tech = ""
		var opts := available_techs(n)
		# The player picks by hand (setting "연구·노선 자동 선택" off): points wait in the bank.
		var queued := queued_tech(n)
		if queued != "":
			n.research_tech = queued
		elif opts.is_empty() or not _auto_picks(n):
			n.research_progress = minf(n.research_progress + points, 400.0)
			return
		else:
			n.research_tech = sim.ai.pick_tech(n, opts)
	n.research_progress += points
	var cost := tech_cost(n, n.research_tech)
	if n.research_progress >= cost:
		n.research_progress -= cost
		n.techs[n.research_tech] = true
		sim.invalidate_stats(n)
		sim.notify("%s: %s 연구를 마쳤습니다." % [n.name, sim.rules.tech(n.research_tech)["name"]], "tech", [n.id])
		# Start the next one straight away so research never sits idle; the player can change it.
		var next := available_techs(n)
		n.research_tech = queued_tech(n)
		if n.research_tech == "" and not next.is_empty() and _auto_picks(n):
			n.research_tech = sim.ai.pick_tech(n, next)
		if n.research_tech == "":
			n.research_progress = minf(n.research_progress, 400.0)


## The player's next research from the queue made on the research page, or "".
func queued_tech(n: NationRegistry.Nation) -> String:
	if n.id != sim.player:
		return ""
	var q: Array = sim.pick_queue["tech"]
	while not q.is_empty():
		var tid: String = q[0]
		if n.techs.has(tid) or sim.rules.tech(tid).is_empty():
			q.pop_front()
			continue
		if can_research(n, tid):
			q.pop_front()
			return tid
		return ""
	return ""


## AI nations always choose their next research; the player only with the setting on.
func _auto_picks(n: NationRegistry.Nation) -> bool:
	return n.id != sim.player or sim.player_auto_pick or n.exiled


func tech_cost(n: NationRegistry.Nation, tid: String) -> float:
	var t := sim.rules.tech(tid)
	var cost := float(t.get("cost", 100))
	# Knowledge spreads: cheaper when a neighbour already knows it.
	for other in sim.neighbor_nations(n.id):
		var o := sim.nation(other)
		if o != null and o.techs.has(tid):
			cost *= 0.75
			break
	# Catch-up: the more of the world already knows it, the cheaper (up to -30%).
	var alive := sim.alive_nations()
	if alive.size() > 1:
		var know := 0
		for o in alive:
			if o != n and o.techs.has(tid):
				know += 1
		cost *= 1.0 - 0.3 * float(know) / float(alive.size() - 1)
	return cost


func can_research(n: NationRegistry.Nation, tid: String) -> bool:
	var t := sim.rules.tech(tid)
	if t.is_empty() or t.get("era") != sim.era or n.techs.has(tid):
		return false
	for r in t.get("requires", []):
		if not n.techs.has(r):
			return false
	return true


func available_techs(n: NationRegistry.Nation) -> Array:
	var out := []
	for t in sim.rules.techs:
		if can_research(n, t["id"]):
			out.append(t["id"])
	return out


func _tick_modifiers(n: NationRegistry.Nation) -> void:
	var keep := []
	var changed := false
	for m in n.modifiers:
		var t := int(m.get("turns", 0))
		if t == 0:
			keep.append(m)
		elif t > 1:
			m["turns"] = t - 1
			keep.append(m)
		else:
			changed = true
	n.modifiers = keep
	if changed:
		sim.invalidate_stats(n)


# ------------------------------------------------------------------ construction

func can_build(n: NationRegistry.Nation, pid: int, bid: String) -> String:
	## Returns "" when allowed, otherwise the reason (Korean, for the UI).
	var b := sim.rules.building(bid)
	if b.is_empty():
		return "알 수 없는 건물"
	if sim.nations.owner_of[pid] != n.id or sim.controller[pid] != n.id:
		return "내 땅이 아닙니다"
	if b.get("era") != sim.era and not (sim.era == "modern" and b.get("era") == "ancient"):
		return "이 시대의 건물이 아닙니다"
	if sim.has_building(pid, bid):
		return "이미 있습니다"
	if b.get("wonder", false):
		if sim.wonder_at.has(bid):
			var o := sim.nation(sim.nations.owner_of[int(sim.wonder_at[bid])])
			return "이미 %s 세웠습니다" % Simulation.jo(o.name if o != null else "다른 나라", "가")
		if pid != n.capital and not bool(sim.cities.main_city(pid).get("great", false)):
			return "수도나 위대한 도시에만 세울 수 있습니다"
		var idx: int = sim.rules.building_index[bid]
		for q in range(1, sim.build_item.size()):
			if sim.build_item[q] == idx and sim.build_by[q] == n.id:
				return "이미 짓고 있습니다"
	if sim.build_item[pid] != -1:
		return "다른 공사 중입니다"
	if b.has("requires_tech") and not n.techs.has(b["requires_tech"]):
		return "%s 연구가 필요합니다" % sim.rules.tech(b["requires_tech"]).get("name", "")
	return site_reason(n, pid, bid)


## What the place and the realm need for a building, whether the slot is free
## or not (the queue asks this too): its era, the research, and the sea for a
## harbor. "" when the place will do.
func site_reason(n: NationRegistry.Nation, pid: int, bid: String) -> String:
	var b := sim.rules.building(bid)
	if b.is_empty():
		return "알 수 없는 건물"
	if b.get("era") != sim.era and not (sim.era == "modern" and b.get("era") == "ancient"):
		return "이 시대의 건물이 아닙니다"
	if b.has("requires_tech") and not n.techs.has(b["requires_tech"]):
		return "%s 연구가 필요합니다" % sim.rules.tech(b["requires_tech"]).get("name", "")
	if not fits_land(pid, b):
		return "바다에 닿은 땅에만 지을 수 있습니다"
	return ""


## Takes away sea-only buildings standing or waiting inland (older saves).
## Returns how many were taken.
func clear_inland_harbors() -> int:
	var gone := 0
	for i in sim.rules.buildings.size():
		var b: Dictionary = sim.rules.buildings[i]
		if not b.get("coastal", false):
			continue
		for pid in range(1, sim.buildings.size()):
			if fits_land(pid, b):
				continue
			if (sim.buildings[pid] >> i) & 1 == 1:
				sim.buildings[pid] &= ~(1 << i)
				gone += 1
			var q: Array = sim.build_queue.get(pid, [])
			if q.has(i):
				var q2 := q.duplicate()
				q2.erase(i)
				if q2.is_empty():
					sim.build_queue.erase(pid)
				else:
					sim.build_queue[pid] = q2
	return gone


## A harbor (and the lighthouse) only where the land meets the sea.
func fits_land(pid: int, b: Dictionary) -> bool:
	return not b.get("coastal", false) or bool(sim.map.get_province(pid).get("coastal", false))


func build(n: NationRegistry.Nation, pid: int, bid: String) -> bool:
	if can_build(n, pid, bid) != "":
		return false
	var b := sim.rules.building(bid)
	# nothing paid now: the work is paid off from production month by month (CityWorks)
	CityWorks.start(sim, pid, sim.rules.building_index[bid], n.id, build_time(b))
	if b.get("wonder", false):
		# a race the whole world hears about
		sim.notify("%s %s 짓기 시작했습니다 (%s)" % [Simulation.jo(n.name, "가"), Simulation.jo(b["name"], "를"), time_text(build_time(b))],
			"world", [n.id], pid, "wonder_start")
	return true


func settle_cost(pid: int) -> Dictionary:
	return {"gold": 20.0 + sim.pop[pid] * 0.15, "production": 10.0}


func can_settle(n: NationRegistry.Nation, pid: int) -> String:
	if sim.era != "ancient":
		return "고대에만 개척할 수 있습니다"
	if sim.nations.owner_of[pid] != 0:
		return "주인 없는 땅이 아닙니다"
	if sim.build_item[pid] != -1:
		return "이미 누군가 개척 중입니다"
	var reach := false
	for q in sim.neighbors_of(pid):
		if sim.nations.owner_of[q] == n.id:
			reach = true
			break
	if not reach and n.techs.has("sailing") and sim.sea_links.has(pid):
		for q in sim.sea_links[pid]:
			if sim.nations.owner_of[q] == n.id:
				reach = true
				break
	if not reach:
		return "내 땅과 붙어 있어야 합니다"
	var c := settle_cost(pid)
	if not can_pay(n, c["gold"], c["production"]):
		return need_text(c["gold"], c["production"])
	return ""


func settle(n: NationRegistry.Nation, pid: int) -> bool:
	if can_settle(n, pid) != "":
		return false
	var c := settle_cost(pid)
	pay(n, c["gold"], c["production"])
	CityWorks.start(sim, pid, -2, n.id, 6 if sim.realtime else 2)
	return true


func _construction() -> void:
	var settled := false
	var go := CityWorks.pay_month(sim)
	for pid in range(1, sim.build_item.size()):
		var item := sim.build_item[pid]
		if item == -1:
			continue
		var by := sim.build_by[pid]
		if item == -2:
			# settling: cancelled if someone else took the land meanwhile
			if sim.nations.owner_of[pid] != 0 or sim.nation(by) == null or not sim.nation(by).is_alive():
				sim.build_item[pid] = -1
				continue
		elif sim.nations.owner_of[pid] != by or sim.controller[pid] != by:
			sim.build_item[pid] = -1
			sim.build_queue.erase(pid)
			continue
		if not go.has(pid):
			continue      # waiting for production: the timer holds
		sim.build_left[pid] -= 1
		if sim.build_left[pid] > 0:
			continue
		settled = finish_work(pid) or settled
	if settled:
		sim.map_changed.emit()      # once for all the land settled this month, not once each
	SettleQueue.pump(sim)


## A work is done: the building stands (or the land is settled); the queue moves.
## Returns true for settled land (the map needs a redraw).
func finish_work(pid: int) -> bool:
	var item := sim.build_item[pid]
	var by := sim.build_by[pid]
	var settled := false
	if item == -1:
		return false
	sim.build_item[pid] = -1
	sim.build_owed[pid] = 0.0
	if true:
		if item == -2:
			sim.nations.cause = "settle"
			sim.nations.transfer(PackedInt32Array([pid]), by)
			sim.controller[pid] = by
			sim.ctrl_ver += 1
			sim.core[pid] = by
			sim.notify("%s %s 땅을 개척했습니다." % [Simulation.jo(sim.nation(by).name, "가"), sim.place_name(pid)], "build", [by])
			settled = true
		elif sim.rules.buildings[item].get("wonder", false):
			_finish_wonder(pid, item, by)
		else:
			sim.buildings[pid] |= 1 << item
			sim.notify("%s에 %s 완공" % [sim.place_name(pid), sim.rules.buildings[item]["name"]], "build", [by])
	if sim.build_queue.has(pid):
		CityWorks.next_from_queue(sim, pid)
	return settled


func _finish_wonder(pid: int, item: int, by: int) -> void:
	var b: Dictionary = sim.rules.buildings[item]
	var n := sim.nation(by)
	if n == null:
		return
	if sim.wonder_at.has(b["id"]):
		# someone finished first this very turn: half the work comes back as production
		var back := CityWorks.work_of(b) * 0.5
		n.production += back
		sim.notify("%s 다른 나라가 먼저 세웠습니다. 들인 생산의 절반(%d)을 돌려받았습니다" % [Simulation.jo(b["name"], "는"), int(back)], "build", [by], pid, "wonder_lost")
		return
	sim.buildings[pid] |= 1 << item
	sim.wonder_at[b["id"]] = pid
	sim.invalidate_stats(n)
	sim.notify("%s %s %s 완성했습니다. 명성 +%d" % [Simulation.jo(n.name, "가"), sim.cities.town_name(pid) + "에", Simulation.jo(b["name"], "를"), int(b.get("fame", 0))],
		"world", [by], pid, "wonder")
	n.history.append({"turn": sim.turn, "year": sim.years_label(), "text": "%s 완성" % b["name"]})
	# everyone else racing for it loses the race
	for q in range(1, sim.build_item.size()):
		if sim.build_item[q] == item and q != pid:
			var o := sim.nation(sim.build_by[q])
			var back := CityWorks.paid(sim, q) * 0.5
			sim.build_item[q] = -1
			sim.build_owed[q] = 0.0
			if o != null:
				o.production += back
				sim.notify("%s %s 먼저 세워 우리 공사가 멈췄습니다. 들인 생산의 절반(%d)을 돌려받았습니다" % [Simulation.jo(n.name, "가"), Simulation.jo(b["name"], "를"), int(back)],
					"build", [o.id], q, "wonder_lost")


func _growth(dt := 1.0) -> void:
	var g := float(sim.era_rule("growth")) * dt
	for pid in range(1, sim.pop.size()):
		var o := sim.nations.owner_of[pid]
		var n: NationRegistry.Nation = sim.nation(o) if o != 0 else null
		var p: float = sim.pop[pid]
		var cap := pop_cap(pid, n)
		var rate := g
		var food_ratio := 1.0
		if n != null:
			rate *= (1.0 + sim.stat(n, "growth") + sim.building_stat(pid, "growth")) * (0.5 + n.stability / 100.0)
			food_ratio = float(n.last.get("food_ratio", 1.0))
			# Granaries are shared across the realm: a surplus speeds growth, a shortfall stops it.
			rate *= clampf(food_ratio - 0.15, 0.0, 1.3)
		if sim.controller[pid] != o:
			rate *= 0.3
			sim.pop[pid] = p * pow(0.99, dt)      # war on the doorstep: people die or flee
			p = sim.pop[pid]
		if food_ratio < 0.9:
			# famine
			sim.pop[pid] = maxf(0.3, p - p * (0.9 - food_ratio) * 0.06 * dt)
			continue
		if p > cap:
			sim.pop[pid] = maxf(0.3, p - (p - cap) * 0.2 * dt)
		else:
			sim.pop[pid] = p + p * rate * (1.0 - p / cap)


func pop_cap(pid: int, n: NationRegistry.Nation) -> float:
	var cap: float = sim.pop_cap[pid] * (1.0 + sim.building_stat(pid, "cap") + sim.building_stat(pid, "food") * 0.3)
	if n != null:
		cap *= 1.0 + sim.stat(n, "food") * 0.5
	return cap
