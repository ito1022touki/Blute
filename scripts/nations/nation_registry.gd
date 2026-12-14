class_name NationRegistry
extends RefCounted
## Who owns which province. Nations can be created, split and emptied at runtime,
## so later stages can add civil wars and independence without changing this layer.

signal ownership_changed(province_ids: PackedInt32Array)
signal nation_created(nation_id: int)
signal nation_emptied(nation_id: int)


class Nation:
	extends RefCounted
	var id := 0
	var tag := ""
	var name := ""
	var color := Color.GRAY
	var province_count := 0

	func is_alive() -> bool:
		return province_count > 0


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
	ownership_changed.emit(province_ids)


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
