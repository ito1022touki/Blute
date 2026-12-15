class_name ArmyAI
## The computer's army sense, kept apart from the line-keeping in fronts.gd:
## how many soldiers a war needs, where to mass them, what to aim at, and when
## a worn-out division should step back. Every helper here is cheap: it runs
## inside the fronts re-plan (every six days per army) or once a year.

const SMART := true          ## master switch: off = the old even spread
const FOCUS_RATIO := 2.2     ## the spearhead wants this much over what faces it
const LOCAL_NEED := 1.5      ## strike only with this local edge (normal/hard)
const LOCAL_NEED_EASY := 1.2
const WEAK_ORG := 0.3        ## below this a division rests behind the line
const WEAK_HP := 35.0
const RIVER_HOLD := 0.75     ## a river in front: this share of the men holds it

static var _easy_day := -1
static var _easy_sim := 0
static var _easy := false


## Easy difficulty (the player's nation carries the "…쉬움" modifier): the
## computer only sizes its armies, aims at the capital and steps back when
## worn out; it does not mass a spearhead or keep reserves.
static func easy(sim: Simulation) -> bool:
	if sim.day != _easy_day or sim.get_instance_id() != _easy_sim:
		_easy_day = sim.day
		_easy_sim = sim.get_instance_id()
		_easy = sim.ai._player_grace_days() > 720
	return _easy


static func smart(sim: Simulation) -> bool:
	return SMART and not easy(sim)


## How many units the realm wants: the peacetime target, raised when the
## enemies (with their allies) field more than we and our allies do, up to
## 1.6 times. The budget check stays with the caller (income after upkeep).
static func threat_target(sim: Simulation, n: NationRegistry.Nation, target: float) -> float:
	if not SMART or not sim.diplomacy.is_at_war(n.id):
		return target
	var foes := 0.0
	for e in sim.diplomacy.at_war_with_list(n.id):
		var en := sim.nation(e)
		if en != null and en.is_alive():
			foes += sim.military.strength(en)
	var ours := maxf(sim.ai.strength_with_allies(n.id), 1.0)
	return target * clampf(foes / ours, 1.0, 1.6)


static func batch_cap(sim: Simulation, n: NationRegistry.Nation) -> int:
	if SMART and sim.diplomacy.is_at_war(n.id) and sim.ai._outmatched(n):
		return 6
	return 4


## The value of taking a province: people, a walled town, and above all the
## enemy capital (the war's main objective, like HOI's victory points).
static func value_of(sim: Simulation, p: int, vs: int) -> float:
	var v := float(sim.pop[p]) + 1.0
	if sim.diplomacy.surrender != null:
		# the surrender rule's victory points: capital, towns, homeland
		return v * sim.diplomacy.surrender.victory_points(p) * (1.5 if sim.has_building(p, "walls") else 1.0)
	if sim.has_building(p, "walls") or sim.has_building(p, "fort"):
		v *= 1.5
	var en := sim.nation(vs)
	if en != null and en.capital == p:
		v *= 4.0
	return v


## The line provinces to mass behind: the stretch where the enemy is thinnest
## and the way to the objective is shortest. Two provinces wide, so the push
## is narrow and strong instead of even and weak. threat: line province ->
## enemy power next to it; dist: steps to the objective (may be empty).
static func focus(line: Array, threat: Dictionary, dist: Dictionary, sim: Simulation, nid: int, vs: int, fr) -> Dictionary:
	var out := {}
	if line.size() <= 2:
		for p in line:
			out[p] = true
		return out
	var avg := 0.0
	for p in line:
		avg += float(threat[p])
	avg = avg / line.size() + 1.0
	var scored := []
	for p in line:
		var dmin := 99
		if not dist.is_empty():
			for q in sim.neighbors_of(p):
				if dist.has(q) and fr._hostile(nid, sim.controller[q], vs):
					dmin = mini(dmin, int(dist[q]))
		var sc := float(threat[p]) / avg + (float(dmin) * 0.35 if dmin < 99 else 5.0)
		scored.append([sc, p])
	scored.sort_custom(func(x, y): return float(x[0]) < float(y[0]))
	for i in mini(2, scored.size()):
		out[scored[i][1]] = true
	return out


## Worn out: low organisation or few men left.
static func weak(sim: Simulation, u: Dictionary) -> bool:
	return sim.campaign.org_ratio(u) < WEAK_ORG or float(u["hp"]) < WEAK_HP


## A friendly neighbour that is not on the line and not next to the enemy,
## where a worn-out division can rest; -1 if none.
static func rest_spot(sim: Simulation, fr, nid: int, vs: int, p: int, on: Dictionary) -> int:
	for q in sim.neighbors_of(p):
		if on.has(q) or not fr._friendly(nid, sim.controller[q]):
			continue
		var safe := true
		for r in sim.neighbors_of(q):
			if fr._hostile(nid, sim.controller[r], vs):
				safe = false
				break
		if safe:
			return q
	return -1


## Every enemy neighbour of a line province lies across a river.
static func behind_river(sim: Simulation, fr, nid: int, vs: int, p: int) -> bool:
	var any := false
	for q in sim.neighbors_of(p):
		if fr._hostile(nid, sim.controller[q], vs):
			if not Rivers.between(p, q):
				return false
			any = true
	return any


## The share of an attack's power left after the river crossing penalty.
static func river_factor(ours: Array, q: int) -> float:
	if ours.is_empty():
		return 1.0
	var wet := 0
	for u in ours:
		if Rivers.between(int(u["p"]), q):
			wet += 1
	return 1.0 - Rivers.ATTACK_PENALTY * float(wet) / float(ours.size())
