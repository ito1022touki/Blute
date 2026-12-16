class_name PeopleTraits
extends RefCounted
## What makes each people its own (1.1), from data/rules/people_traits.json:
##   ability   national stats every nation of that people has
##   building  one of the common buildings, under the people's own name, that
##             does more for them (산성, 김나시온, 로마 가도 ...)
##   units     the people's own units; a unit with "peoples" in units.json
##             can be raised by every nation of those peoples
## A nation's people is its primary people (Ethnicity.of_nation).

static var _data := {}


static func data() -> Dictionary:
	if _data.is_empty():
		var d = Rules.read_json("res://data/rules/people_traits.json")
		_data = d.get("peoples", {}) if typeof(d) == TYPE_DICTIONARY else {}
		if _data.is_empty():
			_data = {"_": {}}
	return _data


static func of_people(eth: String) -> Dictionary:
	return data().get(eth, {})


static func people_of(sim: Simulation, nid: int) -> String:
	if sim.ethnicity == null or nid <= 0:
		return ""
	return sim.ethnicity.of_nation(nid)


static func of_nation(sim: Simulation, nid: int) -> Dictionary:
	return of_people(people_of(sim, nid))


static func ability_stats(sim: Simulation, n) -> Dictionary:
	return of_nation(sim, n.id).get("ability", {}).get("stats", {})


## The extra a building gives in this province because of its owner's people.
static func building_extra(sim: Simulation, pid: int, key: String) -> float:
	var o: int = sim.nations.owner_of[pid]
	if o <= 0:
		return 0.0
	var b: Dictionary = of_nation(sim, o).get("building", {})
	if b.is_empty():
		return 0.0
	var st: Dictionary = b.get("stats", {})
	if not st.has(key):
		return 0.0
	if not sim.has_building(pid, String(b["base"])):
		return 0.0
	return float(st[key])


## The name a building goes by for this nation ("성벽" is "산성" for the Yemaek).
static func building_name(sim: Simulation, nid: int, bid: String, fallback: String) -> String:
	var b: Dictionary = of_nation(sim, nid).get("building", {})
	if not b.is_empty() and String(b.get("base", "")) == bid:
		return String(b["name"])
	return fallback


## May this nation raise a unit limited to cultures, tags or peoples?
static func unit_open(sim: Simulation, n, d: Dictionary) -> bool:
	var cul: Array = d.get("cultures", [])
	var tags: Array = d.get("tags", [])
	var ps: Array = d.get("peoples", [])
	if cul.is_empty() and tags.is_empty() and ps.is_empty():
		return true
	if n == null:
		return false
	if n.culture in cul or n.tag in tags:
		return true
	return not ps.is_empty() and people_of(sim, n.id) in ps


## A short text of the three, for the nation card and the people picker.
static func summary(eth: String, rules: Rules) -> Array:
	var t := of_people(eth)
	if t.is_empty():
		return []
	var out := []
	var ab: Dictionary = t.get("ability", {})
	out.append("능력 · %s: %s (%s)" % [ab.get("name", ""), ab.get("desc", ""), stats_text(ab.get("stats", {}))])
	var b: Dictionary = t.get("building", {})
	var base: String = rules.building(String(b.get("base", ""))).get("name", "")
	out.append("건물 · %s (%s 대신): %s (%s)" % [b.get("name", ""), base, b.get("desc", ""), stats_text(b.get("stats", {}))])
	var names := []
	for uid in t.get("units", []):
		var u := rules.unit(String(uid))
		if not u.is_empty():
			names.append(String(u["name"]))
	if not names.is_empty():
		out.append("부대 · %s" % ", ".join(names))
	return out


const STAT_NAMES := {"tax": "세금", "production": "생산", "manpower": "병력", "combat": "전투력", "defense": "방어",
	"stability": "안정", "food": "식량", "growth": "인구 증가", "research": "연구", "trade": "교역",
	"discipline": "규율", "upkeep": "유지비", "siege": "공성 저항", "cap": "인구 한도", "urban": "도시화"}


static func stats_text(st: Dictionary) -> String:
	var parts := []
	for k in st:
		var v := float(st[k])
		var nm: String = STAT_NAMES.get(k, k)
		if k in ["stability", "siege"]:
			parts.append("%s %+d" % [nm, int(v)])
		else:
			parts.append("%s %+d%%" % [nm, int(round(v * 100.0))])
	return ", ".join(parts)
