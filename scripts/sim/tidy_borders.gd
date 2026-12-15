class_name TidyBorders
## Keeps realms in one piece. Two small rules on top of how land already
## changes hands, so the map does not turn into a chessboard:
##  - tidy(): when a war ends, land a winner would hold cut off from its own
##    realm by someone else's land goes to the co-winner whose land it
##    touches, or stays with its old owner if that owner keeps land beside it.
##  - drift_nation(): a small piece of a realm (3 provinces at most) walled in
##    by one other realm's land slowly goes over to that realm, in peace time.
## An island or a coast reached by sea is not "cut off": only land counts.

const SMALL_PIECE := 3
const DRIFT_CHANCE := 0.25     # a year, so about four years on average


## by_new: receiver id -> PackedInt32Array of provinces it would get.
## Returns the same shape, with cut-off bits moved or left out (left-out
## provinces stay with their present owner).
static func tidy(sim: Simulation, by_new: Dictionary, keep_old := true) -> Dictionary:
	var gain := {}          # pid -> receiver
	for c in by_new:
		for p in by_new[c]:
			gain[int(p)] = int(c)
	if gain.size() < 1:
		return by_new
	var after := func(p: int) -> int:
		return int(gain[p]) if gain.has(p) else sim.nations.owner_of[p]
	var moved := {}         # pid -> new receiver (or -1: stays)
	for c in by_new:
		var mine := {}
		for p in by_new[c]:
			mine[int(p)] = true
		var seen := {}
		for p0 in mine:
			if seen.has(p0):
				continue
			# one connected bit of what c takes
			var comp := [p0]
			seen[p0] = true
			var i := 0
			while i < comp.size():
				for q in sim.neighbors_of(int(comp[i])):
					if mine.has(q) and not seen.has(q):
						seen[q] = true
						comp.append(q)
				i += 1
			var joined := false
			var foreign := false
			var touch := {}         # neighbour owner after the deal -> contacts
			for p in comp:
				for q in sim.neighbors_of(int(p)):
					if mine.has(q):
						continue
					var o: int = after.call(int(q))
					if o == int(c):
						joined = true
					elif o != 0:
						foreign = true
						touch[o] = int(touch.get(o, 0)) + 1
			if joined or not foreign:
				continue        # beside the realm, or an island: fine
			# a co-winner whose land it touches takes it, the most contact first
			var best := -1
			var best_n := 0
			for o in touch:
				if by_new.has(o) and int(o) != int(c) and int(touch[o]) > best_n:
					best = int(o)
					best_n = int(touch[o])
			if best < 0:
				# else its old owner keeps it, if the old owner keeps land beside it
				var old := sim.nations.owner_of[int(comp[0])]
				if keep_old and old != 0 and touch.has(old):
					best = -1
					for p in comp:
						moved[int(p)] = -1
					continue
				continue        # nobody fits: the winner keeps it
			for p in comp:
				moved[int(p)] = best
	if moved.is_empty():
		return by_new
	var out := {}
	for p in gain:
		var r: int = int(moved.get(p, gain[p]))
		if r < 0:
			continue
		if not out.has(r):
			out[r] = PackedInt32Array()
		out[r].append(p)
	return out


## Land-connected pieces of a realm, biggest first.
static func pieces(sim: Simulation, nid: int) -> Array:
	var own := {}
	for p in sim.provinces_of(nid):
		own[p] = true
	var seen := {}
	var out := []
	for p in own:
		if seen.has(p):
			continue
		var comp := [p]
		seen[p] = true
		var i := 0
		while i < comp.size():
			for q in sim.neighbors_of(int(comp[i])):
				if own.has(q) and not seen.has(q):
					seen[q] = true
					comp.append(q)
			i += 1
		out.append(comp)
	out.sort_custom(func(a, b): return a.size() > b.size())
	return out


## Once a year for each realm: its small walled-in bits may go over.
static func drift_nation(sim: Simulation, n: NationRegistry.Nation) -> void:
	if n == null or not n.is_alive() or n.province_count < 2:
		return
	var ps := pieces(sim, n.id)
	if ps.size() < 2:
		return
	for i in range(1, ps.size()):
		var comp: Array = ps[i]
		if comp.size() > SMALL_PIECE or n.capital in comp:
			continue
		var by := 0
		var ok := true
		for p in comp:
			for q in sim.neighbors_of(int(p)):
				var o := sim.nations.owner_of[q]
				if o == n.id:
					continue
				if o == 0 or (by != 0 and o != by):
					ok = false     # open land or two neighbours: not walled in by one realm
					break
				by = o
			if not ok:
				break
		if not ok or by == 0:
			continue
		if sim.diplomacy.at_war_with(n.id, by):
			continue
		# no use of the game's dice: the same world gives the same result
		var roll := float(hash([int(comp[0]), sim.day / Simulation.DAYS_PER_YEAR]) % 10000) / 10000.0
		if roll >= DRIFT_CHANCE:
			continue
		var taker := sim.nation(by)
		if taker == null:
			continue
		var ids := PackedInt32Array()
		for p in comp:
			ids.append(int(p))
			sim.controller[int(p)] = by
		sim.ctrl_ver += 1
		sim.nations.cause = "drift"
		sim.nations.transfer(ids, by)
		var where := sim.place_name(int(comp[0])) + (" 일대" if comp.size() > 1 else "")
		sim.notify("사방이 %s 땅에 막혀 있던 %s의 %s %s 쪽으로 넘어갔습니다" % [
				taker.name, n.name, Simulation.jo(where, "가"), taker.name],
				"info", [n.id, by], int(comp[0]))
