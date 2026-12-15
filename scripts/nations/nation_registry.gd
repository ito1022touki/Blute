class_name NationRegistry
extends RefCounted
## Who owns which province. Nations can be created, split and emptied at runtime,
## so later stages can add civil wars and independence without changing this layer.

signal ownership_changed(province_ids: PackedInt32Array)

var owner_ver := 0       ## bumped whenever land changes owner (for caches)
signal nation_created(nation_id: int)
signal nation_emptied(nation_id: int)


class Nation:
	extends RefCounted
	var id := 0
	var tag := ""
	var name := ""
	var color := Color.GRAY
	var province_count := 0

	# --- simulation state (stage 2+) ---
	var name_en := ""
	var culture := "generic"
	var gov := ""                  ## ruling ideology key
	var previous_gov := ""
	var support := {}              ## ideology key -> percent (sums to 100)
	var capital := 0
	var stability := 55.0
	var discontent := 20.0         ## military discontent
	var war_exhaustion := 0.0
	var gold := 50.0
	var production := 0.0
	var manpower := 20.0
	var divisions := 0.0           ## modern armies (front mode)
	var techs := {}                ## tech id -> true
	var research_tech := ""
	var research_progress := 0.0
	var route_set := ""
	var route_node := ""
	var route_progress := 0
	var route_done: Array = []
	var derail_count := 0
	var derail_cooldown := 0
	var big_event_cooldown := 0
	var response_cooldown := 0
	var modifiers: Array = []      ## {id, name, turns (0 = permanent), stats}
	var claims := {}               ## nation id -> true
	var junta := false
	var exiled := false
	var parent := 0                ## nation this one split from
	var founded_turn := 0
	var cores_count := 0
	var stance := "balanced"       ## fronts: offensive / balanced / defensive
	var focus_target := 0          ## fronts: nation to push against
	var last := {}                 ## last turn's income figures for the UI
	var history: Array = []        ## short log of big events
	var ruler := {}                ## {name, ordinal, age, traits, since, seed} (see Rulers)
	var regnal := {}               ## ruler name -> times used, for "3세"

	func is_alive() -> bool:
		return province_count > 0

	const SAVE_FIELDS := ["id", "tag", "name", "name_en", "province_count", "culture", "gov", "previous_gov",
		"support", "capital", "stability", "discontent", "war_exhaustion", "gold", "production", "manpower",
		"divisions", "techs", "research_tech", "research_progress", "route_set", "route_node", "route_progress",
		"route_done", "derail_count", "derail_cooldown", "big_event_cooldown", "response_cooldown", "modifiers",
		"claims", "junta", "exiled", "parent", "founded_turn", "stance", "focus_target", "last", "history", "ruler", "regnal"]

	func to_dict() -> Dictionary:
		var d := {"color": color.to_html(false)}
		for f in SAVE_FIELDS:
			d[f] = get(f)
		return d

	func load_dict(d: Dictionary) -> void:
		for f in SAVE_FIELDS:
			if d.has(f):
				var v = d[f]
				var cur = get(f)
				if typeof(cur) == TYPE_INT:
					v = int(v)
				elif typeof(cur) == TYPE_FLOAT:
					v = float(v)
				set(f, v)
		color = Color.html(d.get("color", "888888"))
		# JSON turns int keys into strings
		var c := {}
		for k in claims:
			c[int(k)] = true
		claims = c
		for k in last:
			if typeof(last[k]) == TYPE_FLOAT and k == "battles":
				last[k] = int(last[k])
		for m in modifiers:
			m["turns"] = int(m.get("turns", 0))
		for h in history:
			h["turn"] = int(h["turn"])


## nation id -> Nation. Ids are never reused, so saved references stay valid.
var nations := {}
## Index = province id, value = owning nation id (0 = nobody).
var owner_of := PackedInt32Array()
var _next_id := 1


func setup(max_province_id: int) -> void:
	nations.clear()
	_next_id = 1
	owner_of = PackedInt32Array()
	owner_of.resize(max_province_id + 1)


func create_nation(tag: String, nation_name: String, color: Color) -> int:
	var n := Nation.new()
	n.id = _next_id
	_next_id += 1
	n.tag = tag
	n.name = nation_name
	n.color = color
	nations[n.id] = n
	nation_created.emit(n.id)
	return n.id


func get_nation(nation_id: int) -> Nation:
	return nations.get(nation_id)


func owner_nation(province_id: int) -> Nation:
	if province_id <= 0 or province_id >= owner_of.size():
		return null
	return nations.get(owner_of[province_id])


## Why the next transfer() happens ("peace", "capitulate", ...): read by
## probes that look at how land changes hands; cleared after each transfer.
var cause := ""


## Give provinces to a nation (0 = make them unowned).
func transfer(province_ids: PackedInt32Array, nation_id: int) -> void:
	var touched := {}
	for pid in province_ids:
		var old := owner_of[pid]
		if old == nation_id:
			continue
		if old != 0:
			nations[old].province_count -= 1
			touched[old] = true
		if nation_id != 0:
			nations[nation_id].province_count += 1
		owner_of[pid] = nation_id
	for old_id in touched:
		if not nations[old_id].is_alive():
			nation_emptied.emit(old_id)
	owner_ver += 1
	ownership_changed.emit(province_ids)
	cause = ""


## Create a new nation from part of an existing one (civil war, independence, ...).
func split_off(province_ids: PackedInt32Array, tag: String, nation_name: String, color: Color) -> int:
	var new_id := create_nation(tag, nation_name, color)
	transfer(province_ids, new_id)
	return new_id


func provinces_of(nation_id: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	for pid in owner_of.size():
		if owner_of[pid] == nation_id and nation_id != 0:
			out.append(pid)
	return out


func alive_count() -> int:
	var n := 0
	for nation in nations.values():
		if nation.is_alive():
			n += 1
	return n


## Load starting ownership from a scenario JSON (data/scenarios/*.json).
func load_scenario(path: String) -> Error:
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(data) != TYPE_DICTIONARY:
		push_error("NationRegistry: bad scenario %s" % path)
		return ERR_PARSE_ERROR
	for entry in data["nations"]:
		var nid := create_nation(entry["tag"], entry["name"], Color.html(entry["color"]))
		var ids := PackedInt32Array()
		for pid in entry["provinces"]:
			if int(pid) < owner_of.size():
				ids.append(int(pid))
		transfer(ids, nid)
	return OK


func to_dict() -> Dictionary:
	var list := []
	for n in nations.values():
		list.append(n.to_dict())
	return {"next_id": _next_id, "nations": list, "owner_of": Array(owner_of)}


func load_dict(d: Dictionary) -> void:
	nations.clear()
	for nd in d["nations"]:
		var n := Nation.new()
		n.load_dict(nd)
		nations[n.id] = n
	_next_id = int(d["next_id"])
	owner_of = PackedInt32Array(d["owner_of"])
	owner_ver += 1
	ownership_changed.emit(PackedInt32Array(range(owner_of.size())))
