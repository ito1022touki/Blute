extends RefCounted
## Big named seas (동해, 황해, 지중해 서부...) built offline by tools/build_sea_zones.py.
## Every coastal province's harbor lies in one sea; seas that touch are recorded.
## Reached as sim.sea_zones. control(z) says who holds the sea by the fleets in
## its harbors (cached for a day).

const PATH := "res://data/map/sea_zones.json"

var sim = null
var names := PackedStringArray()
var names_en := PackedStringArray()
var open_sea := PackedByteArray()
var cells := PackedInt32Array()       ## zone -> size in grid cells (how big a name it gets)
var labels := PackedVector2Array()     ## zone -> label point (map pixels)
var borders := PackedVector2Array()    ## pairs of points: segments between seas (for draw_multiline)
var _grid := PackedByteArray()         ## zone per grid cell, 255 = land
var _gw := 0
var _gh := 0
var _gc := 8
var _zone_of := {}                     ## pid -> zone
var _adj: Array = []                   ## zone -> Array[int]
var _harbors: Array = []               ## zone -> Array[int] pids
var river_lanes := {}                  ## "a,b" -> Array of [x, y] (raw, see sea_routes.gd)
var river_ports := {}                  ## pid -> Vector2 on the river
var loaded := false
var _ctl_day := -1
var _ctl: Array = []                   ## zone -> Dictionary nid -> share


func load_data() -> void:
	loaded = false
	if not FileAccess.file_exists(PATH):
		return
	var d = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	if not (d is Dictionary):
		return
	var zs: Array = d.get("zones", [])
	var n := zs.size()
	names.resize(n)
	names_en.resize(n)
	open_sea.resize(n)
	labels.resize(n)
	cells.resize(n)
	_adj.clear()
	_harbors.clear()
	for i in n:
		_adj.append([])
		_harbors.append([])
	for z in zs:
		var i := int(z["id"])
		names[i] = String(z["name"])
		names_en[i] = String(z.get("name_en", ""))
		open_sea[i] = 1 if bool(z.get("open", false)) else 0
		labels[i] = Vector2(float(z["label"][0]), float(z["label"][1]))
		cells[i] = int(z.get("cells", 0))
	for pair in d.get("adjacent", []):
		var a := int(pair[0])
		var b := int(pair[1])
		if a == b or a < 0 or b < 0 or a >= n or b >= n:
			continue
		if not (b in _adj[a]):
			_adj[a].append(b)
		if not (a in _adj[b]):
			_adj[b].append(a)
	_zone_of.clear()
	var hz: Dictionary = d.get("harbor_zone", {})
	for k in hz:
		var z := int(hz[k])
		if z >= 0 and z < n:
			_zone_of[int(k)] = z
			_harbors[z].append(int(k))
	borders = PackedVector2Array()
	for line in d.get("borders", []):
		for i in (line as Array).size() - 1:
			borders.append(Vector2(float(line[i][0]), float(line[i][1])))
			borders.append(Vector2(float(line[i + 1][0]), float(line[i + 1][1])))
	var g: Dictionary = d.get("grid", {})
	_gw = int(g.get("w", 0))
	_gh = int(g.get("h", 0))
	_gc = maxi(int(g.get("cell", 8)), 1)
	_grid = PackedByteArray()
	if _gw > 0 and _gh > 0:
		var raw := Marshalls.base64_to_raw(String(g.get("gzip_b64", "")))
		_grid = raw.decompress(_gw * _gh, FileAccess.COMPRESSION_GZIP)
		if _grid.size() != _gw * _gh:
			_grid = PackedByteArray()
	river_lanes = d.get("river_lanes", {})
	river_ports.clear()
	var rp: Dictionary = d.get("river_ports", {})
	for k in rp:
		river_ports[int(k)] = Vector2(float(rp[k][0]), float(rp[k][1]))
	_ctl_day = -1
	loaded = n > 0


func count() -> int:
	return names.size()


## The sea a province's harbor lies in, or -1 (inland or no harbor).
func zone_of(pid: int) -> int:
	return int(_zone_of.get(pid, -1))


## The sea at a map point (water only), or -1. Wraps east-west.
func zone_at(pos: Vector2) -> int:
	if _grid.is_empty():
		return -1
	var gx := posmod(int(floor(pos.x / _gc)), _gw)
	var gy := int(floor(pos.y / _gc))
	if gy < 0 or gy >= _gh:
		return -1
	var v := int(_grid[gy * _gw + gx])
	return -1 if v == 255 else v


func zone_name(z: int) -> String:
	return names[z] if z >= 0 and z < names.size() else ""


func zones_adjacent(z: int) -> Array:
	return _adj[z] if z >= 0 and z < _adj.size() else []


func harbors_in(z: int) -> Array:
	return _harbors[z] if z >= 0 and z < _harbors.size() else []


## Open ocean (storms), as opposed to an inner or coastal sea.
func is_open_sea(z: int) -> bool:
	return z >= 0 and z < open_sea.size() and open_sea[z] == 1


## Who holds the sea: nation id -> share 0..1 of the fleet strength in its
## harbors. Empty when no ships are there. Rebuilt at most once a day.
func control(z: int) -> Dictionary:
	if z < 0 or z >= names.size():
		return {}
	var day := _today()
	if day != _ctl_day or _ctl.size() != names.size():
		_rebuild(day)
	return _ctl[z]


func _today() -> int:
	if sim == null:
		return 0
	return int(sim.day) + int(sim.turn) * 1000000


func _rebuild(day: int) -> void:
	_ctl_day = day
	_ctl.clear()
	var power: Array = []
	for i in names.size():
		_ctl.append({})
		power.append({})
	if sim == null or sim.get("units") == null:
		return
	for u in sim.units:
		if not sim.military.is_naval(u):
			continue
		var z := zone_of(int(u["p"]))
		if z < 0:
			continue
		var def: Dictionary = sim.military.unit_def(u)
		var s := float(def.get("attack", 1.0)) + float(def.get("defense", 0.0))
		s = maxf(s, 1.0) * maxf(float(u.get("hp", 100.0)), 1.0) / 100.0
		if String(u.get("fm", "")) == "patrol":
			s *= 1.5     # a fleet on patrol holds its sea harder (fleets.gd)
		var nid := int(u["n"])
		power[z][nid] = float(power[z].get(nid, 0.0)) + s
	for z in names.size():
		var tot := 0.0
		for k in power[z]:
			tot += float(power[z][k])
		if tot <= 0.0:
			continue
		for k in power[z]:
			_ctl[z][k] = float(power[z][k]) / tot
