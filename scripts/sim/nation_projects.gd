class_name NationProjects
extends RefCounted
## National projects (나라 사업, 1.2). Production a realm cannot store (the
## stock is full and nothing is being built with it) used to be thrown away.
## Now it goes into the project the realm has chosen, as in Civ's projects:
##   reclaim   개간       the hungriest land of the realm grows more food
##   scholars  학당 후원  the realm's research moves on
##   drill     군사 훈련  divisions gain experience, the least seasoned first
##   rites     제사와 축제 stability, and the army's grumbling eases
##   grow      도시 키우기 one chosen city draws people: its towns' share rises
##             for good (sim.city_growth) and settlers move in now
##   auto      알아서     each month the one most needed (hunger, unrest, war, else learning)
## The computer's realms always use "auto". Saved as sim.projects {nid: id}.

const LIST := ["auto", "reclaim", "scholars", "drill", "rites", "grow"]
const NAMES := {"auto": "알아서", "reclaim": "개간", "scholars": "학당 후원", "drill": "군사 훈련", "rites": "제사와 축제", "grow": "도시 키우기"}
const DESCS := {
	"auto": "그달 가장 필요한 사업에 씁니다. 굶으면 개간, 흔들리면 제사, 전쟁 중이면 훈련, 그 밖에는 학당.",
	"reclaim": "식량이 가장 모자란 땅을 일굽니다. 그 땅의 비옥도가 오릅니다 (지형의 1.6배까지).",
	"scholars": "남는 생산으로 학자를 먹입니다. 생산 2가 연구 1이 됩니다.",
	"drill": "사단을 훈련합니다. 경험이 가장 적은 사단부터 경험을 얻어 승급합니다.",
	"rites": "제사와 축제를 엽니다. 안정이 오르고 군 불만이 줄어듭니다.",
	"grow": "고른 도시 하나를 키웁니다. 사람들이 옮겨 와 도시가 커지고, 도시로 모이는 비율이 영영 오릅니다. 위대한 도시로 가는 길입니다. 도시 화면에서 고릅니다.",
}
const SHARES := [0.0, 0.1, 0.25]   ## 사업 몫: of each month's production, given before the stock (1.2.1)
const GROW_SHARE := 0.0005    ## lasting urban share per point of production
const GROW_SHARE_MAX := 0.25
const GROW_K := 0.05          ## thousands who move into the town now, per point
const FERT_PER := 0.004       ## fertility per point of production
const FERT_MAX := 1.6         ## times the terrain's own
const RES_PER := 0.5
const XP_PER := 0.25          ## experience per point
const STAB_PER := 0.06
const DISC_PER := 0.02


static func of(sim: Simulation, nid: int) -> String:
	var p := String(sim.projects.get(nid, "auto"))
	return p if p in LIST else "auto"


static func choose(sim: Simulation, nid: int, id: String) -> void:
	if id in LIST:
		sim.projects[nid] = id


## The share of each month's production the realm gives its project before
## anything is stored (the player's choice, 0 by default; the computer never).
## Lets a realm that uses all its production still run a project.
static func share(sim: Simulation, nid: int) -> float:
	return clampf(float(sim.project_share.get(nid, 0.0)), 0.0, 0.5)


static func set_share(sim: Simulation, nid: int, s: float) -> void:
	sim.project_share[nid] = clampf(s, 0.0, 0.5)


## What "auto" picks this month.
static func pick(sim: Simulation, n) -> String:
	if float(n.last.get("food_ratio", 1.0)) < 0.98:
		return "reclaim"
	if n.stability < 40.0 or n.discontent > 50.0:
		return "rites"
	if not sim.diplomacy.at_war_with_list(n.id).is_empty() and not sim.military.land_units_of(n.id).is_empty():
		return "drill"
	return "scholars"


## Puts `spill` production into the realm's project. Returns what it did, in words.
static func spend(sim: Simulation, n, spill: float) -> String:
	if spill <= 0.01:
		return ""
	var id := of(sim, n.id)
	if id == "auto":
		id = pick(sim, n)
	var said := ""
	match id:
		"reclaim":
			said = _reclaim(sim, n, spill)
			if said == "":           # nothing left to reclaim: the scholars have it
				id = "scholars"
	match id:
		"scholars":
			sim.economy._research(n, spill * RES_PER)
			said = "연구 +%.1f" % (spill * RES_PER)
		"drill":
			said = _drill(sim, n, spill)
		"grow":
			said = _grow(sim, n, spill)
		"rites":
			n.stability = minf(100.0, n.stability + spill * STAB_PER)
			n.discontent = maxf(0.0, n.discontent - spill * DISC_PER)
			said = "안정 +%.1f" % (spill * STAB_PER)
	n.last["project"] = id
	n.last["project_spill"] = snappedf(spill, 0.1)
	n.last["project_did"] = said
	return said


## The city the realm grows (its capital if none was chosen or the chosen is lost).
static func grow_city(sim: Simulation, nid: int) -> int:
	var pid := int(sim.project_city.get(nid, 0))
	if pid > 0 and pid < sim.controller.size() and sim.nations.owner_of[pid] == nid:
		return pid
	var n := sim.nation(nid)
	return n.capital if n != null and n.capital > 0 and sim.nations.owner_of[n.capital] == nid else -1


## The lasting share the project gave this city, while the realm that grew it
## still holds it. Taken by another, it sleeps (the settlers do not serve the
## conqueror) and wakes when the builders take it back. Old saves have no
## builder recorded: their growth counts for whoever holds the city.
static func growth_for(sim: Simulation, pid: int) -> float:
	var g := float(sim.city_growth.get(pid, 0.0))
	if g <= 0.0 or not sim.city_grower.has(pid):
		return g
	return g if sim.nations.owner_of[pid] == int(sim.city_grower[pid]) else 0.0


static func choose_city(sim: Simulation, nid: int, pid: int) -> void:
	sim.project_city[nid] = pid
	sim.projects[nid] = "grow"


static func _grow(sim: Simulation, n, spill: float) -> String:
	var pid := grow_city(sim, n.id)
	if pid <= 0:
		sim.economy._research(n, spill * RES_PER)
		return "연구 +%.1f (키울 도시 없음)" % (spill * RES_PER)
	if int(sim.city_grower.get(pid, n.id)) != n.id:
		sim.city_growth[pid] = 0.0       # a city taken from its builders starts again under us
	sim.city_grower[pid] = n.id
	sim.city_growth[pid] = minf(float(sim.city_growth.get(pid, 0.0)) + spill * GROW_SHARE, GROW_SHARE_MAX)
	var moved := spill * GROW_K
	sim.urban[pid] = minf(sim.urban[pid] + moved, sim.pop[pid] * 0.9)
	return "%s +%d명" % [sim.cities.town_name(pid), int(round(moved * 1000.0))]


static func _reclaim(sim: Simulation, n, spill: float) -> String:
	var best := -1
	var worst := INF
	for pid in sim.provinces_of(n.id):
		var cap := float(sim.economy.province_terrain(pid).get("food", 1.0)) * FERT_MAX
		var f := sim.economy.fertility(pid)
		if f >= cap:
			continue
		# the land feeding its people worst, by what it grows for each mouth
		var need := maxf(sim.pop[pid], 0.1)
		var score := f * maxf(sim.pop[pid] - sim.urban[pid], 0.01) / need
		if score < worst:
			worst = score
			best = pid
	if best < 0:
		return ""
	var cap2 := float(sim.economy.province_terrain(best).get("food", 1.0)) * FERT_MAX
	sim.fertility[best] = minf(sim.economy.fertility(best) + spill * FERT_PER, cap2)
	return "%s 개간" % sim.place_name(best)


static func _drill(sim: Simulation, n, spill: float) -> String:
	var us := sim.military.land_units_of(n.id)
	if us.is_empty():
		sim.economy._research(n, spill * RES_PER)
		return "연구 +%.1f (훈련할 사단 없음)" % (spill * RES_PER)
	var bank := float(sim.project_bank.get(n.id, 0.0)) + spill * XP_PER
	var given := 0
	while bank >= 1.0 and given < 200:
		us.sort_custom(func(a, b): return int(a.get("xp", 0)) < int(b.get("xp", 0)))
		sim.civ._gain_xp(us[0], 1)
		bank -= 1.0
		given += 1
	sim.project_bank[n.id] = bank
	return "경험 +%d" % given


static func to_dict(sim: Simulation) -> Dictionary:
	var pick := {}
	for k in sim.projects:
		pick[str(k)] = String(sim.projects[k])
	var bank := {}
	for k in sim.project_bank:
		bank[str(k)] = snappedf(float(sim.project_bank[k]), 0.01)
	var city := {}
	for k in sim.project_city:
		city[str(k)] = int(sim.project_city[k])
	var grown := {}
	for k in sim.city_growth:
		grown[str(k)] = snappedf(float(sim.city_growth[k]), 0.0001)
	var shares := {}
	for k in sim.project_share:
		shares[str(k)] = snappedf(float(sim.project_share[k]), 0.01)
	return {"pick": pick, "bank": bank, "city": city, "grown": grown, "share": shares, "by": _str_keys(sim.city_grower)}


static func _str_keys(d: Dictionary) -> Dictionary:
	var o := {}
	for k in d:
		o[str(k)] = int(d[k])
	return o


## An old save has no projects: every realm starts on "auto".
static func load_dict(sim: Simulation, d: Dictionary) -> void:
	sim.projects = {}
	sim.project_bank = {}
	sim.project_city = {}
	sim.city_growth = {}
	for k in d.get("pick", {}):
		sim.projects[int(k)] = String(d["pick"][k])
	for k in d.get("bank", {}):
		sim.project_bank[int(k)] = float(d["bank"][k])
	sim.project_city = {}
	for k in d.get("city", {}):
		sim.project_city[int(k)] = int(d["city"][k])
	sim.city_growth = {}
	for k in d.get("grown", {}):
		sim.city_growth[int(k)] = float(d["grown"][k])
	sim.project_share = {}
	for k in d.get("share", {}):
		sim.project_share[int(k)] = float(d["share"][k])
	sim.city_grower = {}
	for k in d.get("by", {}):
		sim.city_grower[int(k)] = int(d["by"][k])
