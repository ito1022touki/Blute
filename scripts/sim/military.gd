class_name Military
extends RefCounted
## Armies. Ancient era: units moved by hand between provinces, battles and sieges.
## Modern era: each nation has a pool of divisions that push along every front.

var sim: Simulation
var _at := {}            ## province id -> Array of unit dicts (rebuilt when dirty)
## Bumped whenever any unit moves, appears or goes: caches of where units may go key on it.
var at_ver := 0
var _at_dirty := true:
	set(v):
		_at_dirty = v
		if v:
			at_ver += 1
## Field battles the player fights are held back until the turn is over, so the
## player can command them (or let them resolve). Off in tests and headless runs.
var interactive := false
var pending: Array = []  ## [{pid, att: [unit], def: [unit]}]


func _init(s: Simulation) -> void:
	sim = s


# ------------------------------------------------------------------ helpers

func unit_def(u: Dictionary) -> Dictionary:
	return sim.rules.units[int(u["t"])]


func mark_dirty() -> void:
	_at_dirty = true


## One unit stepped from one province to the next. The index is patched in place
## instead of rebuilt from every unit (it was rebuilt 260 times a turn late on).
## Units stay in id order inside a province, as a rebuild would leave them.
func moved(u: Dictionary, from: int, to: int) -> void:
	if _at_dirty:
		at_ver += 1
		return
	var uid := int(u["id"])
	var src: Array = _at.get(from, [])
	for i in src.size():
		if is_same(src[i], u):
			src.remove_at(i)
			break
	if src.is_empty():
		_at.erase(from)
	if not _at.has(to):
		_at[to] = []
	var dst: Array = _at[to]
	var at := dst.size()
	for i in dst.size():
		if int(dst[i]["id"]) > uid:
			at = i
			break
	dst.insert(at, u)
	at_ver += 1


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


func land_units_of(nid: int) -> Array:
	var out := []
	for u in sim.units:
		if int(u["n"]) == nid and not is_naval(u):
			out.append(u)
	return out


## Grain the armies eat, in the same units as the people's food (thousands fed).
const FOOD_PER_UNIT := 30.0

func food_upkeep(n: NationRegistry.Nation) -> float:
	var total := 0.0
	for u in sim.units:
		if int(u["n"]) == n.id:
			total += float(unit_def(u).get("food", 0.6))
	return total * FOOD_PER_UNIT


## Why a nation cannot raise this kind of unit ("" when it can).
func unit_available(n: NationRegistry.Nation, t: int) -> String:
	var d: Dictionary = sim.rules.units[t]
	if d.get("era") != "ancient":
		return "이 시대의 병종이 아닙니다"
	if d.has("requires_tech") and not n.techs.has(d["requires_tech"]):
		return "%s 연구가 필요합니다" % sim.rules.tech(d["requires_tech"]).get("name", "")
	var cul: Array = d.get("cultures", [])
	var tags: Array = d.get("tags", [])
	if (not cul.is_empty() or not tags.is_empty()) and not (n.culture in cul) and not (n.tag in tags):
		return "우리 문화권에서는 기를 수 없습니다"
	return UnitLines.superseded_why(sim, n, t)   # a better unit of its line took its place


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
		if int(u["n"]) == n.id and not is_naval(u):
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
			total += float(unit_def(u)["upkeep"]) * (MERC_UPKEEP if u.get("merc", false) else 1.0)
	return total * mult


func best_unit_types(n: NationRegistry.Nation) -> Array:
	var out := []
	for i in sim.rules.units.size():
		var d: Dictionary = sim.rules.units[i]
		if unit_available(n, i) != "" or d.get("naval", false):
			continue
		out.append(i)
	return out


func _new_unit(nid: int, t: int, pid: int) -> Dictionary:
	var u := {"id": sim.next_unit_id, "n": nid, "t": t, "p": pid, "hp": 100.0, "mv": 0.0, "path": [],
		"home": pid, "st": "", "dug": 0, "xp": 0, "lvl": 0}
	sim.next_unit_id += 1
	sim.units.append(u)
	_at_dirty = true
	if sim.civ != null and sim.civ.on():
		u["mv"] = sim.civ.max_mp(u)
		sim.civ.spill(u)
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
	if sim.civ.on():
		count = mini(count, maxi(0, sim.civ.free_places(n.id)))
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
		if sim.civ.on():
			# one unit to a province: a small kingdom still needs a few pieces to
			# play with, a mixed host (foot, bows, horse) rather than one kind
			count = clampi(2 + n.province_count / 4, 2, 16)
			count = mini(count, maxi(1, sim.provinces_of(n.id).size() - 1))
			var mix := _starting_mix(types, count)
			for t in mix:
				_new_unit(n.id, t, n.capital)
			continue
		for i in count:
			var t: int = types[i % mini(types.size(), 2)]
			_new_unit(n.id, t, n.capital)


## Foot, bows, foot, horse, then round again: whatever of each this nation has.
func _starting_mix(types: Array, count: int) -> Array:
	var groups := {"line": ["spear", "heavy_inf", "levy"], "missile": ["missile"],
		"horse": ["heavy_cav", "light_cav", "horse_archer", "chariot"]}
	var pick := {}
	for g in groups:
		for cls in groups[g]:
			for t in types:
				if String(sim.rules.units[t].get("class", "")) == cls:
					pick[g] = t
					break
			if pick.has(g):
				break
	var order := ["line", "missile", "line", "horse", "missile", "line"]
	var out := []
	var i := 0
	while out.size() < count and i < count * 3:
		var g: String = order[i % order.size()]
		i += 1
		if pick.has(g):
			out.append(pick[g])
	while out.size() < count and not types.is_empty():
		out.append(types[out.size() % types.size()])
	return out


func spawn_starting_divisions() -> void:
	for n in sim.alive_nations():
		n.divisions = clampf(sqrt(sim.total_pop(n.id)) / 7.0, 2.0, 80.0)


func desertion(n: NationRegistry.Nation) -> void:
	if sim.era_rule("war_mode") == "fronts":
		n.divisions *= 0.96
		return
	# Hired swords go first: one band walks off when the pay stops.
	for u in sim.units:
		if int(u["n"]) == n.id and u.get("merc", false):
			u["hp"] = 0.0
			sim.notify("%s 급료를 못 받은 용병이 떠났습니다" % Simulation.jo(n.name, "는"), "war", [n.id])
			break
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


## Send one unit home: its upkeep stops and some of its men return as manpower.
func disband(u: Dictionary) -> bool:
	var i := sim.units.find(u)
	if i < 0:
		return false
	var n := sim.nation(int(u["n"]))
	if n != null and not u.get("merc", false):
		n.manpower += float(unit_def(u).get("manpower", 1.0)) * float(u["hp"]) / 100.0 * 0.5
	sim.units.remove_at(i)
	_at_dirty = true
	return true


func remove_units_of(nid: int) -> void:
	var keep := []
	for u in sim.units:
		if int(u["n"]) != nid:
			keep.append(u)
	sim.units = keep
	_at_dirty = true


# ------------------------------------------------------------------ mercenaries
## Gold buys soldiers when the young men run out: no manpower, ready at once,
## but three times the price, double the upkeep, and the first to leave unpaid.
const MERC_PRICE := 2.2
const MERC_UPKEEP := 2.0

func merc_cap(n: NationRegistry.Nation) -> int:
	return clampi(1 + n.province_count / 10, 1, 6)


func mercs_of(nid: int) -> int:
	var c := 0
	for u in sim.units:
		if int(u["n"]) == nid and u.get("merc", false):
			c += 1
	return c


## The strongest foot or horse a nation could hire: the market sells what it knows.
func merc_type(n: NationRegistry.Nation) -> int:
	var best := -1
	var bs := -1.0
	for t in best_unit_types(n):
		var d: Dictionary = sim.rules.units[t]
		if d.has("cultures") or d.has("tags"):
			continue
		var sc := float(d["attack"]) + float(d["defense"])
		if sc > bs:
			bs = sc
			best = t
	return best


func merc_cost(n: NationRegistry.Nation) -> float:
	var t := merc_type(n)
	if t < 0:
		return 0.0
	return roundf(float(sim.rules.units[t]["cost_gold"]) * MERC_PRICE + float(n.province_count))


func can_hire_merc(n: NationRegistry.Nation) -> String:
	if sim.era_rule("war_mode") != "units":
		return "이 시대에는 용병을 쓰지 않습니다"
	if merc_type(n) < 0:
		return "고용할 병사가 없습니다"
	if sim.nations.owner_of[n.capital] != n.id or sim.controller[n.capital] != n.id:
		return "수도를 되찾아야 용병이 옵니다"
	if sim.civ.on() and sim.civ.free_places(n.id) <= 0:
		return "용병을 둘 빈 땅이 없습니다 (한 땅에 한 부대)"
	if mercs_of(n.id) >= merc_cap(n):
		return "용병은 %d부대까지 씁니다 (땅 10곳마다 1부대 더)" % merc_cap(n)
	if n.gold < merc_cost(n):
		return "금 %d가 필요합니다" % int(merc_cost(n))
	return ""


func hire_merc(n: NationRegistry.Nation) -> Dictionary:
	if can_hire_merc(n) != "":
		return {}
	n.gold -= merc_cost(n)
	var u := _new_unit(n.id, merc_type(n), n.capital)
	u["merc"] = true
	sim.units_changed.emit()
	return u


# ------------------------------------------------------------------ recruiting

func recruit_cost(n: NationRegistry.Nation, t: int) -> Dictionary:
	if t < 0:
		var d: Dictionary = sim.rules.division
		return {"gold": float(d["cost_gold"]), "production": float(d["cost_prod"]), "manpower": float(d["manpower"])}
	var u: Dictionary = sim.rules.units[t]
	return {"gold": float(u["cost_gold"]), "production": float(u["cost_prod"]), "manpower": float(u["manpower"])}


## Strategic resources (real time): mounted units need horses from open
## grassland, swordsmen need iron from hills and mountains, elephants need a
## land that keeps them. Each owned source province carries a few units.
const RESOURCE_OF := {"light_cav": "horses", "heavy_cav": "horses", "horse_archer": "horses", "chariot": "horses",
	"heavy_inf": "iron", "elephant": "elephants"}
const RESOURCE_NAME := {"horses": "말", "iron": "철", "elephants": "코끼리"}
var _res_cache := {}


func resource_of(t: int) -> String:
	if t < 0:
		return ""
	return RESOURCE_OF.get(String(sim.rules.units[t].get("class", "")), "")


## How many units of this kind the nation's land can keep.
func resource_supply(n: NationRegistry.Nation, kind: String) -> int:
	var key := "%d|%s|%d" % [n.id, kind, sim.day / 7]
	if _res_cache.has(key):
		return _res_cache[key]
	if _res_cache.size() > 2000:
		_res_cache.clear()
	var c := {"plains": 0, "hills": 0, "mountains": 0, "desert": 0, "all": 0}
	for pid in sim.nations.provinces_of(n.id):
		var tk := terrain_key(pid)
		if c.has(tk):
			c[tk] += 1
		c["all"] += 1
	var v := 0
	match kind:
		"horses":
			v = 1 + c["plains"] / 3 + c["desert"] / 6
			if n.culture == "steppe":
				v = v * 2 + 2
		"iron":
			v = 1 + (c["hills"] + c["mountains"]) / 3
		"elephants":
			v = 1 + c["all"] / 6
	_res_cache[key] = v
	return v


## Units of this kind the nation has, in the field and in training.
func resource_used(n: NationRegistry.Nation, kind: String) -> int:
	var k := 0
	for u in units_of(n.id):
		if RESOURCE_OF.get(String(unit_def(u).get("class", "")), "") == kind:
			k += 1
	for r in sim.recruit_queue:
		if int(r["n"]) == n.id and resource_of(int(r["t"])) == kind:
			k += 1
	return k


func can_recruit(n: NationRegistry.Nation, pid: int, t: int) -> String:
	if t >= 0:
		if sim.era_rule("war_mode") != "units":
			return "이 시대에는 사단을 편성합니다"
		var d: Dictionary = sim.rules.units[t]
		var why := unit_available(n, t)
		if why != "":
			return why
		if sim.nations.owner_of[pid] != n.id or sim.controller[pid] != n.id:
			return "내 땅에서만 모집할 수 있습니다"
		if d.get("naval", false) and not sim.map.get_province(pid).get("coastal", false):
			return "배는 해안에서만 만듭니다"
		if sim.civ.on() and not d.get("naval", false) and sim.civ.free_places(n.id) <= 0:
			return "부대를 둘 빈 땅이 없습니다 (한 땅에 한 부대)"
		if sim.realtime:
			var res := resource_of(t)
			if res != "" and resource_used(n, res) >= resource_supply(n, res):
				return "%s 모자랍니다 (%d/%d). %s" % [Simulation.jo(RESOURCE_NAME[res], "가"), resource_used(n, res), resource_supply(n, res),
					{"horses": "평원을 더 가지면 늘어납니다", "iron": "언덕과 산을 더 가지면 늘어납니다", "elephants": "땅을 더 넓히면 늘어납니다"}[res]]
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
	if sim.realtime:
		left = sim.campaign.train_weeks(t)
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


func step_targets(nid: int, pid: int, naval := false) -> Array:
	if naval:
		# ships hug the coast and cross the sea lanes, never go inland
		var sea: Array = []
		for q in sim.neighbors_of(pid):
			if sim.map.get_province(q).get("coastal", false) and (not sim.sea_routes.loaded or sim.sea_routes.has_route(pid, q)):
				sea.append(q)
		sea.append_array(sim.sea_links.get(pid, []))
		for q in sim.sea_routes.river_links.get(pid, []):   # up and down the big rivers
			if not (q in sea):
				sea.append(q)
		return sea
	var out: Array = sim.neighbors_of(pid).duplicate()
	var n := sim.nation(nid)
	if n != null and n.techs.has("sailing") and sim.sea_links.has(pid) \
			and (not NavalWar.NEED_TRANSPORT or NavalWar.has_lift(sim, nid, pid)):
		out.append_array(sim.sea_links[pid])
	return out


## Cheapest path (Dijkstra) from a unit's province to target, or [] if none.
## The open list is a binary heap ordered by (cost, order of arrival), which
## pops exactly what the old linear scan for the first cheapest entry did, and
## a province reached cheaper since is counted but not expanded again, so the
## paths are exactly the old ones; only the work per step is less.
## (A* with a map-distance guess found equally cheap but different paths, and
## that changed how wars went, so it is not used.)
func find_path(nid: int, from: int, target: int, max_nodes := 2500, naval := false) -> Array:
	if from == target or not passable(nid, target):
		return []
	var dist := {from: 0.0}
	var prev := {}
	var hk := PackedFloat64Array([0.0])     # cost so far
	var hs := PackedInt64Array([0])         # order of arrival, to break ties
	var hp := PackedInt32Array([from])      # province
	var seq := 1
	var visited := 0
	var pass_memo := {}
	var cost_memo := {}
	var me := sim.nation(nid)
	var sails := me != null and me.techs.has("sailing")
	while not hk.is_empty():
		var g := hk[0]
		var p := hp[0]
		_heap_pop(hk, hs, hp)
		if p == target:
			break
		visited += 1
		if visited > max_nodes:
			return []
		if g > float(dist[p]):
			continue      # a stale entry: expanding it again would change nothing
		var nb: Array = sim.neighbors_of(p)
		var steps: Array = nb
		if naval:
			steps = step_targets(nid, p, true)
		elif sails and sim.sea_links.has(p) and (not NavalWar.NEED_TRANSPORT or NavalWar.has_lift(sim, nid, p)):
			steps = nb + sim.sea_links[p]      # what step_targets gives, without asking for the nation each time
		for q in steps:
			# passable and the cost of stepping into a land neighbour depend only
			# on where we step, so each is worked out once per search
			var ok = pass_memo.get(q)
			if ok == null:
				ok = passable(nid, q)
				pass_memo[q] = ok
			if not ok:
				continue
			var c := 1.0
			if not naval:
				if q in nb:
					var mc = cost_memo.get(q)
					if mc == null:
						mc = move_cost(nid, p, q)
						cost_memo[q] = mc
					c = float(mc)
				else:
					c = 4.0      # a sea crossing (move_cost 99) counts as four steps
			var nd: float = g + c
			if nd < float(dist.get(q, INF)):
				dist[q] = nd
				prev[q] = p
				_heap_push(hk, hs, hp, nd, seq, q)
				seq += 1
	if not prev.has(target):
		return []
	var path := []
	var at := target
	while at != from:
		path.push_front(at)
		at = int(prev[at])
	return path


static func _heap_less(hk: PackedFloat64Array, hs: PackedInt64Array, i: int, j: int) -> bool:
	return hk[i] < hk[j] or (hk[i] == hk[j] and hs[i] < hs[j])


static func _heap_swap(hk: PackedFloat64Array, hs: PackedInt64Array, hp: PackedInt32Array, i: int, j: int) -> void:
	var k := hk[i]
	hk[i] = hk[j]
	hk[j] = k
	var s := hs[i]
	hs[i] = hs[j]
	hs[j] = s
	var p := hp[i]
	hp[i] = hp[j]
	hp[j] = p


static func _heap_push(hk: PackedFloat64Array, hs: PackedInt64Array, hp: PackedInt32Array, k: float, s: int, p: int) -> void:
	hk.append(k)
	hs.append(s)
	hp.append(p)
	var i := hk.size() - 1
	while i > 0:
		var up := (i - 1) >> 1
		if not _heap_less(hk, hs, i, up):
			break
		_heap_swap(hk, hs, hp, i, up)
		i = up


static func _heap_pop(hk: PackedFloat64Array, hs: PackedInt64Array, hp: PackedInt32Array) -> void:
	var last := hk.size() - 1
	_heap_swap(hk, hs, hp, 0, last)
	hk.resize(last)
	hs.resize(last)
	hp.resize(last)
	var i := 0
	while true:
		var l := 2 * i + 1
		if l >= last:
			break
		var b := l
		if l + 1 < last and _heap_less(hk, hs, l + 1, l):
			b = l + 1
		if not _heap_less(hk, hs, b, i):
			break
		_heap_swap(hk, hs, hp, i, b)
		i = b


func order_move(uid: int, target: int) -> bool:
	var u := find_unit(uid)
	if u.is_empty():
		return false
	var path := find_path(int(u["n"]), int(u["p"]), target, 2500, is_naval(u))
	if sim.realtime and sim.campaign.routing(u):
		return false
	u["path"] = path
	if not path.is_empty():
		u["dug"] = 0
	return not path.is_empty()


## Several units sent as one stack (the player's right-click on a stack): each
## gets the order, and those that go share a group number so they march at the
## slowest one's pace and arrive together (Campaign._group_leg_days). Returns
## how many set out. The number is one past the highest in use, so a loaded
## game hands out the same numbers as one that ran on.
func order_group(uids: Array, target: int) -> int:
	var ok := 0
	var g := 0
	if uids.size() > 1:
		for v in sim.units:
			g = maxi(g, int(v.get("grp", 0)))
		g += 1
	for uid in uids:
		var u := find_unit(int(uid))
		if u.is_empty():
			continue
		if order_move(int(uid), target):
			ok += 1
			if g > 0:
				u["grp"] = g
			else:
				u.erase("grp")
	return ok


func resolve_movement() -> void:
	if sim.era_rule("war_mode") == "fronts":
		resolve_fronts()
		return
	if sim.civ.on():
		sim.civ.end_phase()
		return
	# refill moves
	for u in sim.units:
		var d := unit_def(u)
		var extra := 1.0 if sim.nation(int(u["n"])) and sim.nation(int(u["n"])).techs.has("logistics") else 0.0
		u["mv"] = float(d["moves"]) + extra
		u["landed"] = false
		# a unit that stays put digs in (up to two turns' worth)
		if (u["path"] as Array).is_empty() and String(u.get("st", "")) in ["hold", "defend", ""]:
			u["dug"] = mini(int(u.get("dug", 0)) + 1, 2)
		else:
			u["dug"] = 0
	var order := sim.units.duplicate()
	_shuffle(order)
	for u in order:
		if float(u["hp"]) <= 5.0 or bool(u.get("pb", false)):
			continue
		_advance(u)
	_remove_dead()
	_attrition_and_heal()
	sim.units_changed.emit()


func _advance(u: Dictionary) -> void:
	var nid := int(u["n"])
	var full: float = float(unit_def(u)["moves"])
	var naval := is_naval(u)
	while not (u["path"] as Array).is_empty() and float(u["mv"]) > 0.0:
		var nxt := int(u["path"][0])
		var cur := int(u["p"])
		if not passable(nid, nxt) or not (nxt in step_targets(nid, cur, naval)):
			u["path"] = []
			return
		if naval:
			if not enemy_units_at(nid, nxt).is_empty():
				u["path"] = []
				return
			var foes := []
			for v in ships_at(nxt):
				if sim.diplomacy.at_war_with(nid, int(v["n"])):
					foes.append(v)
			if not foes.is_empty() and not _sea_battle([u], foes, nxt):
				u["path"] = []
				return
			u["p"] = nxt
			_at_dirty = true
			u["mv"] = float(u["mv"]) - 1.0
			(u["path"] as Array).pop_front()
			continue
		var cost := move_cost(nid, cur, nxt)
		if cost >= 99.0:
			if float(u["mv"]) < full:
				return
			cost = float(u["mv"])
			if _sea_crossing_blocked(u, cur, nxt):
				return
			u["landed"] = true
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
			if _defer_battle(group, nxt, enemies):
				return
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
	if is_naval(u):
		return
	_expel_ships(nid, pid)
	var o := sim.nations.owner_of[pid]
	var c := sim.controller[pid]
	if o == 0:
		return
	if sim.diplomacy.at_war_with(nid, c) and not sim.has_building(pid, "walls") and not sim.has_building(pid, "fort"):
		capture(pid, nid)
	elif c != o and (o == nid or sim.diplomacy.allied(nid, o)) and sim.diplomacy.at_war_with(nid, c):
		capture(pid, nid)


func _must_stop_for_siege(nid: int, pid: int) -> bool:
	if not sim.diplomacy.at_war_with(nid, sim.controller[pid]):
		return false
	if sim.has_building(pid, "walls") or sim.has_building(pid, "fort"):
		return true
	# a fort holds the road: armies marching past one must stop (the limes)
	for q in sim.neighbors_of(pid):
		if sim.has_building(q, "fort") and sim.diplomacy.at_war_with(nid, sim.controller[q]):
			return true
	return false


## Enemy soldiers (not ships) in a province.
func enemy_units_at(nid: int, pid: int) -> Array:
	var out := []
	for v in units_at(pid):
		if sim.diplomacy.at_war_with(nid, int(v["n"])) and not is_naval(v):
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
	sim.ctrl_ver += 1
	sim.siege[pid] = 0
	var on := sim.nation(o)
	if on != null and pid == on.capital and new_c != o:
		on.war_exhaustion = minf(100.0, on.war_exhaustion + 10.0)
		on.stability = maxf(0.0, on.stability - 5.0)
		var tn := sim.nation(new_c)
		if tn != null:
			# the player's own wars, or a great power's seat: everyone hears of it
			var big := sim.is_major(o)
			sim.notify("%s 수도 %s 함락되었습니다. %s 차지했습니다" % [on.name, Simulation.jo(sim.place_name(pid), "가"), Simulation.jo(tn.name, "가")],
				"world" if big else "war", [o, new_c], pid, "capital_fall")
	sim.diplomacy.on_capture(pid, prev, new_c)
	sim.cities.on_capture(pid, prev, new_c)
	sim.map_changed.emit()


const TERRAIN_NAME := {"plains": "평야", "hills": "언덕", "mountains": "산지", "desert": "사막",
	"tundra": "동토", "marsh": "늪지", "ice": "빙원"}
const WIDTH := {"plains": 6, "desert": 6, "tundra": 5, "hills": 4, "marsh": 3, "mountains": 3, "ice": 3}
const ROUT_AT := 35.0
const MAX_BATTLES := 40


func terrain_key(pid: int) -> String:
	return String(sim.map.get_province(pid).get("terrain", "plains"))


func _power(u: Dictionary, attacking: bool) -> float:
	var d := unit_def(u)
	return float(d["attack"] if attacking else d["defense"]) * float(u["hp"]) / 100.0


## One side of a battle: what its units can do on this ground.
func _side(units: Array, n: NationRegistry.Nation, g: Dictionary, attacking: bool, terr: String) -> Dictionary:
	var s := {"ranged": 0.0, "melee": 0.0, "shock": 0.0, "flank": 0.0, "pursuit": 0.0, "spear": 0.0,
		"elephants": 0, "count": units.size(), "morale": 100.0, "types": {}, "mods": [], "mult": 1.0,
		"morale_mult": 1.0, "nid": n.id, "name": n.name, "gen": "" if g.is_empty() else String(g["name"]),
		"gen_id": -1 if g.is_empty() else int(g["id"]), "hp0": 0.0}
	var sorted := units.duplicate()
	sorted.sort_custom(func(a, b): return _power(a, attacking) > _power(b, attacking))
	var width := int(WIDTH.get(terr, 4))
	var open := terr in ["plains", "desert", "tundra"]
	var rough := terr in ["hills", "mountains", "marsh"]
	var morale_sum := 0.0
	var chariot_bad := false
	var horse_bad := false
	for i in sorted.size():
		var u: Dictionary = sorted[i]
		var d := unit_def(u)
		var cls := String(d.get("class", ""))
		var hpf := float(u["hp"]) / 100.0
		var w := 1.0 if i < width else 0.35
		var m := 1.0
		if cls == "chariot":
			m = 1.2 if open else 0.55
			chariot_bad = chariot_bad or not open
		elif cls in ["heavy_cav", "light_cav", "horse_archer"] and terr in ["marsh", "mountains"]:
			m = 0.7
			horse_bad = true
		elif cls == "siege":
			m = 0.4
		s["melee"] += float(d["attack"] if attacking else d["defense"]) * m * hpf * w
		var r := float(d.get("ranged", 0))
		if cls == "horse_archer":
			r *= 1.3 if open else 0.7
		s["ranged"] += r * hpf * w
		s["shock"] += float(d.get("shock", 0)) * hpf * w * (0.4 if cls == "chariot" and not open else 1.0)
		s["flank"] += float(d.get("flank", 0)) * hpf * w * (0.6 if rough else 1.0)
		s["pursuit"] += float(d.get("pursuit", 0)) * hpf
		if cls == "spear":
			s["spear"] += hpf
		if cls == "elephant":
			s["elephants"] += 1
		morale_sum += float(d.get("morale", 1.0))
		s["hp0"] += float(u["hp"])
		var tn: String = d["name"]
		s["types"][tn] = int(s["types"].get(tn, 0)) + 1
	if sorted.size() > width:
		s["mods"].append(["전선 폭 %d: %d개 부대는 뒤에서 대기" % [width, sorted.size() - width], 0])
	if chariot_bad:
		s["mods"].append(["험한 땅에서 전차가 제 힘을 못 냄", -10])
	if horse_bad:
		s["mods"].append(["늪과 산에서 기병이 둔해짐", -8])
	var avg_m := morale_sum / maxf(units.size(), 1.0)
	if avg_m < 0.95:
		s["mods"].append(["징집병이 많아 사기가 약함", int(round((avg_m - 1.0) * 100.0))])
	s["morale_mult"] = avg_m
	return s


func _mod(s: Dictionary, label: String, pct: float, morale := false) -> void:
	if absf(pct) < 0.5:
		return
	s["mods"].append([label, int(round(pct))])
	if morale:
		s["morale_mult"] = float(s["morale_mult"]) * (1.0 + pct / 100.0)
	else:
		s["mult"] = float(s["mult"]) * (1.0 + pct / 100.0)


func _common_mods(s: Dictionary, n: NationRegistry.Nation, g: Dictionary, pid: int) -> void:
	if not g.is_empty():
		_mod(s, "장군 %s, 지휘 %d" % [g["name"], int(g["skill"])], 6.0 * int(g["skill"]))
		if sim.officers.has_trait(g, "beloved"):
			_mod(s, "병사들이 장군을 따름", 20.0, true)
	else:
		_mod(s, "이끄는 장군이 없음", -10.0, true)
	var cb := sim.stat(n, "combat") * 100.0
	_mod(s, "무기와 전술", cb)
	if n.war_exhaustion > 30.0:
		_mod(s, "전쟁에 지침", -(n.war_exhaustion - 30.0) * 0.4, true)
	if float(n.last.get("food_ratio", 1.0)) < 0.95:
		_mod(s, "굶주림", -15.0, true)
	if supply_level(n.id, pid) == 0:
		_mod(s, "보급이 끊김", -10.0, true)
	if n.stability < 30.0:
		_mod(s, "나라가 흔들림", -8.0, true)


func _roll() -> float:
	return sim.rng.randf_range(0.88, 1.12)


func _hit(units: Array, dmg: float) -> float:
	var total := 0.0
	for u in units:
		var d := minf(dmg, float(u["hp"]))
		u["hp"] = float(u["hp"]) - d
		total += d
		_casualties(u, d)
	return total / maxf(units.size(), 1.0)


## Soldiers who fall were farmers from all over the realm: the dead are counted
## here and taken from every province of the nation by its people at the end of
## the day (settle_losses). Taking them all from the unit's home province, where
## nearly every unit is raised (the capital), emptied Chang'an and Pataliputra
## within ten years of war.
var _losses := {}        ## nid -> thousands fallen today, not yet taken from the land


func _casualties(u: Dictionary, hp_lost: float) -> void:
	if hp_lost <= 0.0:
		return
	var d := unit_def(u)
	var men := hp_lost / 100.0 * float(d["manpower"]) * 2.5
	var nid := int(u["n"])
	_losses[nid] = float(_losses.get(nid, 0.0)) + men
	var n := sim.nation(nid)
	if n != null:
		n.war_exhaustion = minf(100.0, n.war_exhaustion + hp_lost / 100.0 * float(d["manpower"]) * 0.12)


## Takes the day's fallen from each nation's land, every province by its share
## of the people (never below 0.3 thousand). Called at the end of every day and
## turn, so nothing is left pending when a game is saved.
func settle_losses() -> void:
	if _losses.is_empty():
		return
	var ids := _losses.keys()
	ids.sort()
	for nid in ids:
		var men := float(_losses[nid])
		var provs := sim.provinces_of(int(nid))
		var total := 0.0
		for pid in provs:
			total += sim.pop[pid]
		if total <= 1.0 or men <= 0.0:
			continue
		var keep := clampf(1.0 - men / total, 0.5, 1.0)
		for pid in provs:
			sim.pop[pid] = maxf(0.3, sim.pop[pid] * keep)
	_losses.clear()


## Three phases: skirmish (missiles), clash (lines meet, cavalry flanks, shock
## troops charge), pursuit (the side whose morale breaks first is cut down).
## Returns true when the attacker wins. Every battle leaves a report in sim.battles.
func battle(attackers: Array, pid: int, defenders: Array) -> bool:
	var an := sim.nation(int(attackers[0]["n"]))
	var dn := sim.nation(int(defenders[0]["n"]))
	var from := int(attackers[0]["p"])
	var ag := sim.officers.commander(an.id, from)
	var dg := sim.officers.commander(dn.id, pid)
	var terr := terrain_key(pid)
	var A := _side(attackers, an, ag, true, terr)
	var D := _side(defenders, dn, dg, false, terr)
	_common_mods(A, an, ag, from)
	_common_mods(D, dn, dg, pid)
	if sim.officers.has_trait(ag, "aggressive"):
		_mod(A, "맹장의 돌격", 15.0)
	if sim.officers.has_trait(dg, "cautious"):
		_mod(D, "신중한 장군의 방어", 15.0)
	var tdef := float(sim.economy.province_terrain(pid).get("defense", 1.0))
	_mod(D, "지형: %s" % TERRAIN_NAME.get(terr, terr), (tdef - 1.0) * 100.0)
	if sim.controller[pid] == dn.id or sim.diplomacy.allied(dn.id, sim.controller[pid]):
		var bd := sim.building_stat(pid, "defense")
		if bd > 0.0:
			_mod(D, "성벽과 요새", bd * 100.0)
	var dug := 0
	for v in defenders:
		dug = maxi(dug, int(v.get("dug", 0)))
	if dug > 0:
		_mod(D, "진지를 굳힘", 10.0 * dug)
	var landed := false
	for a in attackers:
		if bool(a.get("landed", false)):
			landed = true
	if landed:
		_mod(A, "바다에서 상륙하며 싸움", -20.0)
	elif Rivers.between(from, pid):
		_mod(A, Rivers.LABEL, -Rivers.ATTACK_PENALTY * 100.0)
	if sim.officers.has_trait(ag, "horse"):
		A["flank"] = float(A["flank"]) * 1.3
	if sim.officers.has_trait(dg, "horse"):
		D["flank"] = float(D["flank"]) * 1.3
	var am := 100.0 * float(A["morale_mult"])
	var dm := 100.0 * float(D["morale_mult"])
	var phases := []
	var a_loss := 0.0
	var d_loss := 0.0
	# 1. skirmish
	var ar := float(A["ranged"]) * float(A["mult"]) * _roll()
	var dr := float(D["ranged"]) * float(D["mult"]) * _roll()
	var note := ""
	var ld := _hit(defenders, clampf(ar / maxf(defenders.size(), 1.0) * 2.2, 0.0, 22.0))
	var la := _hit(attackers, clampf(dr / maxf(attackers.size(), 1.0) * 2.2, 0.0, 22.0))
	dm -= ld * 1.2
	am -= la * 1.2
	for side in [[A, D, dr, defenders, "d"], [D, A, ar, attackers, "a"]]:
		var me: Dictionary = side[0]
		var foe_ranged: float = side[2]
		if int(me["elephants"]) > 0 and foe_ranged > 7.0 and sim.rng.randf() < 0.35:
			me["shock"] = 0.0
			me["mods"].append(["화살에 놀란 코끼리가 아군을 짓밟음", -15])
			if side[4] == "d":
				am -= 15.0
			else:
				dm -= 15.0
			note = "코끼리가 날뛰었습니다"
	if ar + dr < 0.5:
		note = "활과 돌팔매 없이 바로 맞붙었습니다"
	phases.append({"name": "소규모 교전", "a": la, "d": ld, "note": note})
	a_loss += la
	d_loss += ld
	# 2. clash, up to two rounds
	var rout := ""
	var flank_note := ""
	var af := float(A["flank"]) - float(D["spear"]) * 1.6
	var df := float(D["flank"]) - float(A["spear"]) * 1.6
	var a_flank := 0.0
	var d_flank := 0.0
	if af > df * 1.2 + 1.0:
		a_flank = clampf((af - df) / maxf(float(A["melee"]), 1.0), 0.05, 0.35)
		_mod(A, "기병이 측면을 돌았음", a_flank * 100.0)
		dm -= 10.0
		flank_note = "%s 기병이 측면을 돌았습니다" % an.name
	elif df > af * 1.2 + 1.0:
		d_flank = clampf((df - af) / maxf(float(D["melee"]), 1.0), 0.05, 0.35)
		_mod(D, "기병이 측면을 돌았음", d_flank * 100.0)
		am -= 10.0
		flank_note = "%s 기병이 측면을 돌았습니다" % dn.name
	if float(D["spear"]) > 0.5 and float(A["flank"]) > 1.0:
		A["mods"].append(["창병 대형에 기병이 막힘", -int(clampf(float(D["spear"]) * 6.0, 5.0, 25.0))])
	for rnd in 2:
		var shock_a := float(A["shock"]) if rnd == 0 else 0.0
		var shock_d := float(D["shock"]) * 0.6 if rnd == 0 else 0.0
		var ap := (float(A["melee"]) + shock_a) * float(A["mult"]) * (1.0 + a_flank) * _roll() * clampf(am / 100.0, 0.4, 1.2)
		var dp := (float(D["melee"]) + shock_d) * float(D["mult"]) * (1.0 + d_flank) * _roll() * clampf(dm / 100.0, 0.4, 1.2)
		var r := ap / maxf(dp, 0.05)
		var to_d := clampf(20.0 * pow(r, 0.8), 4.0, 55.0)
		var to_a := clampf(20.0 / pow(r, 0.8), 4.0, 55.0)
		ld = _hit(defenders, to_d)
		la = _hit(attackers, to_a)
		dm -= ld * 1.1
		am -= la * 1.1
		a_loss += la
		d_loss += ld
		var cnote := flank_note if rnd == 0 else ""
		if rnd == 0 and float(A["shock"]) > 2.0:
			cnote = ("%s, " % cnote if cnote != "" else "") + "%s의 돌격" % an.name
		phases.append({"name": "격돌" if rnd == 0 else "격돌 (두 번째)", "a": la, "d": ld, "note": cnote})
		if dm <= ROUT_AT or am <= ROUT_AT:
			rout = "d" if dm - ROUT_AT <= am - ROUT_AT else "a"
			break
	var won := false
	if rout == "d":
		won = true
	elif rout == "":
		# nobody broke: the attacker only carries the field with a clear edge
		won = dm < am - 15.0
		rout = "d" if won else "a"
	# 3. pursuit
	var winner_s: Dictionary = A if won else D
	var loser_units: Array = defenders if won else attackers
	var loser_g: Dictionary = dg if won else ag
	var winner_g: Dictionary = ag if won else dg
	var chase := 3.0 + float(winner_s["pursuit"]) / maxf(loser_units.size(), 1.0) * 3.0
	if sim.officers.has_trait(loser_g, "cautious"):
		chase *= 0.5
	if sim.officers.has_trait(winner_g, "aggressive"):
		chase *= 1.3
	var lp := _hit(loser_units, clampf(chase, 2.0, 30.0))
	if won:
		d_loss += lp
		phases.append({"name": "추격", "a": 0.0, "d": lp, "note": "%s 군이 무너져 달아났습니다" % dn.name})
	else:
		a_loss += lp
		phases.append({"name": "추격", "a": lp, "d": 0.0, "note": "%s 군이 물러났습니다" % an.name})
	var big := attackers.size() + defenders.size() >= 6
	_battle_result(an, dn, won)
	var gmsgs := []
	for pair in [[ag, won], [dg, not won]]:
		var m := sim.officers.after_battle(pair[0], pair[1], big)
		if m != "":
			gmsgs.append(m)
	if won:
		for v in defenders:
			if float(v["hp"]) > 5.0:
				_retreat(v)
	_remove_dead()
	var place: String = sim.place_name(pid)
	var rep := {
		"id": sim.next_battle_id, "turn": sim.turn, "year": sim.years_label(), "pid": pid, "place": place,
		"terrain": TERRAIN_NAME.get(terr, terr), "width": int(WIDTH.get(terr, 4)), "winner": "a" if won else "d",
		"a": _side_report(A, a_loss, am), "d": _side_report(D, d_loss, dm), "phases": phases, "notes": gmsgs,
	}
	sim.next_battle_id += 1
	sim.battles.append(rep)
	while sim.battles.size() > MAX_BATTLES:
		sim.battles.pop_front()
	var winner_name := an.name if won else dn.name
	sim.notify("%s 전투: %s 승리" % [place, winner_name], "battle", [an.id, dn.id], pid, "battle")
	for m in gmsgs:
		sim.notify(m, "battle", [an.id, dn.id], pid)
	return won


func _side_report(s: Dictionary, loss: float, morale: float) -> Dictionary:
	return {"nid": s["nid"], "name": s["name"], "gen": s["gen"], "types": s["types"], "count": s["count"],
		"loss": snappedf(loss, 0.1), "morale": snappedf(clampf(morale, 0.0, 120.0), 0.1), "mods": s["mods"]}


func last_battle_at(pid: int) -> Dictionary:
	for i in range(sim.battles.size() - 1, -1, -1):
		if int(sim.battles[i]["pid"]) == pid:
			return sim.battles[i]
	return {}


func _battle_result(winner_side: NationRegistry.Nation, loser_side: NationRegistry.Nation, att_won: bool) -> void:
	var w := winner_side if att_won else loser_side
	var l := loser_side if att_won else winner_side
	w.last["battles"] = int(w.last.get("battles", 0)) + 1
	l.last["battles"] = int(l.last.get("battles", 0)) - 1
	w.discontent = maxf(0.0, w.discontent - 2.0)
	l.discontent = minf(100.0, l.discontent + 3.0)
	l.war_exhaustion = minf(100.0, l.war_exhaustion + 2.0)
	sim.diplomacy.add_battle_score(w.id, l.id, 3.0)
	sim.legacy.on_battle(w.id, l.id)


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
	v["dug"] = 0
	_at_dirty = true


# ------------------------------------------------------------------ supply and attrition

## 2 = in our own or allied land, 1 = next to it or a fort, 0 = living off enemy country.
func supply_level(nid: int, pid: int) -> int:
	var c := sim.controller[pid]
	if c == nid and _pocketed(nid, pid):
		# our own land, but cut off from the capital: a pocket (HOI encirclement)
		return 1 if sim.has_building(pid, "fort") else 0
	if c == nid or (c != 0 and sim.diplomacy.allied(nid, c)):
		return 2
	if c == 0 and sim.nations.owner_of[pid] == 0:
		return 1
	for q in sim.neighbors_of(pid):
		var cq := sim.controller[q]
		if cq == nid or (cq != 0 and sim.diplomacy.allied(nid, cq)):
			if sim.diplomacy.at_war_with(nid, c) and not enemy_units_at(nid, q).is_empty():
				continue
			return 1
		for r in sim.neighbors_of(q):
			if sim.has_building(r, "fort") and sim.controller[r] == nid:
				return 1
	return 0


var _reach := {}          ## nation id -> {province: true} joined to its capital
var _reach_day := -1
var _reach_ver := -1


## Is this province of ours cut off from our capital by land and sea?
## Only counted in war; at peace the land is never a pocket.
func _pocketed(nid: int, pid: int) -> bool:
	if not sim.diplomacy.is_at_war(nid):
		return false
	# who can reach the capital changes only when land changes hands (or, now
	# and then, a war or alliance does): not every day
	var rkey := sim.month_index() * 7919 + sim.turn
	if _reach_day != rkey or _reach_ver != sim.ctrl_ver:
		_reach.clear()
		_reach_day = rkey
		_reach_ver = sim.ctrl_ver
	if not _reach.has(nid):
		_reach[nid] = _reach_of(nid)
	var r: Dictionary = _reach[nid]
	return not r.is_empty() and not r.has(pid)


## Provinces held by us or our allies that can be reached from our capital
## without crossing enemy-held land (sea links count: ships carry supply).
## An empty answer means the capital is gone, and then nothing is a pocket.
func _reach_of(nid: int) -> Dictionary:
	var n := sim.nation(nid)
	if n == null or n.capital <= 0 or sim.controller[n.capital] != nid:
		return {}
	var seen := {n.capital: true}
	var queue := [n.capital]
	var by_sea := false
	while true:
		while not queue.is_empty():
			var p: int = queue.pop_back()
			var next: Array = sim.neighbors_of(p)
			if sim.sea_links.has(p):
				next = next + (sim.sea_links[p] as Array)
			for q in next:
				if seen.has(q):
					continue
				var c := sim.controller[q]
				if c == nid or (c != 0 and sim.diplomacy.allied(nid, c)):
					seen[q] = true
					queue.append(q)
		if by_sea:
			break
		by_sea = true
		# ships carry supply: once our home reaches the sea, every coast we
		# hold is fed, so landings overseas are not pockets. Only land cut off
		# from every shore is.
		var coastal := false
		for p in seen:
			if sim.sea_links.has(p) or sim.map.get_province(p).get("coastal", false):
				coastal = true
				break
		if not coastal:
			break
		for p in range(1, sim.controller.size()):
			if seen.has(p) or sim.controller[p] != nid:
				continue
			if sim.sea_links.has(p) or sim.map.get_province(p).get("coastal", false):
				seen[p] = true
				queue.append(p)
	return seen


## How many units the land can feed without losses.
func supply_limit(nid: int, pid: int) -> int:
	var l := 4.0 + sqrt(maxf(sim.pop[pid], 0.0)) * 0.2
	if sim.has_building(pid, "road"):
		l += 2.0
	if supply_level(nid, pid) == 2:
		l += 3.0
	if sim.has_building(pid, "fort") and sim.controller[pid] == nid:
		l += 2.0
	if sim.controller[pid] == nid and harbor_blockaded(pid):
		l -= BLOCKADE_SUPPLY    # an enemy fleet at the harbor: no grain comes in by sea
	return maxi(int(l), 2)


## Attrition this turn for one unit, with the reasons: [hp, [[label, hp], ...]].
func attrition(u: Dictionary) -> Array:
	var nid := int(u["n"])
	var pid := int(u["p"])
	var n := sim.nation(nid)
	var parts := []
	if is_naval(u) or n == null:
		return [0.0, parts]
	var lvl := supply_level(nid, pid)
	if lvl == 1:
		parts.append(["보급선 끝자락", 2.0])
	elif lvl == 0:
		if sim.controller[pid] == nid:
			parts.append(["포위되어 보급로가 끊김", 6.0])
		else:
			parts.append(["적지에서 약탈로 버팀", 6.0])
	var here := 0
	for v in units_at(pid):
		if int(v["n"]) == nid and not is_naval(v):
			here += 1
	var lim := supply_limit(nid, pid)
	if here > lim:
		parts.append(["땅이 먹일 수 있는 수(%d)보다 많음" % lim, (here - lim) * 1.5])
	var terr := terrain_key(pid)
	if terr == "desert" and not (n.culture in ["steppe", "middle_east", "african"]):
		parts.append(["사막의 더위와 갈증", 5.0])
	var lat := 84.0 - float(sim.map.get_province(pid)["center"].y) / float(sim.map.height) * 144.0
	if terr in ["tundra", "ice", "mountains"] or lat > 52.0:
		parts.append(["혹독한 겨울", 3.0])
	if float(n.last.get("food_ratio", 1.0)) < 0.95:
		parts.append(["나라에 곡식이 모자람", 6.0])
	var total := 0.0
	for p in parts:
		total += float(p[1])
	if total > 0.0:
		var g := sim.officers.commander(nid, pid)
		if sim.officers.has_trait(g, "logistics"):
			parts.append(["보급의 달인 장군", -total * 0.5])
			total *= 0.5
		if n.techs.has("logistics"):
			parts.append(["병참 기술", -minf(total, 1.5)])
			total = maxf(0.0, total - 1.5)
	return [total, parts]


func _attrition_and_heal() -> void:
	for u in sim.units:
		var a: Array = attrition(u)
		var lost: float = a[0]
		u["att"] = snappedf(lost, 0.1)
		if lost > 0.0:
			u["hp"] = float(u["hp"]) - lost
			_casualties(u, lost)
			continue
		var c := sim.controller[int(u["p"])]
		var nid := int(u["n"])
		var amt := 15.0 if c == nid or sim.diplomacy.allied(nid, c) else 4.0
		u["hp"] = minf(100.0, float(u["hp"]) + amt)
	_remove_dead()


# ------------------------------------------------------------------ sieges

func garrison_power(pid: int) -> float:
	var base := 2.0 + sqrt(maxf(sim.pop[pid], 0.0)) * 0.12
	if sim.has_building(pid, "walls"):
		base *= 2.2
	if sim.has_building(pid, "fort"):
		base *= 1.5
	base *= 1.0 + sim.building_stat(pid, "defense")
	return base * clampf(1.0 - 0.15 * sim.siege[pid], 0.3, 1.0)


func siege_need(pid: int) -> int:
	return 2 + int(sim.building_stat(pid, "siege"))


func besiegers(nid: int, pid: int) -> Array:
	var out := []
	for u in units_at(pid):
		if int(u["n"]) == nid and not is_naval(u) and float(u["hp"]) > 20.0:
			out.append(u)
	return out


func can_assault(nid: int, pid: int) -> String:
	var c := sim.controller[pid]
	if c == 0 or not sim.diplomacy.at_war_with(nid, c):
		return "전쟁 중인 적의 성이 아닙니다"
	if not sim.has_building(pid, "walls") and not sim.has_building(pid, "fort"):
		return "성벽이 없어 들어가기만 하면 됩니다"
	if not enemy_units_at(nid, pid).is_empty():
		return "먼저 성 밖의 적군을 물리쳐야 합니다"
	var us := besiegers(nid, pid)
	if us.is_empty():
		return "체력이 남은 부대가 없습니다"
	for u in us:
		if bool(u.get("assaulted", false)):
			return "이번 턴에는 이미 강습했습니다"
	return ""


func assault_odds(nid: int, pid: int) -> float:
	var us := besiegers(nid, pid)
	var p := 0.0
	for u in us:
		var d := unit_def(u)
		p += float(d["attack"]) * float(u["hp"]) / 100.0 * (3.0 if String(d.get("class", "")) == "siege" else 1.0)
	var g := sim.officers.commander(nid, pid)
	if not g.is_empty():
		p *= 1.0 + 0.06 * int(g["skill"]) + (0.25 if sim.officers.has_trait(g, "siege") else 0.0)
	return p / maxf(garrison_power(pid) * 2.5, 0.1)


## Storm the walls now instead of waiting for hunger to open the gates.
func assault(nid: int, pid: int) -> bool:
	if can_assault(nid, pid) != "":
		return false
	var us := besiegers(nid, pid)
	var r := assault_odds(nid, pid) * _roll()
	var won := r > 1.0
	var loss := clampf(28.0 / maxf(r, 0.3), 8.0, 45.0)
	var avg := _hit(us, loss)
	for u in us:
		u["assaulted"] = true
		u["mv"] = 0.0
	var n := sim.nation(nid)
	var defender := sim.nation(sim.controller[pid])
	var place: String = sim.place_name(pid)
	var rep := {
		"id": sim.next_battle_id, "turn": sim.turn, "year": sim.years_label(), "pid": pid, "place": place,
		"terrain": "성벽", "width": 0, "winner": "a" if won else "d", "assault": true,
		"a": {"nid": nid, "name": n.name, "gen": String(sim.officers.commander(nid, pid).get("name", "")), "types": {}, "count": us.size(), "loss": snappedf(avg, 0.1), "morale": 0.0,
			"mods": [["공성병기와 장군", int(round((assault_odds(nid, pid) - 1.0) * 100.0))]]},
		"d": {"nid": defender.id if defender else 0, "name": defender.name if defender else "", "gen": "", "types": {"수비대": 1}, "count": 1,
			"loss": 0.0, "morale": 0.0, "mods": [["성벽과 수비대", int(round(garrison_power(pid) * 10.0))], ["굶주림으로 약해짐", -int(clampf(15.0 * sim.siege[pid], 0.0, 70.0))]]},
		"phases": [{"name": "성벽 강습", "a": avg, "d": 0.0, "note": "성문이 열렸습니다" if won else "성벽 아래에서 밀려났습니다"}], "notes": [],
	}
	for u in us:
		rep["a"]["types"][unit_def(u)["name"]] = int(rep["a"]["types"].get(unit_def(u)["name"], 0)) + 1
	sim.next_battle_id += 1
	sim.battles.append(rep)
	while sim.battles.size() > MAX_BATTLES:
		sim.battles.pop_front()
	_remove_dead()
	if won:
		capture(pid, nid)
		if n:
			n.war_exhaustion = minf(100.0, n.war_exhaustion + 2.0)
	sim.notify("%s 강습: %s" % [place, "성을 함락했습니다" if won else "실패했습니다"], "battle", [nid, defender.id if defender else 0], pid, "battle")
	sim.units_changed.emit()
	return won


func resolve_sieges() -> void:
	if sim.era_rule("war_mode") != "units" or sim.civ.on():
		return
	var besieged := {}
	for u in sim.units:
		if is_naval(u):
			continue
		var pid := int(u["p"])
		var nid := int(u["n"])
		var c := sim.controller[pid]
		if c == 0 or c == nid or not sim.diplomacy.at_war_with(nid, c):
			continue
		if not enemy_units_at(nid, pid).is_empty():
			continue
		var bonus := 1 + int(unit_def(u).get("siege", 0))
		var g := sim.officers.commander(nid, pid)
		if sim.officers.has_trait(g, "siege"):
			bonus += 1
		besieged[pid] = maxi(int(besieged.get(pid, 0)), bonus)
		if not besieged.has(-pid):
			besieged[-pid] = nid
	for pid in besieged:
		if pid < 0:
			continue
		var nid: int = besieged[-pid]
		var prog := int(besieged[pid])
		if _blockaded(nid, pid):
			prog += 1
		sim.siege[pid] += prog
		if sim.has_building(pid, "walls") or sim.has_building(pid, "fort"):
			sim.pop[pid] = maxf(0.3, sim.pop[pid] * 0.96)   # hunger inside the walls
		var walled := sim.has_building(pid, "walls") or sim.has_building(pid, "fort")
		if not walled or sim.siege[pid] >= siege_need(pid):
			capture(pid, nid)
		elif nid != sim.player and assault_odds(nid, pid) > 1.35 and sim.rng.randf() < 0.6:
			assault(nid, pid)
	for pid in range(1, sim.siege.size()):
		if sim.siege[pid] > 0 and not besieged.has(pid):
			sim.siege[pid] = 0
	for u in sim.units:
		u.erase("assaulted")


# ------------------------------------------------------------------ navies

const NavalWar := preload("res://scripts/sim/naval_war.gd")


func is_naval(u: Dictionary) -> bool:
	return bool(unit_def(u).get("naval", false))


func ships_at(pid: int) -> Array:
	var out := []
	for u in units_at(pid):
		if is_naval(u):
			out.append(u)
	return out


## An enemy fleet lies at this coastal province's harbor (at war with whoever
## holds it): its trade is cut (see Economy.province_yield).
const BLOCKADE_SUPPLY := 3.0   ## fewer units a blockaded port feeds


func harbor_blockaded(pid: int) -> bool:
	if sim.units.is_empty():
		return false
	var c := sim.controller[pid]
	if c == 0:
		return false
	for v in units_at(pid):
		if is_naval(v) and int(v["n"]) != c and float(v["hp"]) > 5.0 and sim.diplomacy.at_war_with(c, int(v["n"])):
			return true
	return false


## Enemy fleets in the waters around a port: at it, or one sea leg away.
func enemy_fleets_near(nid: int, pid: int) -> Array:
	var out := []
	var places: Array = [pid]
	places.append_array(sim.sea_links.get(pid, []))
	for q in places:
		for v in ships_at(int(q)):
			if sim.diplomacy.at_war_with(nid, int(v["n"])):
				out.append(v)
	return out


func _blockaded(nid: int, pid: int) -> bool:
	if not sim.map.get_province(pid).get("coastal", false):
		return false
	if harbor_blockaded(pid):
		return true     # our ships lie at its harbor: nothing comes in by sea
	for q in sim.sea_links.get(pid, []):
		for v in ships_at(int(q)):
			if int(v["n"]) == nid or sim.diplomacy.allied(nid, int(v["n"])):
				return true
	return false


## A land army crossing the sea is met by enemy ships: escorts fight first.
## Returns true when the crossing fails.
func _sea_crossing_blocked(u: Dictionary, from: int, to: int) -> bool:
	var nid := int(u["n"])
	var foes := enemy_fleets_near(nid, from)
	for v in enemy_fleets_near(nid, to):
		if not (v in foes):
			foes.append(v)
	if foes.is_empty():
		return false
	var escort := []
	for v in ships_at(from) + ships_at(to):     # a warship at either end of the leg escorts (Civ style)
		if (int(v["n"]) == nid or sim.diplomacy.allied(nid, int(v["n"]))) and float(v["hp"]) > 5.0 \
				and not bool(unit_def(v).get("transport", false)):
			escort.append(v)    # warships fight; transports only carry
	var ep := 0.0
	for v in escort:
		ep += float(unit_def(v)["attack"]) * float(v["hp"]) / 100.0
	var fp := 0.0
	for v in foes:
		fp += float(unit_def(v)["defense"]) * float(v["hp"]) / 100.0
	var r := ep / maxf(fp, 0.1) * _roll()
	if not escort.is_empty():
		var el := _hit(escort, clampf(22.0 / maxf(r, 0.2), 5.0, 50.0))
		var fl := _hit(foes, clampf(22.0 * r, 5.0, 50.0))
		NavalWar.record(sim, escort, foes, to, r > 1.0, el, fl, "호위 해전")
	var place: String = sim.place_name(to)
	if r > 1.0:
		_remove_dead()
		return false
	_hit([u], 35.0)
	u["path"] = []
	u["mv"] = 0.0
	sim.set_meta("sea_turned_back", int(sim.get_meta("sea_turned_back", 0)) + 1)
	var un := sim.nation(nid)
	sim.notify("%s 앞바다: %s 군대가 바다를 건너다 적 함대에 막혀 배를 잃고 돌아왔습니다 (병력 ▼35%%). %s" % [place, un.name if un else "",
			"호위 함대가 졌습니다" if not escort.is_empty() else "건너는 항구에 우리 전함을 두면 지켜 줍니다"],
			"battle", [nid, int(foes[0]["n"])], to, "battle")
	_remove_dead()
	return true


## Ships caught in a port taken by enemy soldiers flee to the nearest friendly port or sink.
func _sea_battle(attackers: Array, foes: Array, pid: int) -> bool:
	# three phases: missiles, ramming, boarding (NavalWar.fight)
	var won := NavalWar.fight(sim, attackers, foes, pid)
	_remove_dead()
	return won and float(attackers[0]["hp"]) > 5.0


func _expel_ships(nid: int, pid: int) -> void:
	for v in ships_at(pid).duplicate():
		if not sim.diplomacy.at_war_with(nid, int(v["n"])):
			continue
		var to := -1
		for q in sim.sea_links.get(pid, []):
			var c := sim.controller[int(q)]
			if c == int(v["n"]) or sim.diplomacy.allied(int(v["n"]), c):
				to = int(q)
				break
		if to < 0:
			v["hp"] = 0.0
		else:
			v["p"] = to
			v["path"] = []
	_at_dirty = true
	_remove_dead()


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


# ------------------------------------------------------------------ fog of war

## Provinces a nation can see armies in: its own and allied land, where its
## troops stand, and everything next to those.
var _vis_cache := {}       ## nation id -> [key, provinces]


## What a nation can see changes only when a day passes, land changes hands or
## a division moves; the map asks every frame, so the answer is kept.
func visible_provinces(nid: int) -> Dictionary:
	var where := 0
	for u in sim.units:
		where = (where * 31 + int(u["p"]) * 7 + int(u["n"])) & 0x3fffffff
	var key := "%d|%d|%d|%d" % [sim.day, sim.turn, sim.ctrl_ver, where]
	var hit: Array = _vis_cache.get(nid, [])
	if not hit.is_empty() and hit[0] == key:
		return hit[1]
	var out := _visible_provinces(nid)
	_vis_cache[nid] = [key, out]
	return out


func _visible_provinces(nid: int) -> Dictionary:
	var out := {}
	if sim.nation(nid) == null:
		return out
	var eyes := {}
	for pid in range(1, sim.map.max_id + 1):
		var c := sim.controller[pid]
		if c != 0 and (c == nid or sim.diplomacy.allied(nid, c)):
			eyes[pid] = true
	for u in sim.units:
		var un := int(u["n"])
		if un == nid or sim.diplomacy.allied(nid, un):
			eyes[int(u["p"])] = true
	for pid in eyes:
		out[pid] = true
		for q in sim.map.get_province(pid).get("neighbors", []):
			out[int(q)] = true
	return out


func sees(nid: int, pid: int) -> bool:
	return sim.nation(nid) == null or visible_provinces(nid).has(pid)


# ------------------------------------------------------------------ battles the player commands

## Hold a field battle the player is in until the turn is over. The armies stop
## where they stand and do not move until it is fought.
func _defer_battle(group: Array, pid: int, enemies: Array) -> bool:
	if not interactive or sim.player == 0:
		return false
	var a_nid := int(group[0]["n"])
	var mine := a_nid == sim.player
	for v in enemies:
		if int(v["n"]) == sim.player:
			mine = true
	if not mine:
		return false
	for pb in pending:
		if int(pb["pid"]) != pid:
			continue
		if int(pb["att"][0]["n"]) != a_nid or int(pb["from"]) != int(group[0]["p"]):
			return false
		for v in group:
			if not (v in pb["att"]):
				pb["att"].append(v)
			_hold(v)
		return true
	var pb := {"pid": pid, "from": int(group[0]["p"]), "att": group.duplicate(), "def": enemies.duplicate()}
	pending.append(pb)
	for v in group:
		_hold(v)
	for v in enemies:
		v["pb"] = true
	return true


func _hold(v: Dictionary) -> void:
	v["mv"] = 0.0
	v["pb"] = true


## Who is still standing on each side of a held battle.
func pending_sides(pb: Dictionary) -> Array:
	var att := []
	for v in pb["att"]:
		if float(v["hp"]) > 5.0 and not find_unit(int(v["id"])).is_empty() and int(v["p"]) == int(pb["from"]):
			att.append(v)
	var def := []
	if not att.is_empty():
		def = enemy_units_at(int(att[0]["n"]), int(pb["pid"]))
	return [att, def]


## Is the player attacking in this held battle?
func pending_player_attacks(pb: Dictionary) -> bool:
	return int(pb["att"][0]["n"]) == sim.player


## Fight it the usual way (the three phases).
func resolve_pending_auto(pb: Dictionary) -> Dictionary:
	var sides := pending_sides(pb)
	var won := true
	if not (sides[0] as Array).is_empty() and not (sides[1] as Array).is_empty():
		won = battle(sides[0], int(pb["pid"]), sides[1])
	_finish_pending(pb, sides[0], won)
	return last_battle_at(int(pb["pid"]))


## Set up the field for the player to command. Returns null when there is no one
## left to fight (the battle is then settled).
func start_tactical(pb: Dictionary) -> TacticalBattle:
	var sides := pending_sides(pb)
	if (sides[0] as Array).is_empty() or (sides[1] as Array).is_empty():
		_finish_pending(pb, sides[0], true)
		return null
	var tb := TacticalBattle.new(sim)
	tb.setup(sides[0], sides[1], int(pb["pid"]), "a" if pending_player_attacks(pb) else "d")
	return tb


func finish_tactical(pb: Dictionary, tb: TacticalBattle) -> Dictionary:
	var att := []
	for b in tb.side_blocks("a", true):
		var u := find_unit(int(b["uid"]))
		if not u.is_empty():
			att.append(u)
	var won := tb.apply()
	_finish_pending(pb, att, won)
	return last_battle_at(int(pb["pid"]))


func _finish_pending(pb: Dictionary, att: Array, won: bool) -> void:
	var pid := int(pb["pid"])
	pending.erase(pb)
	for v in pb["att"]:
		v.erase("pb")
	for v in pb["def"]:
		v.erase("pb")
	for v in units_at(pid):
		v.erase("pb")
	for v in att:
		if find_unit(int(v["id"])).is_empty():
			continue
		v["mv"] = 0.0
		var path: Array = v["path"]
		if won and float(v["hp"]) > 5.0:
			_enter(v, pid)
			if not path.is_empty() and int(path[0]) == pid:
				path.pop_front()
		else:
			v["path"] = []
	_remove_dead()
	sim.units_changed.emit()
	sim.map_changed.emit()


## Anything still held is fought the usual way (before the next turn, and before saving).
func resolve_all_pending() -> void:
	while not pending.is_empty():
		resolve_pending_auto(pending[0])
