class_name UnitLines
extends RefCounted
## Unit lines: units change with the age and with the people who raise them.
## In units.json a unit may name "upgrades_from" (the unit it improves on, a
## step further down its line) or "replaces" (a people's own version of a base
## unit, e.g. the Roman legionary for the swordsman). A unit is left out of a
## nation's lists once something better of its line is open to that nation,
## so a newcomer sees one choice per line, and old divisions can be re-armed
## ("개량") for the difference in price.

static var _rules_ref: WeakRef = null
static var _line := {}    # type index -> line key (root unit id)
static var _depth := {}   # type index -> steps from the root
static var _members := {} # line key -> [type indexes]
static var _by_id := {}   # unit id -> type index


static func _ensure(sim: Simulation) -> void:
	if _rules_ref != null and _rules_ref.get_ref() == sim.rules and _by_id.size() == sim.rules.units.size():
		return
	_rules_ref = weakref(sim.rules)
	_line.clear()
	_depth.clear()
	_members.clear()
	_by_id.clear()
	var units: Array = sim.rules.units
	for i in units.size():
		_by_id[String(units[i]["id"])] = i
	for i in units.size():
		var id := String(units[i]["id"])
		var depth := 0
		var guard := 0
		while guard < 12:
			guard += 1
			var d: Dictionary = units[_by_id[id]]
			if d.has("replaces") and _by_id.has(String(d["replaces"])):
				id = String(d["replaces"])
			elif d.has("upgrades_from") and _by_id.has(String(d["upgrades_from"])):
				id = String(d["upgrades_from"])
				depth += 1
			else:
				break
		_line[i] = id
		_depth[i] = depth
		if not _members.has(id):
			_members[id] = []
		_members[id].append(i)


static func index_of(sim: Simulation, id: String) -> int:
	_ensure(sim)
	return int(_by_id.get(id, -1))


static func score(d: Dictionary) -> float:
	return float(d.get("attack", 0)) + float(d.get("defense", 0)) + float(d.get("ranged", 0)) + float(d.get("siege", 0))


## Tech and people only (no line check): the part of unit_available that
## does not depend on other units.
static func raw_ok(sim: Simulation, n: NationRegistry.Nation, t: int) -> bool:
	var d: Dictionary = sim.rules.units[t]
	if d.get("era") != "ancient":
		return false
	if d.has("requires_tech") and not n.techs.has(d["requires_tech"]):
		return false
	var cul: Array = d.get("cultures", [])
	var tags: Array = d.get("tags", [])
	if (not cul.is_empty() or not tags.is_empty()) and not (n.culture in cul) and not (n.tag in tags):
		return false
	return true


## True when b is a better choice of a's line (a people's own version of a,
## or a stronger unit of the same line).
static func _better(sim: Simulation, a: int, b: int) -> bool:
	if a == b or _line.get(a, "") != _line.get(b, ""):
		return false
	var da: Dictionary = sim.rules.units[a]
	var db: Dictionary = sim.rules.units[b]
	if String(db.get("replaces", "")) == String(da["id"]):
		return true
	# stronger wins; on a tie a people's own version wins over a common unit
	return score(db) > score(da) or (score(db) == score(da) and db.has("replaces") and not da.has("replaces"))


## The unit that has taken this one's place for this nation, or -1.
static func superseded_by(sim: Simulation, n: NationRegistry.Nation, t: int) -> int:
	_ensure(sim)
	if not _line.has(t):
		return -1
	var best := -1
	for o in _members[_line[t]]:
		if _better(sim, t, o) and raw_ok(sim, n, o):
			if best < 0 or score(sim.rules.units[o]) > score(sim.rules.units[best]):
				best = o
	return best


## "" when nothing better of the line is open; for military.unit_available.
static func superseded_why(sim: Simulation, n: NationRegistry.Nation, t: int) -> String:
	var o := superseded_by(sim, n, t)
	if o < 0:
		return ""
	return "%s 바뀌었습니다" % Simulation.jo(String(sim.rules.units[o]["name"]), "로")


## What this nation raises in place of a unit id (itself, its people's
## version, or a later step), or -1 when none of it is open.
static func best_for_id(sim: Simulation, n: NationRegistry.Nation, id: String) -> int:
	var t := index_of(sim, id)
	if t < 0:
		return -1
	if sim.military.unit_available(n, t) == "":
		return t
	var o := superseded_by(sim, n, t)
	if o >= 0 and sim.military.unit_available(n, o) == "":
		return o
	return -1


## The type this unit can be re-armed as, or -1.
static func upgrade_target(sim: Simulation, n: NationRegistry.Nation, t: int) -> int:
	if n == null or t < 0:
		return -1
	var o := superseded_by(sim, n, t)
	if o < 0:
		return -1
	# the best step may itself be passed over (e.g. a people's own version)
	var guard := 0
	while sim.military.unit_available(n, o) != "" and guard < 6:
		guard += 1
		var nx := superseded_by(sim, n, o)
		if nx < 0:
			return -1
		o = nx
	return o


static func upgrade_cost(sim: Simulation, from_t: int, to_t: int) -> float:
	return maxf(5.0, float(sim.rules.units[to_t]["cost_gold"]) - float(sim.rules.units[from_t]["cost_gold"]))


## [[unit, to type, cost], ...] for the units that could be re-armed now.
static func upgradable(sim: Simulation, n: NationRegistry.Nation, units: Array) -> Array:
	var out := []
	if n == null:
		return out
	for u in units:
		if int(u["n"]) != n.id or float(u["hp"]) <= 5.0:
			continue
		var to := upgrade_target(sim, n, int(u["t"]))
		if to >= 0:
			out.append([u, to, upgrade_cost(sim, int(u["t"]), to)])
	return out


static func total_cost(list: Array) -> float:
	var c := 0.0
	for e in list:
		c += float(e[2])
	return c


## Re-arm as many as the treasury allows (keeping `reserve` gold). Returns
## {"count": n, "gold": spent, "left": not paid for}.
static func upgrade_units(sim: Simulation, n: NationRegistry.Nation, units: Array, reserve := 0.0, max_count := 999) -> Dictionary:
	var done := 0
	var spent := 0.0
	var left := 0
	for e in upgradable(sim, n, units):
		var cost := float(e[2])
		if done >= max_count or n.gold - cost < reserve:
			left += 1
			continue
		n.gold -= cost
		spent += cost
		var u: Dictionary = e[0]
		u["t"] = int(e[1])
		done += 1
	if done > 0:
		sim.military.mark_dirty()
		sim.units_changed.emit()
	return {"count": done, "gold": spent, "left": left}


## The AI re-arms a few units a turn when the chest is comfortable.
static func ai_upgrade(sim: Simulation, n: NationRegistry.Nation) -> void:
	if sim.era_rule("war_mode") != "units":
		return
	var reserve := 60.0 + float(n.province_count) * 4.0
	if n.gold < reserve + 10.0:
		return
	upgrade_units(sim, n, sim.military.units_of(n.id), reserve, 3)


## The newer units for the unit guide: every later step of a line, and the
## people's own units of this nation only (all of them with no nation).
static func guide_extra(sim: Simulation, n: NationRegistry.Nation) -> Array:
	var out := []
	for i in sim.rules.units.size():
		var d: Dictionary = sim.rules.units[i]
		if d.has("upgrades_from") or d.get("transport", false):
			out.append(String(d["id"]))
		elif d.has("replaces"):
			var cul: Array = d.get("cultures", [])
			var tags: Array = d.get("tags", [])
			if n == null or n.culture in cul or n.tag in tags:
				out.append(String(d["id"]))
	return out
