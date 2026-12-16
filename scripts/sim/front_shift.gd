class_name FrontShift
extends RefCounted
## Fronts that move with the war, and a border shared between armies (1.1).
##
## 1. A stretch of border the player painted for an army ("seg") moves forward
##    as the army takes land: each day it becomes the provinces of the new
##    border that lie within two steps of the old stretch. Before, the stretch
##    went stale as soon as the line moved, and the army jumped to the whole
##    border.
## 2. Armies facing the same enemy with no painted stretch share the border:
##    it is laid out end to end and cut into pieces, one per army, sized by how
##    many divisions each has, each army taking the piece nearest to it. Before,
##    every such army spread over the whole border and they stood on each other.

const REACH := 2      ## steps a painted stretch may move in a day


## The painted stretch, carried along to the border as it is today.
## Returns the provinces of `line` it covers now (may be empty if the war
## has moved far away; the caller then falls back to the shared border).
static func follow(sim: Simulation, a: Dictionary, line: Array) -> Array:
	var seg: Array = a.get("seg", [])
	if seg.is_empty():
		return []
	var on := {}
	for p in line:
		on[int(p)] = true
	var keep := {}
	var lost := []
	for p in seg:
		if on.has(int(p)):
			keep[int(p)] = true      # still on the border: stays as it is
		else:
			lost.append(int(p))     # the border moved past it
	# each place the border left: the provinces of today's border within REACH steps of it
	for p in lost:
		var seen := {p: true}
		var frontier := [p]
		for step in REACH:
			var nxt := []
			for x in frontier:
				for q in sim.neighbors_of(x):
					if seen.has(q):
						continue
					seen[q] = true
					nxt.append(q)
					if on.has(q):
						keep[q] = true
			frontier = nxt
	var out := []
	for p in line:
		if keep.has(int(p)):
			out.append(int(p))
	if not out.is_empty() and not lost.is_empty():
		a["seg"] = out.duplicate()      # the stretch moves on with the line
	return out


## The border `line` laid out end to end: start at one end and walk to the
## nearest province not yet visited.
static func chain(sim: Simulation, line: Array) -> Array:
	if line.size() <= 2:
		return line.duplicate()
	var on := {}
	for p in line:
		on[int(p)] = true
	# an end: the province with the fewest neighbours on the line (westmost on a tie)
	var start := int(line[0])
	var best := 99
	for p in line:
		var k := 0
		for q in sim.neighbors_of(int(p)):
			if on.has(q):
				k += 1
		var x: float = sim.map.get_province(int(p))["center"].x
		var bx: float = sim.map.get_province(start)["center"].x
		if k < best or (k == best and x < bx):
			best = k
			start = int(p)
	var out := [start]
	var seen := {start: true}
	var cur := start
	while out.size() < line.size():
		var nb := -1
		var bd := INF
		for p in line:
			if seen.has(int(p)):
				continue
			var d: float = sim.fronts._cdist(cur, int(p))
			if int(p) in sim.neighbors_of(cur):
				d *= 0.5      # a neighbour along the border before a jump across
			if d < bd:
				bd = d
				nb = int(p)
		seen[nb] = true
		out.append(nb)
		cur = nb
	return out


## The piece of the border this army holds when it shares it with the other
## armies of its nation that face the same enemy and have no painted stretch.
static func share(sim: Simulation, a: Dictionary, line: Array) -> Array:
	var fr: Fronts = sim.fronts
	var nid := int(a["n"])
	var vs := int(a["vs"])
	var mates := []
	for b in fr.armies_of(nid):
		if int(b["vs"]) == vs and (b.get("seg", []) as Array).is_empty() and not fr.units_in(b).is_empty():
			mates.append(b)
	if mates.size() <= 1 or line.size() < 2:
		return line
	var ch := chain(sim, line)
	# where each army stands along the chain: the mean place of its divisions
	var pos := {}
	for b in mates:
		var sum := 0.0
		var us := fr.units_in(b)
		for u in us:
			var bi := 0
			var bd := INF
			for i in ch.size():
				var d: float = fr._cdist(int(u["p"]), int(ch[i]))
				if d < bd:
					bd = d
					bi = i
			sum += bi
		pos[int(b["id"])] = sum / maxf(us.size(), 1.0) + int(b["id"]) * 0.001
	mates.sort_custom(func(x, y): return float(pos[int(x["id"])]) < float(pos[int(y["id"])]))
	var total := 0
	for b in mates:
		total += fr.units_in(b).size()
	# every army gets at least one province; the rest by its share of the divisions
	var start := 0
	for i in mates.size():
		var b: Dictionary = mates[i]
		var left := mates.size() - i - 1
		var n := ch.size() - start - left if i == mates.size() - 1 else int(round(float(ch.size()) * fr.units_in(b).size() / maxf(total, 1.0)))
		n = clampi(n, 1, maxi(ch.size() - start - left, 1))
		if int(b["id"]) == int(a["id"]):
			return ch.slice(start, mini(start + n, ch.size()))
		start += n
	return line


## How full the army's line is: [provinces with one of its divisions standing
## on them, provinces of the line].
static func filled(sim: Simulation, a: Dictionary) -> Array:
	var fr: Fronts = sim.fronts
	if int(a["vs"]) == 0:
		return [0, 0]
	var line := fr.army_line(a)
	var on := {}
	for p in line:
		on[int(p)] = true
	var got := {}
	for u in fr.units_in(a):
		if on.has(int(u["p"])) and (u["path"] as Array).is_empty():
			got[int(u["p"])] = true
	return [got.size(), line.size()]
