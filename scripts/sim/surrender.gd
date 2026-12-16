class_name Surrender
extends RefCounted
## Surrender: every nation at war has a surrender progress (0..100) = the share
## of its victory points held by enemies, plus a little for battles lost (at
## most 15). At 80 or more it ALWAYS capitulates: its armies are interned and
## ALL its land goes to the winners (players expect a surrender to hand over
## the whole country): what an enemy holds goes to that enemy, the rest to the
## winner whose land it touches most, else to the main winner. The fallen
## nation goes into exile; a player goes on as in any fall (exile, or another
## nation of the same people).

const THRESHOLD := 80.0
const BATTLE_CAP := 15.0
const CAPITAL_MULT := 5.0
const CORE_MULT := 1.5

var sim: Simulation
var _cache := {}        ## nid -> progress
var _cache_key := -1


func _init(s: Simulation) -> void:
	sim = s


## How much a province is worth to its owner: towns weigh by their size,
## the capital a lot, homeland (core) land more than conquered land.
func victory_points(pid: int) -> float:
	if pid <= 0 or pid >= sim.nations.owner_of.size():
		return 0.0
	var v := 1.0 + sqrt(maxf(0.0, sim.urban[pid])) * 0.6 + sqrt(maxf(0.0, sim.pop[pid])) * 0.05
	var o := sim.nations.owner_of[pid]
	var n := sim.nation(o)
	if n != null and pid == n.capital:
		v *= CAPITAL_MULT
	if pid < sim.core.size() and sim.core[pid] == o:
		v *= CORE_MULT
	return v


## Parts of the progress: {occupied, battle, total, held_vp, all_vp, capital}.
func breakdown(nid: int) -> Dictionary:
	var out := {"occupied": 0.0, "battle": 0.0, "total": 0.0, "held_vp": 0.0, "all_vp": 0.0, "capital": false, "lost": 0, "provs": 0}
	var n := sim.nation(nid)
	if n == null or not n.is_alive() or not sim.diplomacy.is_at_war(nid):
		return out
	var total := 0.0
	var held := 0.0
	var provs := sim.provinces_of(nid)
	for pid in provs:
		var v := victory_points(pid)
		total += v
		var c := sim.controller[pid]
		if c != nid and c != 0 and sim.diplomacy.at_war_with(c, nid):
			held += v
			out["lost"] = int(out["lost"]) + 1
			if pid == n.capital:
				out["capital"] = true
	out["provs"] = provs.size()
	out["held_vp"] = held
	out["all_vp"] = total
	out["occupied"] = 0.0 if total <= 0.0 else held / total * 100.0
	var bat := 0.0
	for w in sim.diplomacy.wars_of(nid):
		var s := sim.diplomacy.side_of(w, nid)
		var enemy := "d" if s == "a" else "a"
		bat = maxf(bat, float(w["battle"].get(enemy, 0.0)) * 0.75)
	out["battle"] = minf(BATTLE_CAP, bat)
	out["total"] = clampf(float(out["occupied"]) + float(out["battle"]), 0.0, 100.0)
	return out


func surrender_progress(nid: int) -> float:
	var key := sim.ctrl_ver * 7919 + sim.nations.owner_ver * 31 + sim.wars.size() + sim.turn * 104729 + sim.day
	if key != _cache_key:
		_cache.clear()
		_cache_key = key
	if not _cache.has(nid):
		_cache[nid] = float(breakdown(nid)["total"])
	return float(_cache[nid])


func invalidate() -> void:
	_cache_key = -1


## Real time: checked every day (only nations at war are looked at), so a
## nation gives up the same day it reaches 80%, not at the next month.
func daily() -> Array:
	if sim.wars.is_empty():
		return []
	return check_all()


## Every nation at war past the mark gives up. Returns the ones that did.
func check_all() -> Array:
	var done := []
	invalidate()
	var seen := {}
	for w in sim.wars.duplicate():
		for nid in (w["attackers"] + w["defenders"]):
			seen[int(nid)] = true
	for nid in seen:
		var n := sim.nation(nid)
		if n == null or not n.is_alive() or not sim.diplomacy.is_at_war(nid):
			continue
		if float(breakdown(nid)["total"]) >= THRESHOLD:
			capitulate(n)
			done.append(nid)
			invalidate()
	return done


## The land the enemy does not hold (or that tidying left with `n`) goes too:
## each free province to the winner (by_new key) with most land around it,
## spreading inward from the border; what no winner touches (islands, far
## enclaves) to `main`. Adds to `by_new` in place.
func _hand_over_rest(n: NationRegistry.Nation, by_new: Dictionary, main: int) -> void:
	var given := {}
	for c in by_new:
		for pid in by_new[c]:
			given[int(pid)] = int(c)
	var rest := []
	for pid in sim.provinces_of(n.id):
		if not given.has(pid):
			rest.append(pid)
	if rest.is_empty():
		return
	if not by_new.has(main) and sim.nation(main) != null:
		by_new[main] = PackedInt32Array()
	var guard := 0
	while not rest.is_empty() and guard < 400:
		guard += 1
		var next := []
		var placed := false
		for pid in rest:
			var votes := {}
			for q in sim.neighbors_of(pid):
				var who := int(given.get(q, -1))
				if who < 0:
					var o := sim.nations.owner_of[q]
					if o != 0 and o != n.id and by_new.has(o):
						who = o
				if who > 0:
					votes[who] = int(votes.get(who, 0)) + 1
			if votes.is_empty():
				next.append(pid)
				continue
			var best := -1
			var bv := -1
			var keys := votes.keys()
			keys.sort()
			for k in keys:
				if int(votes[k]) > bv:
					bv = int(votes[k])
					best = int(k)
			given[pid] = best
			by_new[best].append(pid)
			placed = true
		rest = next
		if not placed:
			break
	for pid in rest:
		if by_new.has(main):
			by_new[main].append(pid)


## The nation gives up every war it is in.
func capitulate(n: NationRegistry.Nation) -> void:
	var dip := sim.diplomacy
	var wars := dip.wars_of(n.id).duplicate()
	if wars.is_empty():
		return
	# who takes what: land the enemy holds goes to whoever holds it
	var by_new := {}
	var lost := 0
	for pid in sim.provinces_of(n.id):
		var c := sim.controller[pid]
		if c != n.id and c != 0 and dip.at_war_with(c, n.id):
			if not by_new.has(c):
				by_new[c] = PackedInt32Array()
			by_new[c].append(pid)
			lost += 1
	by_new = TidyBorders.tidy(sim, by_new)
	var winners := {}
	for w in wars:
		winners[dip.enemy_leader(w, n.id)] = true
	_hand_over_rest(n, by_new, dip.enemy_leader(wars[0], n.id))
	for c in by_new:
		winners[c] = true
	sim.military.remove_units_of(n.id)     # armies interned
	n.divisions = 0.0
	for c in by_new:
		sim.nations.cause = "capitulate"
		sim.nations.transfer(by_new[c], c)
		for pid in by_new[c]:
			sim.siege[pid] = 0
	for w in wars:
		if not (w in sim.wars):
			continue
		var enemies: Array = w["defenders"] if dip.side_of(w, n.id) == "a" else w["attackers"]
		if dip.leader(w, n.id) == n.id:
			dip._end_war(w)
		else:
			dip.leave_war(w, n.id)
			var truce_turns := int(sim.era_rule("truce_turns"))
			for e in enemies:
				sim.truces[sim.pair_key(n.id, int(e))] = sim.turn + truce_turns
	# a new seat if the capital was taken
	var left := sim.provinces_of(n.id)
	if not left.is_empty() and sim.nations.owner_of[n.capital] != n.id:
		var best := left[0]
		for pid in left:
			if sim.pop[pid] > sim.pop[best]:
				best = pid
		n.capital = best
	sim.military.mark_dirty()
	sim.map_changed.emit()
	n.stability = maxf(0.0, n.stability - 10.0)
	n.war_exhaustion = maxf(0.0, n.war_exhaustion - 30.0)
	var names := []
	for c in winners:
		var wn := sim.nation(int(c))
		if wn == null:
			continue
		names.append(wn.name)
		wn.stability = minf(100.0, wn.stability + 5.0)
		n.claims[int(c)] = true
		wn.claims.erase(n.id)
		if sim.legacy != null:
			sim.legacy.on_peace(int(c), [n.id])
	var about: Array = [n.id] + winners.keys()
	if left.is_empty():
		for k in sim.alliances.keys():
			if k.begins_with("%d:" % n.id) or k.ends_with(":%d" % n.id):
				sim.alliances.erase(k)
		for wc in winners:
			sim.ethnicity.record(n.id, int(wc), "conquest")
		sim.notify("%s 항복하고 무너졌습니다. 땅은 %s에게 넘어갔습니다" % [Simulation.jo(n.name, "가"), ", ".join(names)], "world", about, n.capital, "collapse")
		sim.politics.go_into_exile(n)
		return
	n.history.append({"turn": sim.turn, "year": sim.years_label(), "text": "항복"})
	var me := sim.player
	if n.id == me:
		sim.notify("항복했습니다 (항복 점수 80%% 도달). 적이 점령한 지역 %d개를 내주고 군대는 해산됐습니다. 남은 땅으로 나라를 이어갑니다" % lost, "peace", about, n.capital, "surrender")
	elif winners.has(me) and me != 0:
		var mine := (by_new[me] as PackedInt32Array).size() if by_new.has(me) else 0
		sim.notify("%s 항복했습니다! 우리가 점령한 지역 %d개를 차지했습니다" % [Simulation.jo(n.name, "가"), mine], "peace", about, n.capital, "surrender")
	else:
		sim.notify("%s %s에게 항복했습니다 (지역 %d개를 내줌)" % [Simulation.jo(n.name, "가"), ", ".join(names), lost], "world", about, n.capital, "surrender")
