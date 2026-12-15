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
## Who came after whom (phase 4): {from, to, type, y, from_name, to_name}. Types:
## succession, split, union, dynasty, regime, restore, continue (the player went on
## as another nation of their people) and conquest, which is recorded but never
## makes the conqueror a successor.
var succession: Array = []
const SUCCESSION_TYPES := {"succession": "직접 계승", "split": "분열", "union": "통합", "dynasty": "왕조 교체",
	"regime": "정권 교체", "restore": "복원", "continue": "민족의 이어짐", "conquest": "정복·병합"}
## The people's own chronicle (phase 5): {y, k (kind), t (text)}, oldest first.
## Kept apart from the realm's short log, it follows the people through every
## nation it lives in, the fallen ones too.
var chronicle: Array = []
var _chron_keys := {}
var _gain := 0                        ## provinces where the player's people became the majority this decade
var _loss := 0
const CHRON_MAX := 3000
const CHRON_TAGS := ["war_declared", "collapse", "surrender", "capital_fall", "capture", "retake", "civil_war", "coup",
	"revolution", "union", "transform", "wonder", "wonder_lost", "ambition", "people_continue"]
const CHRON_KINDS := {"start": "시작", "war": "전쟁", "peace": "강화", "land": "땅", "fall": "무너짐", "succession": "계승",
	"ally": "동맹", "tech": "연구", "people": "사람", "summary": "모습", "politics": "정치", "wonder": "업적", "ambition": "염원"}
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
	succession.clear()
	chronicle.clear()
	_chron_keys.clear()
	aim_base = {}
	aims_done = []
	_gain = 0
	_loss = 0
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
	return {"era": era, "player": player_eth, "nations": ne, "prov_people": pp, "prov_culture": pc, "changes": changes, "succession": succession,
		"chronicle": chronicle, "aim_base": aim_base, "aims_done": aims_done}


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
	succession = d.get("succession", [])
	for r in succession:
		r["from"] = int(r["from"])
		r["to"] = int(r["to"])
		r["y"] = int(r["y"])
	aim_base = d.get("aim_base", {})
	if aim_base.has("homeland"):
		aim_base["homeland"] = (aim_base["homeland"] as Array).map(func(x): return int(x))
	aims_done = d.get("aims_done", [])
	chronicle = d.get("chronicle", [])
	_chron_keys.clear()
	for c in chronicle:
		c["y"] = int(c["y"])
		_chron_keys["%d|%s" % [int(c["y"]), String(c["t"])]] = true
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
	# a realm of several peoples: each people where it lived, not the same mix everywhere
	for n in sim.nations.nations.values():
		if n.is_alive() and (people_of_tag.get(n.tag, {}) as Dictionary).size() > 1:
			_localize(n.id)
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


## The peoples of a mixed realm placed by where they lived (the data's modern
## countries, or their coasts for seafaring peoples), keeping the realm's mix as
## a whole: weights, then a few rounds of fitting every people's total back to
## its share of the realm.
func _localize(nid: int) -> void:
	var n = sim.nations.get_nation(nid)
	var mix: Dictionary = people_of_tag.get(n.tag, {})
	var provs: Array = Array(sim.provinces_of(nid))
	if provs.size() < 2 or mix.size() < 2:
		return
	var rows := {}
	for pid in provs:
		var pr: Dictionary = sim.map.get_province(pid)
		var cc := String(pr.get("country", ""))
		var coast := bool(pr.get("coastal", false))
		var row := {}
		var sum := 0.0
		for k in mix:
			var x := get_eth(String(k))
			var m := 1.0
			if cc in x.get("countries", []):
				m = 6.0
			elif coast and cc in x.get("coast_countries", []):
				m = 3.0
			row[k] = float(mix[k]) * m
			sum += float(row[k])
		for k in row:
			row[k] = float(row[k]) / sum
		rows[pid] = row
	for _round_i in 6:
		for k in mix:
			var col := 0.0
			for pid in provs:
				col += float(rows[pid][k])
			var want := float(mix[k]) * provs.size()
			if col <= 0.0:
				continue
			var f := want / col
			for pid in provs:
				rows[pid][k] = float(rows[pid][k]) * f
		for pid in provs:
			var sum := 0.0
			for k in rows[pid]:
				sum += float(rows[pid][k])
			for k in rows[pid]:
				rows[pid][k] = float(rows[pid][k]) / sum
	for pid in provs:
		var row: Dictionary = rows[pid]
		var keep := {}
		var sum := 0.0
		for k in row:
			if float(row[k]) >= 0.02:
				keep[k] = float(row[k])
				sum += float(row[k])
		for k in keep:
			keep[k] = float(keep[k]) / sum
		prov_people[pid] = keep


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
	chronicle_decade()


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
	if after != before and before != "" and kind == "people":
		var pe := player_people()
		if pe != "":
			if after == pe:
				_gain += 1
			elif before == pe:
				_loss += 1
	if after != before and before != "":
		changes.append({"pid": pid, "y": int(floor(sim.year)), "kind": kind, "from": before, "to": after})
		if changes.size() > CHANGES_MAX:
			changes.pop_front()



# ------------------------------------------------------------------ succession (phase 4)

func type_name(t: String) -> String:
	return String(SUCCESSION_TYPES.get(t, t))


## Note that `to` came after `from` (the same id for a dynasty or regime change in
## place). The same tie in the same year is kept once.
func record(from_id: int, to_id: int, type: String) -> void:
	if sim == null or from_id <= 0 or to_id <= 0 or not SUCCESSION_TYPES.has(type):
		return
	var y := int(floor(sim.year))
	for r in succession:
		if int(r["from"]) == from_id and int(r["to"]) == to_id and String(r["type"]) == type and int(r["y"]) == y:
			return
	var a = sim.nations.get_nation(from_id)
	var b = sim.nations.get_nation(to_id)
	succession.append({"from": from_id, "to": to_id, "type": type, "y": y,
		"from_name": a.name if a != null else "", "to_name": b.name if b != null else ""})
	# a nation made in play keeps the people of the one it came from
	if type in ["split", "succession", "restore"] and not nation_eth.has(to_id):
		var e := of_nation(from_id)
		if e != "":
			nation_eth[to_id] = e
	_chron_succession(succession[-1])


## A dynasty or regime change in place: the record keeps the old and the new name.
func record_rename(nid: int, old_name: String, type: String) -> void:
	var before := succession.size()
	_hold_rename = true
	record(nid, nid, type)
	_hold_rename = false
	if succession.size() > before:
		succession[-1]["from_name"] = old_name
		_chron_succession(succession[-1])


## Ties that pass a people's story on (never conquest).
func successors_of(nid: int) -> Array:
	var out: Array = []
	for r in succession:
		if int(r["from"]) == nid and int(r["to"]) != nid and String(r["type"]) != "conquest" and not out.has(int(r["to"])):
			out.append(int(r["to"]))
	return out


## Where a player whose nation has fallen may go on, closest ties first:
## [[nation id, why], ...]. Only living nations, never the one that fell, never
## a nation tied only by conquest.
func candidates_for_player(old_id: int) -> Array:
	var out: Array = []
	var seen := {old_id: true}
	var people := player_people()
	var old = sim.nations.get_nation(old_id)
	var old_name: String = old.name if old != null else ""
	var add := func(nid: int, why: String):
		if seen.has(nid):
			return
		var n = sim.nations.get_nation(nid)
		if n == null or not n.is_alive() or n.exiled:
			return
		seen[nid] = true
		out.append([nid, why])
	# 1. what came straight out of the fallen nation
	for r in succession:
		if int(r["from"]) == old_id and String(r["type"]) != "conquest":
			add.call(int(r["to"]), "%s에서 %s" % [old_name, {"split": "갈라져 나온 나라", "union": "하나가 된 나라"}.get(String(r["type"]), "이어진 나라")])
	if people == "":
		return out
	# 2. the people's own nations, closest ties first
	var pname := eth_name(people)
	for rel in REL_ORDER:
		for r in related(people):
			if String(r["rel"]) != rel or int(r["nation"]) == 0:
				continue
			var why := "같은 %s의 나라" % pname if rel in ["core", "regime"] else ("%s 이어진 왕조" % Simulation.jo(pname, "와") if rel == "dynasty" else "%s 문화가 가까운 나라" % Simulation.jo(pname, "와"))
			add.call(int(r["nation"]), why)
	# 3. nations born in play of the same people
	for n in sim.nations.nations.values():
		if of_nation(n.id) == people:
			add.call(n.id, "같은 %s의 나라" % pname)
	return out


## Succession records about one nation, oldest first, as lines for the chronicle.
func lines_for(nid: int) -> Array:
	var out: Array = []
	for r in succession:
		if int(r["from"]) == nid or int(r["to"]) == nid:
			out.append(r)
	return out



# ------------------------------------------------------------------ the people's chronicle (phase 5)

var _hold_rename := false
var aim_base := {}                    ## the people's picture at the start, to measure the aims against
var aims_done: Array = []             ## aim ids fulfilled (once each, written in the chronicle)


func kind_name(k: String) -> String:
	return String(CHRON_KINDS.get(k, ""))


## Is this nation one of the player's people (or the one they play)?
func _ours(nid: int) -> bool:
	var pe := player_people()
	if pe == "" or sim == null:
		return false
	return nid == int(sim.player) or of_nation(nid) == pe


## One line in the people's chronicle; the same text in the same year is kept once.
func chron(k: String, text: String, y := -999999) -> void:
	if sim == null or player_people() == "" or text == "":
		return
	if y == -999999:
		y = int(floor(sim.year))
	var key := "%d|%s" % [y, text]
	if _chron_keys.has(key):
		return
	_chron_keys[key] = true
	chronicle.append({"y": y, "k": k, "t": text})
	if chronicle.size() > CHRON_MAX:
		var old: Dictionary = chronicle.pop_front()
		_chron_keys.erase("%d|%s" % [int(old["y"]), String(old["t"])])


## The game begins: where the people's story starts.
func chron_begin(nid: int) -> void:
	var pe := player_people()
	var n = sim.nations.get_nation(nid) if sim != null else null
	if pe == "" or n == null:
		return
	var land := 0
	for r in related(pe):
		var o = sim.nations.get_nation(int(r["nation"]))
		if o != null and o.is_alive():
			land += o.province_count
	aims_begin()
	chron("start", "%s의 이야기가 %s에서 시작됩니다. 같은 민족과 가까운 나라들의 땅은 %d곳입니다." % [eth_name(pe), n.name, land])


## A message about the world: kept if it is about the people's nations and matters.
func on_notify(text: String, kind: String, about: Array, tag: String) -> void:
	if player_people() == "" or sim == null:
		return
	var ours := false
	for a in about:
		if _ours(int(a)):
			ours = true
			break
	if not ours:
		return
	var k := ""
	if tag in ["collapse", "surrender"]:
		k = "fall"
	elif tag in ["capture", "retake", "capital_fall"]:
		k = "land"
	elif tag in ["civil_war", "coup", "revolution"]:
		k = "politics"
	elif tag in ["wonder", "wonder_lost"]:
		k = "wonder"
	elif tag == "ambition":
		k = "ambition"
	elif tag in ["union", "transform", "people_continue"]:
		k = "succession"
	elif tag == "war_declared" or kind == "war":
		k = "war"
	elif kind == "peace":
		k = "peace"
	elif kind == "diplomacy" and "동맹" in text:
		k = "ally"
	elif kind == "tech" and int(sim.player) in about:
		k = "tech"
	if k != "":
		chron(k, text)


func _chron_succession(r: Dictionary) -> void:
	if _hold_rename:
		return
	var f := int(r["from"])
	var t := int(r["to"])
	if not (_ours(f) or _ours(t)):
		return
	var a := String(r.get("from_name", ""))
	var b := String(r.get("to_name", ""))
	if f == t and a == b:
		return              # a change in place that left the name as it was
	var text := ""
	match String(r["type"]):
		"split": text = "%s에서 %s 갈라져 나왔습니다." % [a, Simulation.jo(b, "가")]
		"union": text = "%s %s 하나가 되었습니다." % [Simulation.jo(a, "와"), Simulation.jo(b, "가")]
		"restore": text = "%s 다시 일어섰습니다." % Simulation.jo(b, "가")
		"continue": text = "%s 무너진 뒤, %s의 이야기는 %s 이어 갑니다." % [Simulation.jo(a, "가"), eth_name(player_people()), Simulation.jo(b, "로")]
		"conquest": text = "%s %s에게 정복되었습니다." % [Simulation.jo(a, "가"), b]
		"dynasty", "regime": text = "%s %s 바뀌었습니다 (%s)." % [Simulation.jo(a, "가"), Simulation.jo(b, "로"), type_name(String(r["type"]))]
		_: text = "%s에서 %s 이어졌습니다." % [a, Simulation.jo(b, "로")]
	chron("fall" if String(r["type"]) == "conquest" else "succession", text, int(r["y"]))


## Where the people stand: their share of the world's people and their land.
func people_share(eth_id: String) -> Array:
	var total := 0.0
	var mine := 0.0
	var land := 0
	for pid in range(1, prov_people.size()):
		var p := maxf(float(sim.pop[pid]), 0.01) if pid < sim.pop.size() else 1.0
		var d: Dictionary = prov_people[pid]
		if d.is_empty():
			continue
		total += p
		mine += p * float(d.get(eth_id, 0.0))
		if majority(d) == eth_id:
			land += 1
	return [mine / total if total > 0.0 else 0.0, land]


## Every decade: majorities won and lost; every fifty years, a picture of the people.
func chronicle_decade() -> void:
	var pe := player_people()
	if pe == "" or sim == null:
		_gain = 0
		_loss = 0
		return
	var name := eth_name(pe)
	if _gain > 0:
		chron("people", "지난 10년 동안 %d곳에서 %s 다수가 되었습니다." % [_gain, Simulation.jo(name, "가")])
	if _loss > 0:
		chron("people", "지난 10년 동안 %d곳에서 %s 더는 다수가 아닙니다." % [_loss, Simulation.jo(name, "가")])
	_gain = 0
	_loss = 0
	_check_aims()
	var y := int(floor(sim.year))
	if posmod(y, 50) < 10:
		var sh := people_share(pe)
		var states := 0
		for n in sim.nations.nations.values():
			if n.is_alive() and of_nation(n.id) == pe:
				states += 1
		chron("summary", "%s: 나라 %d개, 다수로 사는 땅 %d곳, 세계 사람의 %.1f%%." % [name, states, int(sh[1]), float(sh[0]) * 100.0])


## A short history of the people for the end screen: the start, every hand-over
## of the story, falls of their nations, and the latest picture.
func history_summary(max_lines := 8) -> Array:
	var pick: Array = []
	var last_summary := {}
	for c in chronicle:
		var k := String(c["k"])
		if k in ["start", "succession"] or (k == "fall" and "무너졌" in String(c["t"])):
			pick.append(c)
		elif k == "summary":
			last_summary = c
	if pick.size() > max_lines - 1:
		pick = pick.slice(0, 1) + pick.slice(pick.size() - (max_lines - 2))
	if not last_summary.is_empty():
		pick.append(last_summary)
	var out: Array = []
	for c in pick:
		out.append("%s  %s" % [year_label(int(c["y"])), String(c["t"])])
	return out


static func year_label(y: int) -> String:
	return "기원전 %d년" % -y if y < 0 else "%d년" % y



# ------------------------------------------------------------------ the people's aims (phase 6)

## Six things a people hopes for over a long life, measured against where it
## stood at the start. Each is worth AIM_POINTS; the two a people holds dearest
## count half again. Shown in the goals tab and judged on the end screen,
## beside the realm's fame (the world ranking itself stays nation against nation).
const AIMS := {
	"homeland": {"name": "고향을 지키자", "icon": "walls",
		"desc": "처음에 민족이 다수로 살며 같은 민족의 나라가 다스리던 땅 가운데, 지금도 그런 곳의 비율"},
	"culture": {"name": "문화를 심자", "icon": "scroll",
		"desc": "민족의 나라가 다스리는 땅 가운데 그 나라의 문화가 자리 잡은 곳, 처음과 견주어"},
	"kin": {"name": "가까운 나라들의 번영", "icon": "alliance",
		"desc": "같은 민족과 가까운 나라들이 가진 땅, 처음과 견주어"},
	"lineage": {"name": "이름을 잇자", "icon": "laurel",
		"desc": "같은 민족의 나라가 살아 있는가, 그리고 이야기를 몇 번 이어 갔는가"},
	"exchange": {"name": "이웃과 오가자", "icon": "diplomacy",
		"desc": "지금 함께하는 동맹국, 최근 100년 사이의 동맹과 강화, 민족의 나라 안에 함께 사는 다른 민족"},
	"legacy": {"name": "오래 남는 흔적", "icon": "population",
		"desc": "세계 사람 가운데 이 민족이 차지하는 비율, 처음과 견주어"},
}
const AIM_ORDER := ["homeland", "culture", "kin", "lineage", "exchange", "legacy"]
const AIM_POINTS := 40.0
## What each people holds dearest (counts x1.5).
const AIM_FOCUS := {
	"yemaek": ["homeland", "lineage"], "han_people": ["homeland", "exchange"], "wa": ["homeland", "culture"],
	"huaxia": ["culture", "legacy"], "baiyue": ["homeland", "exchange"], "southwest_yi": ["homeland", "lineage"],
	"xiongnu": ["kin", "legacy"], "saka": ["kin", "exchange"], "iranian": ["culture", "lineage"],
	"caucasian": ["homeland", "exchange"], "hellene": ["culture", "exchange"], "latin": ["culture", "legacy"],
	"phoenician": ["exchange", "legacy"], "berber": ["homeland", "kin"], "nile": ["lineage", "homeland"],
	"arab": ["exchange", "kin"], "celt": ["homeland", "kin"], "german": ["kin", "legacy"],
	"thraco_illyrian": ["homeland", "kin"], "iberian_lusitanian": ["homeland", "lineage"],
	"indo_aryan": ["culture", "lineage"], "dravidian": ["exchange", "culture"], "maya": ["culture", "lineage"],
	"zapotec": ["homeland", "culture"], "andean": ["homeland", "legacy"],
}
## Calibrated on 1,000-year AI runs of 12 peoples: holding on as at the start
## lands near 0.55 (이어진 민족); only a people that clearly grew reaches the top.
const AIM_GRADES := [[0.85, "민족의 황금기"], [0.68, "번영한 민족"], [0.45, "이어진 민족"], [0.25, "흔들린 민족"], [0.0, "잊혀 가는 민족"]]


func aim_focus(eth_id: String) -> Array:
	return AIM_FOCUS.get(eth_id, ["homeland", "lineage"])


## Nations whose land counts as the people's own: its nations, and the core and
## regime nations of its data.
func _people_nations(eth_id: String) -> Dictionary:
	var out := {}
	for r in related(eth_id):
		if String(r["rel"]) in ["core", "regime"] and int(r["nation"]) != 0:
			out[int(r["nation"])] = true
	for n in sim.nations.nations.values():
		if of_nation(n.id) == eth_id:
			out[n.id] = true
	return out


## Nations of the people and those near it (kin, dynasty ties too).
func _kin_nations(eth_id: String) -> Dictionary:
	var out := _people_nations(eth_id)
	for r in related(eth_id):
		if int(r["nation"]) != 0:
			out[int(r["nation"])] = true
	return out


func _land_of(ids: Dictionary) -> int:
	var c := 0
	for nid in ids:
		var n = sim.nations.get_nation(int(nid))
		if n != null and n.is_alive():
			c += n.province_count
	return c


func _culture_held(ids: Dictionary) -> int:
	var c := 0
	for pid in range(1, mini(prov_culture.size(), sim.nations.owner_of.size())):
		var o := int(sim.nations.owner_of[pid])
		if o == 0 or not ids.has(o):
			continue
		var d: Dictionary = prov_culture[pid]
		if not d.is_empty() and majority(d) == _culture_key(sim.nations.get_nation(o)):
			c += 1
	return c


## The picture at the start (or, for a save from before the aims, at loading).
func aims_begin() -> void:
	var pe := player_people()
	if pe == "" or sim == null or prov_people.is_empty():
		return
	var own := _people_nations(pe)
	var home: Array = []
	for pid in range(1, prov_people.size()):
		if majority(prov_people[pid]) == pe and own.has(int(sim.nations.owner_of[pid])):
			home.append(pid)      # the people's land that its own nations hold
	aim_base = {"eth": pe, "homeland": home, "culture": _culture_held(own), "kin": _land_of(_kin_nations(pe)),
		"share": float(people_share(pe)[0])}
	aim_base["exchange_v"] = float(_exchange(pe, own)[0])


## Growth against the start, as 0..1: the same as the start is half way, half
## again as much is full, half as much or less is nothing.
static func _grow(now: float, base: float) -> float:
	if base <= 0.0:
		return 1.0 if now > 0.0 else 0.0
	return clampf(now / base - 0.5, 0.0, 1.0)


## Each aim as {id, name, desc, value 0..1, detail, points, max, focus}.
func aims() -> Array:
	var pe := player_people()
	if pe == "" or sim == null:
		return []
	if aim_base.is_empty() or String(aim_base.get("eth", "")) != pe:
		aims_begin()
	if aim_base.is_empty():
		return []
	var own := _people_nations(pe)
	var focus := aim_focus(pe)
	var out: Array = []
	for id in AIM_ORDER:
		var v := 0.0
		var detail := ""
		match id:
			"homeland":
				var home: Array = aim_base.get("homeland", [])
				var kept := 0
				for pid in home:
					var o := int(sim.nations.owner_of[int(pid)])
					if own.has(o) and (sim.controller.is_empty() or int(sim.controller[int(pid)]) == o):
						kept += 1
				v = float(kept) / float(home.size()) if not home.is_empty() else 0.0
				detail = "고향 %d곳 가운데 %d곳" % [home.size(), kept]
			"culture":
				var now := _culture_held(own)
				v = _grow(float(now), float(aim_base.get("culture", 0)))
				detail = "%d곳 (처음 %d곳)" % [now, int(aim_base.get("culture", 0))]
			"kin":
				var now := _land_of(_kin_nations(pe))
				v = _grow(float(now), float(aim_base.get("kin", 0)))
				detail = "땅 %d곳 (처음 %d곳)" % [now, int(aim_base.get("kin", 0))]
			"lineage":
				var alive := 0
				for nid in own:
					var n = sim.nations.get_nation(int(nid))
					if n != null and n.is_alive():
						alive += 1
				var hand := 0
				for r in succession:
					if String(r["type"]) in ["continue", "restore", "split", "dynasty", "regime", "union", "succession"] and (_ours(int(r["from"])) or _ours(int(r["to"]))):
						hand += 1
				v = clampf((0.7 if alive > 0 else 0.0) + 0.1 * float(hand), 0.0, 1.0)
				detail = "살아 있는 나라 %d개, 이어 간 일 %d번" % [alive, hand]
			"exchange":
				var ex := _exchange(pe, own)
				v = float(ex[0])
				detail = String(ex[1])
			"legacy":
				var sh := float(people_share(pe)[0])
				v = _grow(sh, float(aim_base.get("share", 0.0)))
				detail = "세계 사람의 %.1f%% (처음 %.1f%%)" % [sh * 100.0, float(aim_base.get("share", 0.0)) * 100.0]
		var mx := AIM_POINTS * (1.5 if id in focus else 1.0)
		out.append({"id": id, "name": AIMS[id]["name"], "desc": AIMS[id]["desc"], "icon": AIMS[id]["icon"],
			"value": v, "start": aim_start(id), "detail": detail, "points": round(v * mx), "max": mx, "focus": id in focus})
	return out


## The exchange aim as [value, detail]. It measures what holds now, so it can be
## lost again: allies today, deals of the last hundred years, other peoples
## living in the people's realms.
func _exchange(pe: String, own: Dictionary) -> Array:
	var deals := 0
	for c in chronicle:
		if String(c["k"]) in ["ally", "peace"] and float(c["y"]) >= sim.year - 100.0:
			deals += 1
	var others := {}
	var partners := {}
	for nid in own:
		var n = sim.nations.get_nation(int(nid))
		if n == null or not n.is_alive():
			continue
		for kv in composition(n.id):
			if String(kv[0]) != pe and float(kv[1]) >= 0.05:
				others[String(kv[0])] = true
		for al in sim.diplomacy.allies_of(n.id):
			if not own.has(int(al)):
				partners[int(al)] = true
	var v := clampf(0.2 * float(mini(partners.size(), 3)) + 0.05 * float(mini(deals, 4)) + 0.1 * float(mini(others.size(), 2)), 0.0, 1.0)
	return [v, "동맹국 %d, 최근 100년 동맹과 강화 %d번, 함께 사는 민족 %d" % [partners.size(), deals, others.size()]]


## Where an aim stood at the start, to show whether it rose or fell.
func aim_start(id: String) -> float:
	match id:
		"homeland":
			return 1.0
		"lineage":
			return 0.7
		"exchange":
			return float(aim_base.get("exchange_v", -1.0))
	return 0.5


## [points, max, grade name]
func aims_total(list_: Array = []) -> Array:
	if list_.is_empty():
		list_ = aims()
	var pts := 0.0
	var mx := 0.0
	for a in list_:
		pts += float(a["points"])
		mx += float(a["max"])
	var frac := pts / mx if mx > 0.0 else 0.0
	var grade := ""
	for g in AIM_GRADES:
		if frac >= float(g[0]):
			grade = String(g[1])
			break
	return [pts, mx, grade]


## An aim reached in full is written in the chronicle, once.
func _check_aims() -> void:
	if aim_base.is_empty():
		return
	for a in aims():
		if float(a["value"]) >= 0.999 and not aims_done.has(a["id"]):
			aims_done.append(a["id"])
			chron("ambition", "%s의 염원을 이루었습니다: %s." % [eth_name(player_people()), String(a["name"])])
