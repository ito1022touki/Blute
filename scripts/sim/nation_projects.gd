class_name NationProjects
extends RefCounted
## National projects (나라 사업, 1.2). Production a realm cannot store (the
## stock is full and nothing is being built with it) used to be thrown away.
## Now it goes into the project the realm has chosen, as in Civ's projects:
##   reclaim   개간       the hungriest land of the realm grows more food
##   scholars  학당 후원  the realm's research moves on
##   drill     군사 훈련  divisions gain experience, the least seasoned first
##   rites     제사와 축제 stability, and the army's grumbling eases
##   auto      알아서     each month the one most needed (hunger, unrest, war, else learning)
## The computer's realms always use "auto". Saved as sim.projects {nid: id}.

const LIST := ["auto", "reclaim", "scholars", "drill", "rites"]
const NAMES := {"auto": "알아서", "reclaim": "개간", "scholars": "학당 후원", "drill": "군사 훈련", "rites": "제사와 축제"}
const DESCS := {
	"auto": "그달 가장 필요한 사업에 씁니다. 굶으면 개간, 흔들리면 제사, 전쟁 중이면 훈련, 그 밖에는 학당.",
	"reclaim": "식량이 가장 모자란 땅을 일굽니다. 그 땅의 비옥도가 오릅니다 (지형의 1.6배까지).",
	"scholars": "남는 생산으로 학자를 먹입니다. 생산 2가 연구 1이 됩니다.",
	"drill": "사단을 훈련합니다. 경험이 가장 적은 사단부터 경험을 얻어 승급합니다.",
	"rites": "제사와 축제를 엽니다. 안정이 오르고 군 불만이 줄어듭니다.",
}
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
		"rites":
			n.stability = minf(100.0, n.stability + spill * STAB_PER)
			n.discontent = maxf(0.0, n.discontent - spill * DISC_PER)
			said = "안정 +%.1f" % (spill * STAB_PER)
	n.last["project"] = id
	n.last["project_spill"] = snappedf(spill, 0.1)
	n.last["project_did"] = said
	return said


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
	return {"pick": pick, "bank": bank}


## An old save has no projects: every realm starts on "auto".
static func load_dict(sim: Simulation, d: Dictionary) -> void:
	sim.projects = {}
	sim.project_bank = {}
	for k in d.get("pick", {}):
		sim.projects[int(k)] = String(d["pick"][k])
	for k in d.get("bank", {}):
		sim.project_bank[int(k)] = float(d["bank"][k])
