class_name Rules
extends RefCounted
## Game content loaded from data/rules/*.json. Nothing here changes during play.

const DIR := "res://data/rules/"

var eras := {}
var transition := {}
var ideologies := {}
var terrain := {}
var buildings: Array = []
var building_index := {}       ## id -> bit index
var units: Array = []
var unit_index := {}           ## id -> index
var division := {}
var techs: Array = []
var tech_index := {}           ## id -> index
var routes := {}               ## set key -> {name, tier, nodes, by_id}
var events: Array = []
var responses := {}


static func read_json(path: String) -> Variant:
	var text := FileAccess.get_file_as_string(path)
	if text.is_empty():
		push_error("Rules: cannot read %s" % path)
		return null
	return JSON.parse_string(text)


func load_all() -> Error:
	var e = read_json(DIR + "eras.json")
	if e == null:
		return ERR_FILE_CANT_READ
	transition = e.get("transition", {})
	for k in e:
		if not k.begins_with("_") and k != "transition":
			eras[k] = e[k]
	ideologies = _strip(read_json(DIR + "ideologies.json"))
	terrain = _strip(read_json(DIR + "terrain.json"))
	buildings = read_json(DIR + "buildings.json")["list"]
	for i in buildings.size():
		building_index[buildings[i]["id"]] = i
	var u = read_json(DIR + "units.json")
	units = u["list"]
	division = u["divisions"]
	for i in units.size():
		unit_index[units[i]["id"]] = i
	var tj: Dictionary = read_json(DIR + "techs.json")
	techs = tj["list"]
	tech_cats = tj.get("categories", {})
	for i in techs.size():
		tech_index[techs[i]["id"]] = i
	var r: Dictionary = read_json(DIR + "routes.json")["sets"]
	# nation route sets live in their own file; one there replaces one of the same key
	if FileAccess.file_exists(DIR + "routes_nations.json"):
		var more = read_json(DIR + "routes_nations.json")
		if typeof(more) == TYPE_DICTIONARY:
			r.merge(more.get("sets", {}), true)
	for key in r:
		var s: Dictionary = r[key]
		var by_id := {}
		for node in s["nodes"]:
			by_id[node["id"]] = node
		s["by_id"] = by_id
		routes[key] = s
	events = read_json(DIR + "events.json")["list"]
	responses = _strip(read_json(DIR + "responses.json"))
	return OK


func _strip(d: Dictionary) -> Dictionary:
	var out := {}
	for k in d:
		if not str(k).begins_with("_"):
			out[k] = d[k]
	return out


func era_ideologies(era: String) -> Array:
	return eras[era]["ideologies"]


func ideology_name(key: String) -> String:
	return ideologies.get(key, {}).get("name", key)


func is_elective(key: String) -> bool:
	return ideologies.get(key, {}).get("kind", "") == "elective"


## The five kinds of knowledge: id -> {name, icon, color}.
var tech_cats := {}


func tech_cat(id: String) -> Dictionary:
	var c: String = tech(id).get("cat", "science")
	return tech_cats.get(c, {"name": "학문", "icon": "research", "color": "6fb1ff"})


func tech(id: String) -> Dictionary:
	return techs[tech_index[id]] if tech_index.has(id) else {}


func building(id: String) -> Dictionary:
	return buildings[building_index[id]] if building_index.has(id) else {}


func unit(id: String) -> Dictionary:
	return units[unit_index[id]] if unit_index.has(id) else {}


func route_node(set_key: String, node_id: String) -> Dictionary:
	if not routes.has(set_key):
		return {}
	return routes[set_key]["by_id"].get(node_id, {})
