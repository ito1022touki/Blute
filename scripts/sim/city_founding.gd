class_name CityFounding
extends RefCounted
## Founding new cities (1.1). A province of ours with no town on record can be
## given a city. It is named by the land and by who founds it, never by the
## player: Han people call it 익주성, Greeks 익주폴리스, Romans 콜로니아 익주,
## Dacians -다바, Iberians -브리가, and so on. A founded city draws people
## to its province's towns, and once 40,000 live there it is a great city like
## any other.
##
## Saved as sim.cities.founded: [{pid, name, x, y, nid, year}], added again to
## the era's city list on loading (at the end, so city_share indices still fit).

const GOLD := 60.0
const PROD := 60.0
const MIN_POP := 4.0          ## thousands in the province
const URBAN_BONUS := 0.8      ## share of the era's base urban share added in its province
const START_K := 1.5          ## thousands who move in at once
const ID_BASE := 900000

## How each people names a new town: "%s" is the land.
const PATTERN := {
	"yemaek": "%s성", "han_people": "%s성", "huaxia": "%s성", "baiyue": "%s성", "southwest_yi": "%s성",
	"wa": "%s노미야", "xiongnu": "%s 오르두", "saka": "%s 오르두",
	"iranian": "%s케르트", "caucasian": "%s케르트", "hellene": "%s폴리스", "latin": "콜로니아 %s",
	"phoenician": "카르트 %s", "celt": "%s두눔", "german": "%s하임", "thraco_illyrian": "%s다바",
	"iberian_lusitanian": "%s브리가", "indo_aryan": "%s푸라", "dravidian": "%s푸라",
}


## The name a city founded here by this nation takes.
static func name_for(sim: Simulation, nid: int, pid: int) -> String:
	var land := sim.cities.area_name(pid)
	if land == "":
		land = sim.plain_province_name(pid)
	land = land.trim_suffix(" 고을").strip_edges()
	# "회계 동부" -> "회계": the land's own name, without the part of it
	for part in [" 북동부", " 남동부", " 북서부", " 남서부", " 동부", " 서부", " 남부", " 북부", " 중부", " 동쪽", " 서쪽", " 남쪽", " 북쪽"]:
		land = land.trim_suffix(part)
	var pat: String = PATTERN.get(PeopleTraits.people_of(sim, nid), "%s")
	var nm := pat % land
	var taken := {}
	for c in sim.cities.list:
		taken[String(c["name"])] = true
	if taken.has(nm):
		nm = "새 " + nm
	var k := 2
	var base := nm
	while taken.has(nm):
		nm = "%s %d" % [base, k]
		k += 1
	return nm


## Why this nation cannot found a city here ("" when it can).
static func can_found(sim: Simulation, n, pid: int) -> String:
	if n == null or pid <= 0 or pid >= sim.controller.size():
		return "도시를 세울 수 없습니다"
	if sim.nations.owner_of[pid] != n.id:
		return "우리 땅이 아닙니다"
	if sim.controller[pid] != n.id:
		return "적이 점령하고 있습니다"
	if not sim.cities.cities_in(pid).is_empty():
		return "이미 도시가 있습니다"
	if sim.pop[pid] < MIN_POP:
		return "사람이 너무 적습니다 (인구 %d천 이상 필요)" % int(MIN_POP)
	if not sim.economy.can_pay(n, GOLD, PROD):
		return Economy.need_text(GOLD, PROD)
	return ""


static func found(sim: Simulation, n, pid: int) -> Dictionary:
	if can_found(sim, n, pid) != "":
		return {}
	sim.economy.pay(n, GOLD, PROD)
	var c: Vector2 = sim.map.get_province(pid)["center"]
	var rec := {"pid": pid, "name": name_for(sim, n.id, pid), "x": c.x, "y": c.y, "nid": n.id, "year": sim.year}
	sim.cities.founded.append(rec)
	var e := _add(sim, rec)
	sim.urban[pid] = minf(sim.urban[pid] + START_K, sim.pop[pid] * 0.75)
	sim.notify("%s 새 도시 %s 세웠습니다." % [Simulation.jo(n.name, "가"), Simulation.jo(String(rec["name"]), "를")], "city", [n.id], pid)
	return e


## Puts a founded city into the era's list (when founding, and after loading).
static func _add(sim: Simulation, rec: Dictionary) -> Dictionary:
	var pid := int(rec["pid"])
	var e := {
		"id": ID_BASE + sim.cities.list.size(), "name": String(rec["name"]), "name_en": "",
		"pid": pid, "pos": Vector2(float(rec["x"]), float(rec["y"])), "pop_k": 0.0,
		"main": true, "source": "founded", "great": false, "weight": 1.0, "capital": false,
		"share": 1.0, "founded": true,
	}
	sim.cities.list.append(e)
	var idxs: Array = sim.cities.by_province.get(pid, [])
	idxs.push_front(sim.cities.list.size() - 1)
	sim.cities.by_province[pid] = idxs
	return e


## After the era's cities are loaded from a save: the founded ones come back.
static func restore(sim: Simulation, arr: Array) -> void:
	sim.cities.founded = []
	for r in arr:
		if typeof(r) != TYPE_DICTIONARY or int(r.get("pid", 0)) <= 0:
			continue
		sim.cities.founded.append(r)
		_add(sim, r)


## The pull of a founded city on its province's towns.
static func urban_bonus(sim: Simulation, pid: int) -> float:
	var c := sim.cities.main_city(pid)
	return URBAN_BONUS if not c.is_empty() and bool(c.get("founded", false)) else 0.0
