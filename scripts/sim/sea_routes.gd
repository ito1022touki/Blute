extends RefCounted
## Sea lanes for ships: a harbor point on the water for each coastal province and
## a water-only polyline between naval neighbours (built offline by
## tools/build_sea_routes.py). Ships are drawn on these so they never cross land.

const PATH := "res://data/map/sea_routes.json"

var harbors := {}   ## province id -> Vector2 (on water)
var routes := {}    ## Vector2i(min id, max id) -> PackedVector2Array (from min to max)
var loaded := false
var river_links := {}  ## province id -> Array of province ids a ship reaches up or down a big river
var river_ports := {}  ## province id -> Vector2 on the river (inland river provinces)
var river_routes := {} ## Vector2i(min id, max id) -> PackedVector2Array along the river (kept apart from the water lanes)


func load_data() -> void:
	harbors.clear()
	routes.clear()
	loaded = false
	if not FileAccess.file_exists(PATH):
		return
	var d = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	if not (d is Dictionary):
		return
	var hs: Dictionary = d.get("harbors", {})
	for k in hs:
		harbors[int(k)] = Vector2(float(hs[k][0]), float(hs[k][1]))
	var rs: Dictionary = d.get("routes", {})
	for k in rs:
		var ab: PackedStringArray = String(k).split(",")
		var pts := PackedVector2Array()
		for p in rs[k]:
			pts.append(Vector2(float(p[0]), float(p[1])))
		routes[Vector2i(int(ab[0]), int(ab[1]))] = pts
	loaded = not routes.is_empty()


## Ships may also go along the big rivers (data/map/sea_zones.json, built by
## tools/build_sea_zones.py): the lane is the river's own line.
func add_river_lanes(lanes: Dictionary, ports: Dictionary) -> void:
	river_links.clear()
	river_routes.clear()
	river_ports = ports
	for k in lanes:
		var ab: PackedStringArray = String(k).split(",")
		var a := int(ab[0])
		var b := int(ab[1])
		var key := Vector2i(mini(a, b), maxi(a, b))
		if not routes.has(key):
			var pts := PackedVector2Array()
			for p in lanes[k]:
				pts.append(Vector2(float(p[0]), float(p[1])))
			if pts.size() < 2:
				continue
			river_routes[key] = pts
		if not river_links.has(a):
			river_links[a] = []
		if not river_links.has(b):
			river_links[b] = []
		if not (b in river_links[a]):
			river_links[a].append(b)
		if not (a in river_links[b]):
			river_links[b].append(a)


func is_river_link(a: int, b: int) -> bool:
	return b in river_links.get(a, [])


func has_route(a: int, b: int) -> bool:
	var key := Vector2i(mini(a, b), maxi(a, b))
	return routes.has(key) or river_routes.has(key)


func _lane(a: int, b: int) -> PackedVector2Array:
	var key := Vector2i(mini(a, b), maxi(a, b))
	var r = routes.get(key)
	if r == null:
		r = river_routes.get(key, PackedVector2Array())
	return r


func harbor(pid: int, fallback: Vector2) -> Vector2:
	if harbors.has(pid):
		return harbors[pid]
	return river_ports.get(pid, fallback)


## The polyline from a to b (in that direction), or an empty array.
func route(a: int, b: int) -> PackedVector2Array:
	var r: PackedVector2Array = _lane(a, b)
	if a > b and not r.is_empty():
		var rev := r.duplicate()
		rev.reverse()
		return rev
	return r


## Point at fraction t (0..1, by length) along the lane from a to b. The lane may
## run past the map edge (x < 0 or > width); callers wrap like other positions.
func point_on(a: int, b: int, t: float, fallback: Vector2) -> Vector2:
	var r: PackedVector2Array = _lane(a, b)
	if r.size() < 2:
		return fallback
	if a > b:
		t = 1.0 - t
	t = clampf(t, 0.0, 1.0)
	var total := 0.0
	for i in r.size() - 1:
		total += r[i].distance_to(r[i + 1])
	var want := total * t
	for i in r.size() - 1:
		var seg := r[i].distance_to(r[i + 1])
		if want <= seg or i == r.size() - 2:
			return r[i].lerp(r[i + 1], clampf(want / maxf(seg, 0.001), 0.0, 1.0))
		want -= seg
	return r[r.size() - 1]


## First point of the lane a->b (no copy), or fallback.
func lane_start(a: int, b: int, fallback: Vector2) -> Vector2:
	var r: PackedVector2Array = _lane(a, b)
	if r.is_empty():
		return fallback
	return r[0] if a < b else r[r.size() - 1]
