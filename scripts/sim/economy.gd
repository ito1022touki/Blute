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


## One province's yearly figures for its owner (0 if it is occupied).
func province_yield(pid: int, n: NationRegistry.Nation) -> Dictionary:
	var t := province_terrain(pid)
	var p: float = sim.pop[pid]
	var sp := sqrt(p)
	var occupied := sim.controller[pid] != n.id
	var f := 0.0 if occupied else 1.0
	var tax := (0.3 + sp * 0.12) * (1.0 + sim.building_stat(pid, "tax") + sim.stat(n, "tax")) * f
	var prod := float(t.get("production", 1.0)) * (0.4 + sp * 0.08) \
		* (1.0 + sim.building_stat(pid, "production") + sim.stat(n, "production")) * f
	var mp := p * 0.0004 * (1.0 + sim.building_stat(pid, "manpower") + sim.stat(n, "manpower")) * f
	if sim.era == "modern":
		tax *= 0.35
		prod *= 0.35
		mp *= 0.12
	return {"tax": tax, "production": prod, "manpower": mp}


func income(n: NationRegistry.Nation) -> Dictionary:
	var tax := 0.0
	var prod := 0.0
	var mp := 0.0
	var tpop := 0.0
	var libs := 0.0
	var stability_b := 0.0
	var provs := sim.provinces_of(n.id)
	for pid in provs:
		var y := province_yield(pid, n)
		tax += y["tax"]
		prod += y["production"]
		mp += y["manpower"]
		tpop += sim.pop[pid]
		libs += sim.building_stat(pid, "research")
		stability_b += sim.building_stat(pid, "stability")
	var sf := stab_factor(n)
	tax *= sf
	var count := maxf(provs.size(), 1)
	var research := (2.0 + sqrt(tpop) * 0.25) * (1.0 + sim.stat(n, "research") + libs / count * 0.5)
	if sim.era == "modern":
		research *= 0.3
	var upkeep := sim.military.upkeep(n)
	return {
		"tax": tax, "production": prod, "manpower": mp, "research": research, "upkeep": upkeep,
		"net": tax - upkeep, "pop": tpop, "building_stability": stability_b / count * 8.0,
	}


func process_turn() -> void:
	for n in sim.alive_nations():
		_nation_turn(n)
	_construction()
	sim.military.process_recruits()
	_growth()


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


func _research(n: NationRegistry.Nation, points: float) -> void:
	if n.research_tech == "" or n.techs.has(n.research_tech) or not can_research(n, n.research_tech):
		n.research_tech = ""
		var opts := available_techs(n)
		if opts.is_empty():
			n.research_progress = minf(n.research_progress + points, 400.0)
			return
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
		n.research_tech = sim.ai.pick_tech(n, next) if not next.is_empty() else ""


func tech_cost(n: NationRegistry.Nation, tid: String) -> float:
	var t := sim.rules.tech(tid)
	var cost := float(t.get("cost", 100))
	# Knowledge spreads: cheaper when a neighbour already knows it.
	for other in sim.neighbor_nations(n.id):
		var o := sim.nation(other)
		if o != null and o.techs.has(tid):
			cost *= 0.75
			break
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
	if sim.build_item[pid] != -1:
		return "다른 공사 중입니다"
	if b.has("requires_tech") and not n.techs.has(b["requires_tech"]):
		return "%s 연구가 필요합니다" % sim.rules.tech(b["requires_tech"]).get("name", "")
	if b.get("coastal", false) and not sim.map.get_province(pid).get("coastal", false):
		return "해안에만 지을 수 있습니다"
	if n.gold < float(b["cost_gold"]) or n.production < float(b["cost_prod"]):
		return "금 %d, 생산 %d가 필요합니다" % [b["cost_gold"], b["cost_prod"]]
	return ""


func build(n: NationRegistry.Nation, pid: int, bid: String) -> bool:
	if can_build(n, pid, bid) != "":
		return false
	var b := sim.rules.building(bid)
	n.gold -= float(b["cost_gold"])
	n.production -= float(b["cost_prod"])
	sim.build_item[pid] = sim.rules.building_index[bid]
	sim.build_left[pid] = int(b.get("turns", 1))
	sim.build_by[pid] = n.id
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
	if n.gold < c["gold"] or n.production < c["production"]:
		return "금 %d, 생산 %d가 필요합니다" % [int(c["gold"]), int(c["production"])]
	return ""


func settle(n: NationRegistry.Nation, pid: int) -> bool:
	if can_settle(n, pid) != "":
		return false
	var c := settle_cost(pid)
	n.gold -= c["gold"]
	n.production -= c["production"]
	sim.build_item[pid] = -2
	sim.build_left[pid] = 2
	sim.build_by[pid] = n.id
	return true


func _construction() -> void:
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
			continue
		sim.build_left[pid] -= 1
		if sim.build_left[pid] > 0:
			continue
		sim.build_item[pid] = -1
		if item == -2:
			sim.nations.transfer(PackedInt32Array([pid]), by)
			sim.controller[pid] = by
			sim.core[pid] = by
			sim.notify("%s %s 땅을 개척했습니다." % [Simulation.jo(sim.nation(by).name, "가"), sim.map.get_province(pid)["name"]], "build", [by])
			sim.map_changed.emit()
		else:
			sim.buildings[pid] |= 1 << item
			sim.notify("%s에 %s 완공" % [sim.map.get_province(pid)["name"], sim.rules.buildings[item]["name"]], "build", [by])


func _growth() -> void:
	var g := float(sim.era_rule("growth"))
	for pid in range(1, sim.pop.size()):
		var o := sim.nations.owner_of[pid]
		var n: NationRegistry.Nation = sim.nation(o) if o != 0 else null
		var p: float = sim.pop[pid]
		var cap := pop_cap(pid, n)
		var rate := g
		if n != null:
			rate *= (1.0 + sim.stat(n, "growth") + sim.building_stat(pid, "growth")) * (0.5 + n.stability / 100.0)
		if sim.controller[pid] != o:
			rate *= 0.3
		var t := province_terrain(pid)
		var food := float(t.get("food", 1.0)) * (1.0 + sim.building_stat(pid, "food") + (sim.stat(n, "food") if n else 0.0))
		if food < 1.0:
			rate *= 0.5
		if p > cap:
			sim.pop[pid] = maxf(0.3, p - (p - cap) * 0.2)
		else:
			sim.pop[pid] = p + p * rate * (1.0 - p / cap)


func pop_cap(pid: int, n: NationRegistry.Nation) -> float:
	var cap: float = sim.pop_cap[pid] * (1.0 + sim.building_stat(pid, "cap") + sim.building_stat(pid, "food") * 0.3)
	if n != null:
		cap *= 1.0 + sim.stat(n, "food") * 0.5
	return cap
