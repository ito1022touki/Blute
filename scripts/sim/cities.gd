class_name Cities
extends RefCounted
## Towns and cities. Every province has an urban core (`sim.urban`, thousands of
## people) that the economy runs on; the named cities in data/cities/<era>.json
## are what is lettered on the map and which places count as great cities.
##
## Names are data, the urban population is simulation state. A named city's
## population is its share of its province's urban core, so a city grows when
## the province's towns grow and shrinks when they are sacked or starve.

const GREAT_POP := {"ancient": 40.0, "modern": 3000.0}   ## thousands: a "great city"
const BASE_SHARE := {"ancient": 0.07, "modern": 0.52}    ## urban share of a province with no help

var sim: Simulation
var list: Array = []                 ## {id, name, name_en, pid, pos, weight, main, great}
var by_province := {}                ## pid -> Array of indices into list (main first)
var areas := {}                   ## pid -> the era name of the land, where no town is known
var era_loaded := ""
var added_pop := 0.0                 ## thousands added so known cities fit their provinces
var founded: Array = []              ## cities founded in play (CityFounding), saved


func _init(s: Simulation) -> void:
	sim = s


func load_era(era: String) -> void:
	list.clear()
	founded = []
	by_province.clear()
	areas.clear()
	era_loaded = era
	# what the land itself was called, for provinces with no known town
	var ad = Rules.read_json("res://data/map/%s_areas.json" % era) if FileAccess.file_exists("res://data/map/%s_areas.json" % era) else null
	if typeof(ad) == TYPE_DICTIONARY:
		for k in ad.get("areas", {}):
			areas[int(k)] = String(ad["areas"][k])
	var d = Rules.read_json("res://data/cities/%s.json" % era)
	if typeof(d) != TYPE_DICTIONARY:
		return
	var per_pid := {}
	for c in d["cities"]:
		var pid := int(c["pid"])
		if pid <= 0 or pid > sim.map.max_id:
			continue
		var e := {
			"id": int(c["id"]), "name": String(c["name"]), "name_en": String(c.get("name_en", "")),
			"pid": pid, "pos": Vector2(float(c["x"]), float(c["y"])), "pop_k": float(c.get("pop_k", 0.0)),
			"main": bool(c.get("main", false)), "source": String(c.get("source", "")),
			"great": false, "weight": 1.0, "capital": bool(c.get("capital", false)),
		}
		list.append(e)
		if not per_pid.has(pid):
			per_pid[pid] = []
		per_pid[pid].append(list.size() - 1)
	# main city first; weights split the urban core between a province's cities
	for pid in per_pid:
		var idxs: Array = per_pid[pid]
		idxs.sort_custom(func(a, b): return (1 if list[a]["main"] else 0) * 1e9 + list[a]["pop_k"] > (1 if list[b]["main"] else 0) * 1e9 + list[b]["pop_k"])
		var total := 0.0
		for i in idxs:
			total += maxf(list[i]["pop_k"], 1.0)
		for i in idxs:
			list[i]["weight"] = maxf(list[i]["pop_k"], 1.0) / total if idxs.size() > 1 else 1.0
		by_province[pid] = idxs


## Starting urban cores: a base share of each province, raised to fit known cities.
func init_urban() -> void:
	var n_prov := sim.map.max_id + 1
	sim.urban = PackedFloat32Array()
	sim.urban.resize(n_prov)
	added_pop = 0.0
	for pid in range(1, n_prov):
		# A great city the province's figure cannot hold: the province had more people.
		# Ancient only: modern metro figures spill over province lines, so modern
		# province populations (real census data) are left alone.
		var known := 0.0
		for i in by_province.get(pid, []):
			if list[i]["source"] == "curated":
				known += list[i]["pop_k"]
		var fit := 0.6
		if known > sim.pop[pid] * fit:
			added_pop += known / fit - sim.pop[pid]
			sim.pop[pid] = known / fit
			sim.pop_cap[pid] = maxf(sim.pop_cap[pid], sim.pop[pid] * 1.3)
		sim.urban[pid] = start_urban(pid)
	_set_shares()
	_mark_great()


## Each named city's share of its province's towns, fixed when the era starts:
## a city with a known population keeps that share as its province grows or shrinks.
func _set_shares() -> void:
	for c in list:
		var u: float = sim.urban[int(c["pid"])] * float(c["weight"])
		var share := 0.6 if sim.era == "ancient" else 0.3
		if c["pop_k"] > 0.0 and u > 0.0:
			share = clampf(c["pop_k"] / u, 0.05, 1.0)
		c["share"] = snappedf(share, 0.0001)


## After loading a save. City shares are fixed when the era starts; a save that
## lacks them gets them rebuilt as at the start of the era.
func restore(shares: Array) -> void:
	if shares.size() == list.size():
		for i in list.size():
			list[i]["share"] = float(shares[i])
	else:
		var saved := sim.urban.duplicate()
		var pops := sim.pop.duplicate()
		var caps := sim.pop_cap.duplicate()
		init_urban()
		sim.urban = saved
		sim.pop = pops
		sim.pop_cap = caps
	_mark_great()


func start_urban(pid: int) -> float:
	var p: float = sim.pop[pid]
	var share: float = BASE_SHARE.get(sim.era, 0.1) * _site_factor(pid)
	var u := p * share
	var known := 0.0
	for i in by_province.get(pid, []):
		known += list[i]["pop_k"]
	if known > 0.0:
		u = maxf(u, known * (1.0 if sim.era == "ancient" else 0.7))
	return clampf(u, 0.0, p * (0.75 if sim.era == "ancient" else 0.93))


## Coasts and fertile plains gather towns; mountains, deserts and tundra do not.
func _site_factor(pid: int) -> float:
	var p := sim.map.get_province(pid)
	var f := 1.0
	if p.get("coastal", false):
		f *= 1.35
	match String(p.get("terrain", "plains")):
		"plains":
			f *= 1.1
		"mountains", "tundra", "ice":
			f *= 0.6
		"desert":
			f *= 0.8
	return f


func _mark_great() -> void:
	var limit: float = GREAT_POP.get(sim.era, 100.0)
	for c in list:
		if sim.era == "modern":
			# Modern figures for unnamed towns are guesses: only real, recorded
			# metropolises and national capitals count as great cities.
			c["great"] = c["source"] == "ne" and (c["capital"] or c["pop_k"] >= limit)
		else:
			c["great"] = c["main"] and (c["source"] == "curated" or city_pop(c) >= limit)


## Thousands recorded for the province's cities (curated figures only), the
## size its towns hold to while fed and not occupied.
func known_pop(pid: int) -> float:
	var k := 0.0
	for i in by_province.get(pid, []):
		if list[i]["source"] == "curated":
			k += float(list[i]["pop_k"])
	return k


## Thousands of people living in this named city right now.
func city_pop(c: Dictionary) -> float:
	if sim.urban.size() <= int(c["pid"]):
		return c["pop_k"]
	return sim.urban[int(c["pid"])] * float(c["weight"]) * float(c.get("share", 1.0))


func main_city(pid: int) -> Dictionary:
	var idxs: Array = by_province.get(pid, [])
	return list[idxs[0]] if not idxs.is_empty() else {}


func cities_in(pid: int) -> Array:
	var out := []
	for i in by_province.get(pid, []):
		out.append(list[i])
	return out


## The era's name for the land around a province ("익주", "갈리아"), or "".
func area_name(pid: int) -> String:
	return areas.get(pid, "")


## Short name for a province's town, even when no historical name is known.
func town_name(pid: int) -> String:
	var c := main_city(pid)
	if not c.is_empty():
		return c["name"]
	if areas.has(pid):
		return "%s 고을" % areas[pid]
	return "%s 고을" % sim.plain_province_name(pid) if sim.era == "ancient" else sim.plain_province_name(pid)


## Size class 1..5 from the urban core, for icons and building limits.
func size_class(pid: int) -> int:
	var u: float = sim.urban[pid]
	var steps: Array = [2.0, 8.0, 25.0, 80.0] if sim.era == "ancient" else [50.0, 250.0, 1000.0, 4000.0]
	var s := 1
	for t in steps:
		if u >= t:
			s += 1
	return s


func size_name(pid: int) -> String:
	return ["마을", "읍", "도시", "큰 도시", "대도시"][size_class(pid) - 1]


# ------------------------------------------------------------------ the turn

## The urban share a province is heading for, and why (list of [label, change]).
func target_share(pid: int, n: NationRegistry.Nation) -> Array:
	var parts := []
	var base: float = BASE_SHARE.get(sim.era, 0.1)
	var share := base
	parts.append(["기본 (%s)" % ("고대" if sim.era == "ancient" else "현대"), base])
	var site := _site_factor(pid)
	if absf(site - 1.0) > 0.01:
		parts.append(["입지 (해안, 지형)", base * (site - 1.0)])
		share += base * (site - 1.0)
	if n != null:
		var tr: float = sim.economy.trade_index(n)
		var t_add := base * clampf(tr - 1.0, -0.5, 1.5) * 0.6
		if absf(t_add) > 0.001:
			parts.append(["교역", t_add])
			share += t_add
		var food: float = n.last.get("food_ratio", 1.0)
		if food < 1.0:
			var f_add := -share * (1.0 - food) * 1.5
			parts.append(["식량 부족", f_add])
			share += f_add
		var b := sim.building_stat(pid, "urban") + sim.stat(n, "urban")
		if b != 0.0:
			parts.append(["건물, 기술", base * b])
			share += base * b
		if pid == n.capital:
			parts.append(["수도", base * 0.8])
			share += base * 0.8
		var gr := float(sim.city_growth.get(pid, 0.0))
		if gr > 0.0:
			parts.append(["나라 사업으로 키움", gr])
			share += gr
		var fb := CityFounding.urban_bonus(sim, pid)
		if fb > 0.0:
			parts.append(["새로 세운 도시", base * fb])
			share += base * fb
	var cap := 0.75 if sim.era == "ancient" else 0.93
	return [clampf(share, 0.01, cap), parts]


func process_turn() -> void:
	for pid in range(1, sim.urban.size()):
		var o := sim.nations.owner_of[pid]
		var p: float = sim.pop[pid]
		var u: float = sim.urban[pid]
		if o == 0:
			sim.urban[pid] = minf(u, p * 0.5)
			continue
		var n := sim.nation(o)
		var target: float = target_share(pid, n)[0] * p
		# a city on record (Rome, Alexandria, Chang'an) keeps its recorded size in
		# peace and plenty: the plain urban share would shrink it a little every
		# ten years, about a tenth in thirty years, for no reason a player can see
		var fed := float(n.last.get("food_ratio", 1.0)) >= 0.95 if n != null else true
		if fed:
			target = maxf(target, minf(known_pop(pid), p * 0.75))
		var speed := 0.05
		if sim.controller[pid] != o:
			# Occupied towns are plundered and their people flee to the countryside.
			target = u * 0.97
			speed = 1.0
		u += (target - u) * speed
		sim.urban[pid] = clampf(u, 0.0, p * 0.95)
	# cities grow into great cities (and fall back) as their people come and go
	var was := {}
	for c in list:
		if bool(c.get("great", false)):
			was[c["id"]] = true
	_mark_great()
	for c in list:
		if bool(c["great"]) and not was.has(c["id"]) and sim.nations.owner_of[int(c["pid"])] == sim.player and sim.player != 0:
			sim.notify("%s 큰 도시로 자랐습니다." % Simulation.jo(String(c["name"]), "가"), "city", [sim.player], int(c["pid"]))


## A province changed hands in war: losing a great city hurts.
func on_capture(pid: int, prev: int, now: int) -> void:
	var c := main_city(pid)
	if c.is_empty() or not c["great"]:
		return
	var owner := sim.nations.owner_of[pid]
	var on := sim.nation(owner)
	if now != owner and on != null:
		on.stability = maxf(0.0, on.stability - 3.0)
		on.war_exhaustion = minf(100.0, on.war_exhaustion + 4.0)
		var by := sim.nation(now)
		if by != null:
			sim.notify("%s 대도시 %s%s 점령했습니다." % [Simulation.jo(by.name, "가"), c["name"],
				"을" if Simulation.jo(c["name"], "를").ends_with("을") else "를"], "war", [owner, now], pid, "capture")
	elif now == owner and prev != owner and on != null:
		sim.notify("%s %s 되찾았습니다." % [Simulation.jo(on.name, "가"), Simulation.jo(c["name"], "를")], "war", [owner], pid, "retake")
