class_name CivCombat
extends RefCounted
## Unit war in the manner of the classic turn-based 4X games: one fighting unit
## per province, movement points spent on terrain, zones of control, and every
## attack resolved at once with a strength-versus-strength formula the player
## can read before committing. Cities have walls that must be battered down to
## nothing and then taken by a melee unit.
##
## The player moves and attacks during their own turn; computer nations act one
## after another when the turn ends. The older stack-and-battle system (with
## the tactical battle screen) is still in Military and runs when the era's
## "combat" rule is not "civ" or Simulation.classic_combat is set.

var sim: Simulation

const HEAL_HOME := 20.0
const HEAL_FRIEND := 10.0
const HEAL_ENEMY := 5.0
const CITY_HEAL := 20.0
const XP_LEVELS := [15, 45, 90]
const CITY_STRIKE_MAX := 30.0
const PROMO_STR := 3
## what a unit may learn each time it rises a rank (one pick a rank)
const PERKS := {
	"shock": {"name": "돌격 훈련", "desc": "근접 공격할 때 힘 +7", "icon": "sword"},
	"shieldwall": {"name": "방패벽", "desc": "공격받을 때 힘 +7", "icon": "walls"},
	"marksman": {"name": "명사수", "desc": "원거리 공격 힘 +7", "icon": "bow"},
	"rough": {"name": "험지 전투", "desc": "언덕, 산, 숲, 늪에서 싸울 때 힘 +6", "icon": "land"},
	"breaker": {"name": "성벽 부수기", "desc": "도시를 칠 때 힘 +10", "icon": "assault"},
	"pursuit": {"name": "강행군", "desc": "이동력 +1", "icon": "horse"},
	"medic": {"name": "군의관", "desc": "턴마다 체력 10 더 회복", "icon": "herb"},
}
const ROUGH := ["hills", "mountains", "forest", "marsh"]
## a unit can be re-armed as the next kind in its line, keeping rank and skills
const UPGRADE := {"levy": "spearman", "spearman": "swordsman", "slinger": "archer", "chariot": "cavalry"}
const FLANK_EACH := 2
const FLANK_MAX := 8
const HORSE := ["heavy_cav", "light_cav", "horse_archer", "chariot"]

## province id -> current city hit points (missing = undamaged)
var city_hp := {}
## province id -> turn the city was last struck (it heals when left alone)
var city_hit := {}
## recent blows, for the map to show (not saved): from, to, damage each way
var hits := []
## the provinces each unit stepped through since the map last looked, so it can
## walk them there one by one (not saved; kept only while a map is watching)
var walks := {}
var log_walks := false
## counters for probes and tests
var stats := {}


func _count(k: String) -> void:
	stats[k] = int(stats.get(k, 0)) + 1


func _init(s: Simulation) -> void:
	sim = s


func on() -> bool:
	return sim.era_rule("war_mode") == "units" and String(sim.era_rule("combat")) == "civ" and not sim.classic_combat and not sim.realtime


func mil() -> Military:
	return sim.military


# ================================================================== unit numbers

func def_of(u: Dictionary) -> Dictionary:
	return sim.rules.units[int(u["t"])]


func cls(u: Dictionary) -> String:
	return String(def_of(u).get("class", ""))


func is_ranged(u: Dictionary) -> bool:
	return float(def_of(u).get("ranged", 0)) > 0.0 or cls(u) == "siege"


func is_naval(u: Dictionary) -> bool:
	return bool(def_of(u).get("naval", false))


func max_mp(u: Dictionary) -> float:
	return maxf(1.0, ceilf(float(def_of(u)["moves"]) / 2.0)) + (1.0 if has_perk(u, "pursuit") else 0.0)


func has_perk(u: Dictionary, id: String) -> bool:
	return (u.get("perks", []) as Array).has(id)


## Ranks waiting for a pick.
func promo_left(u: Dictionary) -> int:
	return int(u.get("promo", 0))


## What this unit could learn now, best fits first.
func perk_options(u: Dictionary) -> Array:
	var c := cls(u)
	var out := []
	var order := []
	if is_naval(u):
		order = ["shock", "shieldwall", "pursuit", "medic"]
	elif c == "siege":
		order = ["breaker", "shieldwall", "medic", "pursuit"]
	elif is_ranged(u):
		order = ["marksman", "rough", "shieldwall", "medic", "pursuit"]
	elif c in HORSE:
		order = ["shock", "pursuit", "breaker", "medic", "shieldwall"]
	elif c == "spear":
		order = ["shieldwall", "rough", "shock", "breaker", "medic"]
	else:
		order = ["shock", "breaker", "rough", "shieldwall", "medic", "pursuit"]
	for id in order:
		if not has_perk(u, id):
			out.append(id)
	return out


func take_perk(u: Dictionary, id: String) -> bool:
	if promo_left(u) <= 0 or not perk_options(u).has(id):
		return false
	var list: Array = u.get("perks", [])
	list.append(id)
	u["perks"] = list
	u["promo"] = promo_left(u) - 1
	if id == "pursuit" and float(u.get("mv", 0.0)) > 0.0:
		u["mv"] = float(u["mv"]) + 1.0
	mil().mark_dirty()
	return true


## The kind this unit can be re-armed as now, or -1.
func upgrade_type(u: Dictionary) -> int:
	var n := sim.nation(int(u["n"]))
	if n == null:
		return -1
	var lt := UnitLines.upgrade_target(sim, n, int(u["t"]))   # a later unit of its own line first
	if lt >= 0:
		return lt
	var to := String(UPGRADE.get(String(def_of(u)["id"]), ""))
	if to == "":
		return -1
	return UnitLines.best_for_id(sim, n, to)


func upgrade_cost(u: Dictionary) -> float:
	var t := upgrade_type(u)
	if t < 0:
		return 0.0
	return maxf(10.0, (float(sim.rules.units[t]["cost_gold"]) - float(def_of(u)["cost_gold"])) * 1.5)


## Why this unit cannot be re-armed now ("" when it can).
func can_upgrade(u: Dictionary) -> String:
	if upgrade_type(u) < 0:
		return "더 나은 병종이 없습니다"
	var n := sim.nation(int(u["n"]))
	if sim.controller[int(u["p"])] != n.id:
		return "우리 땅에 있어야 무장을 바꿀 수 있습니다"
	if float(u.get("mv", 0.0)) <= 0.0:
		return "이번 턴에 이미 움직였습니다"
	if n.gold < upgrade_cost(u):
		return "금 %d가 필요합니다" % int(upgrade_cost(u))
	return ""


func upgrade(u: Dictionary) -> bool:
	if can_upgrade(u) != "":
		return false
	var n := sim.nation(int(u["n"]))
	n.gold -= upgrade_cost(u)
	u["t"] = upgrade_type(u)
	u["mv"] = 0.0
	u["acted"] = true
	mil().mark_dirty()
	sim.units_changed.emit()
	return true


## Perks that bear on one fight. role: "att" or "def".
func _perk_mods(u: Dictionary, role: String, vs_city: bool, fight_pid: int, mods: Array) -> int:
	var got := []
	if role == "att" and not is_ranged(u) and has_perk(u, "shock"):
		got.append(["shock", 7])
	if role == "def" and has_perk(u, "shieldwall"):
		got.append(["shieldwall", 7])
	if role == "att" and is_ranged(u) and has_perk(u, "marksman"):
		got.append(["marksman", 7])
	if role == "att" and vs_city and has_perk(u, "breaker"):
		got.append(["breaker", 10])
	if has_perk(u, "rough") and mil().terrain_key(fight_pid) in ROUGH:
		got.append(["rough", 6])
	var t := 0
	for g in got:
		mods.append([String(PERKS[g[0]]["name"]), int(g[1])])
		t += int(g[1])
	return t


func melee_str(u: Dictionary) -> int:
	return 5 * int(def_of(u)["attack"]) + 5


func defense_str(u: Dictionary) -> int:
	var d := def_of(u)
	if is_ranged(u):
		return 5 * int(d["defense"])
	return 5 * int(d["defense"]) + 5


func ranged_str(u: Dictionary, vs_city: bool) -> int:
	if cls(u) == "siege":
		return 40 if vs_city else 15
	return 5 * int(def_of(u).get("ranged", 0)) + 5


func level(u: Dictionary) -> int:
	return int(u.get("lvl", 0))


func xp_next(u: Dictionary) -> int:
	var l := level(u)
	return XP_LEVELS[l] if l < XP_LEVELS.size() else -1


func _gain_xp(u: Dictionary, amount: int) -> void:
	if u.is_empty():
		return
	u["xp"] = int(u.get("xp", 0)) + amount
	while level(u) < XP_LEVELS.size() and int(u["xp"]) >= int(XP_LEVELS[level(u)]):
		u["lvl"] = level(u) + 1
		u["hp"] = minf(100.0, float(u["hp"]) + 30.0)
		u["promo"] = promo_left(u) + 1
		if int(u["n"]) == sim.player:
			sim.notify("%s 부대가 %d단계로 승급했습니다. 부대를 골라 새 기술을 익히세요" % [def_of(u)["name"], level(u)],
				"war", [sim.player], int(u["p"]))
		else:
			var opts := perk_options(u)
			if not opts.is_empty():
				take_perk(u, String(opts[0]))


# ================================================================== cities

func is_city(pid: int) -> bool:
	if pid <= 0 or sim.nations.owner_of[pid] == 0:
		return false
	var o := sim.nation(sim.nations.owner_of[pid])
	if o != null and o.capital == pid:
		return true
	if sim.has_building(pid, "walls") or sim.has_building(pid, "fort"):
		return true
	return sim.cities.size_class(pid) >= 4


func city_max_hp(pid: int) -> float:
	var h := 100.0
	if sim.has_building(pid, "walls"):
		h += 100.0
	if sim.has_building(pid, "fort"):
		h += 50.0
	return h


func city_hp_of(pid: int) -> float:
	return float(city_hp.get(pid, city_max_hp(pid)))


func _set_city_hp(pid: int, hp: float) -> void:
	_ver += 1
	var m := city_max_hp(pid)
	if hp >= m:
		city_hp.erase(pid)
	else:
		city_hp[pid] = snappedf(maxf(0.0, hp), 0.1)


## Strength of a city's walls and watch, with the reasons.
func city_strength(pid: int) -> Array:
	var mods := []
	var base := 15 + mini(12, int(sqrt(maxf(sim.pop[pid], 0.0)) * 0.6))
	mods.append(["도시 수비대", base])
	var total := base
	var o := sim.nation(sim.nations.owner_of[pid])
	if o != null and o.capital == pid:
		mods.append(["수도", 3])
		total += 3
	if sim.has_building(pid, "walls"):
		mods.append(["성벽", 8])
		total += 8
	if sim.has_building(pid, "fort"):
		mods.append(["요새", 5])
		total += 5
	var terr := mil().terrain_key(pid)
	if terr in ["hills", "mountains"]:
		mods.append(["높은 곳의 성", 3])
		total += 3
	var c := sim.controller[pid]
	var g := _garrison(pid, c)
	if not g.is_empty():
		var bonus := maxi(2, (defense_str(g) - 20) / 3)
		mods.append(["안에 든 %s" % def_of(g)["name"], bonus])
		total += bonus
	var cn := sim.nation(c)
	if cn != null:
		var cb := int(round(sim.stat(cn, "combat") * 30.0))
		if cb != 0:
			mods.append(["무기와 전술", cb])
			total += cb
	return [total, mods]


func _garrison(pid: int, nid: int) -> Dictionary:
	for v in mil().units_at(pid):
		if int(v["n"]) == nid and not is_naval(v):
			return v
	return {}


func enemy_city(nid: int, pid: int) -> bool:
	if not is_city(pid):
		return false
	var c := sim.controller[pid]
	return c != 0 and c != nid and sim.diplomacy.at_war_with(nid, c)


# ================================================================== where units may go

func land_unit_at(pid: int, skip: Dictionary = {}) -> Dictionary:
	# compare ids, not the dictionaries: == on a Dictionary walks every key
	var sid := int(skip.get("id", -1))
	for v in mil().units_at(pid):
		if int(v["id"]) != sid and not is_naval(v) and float(v["hp"]) > 0.0:
			return v
	return {}


func ship_at(pid: int, skip: Dictionary = {}) -> Dictionary:
	# compare ids, not the dictionaries: == on a Dictionary walks every key
	var sid := int(skip.get("id", -1))
	for v in mil().units_at(pid):
		if int(v["id"]) != sid and is_naval(v) and float(v["hp"]) > 0.0:
			return v
	return {}


func _blocker(u: Dictionary, pid: int) -> Dictionary:
	return ship_at(pid, u) if is_naval(u) else land_unit_at(pid, u)


func hostile(nid: int, other: int) -> bool:
	return other != nid and sim.diplomacy.at_war_with(nid, other)


## Entering a province next to an enemy unit or an enemy city ends the move.
func in_zoc(nid: int, pid: int) -> bool:
	for q in sim.neighbors_of(pid):
		for v in mil().units_at(q):
			if hostile(nid, int(v["n"])) and not is_naval(v):
				return true
		if enemy_city(nid, q):
			return true
	return false


## Where a unit can end its move this turn, what it can attack, and how to get there.
## ends: pid -> mp left; prev: pid -> pid; attack: target pid -> province to strike from.
## The answer is kept per unit until anything it rests on changes (a unit moves,
## a wall is hit, a war starts or ends, a new turn): the computer asks the same
## question two or three times for every unit it moves.
var _ver := 0
var _rcache := {}
var _rcache_turn := -1


func reachable(u: Dictionary) -> Dictionary:
	if _rcache_turn != sim.turn:
		_rcache.clear()
		_rcache_turn = sim.turn
	var m := mil()
	m.units_at(0)     # settle the index so its version is current
	var key := [int(u["p"]), float(u.get("mv", 0.0)), int(u["t"]), (u.get("perks", []) as Array).size(),
		m.at_ver, _ver, sim.diplomacy.war_ver]
	var uid := int(u["id"])
	var hit = _rcache.get(uid)
	if hit != null and hit[0] == key:
		return hit[1]
	var r := _reachable(u)
	_rcache[uid] = [key, r]
	return r


func _reachable(u: Dictionary) -> Dictionary:
	var nid := int(u["n"])
	var start := int(u["p"])
	var full := max_mp(u)
	var naval := is_naval(u)
	var left := {start: float(u.get("mv", 0.0))}
	var prev := {}
	var ends := {}
	var attack := {}
	var open := [start]
	var m := mil()
	var zoc := {}
	while not open.is_empty():
		var bi := 0
		for i in open.size():
			if float(left[open[i]]) > float(left[open[bi]]):
				bi = i
		var cur: int = open[bi]
		open.remove_at(bi)
		var mp := float(left[cur])
		var occ := _blocker(u, cur)
		var can_end := cur == start or occ.is_empty()
		if can_end:
			ends[cur] = mp
		if mp <= 0.0:
			continue
		# what could be struck from here
		if can_end:
			for q in _strike_targets(u, cur):
				if not attack.has(q) or float(ends.get(int(attack[q]), -1.0)) < mp:
					attack[q] = cur
		for q in m.step_targets(nid, cur, naval):
			if not m.passable(nid, q):
				continue
			var blk := _blocker(u, q)
			if not blk.is_empty() and hostile(nid, int(blk["n"])):
				continue
			if not naval and enemy_city(nid, q) and city_hp_of(q) > 0.0:
				continue
			if not naval and enemy_city(nid, q) and is_ranged(u):
				continue     # only a melee unit takes a city
			var cost := 1.0 if naval else m.move_cost(nid, cur, q)
			var lm := 0.0
			if cost >= 99.0:
				# embark: a whole turn, only from a fresh start
				if cur != start or mp < full or not blk.is_empty():
					continue
				if _sea_closed(nid, cur, q):
					continue
				lm = 0.0
			elif mp >= cost:
				lm = mp - cost
			elif mp >= full:
				lm = 0.0
			else:
				continue
			if not naval and lm > 0.0:
				if not zoc.has(q):
					zoc[q] = in_zoc(nid, q)
				if zoc[q]:
					lm = 0.0
			if not blk.is_empty() and lm <= 0.0:
				continue      # cannot stop on a friend
			if lm > float(left.get(q, -1.0)):
				left[q] = lm
				prev[q] = cur
				open.append(q)
	return {"ends": ends, "prev": prev, "attack": attack}


## Provinces this unit could attack standing at `from`.
## Enemy ships off either shore close the crossing unless a ship of ours waits
## at the shore to see the army over. (A pure check: nothing is fought here.)
func _sea_closed(nid: int, from: int, to: int) -> bool:
	var m := mil()
	if m.enemy_fleets_near(nid, from).is_empty() and m.enemy_fleets_near(nid, to).is_empty():
		return false
	for v in m.ships_at(from):
		if int(v["n"]) == nid:
			return false
	return true


func _strike_targets(u: Dictionary, from: int) -> Array:
	var nid := int(u["n"])
	var out := []
	var near: Array = sim.neighbors_of(from) if not is_naval(u) else mil().step_targets(nid, from, true)
	for q in near:
		if is_naval(u):
			var sh := ship_at(q)
			if not sh.is_empty() and hostile(nid, int(sh["n"])):
				out.append(q)
			continue
		var v := land_unit_at(q)
		if not v.is_empty() and hostile(nid, int(v["n"])):
			out.append(q)
		elif enemy_city(nid, q) and city_hp_of(q) > 0.0:
			out.append(q)
	return out


func path_to(r: Dictionary, target: int) -> Array:
	var path := []
	var at := target
	var prev: Dictionary = r["prev"]
	while prev.has(at):
		path.push_front(at)
		at = int(prev[at])
	return path


## Walk to a province inside this turn's reach. Returns false if it is out of reach.
func move_to(u: Dictionary, target: int, r: Dictionary = {}) -> bool:
	if r.is_empty():
		r = reachable(u)
	if not (r["ends"] as Dictionary).has(target):
		return false
	if target == int(u["p"]):
		return true
	for q in path_to(r, target):
		_enter(u, q)
	u["mv"] = float(r["ends"][target])
	u["acted"] = true
	u["dug"] = 0
	u.erase("skip")
	mil().at_ver += 1     # moves were patched into the index step by step
	return true


func _enter(u: Dictionary, pid: int) -> void:
	var m := mil()
	var cur := int(u["p"])
	if not (pid in sim.neighbors_of(cur)) and not is_naval(u):
		u["landed"] = true
	u["p"] = pid
	m.moved(u, cur, pid)
	if log_walks:
		var wid := int(u["id"])
		if not walks.has(wid):
			walks[wid] = [cur]
		(walks[wid] as Array).append(pid)
	if is_naval(u):
		return
	m._expel_ships(int(u["n"]), pid)
	var nid := int(u["n"])
	var o := sim.nations.owner_of[pid]
	var c := sim.controller[pid]
	if o == 0 or c == nid:
		if o != 0 and c != o and (o == nid or sim.diplomacy.allied(nid, o)) and sim.diplomacy.at_war_with(nid, c):
			m.capture(pid, nid)
		return
	if sim.diplomacy.at_war_with(nid, c):
		_take(pid, nid)
	elif c != o and (o == nid or sim.diplomacy.allied(nid, o)):
		m.capture(pid, nid)


func _take(pid: int, nid: int) -> void:
	var was_city := is_city(pid)
	var loser := sim.controller[pid]
	mil().capture(pid, nid)
	_count("take_city" if was_city else "take_land")
	if was_city:
		_set_city_hp(pid, city_max_hp(pid) * 0.3)
		city_hit[pid] = sim.turn
		var place: String = sim.place_name(pid)
		var w := sim.nation(nid)
		if w != null and (nid == sim.player or loser == sim.player):
			sim.notify("%s 함락: %s 차지" % [place, w.name], "battle", [nid, loser], pid, "battle")


## Keep walking a long march that did not fit in one turn.
func continue_path(u: Dictionary) -> void:
	var path: Array = u.get("path", [])
	if path.is_empty() or float(u.get("mv", 0.0)) <= 0.0:
		return
	var r := reachable(u)
	var ends: Dictionary = r["ends"]
	var best := -1
	for i in path.size():
		var q := int(path[i])
		if ends.has(q) and q != int(u["p"]):
			best = i
		elif not (r["prev"] as Dictionary).has(q):
			break
	if best < 0:
		# blocked: try again next turn unless an enemy stands in the way
		var nxt := int(path[0])
		var blk := land_unit_at(nxt)
		if not blk.is_empty() and hostile(int(u["n"]), int(blk["n"])):
			u["path"] = []
		return
	move_to(u, int(path[best]), r)
	u["path"] = path.slice(best + 1)


## The player's order on a province: attack it if there is something to strike,
## otherwise walk there (as far as this turn allows, the rest next turn).
## Returns a short Korean reason when nothing could be done, "" when done.
func command(u: Dictionary, pid: int) -> String:
	if u.is_empty() or pid <= 0:
		return "부대를 먼저 고르세요"
	if pid == int(u["p"]):
		u["path"] = []
		return ""
	var r := reachable(u)
	if (r["attack"] as Dictionary).has(pid):
		var res := attack(u, pid, r)
		return "" if not res.is_empty() else "공격할 수 없습니다"
	var nid := int(u["n"])
	var blk := _blocker(u, pid)
	if (not blk.is_empty() and hostile(nid, int(blk["n"]))) or (enemy_city(nid, pid) and city_hp_of(pid) > 0.0):
		if float(u.get("mv", 0.0)) <= 0.0:
			return "이번 턴에는 더 움직일 수 없습니다"
		# march on it; the attack comes when it is in reach
		var p := mil().find_path(nid, int(u["p"]), pid, 2500, is_naval(u))
		if p.size() <= 1:
			return "지금은 닿을 수 없습니다"
		u["path"] = p.slice(0, p.size() - 1)
		continue_path(u)
		return ""
	if (r["ends"] as Dictionary).has(pid):
		u["path"] = []
		move_to(u, pid, r)
		return ""
	var path := mil().find_path(nid, int(u["p"]), pid, 2500, is_naval(u))
	if path.is_empty():
		return "그곳으로 가는 길이 없습니다"
	u["path"] = path
	continue_path(u)
	return ""


# ================================================================== strength and the preview

func _general_near(nid: int, pid: int) -> Dictionary:
	var best := {}
	for g in sim.generals:
		if int(g["n"]) != nid or int(g["at"]) < 0:
			continue
		var gu := mil().find_unit(int(g["at"]))
		if gu.is_empty():
			continue
		var gp := int(gu["p"])
		if gp != pid and not (gp in sim.neighbors_of(pid)):
			continue
		if best.is_empty() or int(g["skill"]) > int(best["skill"]):
			best = g
	return best


func _friends_next_to(nid: int, pid: int, skip: Dictionary) -> int:
	var c := 0
	for q in sim.neighbors_of(pid):
		var v := land_unit_at(q)
		if v.is_empty() or v == skip:
			continue
		var vn := int(v["n"])
		if vn == nid or sim.diplomacy.allied(nid, vn):
			c += 1
	return c


func _common(u: Dictionary, mods: Array) -> int:
	var n := sim.nation(int(u["n"]))
	var t := 0
	var hp := float(u["hp"])
	if hp < 100.0:
		var h := -int((100.0 - hp) / 10.0)
		if h != 0:
			mods.append(["다친 병사", h])
			t += h
	if level(u) > 0:
		mods.append(["승급 %d단계" % level(u), PROMO_STR * level(u)])
		t += PROMO_STR * level(u)
	var g := _general_near(int(u["n"]), int(u["p"]))
	if not g.is_empty():
		var gb := 3 + int(g["skill"])
		mods.append(["장군 %s" % g["name"], gb])
		t += gb
	if n == null:
		return t
	var cb := int(round(sim.stat(n, "combat") * 30.0))
	if cb != 0:
		mods.append(["무기와 전술", cb])
		t += cb
	if float(n.last.get("food_ratio", 1.0)) < 0.95:
		mods.append(["굶주림", -3])
		t -= 3
	if n.war_exhaustion > 50.0:
		mods.append(["전쟁에 지침", -3])
		t -= 3
	if mil().supply_level(n.id, int(u["p"])) == 0:
		mods.append(["보급이 끊김", -3])
		t -= 3
	return t


func _matchups(me: Dictionary, foe: Dictionary, fight_pid: int, mods: Array) -> int:
	var t := 0
	var c := cls(me)
	var terr := mil().terrain_key(fight_pid)
	if c == "spear" and not foe.is_empty() and cls(foe) in HORSE:
		mods.append(["기병을 막는 창", 10])
		t += 10
	if c == "chariot" and terr in ["hills", "mountains", "marsh"]:
		mods.append(["험한 땅의 전차", -8])
		t -= 8
	elif c in ["heavy_cav", "light_cav", "horse_archer"] and terr in ["marsh", "mountains"]:
		mods.append(["늪과 산의 기병", -5])
		t -= 5
	if c == "elephant" and not foe.is_empty() and cls(foe) in HORSE:
		mods.append(["코끼리에 놀란 말", 5])
		t += 5
	return t


## Everything about an attack before it happens. Empty when there is nothing to strike.
## kind: melee, ranged, city, capture.
func preview(u: Dictionary, pid: int) -> Dictionary:
	if u.is_empty() or pid <= 0:
		return {}
	var nid := int(u["n"])
	var foe := ship_at(pid) if is_naval(u) else land_unit_at(pid)
	if not foe.is_empty() and not hostile(nid, int(foe["n"])):
		foe = {}
	var city := not is_naval(u) and enemy_city(nid, pid)
	if foe.is_empty() and not city:
		return {}
	var ranged := is_ranged(u)
	var a_mods := []
	var d_mods := []
	var a_str := 0
	var d_str := 0
	var target_hp := 0.0
	var target_max := 100.0
	var target_name := ""
	var kind := "ranged" if ranged else "melee"
	if city:
		if city_hp_of(pid) <= 0.0:
			if ranged:
				return {}
			return {"kind": "capture", "pid": pid, "name": sim.place_name(pid), "a_str": 0, "d_str": 0,
				"a_mods": [], "d_mods": [], "to_def": 0.0, "to_att": 0.0, "hp": 0.0, "max": city_max_hp(pid),
				"att_hp": float(u["hp"]), "outcome": "capture"}
		kind = "ranged" if ranged else "city"
		var cs: Array = city_strength(pid)
		d_str = int(cs[0])
		d_mods = cs[1]
		target_hp = city_hp_of(pid)
		target_max = city_max_hp(pid)
		target_name = sim.place_name(pid)
		a_str = ranged_str(u, true) if ranged else melee_str(u)
		a_mods.append(["%s 공격" % ("원거리" if ranged else "근접"), a_str])
		a_str += _common(u, a_mods)
		a_str += _perk_mods(u, "att", true, pid, a_mods)
		if cls(u) == "siege":
			pass
		elif not ranged:
			a_mods.append(["성벽을 오르는 공격", -5])
			a_str -= 5
	else:
		target_hp = float(foe["hp"])
		target_name = String(def_of(foe)["name"])
		a_str = ranged_str(u, false) if ranged else melee_str(u)
		a_mods.append(["%s 공격" % ("원거리" if ranged else "근접"), a_str])
		a_str += _common(u, a_mods)
		a_str += _matchups(u, foe, pid, a_mods)
		a_str += _perk_mods(u, "att", false, pid, a_mods)
		d_str = defense_str(foe)
		d_mods.append(["방어", d_str])
		d_str += _common(foe, d_mods)
		d_str += _matchups(foe, u, pid, d_mods)
		d_str += _perk_mods(foe, "def", false, pid, d_mods)
		var tdef := float(sim.economy.province_terrain(pid).get("defense", 1.0))
		var tb := int(round((tdef - 1.0) * 10.0))
		if tb != 0 and not is_naval(foe):
			d_mods.append(["지형: %s" % Military.TERRAIN_NAME.get(mil().terrain_key(pid), ""), tb])
			d_str += tb
		var dug := int(foe.get("dug", 0))
		if dug > 0:
			d_mods.append(["진지를 굳힘", 3 * dug])
			d_str += 3 * dug
		if is_city(pid) and sim.controller[pid] == int(foe["n"]):
			d_mods.append(["성 안에서 싸움", 5])
			d_str += 5
		if not is_naval(u):
			var sup := mini(FLANK_MAX, FLANK_EACH * _friends_next_to(int(foe["n"]), pid, foe))
			if sup > 0:
				d_mods.append(["곁의 아군이 받침", sup])
				d_str += sup
			if not ranged:
				var fl := mini(FLANK_MAX, FLANK_EACH * _friends_next_to(nid, pid, u))
				if fl > 0:
					a_mods.append(["옆에서 함께 침 (측면)", fl])
					a_str += fl
				if not (pid in sim.neighbors_of(int(u["p"]))):
					a_mods.append(["바다를 건너 공격", -10])
					a_str -= 10
				elif Rivers.between(int(u["p"]), pid):
					a_mods.append([Rivers.LABEL, -Rivers.CIV_PENALTY])
					a_str -= Rivers.CIV_PENALTY
	var to_def := _dmg(a_str - d_str)
	var to_att := 0.0 if ranged else _dmg(d_str - a_str)
	var att_hp := float(u["hp"])
	var outcome := "even"
	if to_def >= target_hp:
		outcome = "kill" if not city else "breach"
	elif to_att >= att_hp:
		outcome = "die"
	elif to_def > to_att * 1.3:
		outcome = "win"
	elif to_att > to_def * 1.3:
		outcome = "lose"
	return {"kind": kind, "pid": pid, "name": target_name, "a_str": a_str, "d_str": d_str,
		"a_mods": a_mods, "d_mods": d_mods, "to_def": minf(to_def, target_hp), "to_att": minf(to_att, att_hp),
		"hp": target_hp, "max": target_max, "att_hp": att_hp, "outcome": outcome, "city": city,
		"foe_nation": int(foe["n"]) if not foe.is_empty() else sim.controller[pid]}


func _dmg(diff: int) -> float:
	return 30.0 * exp(0.04 * float(diff))


# ================================================================== the attack

## Attack the province now. Moves next to it first when needed (melee and
## ranged both strike from an adjacent province). Returns the preview with the
## real numbers, or {} if the attack could not be made.
func attack(u: Dictionary, pid: int, r: Dictionary = {}) -> Dictionary:
	if r.is_empty():
		r = reachable(u)
	_ver += 1     # a fight changes who stands where and what holds
	var atk: Dictionary = r["attack"]
	if not atk.has(pid):
		# a city already at zero is walked into, not attacked
		if enemy_city(int(u["n"]), pid) and city_hp_of(pid) <= 0.0 and not is_ranged(u):
			var from_c := -1
			for q in sim.neighbors_of(pid):
				if (r["ends"] as Dictionary).has(q) and float(r["ends"][q]) > 0.0:
					from_c = q
					break
			if from_c < 0:
				return {}
			move_to(u, from_c, r)
			return _capture(u, pid)
		return {}
	var from := int(atk[pid])
	if from != int(u["p"]):
		move_to(u, from, r)
	var p := preview(u, pid)
	if p.is_empty():
		return {}
	if String(p["kind"]) == "capture":
		return _capture(u, pid)
	_count("attack_" + String(p["kind"]))
	var roll_d := sim.rng.randf_range(0.85, 1.15)
	var roll_a := sim.rng.randf_range(0.85, 1.15)
	var to_def := maxf(1.0, float(_dmg(int(p["a_str"]) - int(p["d_str"]))) * roll_d)
	var to_att := 0.0 if is_ranged(u) else maxf(1.0, _dmg(int(p["d_str"]) - int(p["a_str"])) * roll_a)
	u["mv"] = 0.0
	u["acted"] = true
	u["dug"] = 0
	u["path"] = []
	u.erase("skip")
	var an := sim.nation(int(u["n"]))
	var m := mil()
	var killed := false
	var att_died := false
	# who fought and how hale each was, so the map can play the blow out
	var blow := {"aid": int(u["id"]), "aut": String(def_of(u)["id"]), "at": int(u["t"]), "ah0": float(u["hp"]),
		"alvl": int(u.get("lvl", 0)), "did": -1, "dut": "", "dh0": 0.0, "dmax": 100.0}
	if bool(p.get("city", false)):
		blow["dh0"] = city_hp_of(pid)
		blow["dmax"] = city_max_hp(pid)
		var hp := city_hp_of(pid) - to_def
		to_def = minf(to_def, city_hp_of(pid))
		_set_city_hp(pid, hp)
		city_hit[pid] = sim.turn
		_hurt(u, to_att)
		att_died = float(u["hp"]) <= 0.0
		_gain_xp(u, 3)
		if hp <= 0.0 and not is_ranged(u) and not att_died:
			_capture(u, pid)
			killed = true
		elif hp <= 0.0 and int(u["n"]) == sim.player:
			sim.notify("%s 성벽이 무너졌습니다. 근접 부대로 들어가면 함락됩니다" % sim.place_name(pid), "war", [sim.player], pid)
	else:
		var foe := ship_at(pid) if is_naval(u) else land_unit_at(pid)
		var dn := sim.nation(int(foe["n"]))
		blow["did"] = int(foe["id"])
		blow["dut"] = String(def_of(foe)["id"])
		blow["dt"] = int(foe["t"])
		blow["dh0"] = float(foe["hp"])
		blow["dlvl"] = int(foe.get("lvl", 0))
		to_def = minf(to_def, float(foe["hp"]))
		_hurt(foe, to_def)
		if not is_ranged(u):
			if float(foe["hp"]) <= 0.0:
				to_att = minf(to_att, float(u["hp"]) - 1.0)
			_hurt(u, maxf(0.0, to_att))
		killed = float(foe["hp"]) <= 0.0
		att_died = float(u["hp"]) <= 0.0
		_gain_xp(u, 5 if not is_ranged(u) else 3)
		if not killed:
			_gain_xp(foe, 3)
		if killed:
			_count("kill")
			_gain_xp(u, 5)
			if an != null and dn != null:
				m._battle_result(an, dn, true)
				sim.diplomacy.add_battle_score(an.id, dn.id, 2.0)
			_after_kill(u, foe)
		elif att_died and an != null and dn != null:
			m._battle_result(an, dn, false)
			sim.diplomacy.add_battle_score(dn.id, an.id, 2.0)
		var me := sim.player
		if me != 0 and (int(foe["n"]) == me or int(u["n"]) == me):
			var place: String = sim.place_name(pid)
			if killed and int(foe["n"]) == me:
				sim.notify("%s에서 우리 %s 부대가 쓰러졌습니다" % [place, def_of(foe)["name"]], "battle", [me], pid)
			elif att_died and int(u["n"]) == me:
				sim.notify("%s 공격에서 우리 %s 부대가 쓰러졌습니다" % [place, def_of(u)["name"]], "battle", [me], pid)
		m._remove_dead()
		m.mark_dirty()
		# a melee unit that wins walks into the empty province
		if killed and not is_ranged(u) and not att_died and not is_naval(u):
			if land_unit_at(pid).is_empty() and not (enemy_city(int(u["n"]), pid) and city_hp_of(pid) > 0.0):
				_enter(u, pid)
	m._remove_dead()
	m.mark_dirty()
	_log_hit(from, pid, to_def, to_att, killed, att_died, String(p["kind"]), int(u["n"]), int(p.get("foe_nation", 0)), blow)
	sim.units_changed.emit()
	p["to_def"] = to_def
	p["to_att"] = to_att
	p["killed"] = killed
	p["att_died"] = att_died
	p["done"] = true
	return p


func _log_hit(from: int, to: int, dd: float, da: float, killed: bool, died: bool, kind: String, an: int, dn: int, blow := {}) -> void:
	var h := {"from": from, "to": to, "dd": dd, "da": da, "killed": killed, "died": died, "kind": kind, "an": an, "dn": dn}
	h.merge(blow)
	hits.append(h)
	if hits.size() > 400:
		var drop := hits.size() - 300
		hits = hits.slice(drop)
		hit_base += drop


## index of hits[0] among every blow ever logged, so the map can tell new ones
var hit_base := 0


func _hurt(u: Dictionary, dmg: float) -> void:
	if dmg <= 0.0:
		return
	var lost := minf(dmg, float(u["hp"]))
	u["hp"] = float(u["hp"]) - dmg
	if float(u["hp"]) < 1.0:
		u["hp"] = 0.0
	mil()._casualties(u, lost)


func _after_kill(u: Dictionary, foe: Dictionary) -> void:
	for pair in [[_general_near(int(u["n"]), int(u["p"])), true], [_general_near(int(foe["n"]), int(foe["p"])), false]]:
		var g: Dictionary = pair[0]
		if g.is_empty():
			continue
		var msg := sim.officers.after_battle(g, bool(pair[1]), false)
		if msg != "" and (int(g["n"]) == sim.player):
			sim.notify(msg, "battle", [int(g["n"])], int(foe["p"]))


func _capture(u: Dictionary, pid: int) -> Dictionary:
	var nid := int(u["n"])
	var c := sim.controller[pid]
	# whoever was still inside is lost with the city
	for v in mil().units_at(pid):
		if int(v["n"]) == c or hostile(nid, int(v["n"])):
			if not is_naval(v):
				v["hp"] = 0.0
	mil()._remove_dead()
	_enter(u, pid)
	u["mv"] = 0.0
	u["acted"] = true
	u["path"] = []
	_gain_xp(u, 5)
	var an := sim.nation(nid)
	var dn := sim.nation(c)
	if an != null and dn != null:
		sim.diplomacy.add_battle_score(nid, c, 4.0)
		sim.legacy.on_battle(nid, c)
	sim.units_changed.emit()
	return {"kind": "capture", "pid": pid, "done": true, "killed": true, "to_def": 0.0, "to_att": 0.0}


# ================================================================== the turn

## Computer nations get their movement back before they act.
func begin_ai_phase() -> void:
	for u in sim.units:
		if int(u["n"]) != sim.player:
			u["mv"] = max_mp(u)


## After everyone has acted: cities shoot, the idle heal and dig in, the
## player's units get their movement back and long marches go on.
func end_phase() -> void:
	_city_strikes()
	var m := mil()
	for u in sim.units:
		var acted := bool(u.get("acted", false))
		var pid := int(u["p"])
		var nid := int(u["n"])
		var n := sim.nation(nid)
		var lost := 0.0
		if n != null and float(n.last.get("food_ratio", 1.0)) < 0.95:
			lost = 5.0
		u["att"] = lost
		if lost > 0.0:
			_hurt(u, lost)
		elif not acted and not bool(u.get("hit", false)):
			var c := sim.controller[pid]
			var amt := HEAL_ENEMY
			if c == nid:
				amt = HEAL_HOME
			elif c == 0 or sim.diplomacy.allied(nid, c) or not sim.diplomacy.at_war_with(nid, c):
				amt = HEAL_FRIEND
			if is_city(pid) and c == nid:
				amt += 5.0
			if has_perk(u, "medic"):
				amt += 10.0
			u["hp"] = minf(100.0, float(u["hp"]) + amt)
		if acted:
			u["dug"] = 0
		else:
			u["dug"] = mini(int(u.get("dug", 0)) + 1, 2)
		u["acted"] = false
		u["hit"] = false
		u["landed"] = false
	m._remove_dead()
	# cities left alone mend their walls
	for pid in city_hp.keys():
		if int(city_hit.get(pid, -99)) < sim.turn:
			_set_city_hp(int(pid), float(city_hp[pid]) + CITY_HEAL)
	for pid in city_hit.keys():
		if int(city_hit[pid]) < sim.turn - 3:
			city_hit.erase(pid)
	# a city that changed hands in peace keeps no damage from the old war
	for pid in city_hp.keys():
		if not is_city(int(pid)):
			city_hp.erase(pid)
	# the player's armies: fresh legs, and marches that were ordered go on
	var pn := sim.player_nation()
	for u in sim.units:
		if int(u["n"]) == sim.player:
			u["mv"] = max_mp(u)
	if pn != null and pn.is_alive():
		var auto_att := []
		var auto_def := []
		for u in sim.units:
			if int(u["n"]) != sim.player or is_naval(u):
				continue
			match String(u.get("st", "")):
				"attack":
					auto_att.append(u)
				"defend":
					auto_def.append(u)
		if not auto_att.is_empty():
			ai_units(pn, auto_att, "attack")
		if not auto_def.is_empty():
			ai_units(pn, auto_def, "defend")
		for u in sim.units.duplicate():
			if int(u["n"]) == sim.player and not (u["path"] as Array).is_empty():
				continue_path(u)
	m._remove_dead()
	sim.units_changed.emit()


## Every city with an enemy next to it fires once at the weakest one.
func _city_strikes() -> void:
	var m := mil()
	var done := {}
	for v in sim.units.duplicate():
		if float(v["hp"]) <= 0.0 or is_naval(v):
			continue
		var vn := int(v["n"])
		for q in sim.neighbors_of(int(v["p"])):
			if done.has(q) or not is_city(q) or city_hp_of(q) <= 0.0:
				continue
			var c := sim.controller[q]
			if c == 0 or not hostile(c, vn):
				continue
			# the weakest enemy next to this city
			var target := {}
			for r in sim.neighbors_of(q):
				var w := land_unit_at(r)
				if w.is_empty() or not hostile(c, int(w["n"])):
					continue
				if target.is_empty() or float(w["hp"]) < float(target["hp"]):
					target = w
			if target.is_empty():
				continue
			done[q] = true
			var cs := int(city_strength(q)[0])
			var dmods := []
			var ds := defense_str(target) + _common(target, dmods)
			var dmg := minf(CITY_STRIKE_MAX, _dmg(cs - 8 - ds) * sim.rng.randf_range(0.85, 1.15) * 0.7)
			var th0 := float(target["hp"])
			_hurt(target, dmg)
			target["hit"] = true
			_log_hit(q, int(target["p"]), dmg, 0.0, float(target["hp"]) <= 0.0, false, "city_strike", c, int(target["n"]),
				{"aid": -1, "did": int(target["id"]), "dut": String(def_of(target)["id"]), "dt": int(target["t"]), "dh0": th0, "dlvl": int(target.get("lvl", 0))})
			if int(target["n"]) == sim.player and float(target["hp"]) <= 0.0:
				sim.notify("%s의 화살에 우리 %s 부대가 쓰러졌습니다" % [sim.place_name(q), def_of(target)["name"]], "battle", [sim.player], q)
	m._remove_dead()


## A unit that has just been raised stands in a free province of its own
## nation as near the muster place as possible.
func spill(u: Dictionary) -> void:
	var pid := int(u["p"])
	if _blocker(u, pid).is_empty():
		return
	var q := room(int(u["n"]), pid, is_naval(u), u)
	if q > 0:
		u["p"] = q
		mil().mark_dirty()


## The nearest province of our own, reached over our own land (or coast, for a
## ship), with no unit of that kind in it; 0 when every one is taken.
func room(nid: int, pid: int, naval: bool, me: Dictionary = {}) -> int:
	var seen := {pid: true}
	var queue := [pid]
	while not queue.is_empty():
		var p: int = queue.pop_front()
		var nb: Array = mil().step_targets(nid, p, true) if naval else sim.neighbors_of(p)
		for q in nb:
			if seen.has(q):
				continue
			seen[q] = true
			if sim.controller[q] != nid:
				continue
			if naval and not sim.map.get_province(q).get("coastal", false):
				continue
			var there := ship_at(q, me) if naval else land_unit_at(q, me)
			if there.is_empty():
				return q
			queue.append(q)
	return 0


## Free places of our own for new land units, less those already promised to
## recruits in training.
func free_places(nid: int) -> int:
	var free := 0
	for q in sim.provinces_of(nid):
		if sim.controller[q] == nid and land_unit_at(q).is_empty():
			free += 1
	for r in sim.recruit_queue:
		if int(r["n"]) == nid and int(r["t"]) >= 0 and not sim.rules.units[int(r["t"])].get("naval", false):
			free -= 1
	return free


# ================================================================== computer players

func ai_act(n: NationRegistry.Nation) -> void:
	var land := []
	for u in sim.units:
		if int(u["n"]) == n.id and not is_naval(u):
			land.append(u)
	ai_units(n, land, "ai")
	_ai_fleet(n)
	# re-arm one unit at home when the treasury is comfortable
	for u in land:
		if float(u["hp"]) > 0.0 and float(u.get("mv", 0.0)) > 0.0 and upgrade_type(u) >= 0 \
				and n.gold > upgrade_cost(u) * 3.0 + 40.0 and can_upgrade(u) == "":
			upgrade(u)
			break


func _ai_fleet(n: NationRegistry.Nation) -> void:
	for u in sim.units.duplicate():
		if int(u["n"]) != n.id or not is_naval(u) or float(u["hp"]) <= 0.0:
			continue
		var r := reachable(u)
		var best := ""
		var bs := 5.0
		var bt := -1
		for q in r["attack"]:
			var p := preview(u, int(q))
			if p.is_empty():
				continue
			var sc := float(p["to_def"]) - float(p["to_att"]) * 1.2
			if sc > bs:
				bs = sc
				bt = int(q)
		if bt > 0:
			attack(u, bt, r)
			continue
		var port := sim.ai._home_port(n)
		if port > 0 and int(u["p"]) != port:
			u["path"] = mil().find_path(n.id, int(u["p"]), port, 600, true)
			continue_path(u)


func ai_units(n: NationRegistry.Nation, units: Array, mode: String) -> void:
	if units.is_empty():
		return
	_ai_unstack(units)
	var enemies := sim.diplomacy.at_war_with_list(n.id)
	if enemies.is_empty():
		_ai_peace(n, units)
		return
	var targets: Array = sim.ai._targets(n, mode)
	if targets.is_empty():
		_ai_peace(n, units)
		return
	var dist := sim.ai._distance_field(n.id, targets, 40)
	var home := {}
	# keep the capital: a unit stays inside when enemies are two steps away
	var guard_id := -1
	if mode == "ai":
		var near := sim.ai._distance_field(n.id, [n.capital], 2)
		var threat := false
		for v in sim.units:
			if hostile(n.id, int(v["n"])) and near.has(int(v["p"])) and not is_naval(v):
				threat = true
				break
		if threat and sim.controller[n.capital] == n.id:
			var g := land_unit_at(n.capital)
			if not g.is_empty() and int(g["n"]) == n.id:
				guard_id = int(g["id"])
			else:
				for u in units:
					var r0 := reachable(u)
					if (r0["ends"] as Dictionary).has(n.capital):
						move_to(u, n.capital, r0)
						guard_id = int(u["id"])
						break
	var ordered := units.duplicate()
	ordered.sort_custom(func(a, b):
		var ra := 0 if is_ranged(a) else 1
		var rb := 0 if is_ranged(b) else 1
		if ra != rb:
			return ra < rb
		return int(dist.get(int(a["p"]), 999)) < int(dist.get(int(b["p"]), 999)))
	for u in ordered:
		if float(u["hp"]) <= 0.0 or float(u.get("mv", 0.0)) <= 0.0:
			continue
		var low := float(u["hp"]) < 35.0
		# 1. strike if it pays
		if _ai_strike(u, low):
			continue
		if int(u["id"]) == guard_id:
			continue
		# 2. hurt units fall back to friendly ground to mend
		if low:
			if home.is_empty():
				home = _own_field(n)
			_ai_step(u, home, true, mode)
			continue
		# 3. advance on the targets
		_ai_step(u, dist, false, mode)
		if float(u.get("mv", 0.0)) > 0.0 and not is_ranged(u):
			_ai_strike(u, low)


func _own_field(n: NationRegistry.Nation) -> Dictionary:
	var safe := []
	for pid in sim.provinces_of(n.id):
		if sim.controller[pid] == n.id and not in_zoc(n.id, pid):
			safe.append(pid)
	if safe.is_empty():
		safe.append(n.capital)
	return sim.ai._distance_field(n.id, safe, 20)


## Pick the best attack in reach; true when one was made.
func _ai_strike(u: Dictionary, low: bool) -> bool:
	var r := reachable(u)
	var best := -1
	var bs := 0.0
	for q in r["attack"]:
		var p := preview(u, int(q))
		if p.is_empty():
			continue
		var sc := _attack_value(u, p, low)
		if sc > bs:
			bs = sc
			best = int(q)
	# a city with its walls down: walk in
	if not is_ranged(u):
		for q in sim.neighbors_of(int(u["p"])):
			if enemy_city(int(u["n"]), q) and city_hp_of(q) <= 0.0 and land_unit_at(q).is_empty():
				bs = 999.0
				best = q
	if best < 0:
		return false
	var res := attack(u, best, r)
	return not res.is_empty()


func _attack_value(u: Dictionary, p: Dictionary, low: bool) -> float:
	var to_def := float(p["to_def"])
	var to_att := float(p["to_att"])
	var hp := float(u["hp"])
	match String(p["kind"]):
		"capture":
			return 999.0
		"ranged":
			var v := to_def + (40.0 if to_def >= float(p["hp"]) else 0.0)
			return v if v >= 6.0 else 0.0
		"city":
			if hp - to_att < 30.0:
				return 0.0
			if to_def >= float(p["hp"]):
				return 200.0
			var v2 := to_def - to_att * 0.9
			return v2 if v2 > 4.0 else 0.0
	# melee on a unit
	if to_def >= float(p["hp"]) and hp - to_att > 10.0:
		return 100.0 + to_def
	if low or hp - to_att < 35.0:
		return 0.0
	var v3 := to_def - to_att * 1.15
	return v3 if v3 > 3.0 else 0.0


## Move one unit down a distance field. Ranged units stop where they can shoot.
func _ai_step(u: Dictionary, field: Dictionary, retreat: bool, mode: String) -> void:
	var nid := int(u["n"])
	var r := reachable(u)
	var ends: Dictionary = r["ends"]
	var cur := int(u["p"])
	var best := cur
	var bs := _spot_score(u, cur, field, retreat, mode)
	for q in ends:
		if mode == "defend" and sim.controller[int(q)] != nid:
			continue
		var s := _spot_score(u, int(q), field, retreat, mode)
		if s < bs:
			bs = s
			best = int(q)
	if best != cur:
		move_to(u, best, r)
	elif not field.has(cur) and not retreat:
		# out of the field's reach: take the long road toward the nearest target
		var t := _nearest_target(field, cur)
		if t > 0:
			u["path"] = mil().find_path(nid, cur, t, 1500)
			continue_path(u)
			u["path"] = []


func _nearest_target(field: Dictionary, _from: int) -> int:
	for pid in field:
		if int(field[pid]) == 0:
			return int(pid)
	return -1


func _spot_score(u: Dictionary, pid: int, field: Dictionary, retreat: bool, _mode: String) -> float:
	var d := float(field.get(pid, 99))
	var s := d * 10.0
	var terr := float(sim.economy.province_terrain(pid).get("defense", 1.0))
	s -= (terr - 1.0) * 8.0
	if retreat:
		if sim.controller[pid] == int(u["n"]):
			s -= 6.0
		return s
	var nid := int(u["n"])
	if is_ranged(u):
		# stand behind the line: next to a target, but not in front of friends
		var shoot := _strike_targets(u, pid).size()
		if shoot > 0:
			s -= 12.0
		if _friends_next_to(nid, pid, u) == 0 and shoot > 0:
			s += 6.0
	else:
		s -= float(_friends_next_to(nid, pid, u)) * 1.5
	if is_city(pid) and sim.controller[pid] == nid:
		s -= 3.0
	return s


## Two units in one province (fresh recruits, a retreat): the newer one moves aside.
func _ai_unstack(units: Array) -> void:
	for u in units:
		if float(u.get("mv", 0.0)) <= 0.0 or is_naval(u):
			continue
		var other := land_unit_at(int(u["p"]), u)
		if other.is_empty():
			continue
		var nid := int(u["n"])
		var r := reachable(u)
		var best := -1
		var bs := INF
		for q in r["ends"]:
			if int(q) == int(u["p"]):
				continue
			var sc := 0.0 if sim.controller[int(q)] == nid else 5.0
			sc += 3.0 if in_zoc(nid, int(q)) else 0.0
			sc += 4.0 - float(r["ends"][q])
			if sc < bs:
				bs = sc
				best = int(q)
		if best > 0:
			move_to(u, best, r)


## In peace: armies abroad come home, crowds spread out a little.
func _ai_peace(n: NationRegistry.Nation, units: Array) -> void:
	var field := {}
	for u in units:
		if float(u.get("mv", 0.0)) <= 0.0:
			continue
		if sim.controller[int(u["p"])] == n.id:
			continue
		if field.is_empty():
			field = _own_field(n)
		_ai_step(u, field, true, "ai")


# ================================================================== save

func to_dict() -> Dictionary:
	var hp := {}
	for k in city_hp:
		hp[str(k)] = snappedf(float(city_hp[k]), 0.1)
	var hit := {}
	for k in city_hit:
		hit[str(k)] = int(city_hit[k])
	return {"hp": hp, "hit": hit}


func load_dict(d: Dictionary) -> void:
	_ver += 1
	_rcache.clear()
	hit_base += hits.size()
	hits.clear()
	city_hp.clear()
	city_hit.clear()
	for k in d.get("hp", {}):
		city_hp[int(k)] = float(d["hp"][k])
	for k in d.get("hit", {}):
		city_hit[int(k)] = int(d["hit"][k])


func reset() -> void:
	_ver += 1
	_rcache.clear()
	hit_base += hits.size()
	hits.clear()
	city_hp.clear()
	city_hit.clear()
