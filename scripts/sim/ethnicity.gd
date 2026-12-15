class_name Ethnicity
extends RefCounted
## Peoples (민족): a layer over the nations that does not change how they play.
## Each nation belongs to one people (its "primary" one); a people lists the nations
## it is tied to and how (core, ruling dynasty, culture kin, regime change).
## The player picks a people first, then one of its nations; the pick is kept so a
## people's story can go on through other nations later (succession, chronicle,
## ambitions build on this). Data: data/ethnicities/<era>.json.

const DATA_DIR := "res://data/ethnicities/"
const REL_ORDER := ["core", "regime", "dynasty", "kin"]

var sim
var era := ""
var list: Array = []                 ## ethnicity dicts in data order
var by_id := {}                      ## id -> ethnicity dict
var people_of_tag := {}              ## nation tag -> {ethnicity id: share}
var rel_names := {}
var nation_eth := {}                 ## nation id -> ethnicity id (filled lazily)
var player_eth := ""                 ## the people the player chose ("" = none chosen, e.g. tutorial)

## Who lives where (민족 분포) and which way of life (문화) they keep, per province
## (index = province id): {id: share}, shares sum to 1, {} = nobody recorded (empty
## land far from any realm). People and culture are kept apart: a province can be
## 예맥 by people and 화하 by culture after long Han rule.
var prov_people: Array = []
var prov_culture: Array = []
var changes: Array = []              ## {pid, y, kind ("people"/"culture"), from, to}: a province's majority changed
var culture_names := {}
var _color_cache := {}
var _comp_cache := {}                ## nation id -> composition, cleared monthly
const CHANGES_MAX := 400
const SPREAD_STEPS := 3              ## empty land this close to a realm starts with its people
const PEOPLE_DRIFT := 0.004          ## a year under a realm of another people (about 250 years to turn over)
const CULTURE_DRIFT := 0.012         ## culture follows the ruler faster (about 80 years)
const MIN_SHARE := 0.005


func _init(s = null) -> void:
	sim = s


func load_era(e: String) -> void:
	if e == era and not list.is_empty():
		return
	era = e
	list = []
	by_id = {}
	people_of_tag = {}
	rel_names = {}
	var d = Rules.read_json(DATA_DIR + e + ".json")
	if typeof(d) != TYPE_DICTIONARY:
		return
	list = d.get("ethnicities", [])
	for x in list:
		by_id[String(x["id"])] = x
	people_of_tag = d.get("nation_people", {})
	rel_names = d.get("rel_names", {})
	culture_names = d.get("culture_names", {})
	_color_cache.clear()


func reset() -> void:
	nation_eth.clear()
	player_eth = ""
	prov_people = []
	prov_culture = []
	changes.clear()
	_comp_cache.clear()
	if sim != null:
		load_era(sim.era)


func has_data() -> bool:
	return not list.is_empty()


func get_eth(id: String) -> Dictionary:
	return by_id.get(id, {})


func eth_name(id: String) -> String:
	return String(get_eth(id).get("name", ""))


func rel_name(rel: String) -> String:
	return String(rel_names.get(rel, rel))


## The people a nation tag belongs to: where it is a core nation, else where it is
## a regime or ruling dynasty, else the largest people on its land.
func primary_of_tag(tag: String) -> String:
	for rel in REL_ORDER:
		if rel == "kin":
			break
		for x in list:
			for n in x["nations"]:
				if String(n["tag"]) == tag and String(n["rel"]) == rel:
					return String(x["id"])
	var best := ""
	var share := -1.0
	var mix: Dictionary = people_of_tag.get(tag, {})
	for k in mix:
		if float(mix[k]) > share:
			share = float(mix[k])
			best = String(k)
	return best


## The people of a living or dead nation. Nations made during play (civil wars,
## breakaways) take their parent's people; failing that, a people of the same
## culture.
func of_nation(nid: int) -> String:
	if nid <= 0:
		return ""
	if nation_eth.has(nid):
		return String(nation_eth[nid])
	var n = sim.nations.get_nation(nid) if sim != null else null
	if n == null:
		return ""
	var e := primary_of_tag(n.tag)
	if e == "" and int(n.parent) > 0 and int(n.parent) != nid:
		e = of_nation(int(n.parent))
	if e == "":
		for x in list:
			if String(n.culture) in (x.get("culture", []) as Array):
				e = String(x["id"])
				break
	if e != "":
		nation_eth[nid] = e
	return e


## Nations of a people with how they are tied: [{tag, rel, note, nation (id, 0 if not in play)}].
func related(eth_id: String) -> Array:
	var out: Array = []
	var x := get_eth(eth_id)
	for n in x.get("nations", []):
		var nat = sim.nation_by_tag(String(n["tag"])) if sim != null else null
		out.append({"tag": String(n["tag"]), "rel": String(n["rel"]), "note": String(n.get("note", "")),
			"nation": nat.id if nat != null else 0})
	return out


## Living nations a player of this people may take up, closest ties first.
func playable(eth_id: String) -> Array:
	var out: Array = []
	for rel in REL_ORDER:
		for r in related(eth_id):
			if r["rel"] != rel or int(r["nation"]) == 0:
				continue
			var n = sim.nations.get_nation(int(r["nation"]))
			if n != null and n.is_alive() and not out.has(n.id):
				out.append(n.id)
	# nations born in play (splits) of this people
	for n in sim.nations.nations.values():
		if n.is_alive() and not out.has(n.id) and of_nation(n.id) == eth_id:
			out.append(n.id)
	return out


## The peoples a nation tag is tied to, as [{id, rel}], closest first.
func peoples_of_tag(tag: String) -> Array:
	var out: Array = []
	for rel in REL_ORDER:
		for x in list:
			for n in x["nations"]:
				if String(n["tag"]) == tag and String(n["rel"]) == rel:
					out.append({"id": String(x["id"]), "rel": rel})
	return out


func set_player(eth_id: String) -> void:
	player_eth = eth_id if by_id.has(eth_id) else ""


## The player's people: the one they chose, else the people of the nation they play.
func player_people() -> String:
	if player_eth != "":
		return player_eth
	return of_nation(int(sim.player)) if sim != null else ""


func to_dict() -> Dictionary:
	var ne := {}
	for k in nation_eth:
		ne[str(k)] = nation_eth[k]
	var pp: Array = []
	var pc: Array = []
	for pid in prov_people.size():
		pp.append(prov_people[pid])        # full precision: a loaded game must play on exactly as the saved one
		pc.append(prov_culture[pid] if pid < prov_culture.size() else {})
	return {"era": era, "player": player_eth, "nations": ne, "prov_people": pp, "prov_culture": pc, "changes": changes}


func _round(d: Dictionary) -> Dictionary:
	var o := {}
	for k in d:
		o[k] = snappedf(float(d[k]), 0.001)
	return o


func load_dict(d: Dictionary) -> void:
	load_era(String(d.get("era", sim.era if sim != null else "ancient")))
	nation_eth.clear()
	var ne: Dictionary = d.get("nations", {})
	for k in ne:
		nation_eth[int(k)] = String(ne[k])
	player_eth = String(d.get("player", ""))
	if player_eth != "" and not by_id.has(player_eth):
		player_eth = ""
	changes = d.get("changes", [])
	for c in changes:
		c["pid"] = int(c["pid"])
	_comp_cache.clear()
	var pp: Array = d.get("prov_people", [])
	var pc: Array = d.get("prov_culture", [])
	if sim != null and pp.size() == sim.map.max_id + 1:
		prov_people = []
		prov_culture = []
		for pid in pp.size():
			prov_people.append(_clean(pp[pid]))
			prov_culture.append(_clean(pc[pid]) if pid < pc.size() else {})
	else:
		init_distribution()     # a save from before the distribution was kept


## Shares read back from a save: only known keys, floats, summing to 1.
func _clean(d) -> Dictionary:
	var o := {}
	if typeof(d) != TYPE_DICTIONARY:
		return o
	var s := 0.0
	for k in d:
		var v := float(d[k])
		if v > 0.0:
			o[String(k)] = v
			s += v
	if s > 0.0 and absf(s - 1.0) > 0.000001:
		for k in o:
			o[k] = o[k] / s
	return o


## A save from before peoples (version 1): every nation gets its people from its
## tag or parent, and the player's people is the one of the nation they play.
func migrate_v1() -> void:
	reset()
	if sim == null:
		return
	for n in sim.nations.nations.values():
		of_nation(n.id)
	if int(sim.player) > 0:
		player_eth = of_nation(int(sim.player))
	init_distribution()



# ------------------------------------------------------------------ distribution (phase 3)

func _culture_key(n) -> String:
	return String(n.culture) if n != null else ""


## Fill every province from who holds it now; empty land near a realm takes the
## nearest realm's people, empty land far from everyone stays unrecorded.
func init_distribution() -> void:
	prov_people = []
	prov_culture = []
	changes.clear()
	_comp_cache.clear()
	if sim == null or sim.map == null:
		return
	var n_prov: int = sim.map.max_id + 1
	prov_people.resize(n_prov)
	prov_culture.resize(n_prov)
	var frontier: Array = []
	for pid in n_prov:
		prov_people[pid] = {}
		prov_culture[pid] = {}
	for pid in range(1, n_prov):
		var o: int = sim.nations.owner_of[pid]
		if o == 0:
			continue
		_fill_from_nation(pid, o)
		frontier.append(pid)
	# spread a few steps into empty land
	for _step in SPREAD_STEPS:
		var nxt: Array = []
		for pid in frontier:
			var pr: Dictionary = sim.map.get_province(pid)
			if pr.is_empty():
				continue
			for q in pr["neighbors"]:
				var qi := int(q)
				if qi <= 0 or qi >= n_prov or not (prov_people[qi] as Dictionary).is_empty():
					continue
				if sim.map.get_province(qi).is_empty():
					continue
				prov_people[qi] = (prov_people[pid] as Dictionary).duplicate()
				prov_culture[qi] = (prov_culture[pid] as Dictionary).duplicate()
				nxt.append(qi)
		frontier = nxt


func _fill_from_nation(pid: int, nid: int) -> void:
	var n = sim.nations.get_nation(nid)
	if n == null:
		return
	var mix: Dictionary = people_of_tag.get(n.tag, {})
	if mix.is_empty():
		var e := of_nation(nid)
		if e != "":
			mix = {e: 1.0}
	prov_people[pid] = (mix as Dictionary).duplicate()
	var ck := _culture_key(n)
	prov_culture[pid] = {ck: 1.0} if ck != "" else {}


func people_at(pid: int) -> Dictionary:
	return prov_people[pid] if pid >= 0 and pid < prov_people.size() else {}


func culture_at(pid: int) -> Dictionary:
	return prov_culture[pid] if pid >= 0 and pid < prov_culture.size() else {}


static func majority(d: Dictionary) -> String:
	var best := ""
	var bv := -1.0
	for k in d:
		if float(d[k]) > bv:
			bv = float(d[k])
			best = String(k)
	return best


## Shares sorted biggest first: [[id, share], ...].
static func ranked(d: Dictionary) -> Array:
	var out: Array = []
	for k in d:
		out.append([String(k), float(d[k])])
	out.sort_custom(func(a, b): return a[1] > b[1])
	return out


func culture_name(key: String) -> String:
	return String(culture_names.get(key, key))


## "예맥 80%, 화하 20%" for a place card (top two).
func place_line(pid: int) -> String:
	var r := ranked(people_at(pid))
	if r.is_empty():
		return ""
	var parts: Array = []
	for x in r.slice(0, 2):
		if float(x[1]) < 0.05:
			continue
		parts.append("%s %d%%" % [eth_name(String(x[0])), roundi(float(x[1]) * 100.0)])
	return ", ".join(parts)


## A people's colour on the map: its first core nation's colour.
func color_of(eth_id: String) -> Color:
	if _color_cache.has(eth_id):
		return _color_cache[eth_id]
	var c := Color.from_hsv(float(hash(eth_id) % 360) / 360.0, 0.5, 0.7)
	var x := get_eth(eth_id)
	for r in x.get("nations", []):
		if String(r["rel"]) != "core":
			continue
		var n = sim.nation_by_tag(String(r["tag"])) if sim != null else null
		if n != null:
			c = n.color
			break
	_color_cache[eth_id] = c
	return c


## Who a realm's people are, weighted by how many live in each province:
## [[id, share], ...] biggest first.
func composition(nid: int) -> Array:
	if _comp_cache.has(nid):
		return _comp_cache[nid]
	var tot := {}
	var sum := 0.0
	if sim != null and nid > 0:
		for pid in sim.provinces_of(nid):
			var w := maxf(float(sim.pop[pid]), 0.01)
			var d := people_at(pid)
			for k in d:
				tot[k] = float(tot.get(k, 0.0)) + w * float(d[k])
				sum += w * float(d[k])
	if sum > 0.0:
		for k in tot:
			tot[k] = float(tot[k]) / sum
	var r := ranked(tot)
	_comp_cache[nid] = r
	return r


## A twelfth of the provinces each month: land newly held gets its holder's people,
## and over the years people and culture lean towards the realm that holds them.
func monthly(mi: int) -> void:
	_comp_cache.clear()
	if prov_people.is_empty():
		return
	for pid in range(1 + (mi % 12), prov_people.size(), 12):
		step_province(pid, 1.0)


## Ten-year turns (tests, spectating): every province, ten years at once.
func decade() -> void:
	_comp_cache.clear()
	for pid in range(1, prov_people.size()):
		step_province(pid, 10.0)


func step_province(pid: int, years: float) -> void:
	var o: int = sim.nations.owner_of[pid]
	if o == 0:
		return
	if (prov_people[pid] as Dictionary).is_empty():
		_fill_from_nation(pid, o)      # settled land: the settlers' people
		return
	if not sim.controller.is_empty() and sim.controller[pid] != o:
		return                          # under occupation nothing settles
	var e := of_nation(o)
	if e != "":
		_lean(pid, prov_people, e, PEOPLE_DRIFT * years, "people")
	var ck := _culture_key(sim.nations.get_nation(o))
	if ck != "":
		_lean(pid, prov_culture, ck, CULTURE_DRIFT * years, "culture")


func _lean(pid: int, arr: Array, toward: String, amount: float, kind: String) -> void:
	var d: Dictionary = arr[pid]
	var before := majority(d)
	var have := float(d.get(toward, 0.0))
	if have >= 0.999:
		return
	var take := minf(amount, 1.0 - have)
	var others := 1.0 - have
	for k in d.keys():
		if k == toward:
			continue
		d[k] = float(d[k]) - take * float(d[k]) / others
		if float(d[k]) < MIN_SHARE:
			take += float(d[k])
			d.erase(k)
	d[toward] = minf(have + take, 1.0)
	var s := 0.0
	for k in d:
		s += float(d[k])
	if absf(s - 1.0) > 0.0001:
		for k in d:
			d[k] = float(d[k]) / s
	var after := majority(d)
	if after != before and before != "":
		changes.append({"pid": pid, "y": int(floor(sim.year)), "kind": kind, "from": before, "to": after})
		if changes.size() > CHANGES_MAX:
			changes.pop_front()
