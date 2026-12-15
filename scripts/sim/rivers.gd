class_name Rivers
extends RefCounted
## The great rivers (data/map/rivers.json, made by tools/build_rivers.py).
## Static and read once: which neighbouring provinces a river runs between
## (an attack across it is harder) and which provinces lie on a river (a
## little more food). The map's river layer draws the same lines.

const PATH := "res://data/map/rivers.json"
const ATTACK_PENALTY := 0.25        ## attacker loses this share of strength across a river
const CIV_PENALTY := 8              ## the same in the unit-by-unit fight's points
const FOOD_BONUS := 0.10            ## extra food in a river province
const LABEL := "강 건너 공격: 불리"

static var _loaded := false
static var _edges := {}             ## a * 65536 + b (a < b) -> river index
static var _on_river := {}          ## province id -> river index (first river through it)
static var _list: Array = []


static func _load() -> void:
	if _loaded:
		return
	_loaded = true
	var text := FileAccess.get_file_as_string(PATH)
	var data = JSON.parse_string(text) if not text.is_empty() else null
	if typeof(data) != TYPE_DICTIONARY:
		push_warning("Rivers: cannot read %s" % PATH)
		return
	_list = data.get("rivers", [])
	for i in _list.size():
		var r: Dictionary = _list[i]
		for e in r.get("edges", []):
			var a := mini(int(e[0]), int(e[1]))
			var b := maxi(int(e[0]), int(e[1]))
			if not _edges.has(a * 65536 + b):
				_edges[a * 65536 + b] = i
		for p in r.get("provinces", []):
			if not _on_river.has(int(p)):
				_on_river[int(p)] = i


## Every river: {name, name_en, size ("big"/"small"), pts [[x, y]...] source to mouth, provinces, edges}.
static func all() -> Array:
	_load()
	return _list


## Does a river run between these two neighbouring provinces?
static func between(a: int, b: int) -> bool:
	if a <= 0 or b <= 0 or a == b:
		return false
	_load()
	return _edges.has(mini(a, b) * 65536 + maxi(a, b))


## The Korean name of the river between a and b, or "".
static func name_between(a: int, b: int) -> String:
	if not between(a, b):
		return ""
	return String(_list[int(_edges[mini(a, b) * 65536 + maxi(a, b)])]["name"])


static func on_river(pid: int) -> bool:
	_load()
	return _on_river.has(pid)


static func river_name(pid: int) -> String:
	_load()
	return String(_list[int(_on_river[pid])]["name"]) if _on_river.has(pid) else ""


static func edge_count() -> int:
	_load()
	return _edges.size()
