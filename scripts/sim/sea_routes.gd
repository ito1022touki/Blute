extends RefCounted
## Sea lanes for ships: a harbor point on the water for each coastal province and
## a water-only polyline between naval neighbours (built offline by
## tools/build_sea_routes.py). Ships are drawn on these so they never cross land.

const PATH := "res://data/map/sea_routes.json"

var harbors := {}   ## province id -> Vector2 (on water)
var routes := {}    ## Vector2i(min id, max id) -> PackedVector2Array (from min to max)
var loaded := false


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


func has_route(a: int, b: int) -> bool:
	return routes.has(Vector2i(mini(a, b), maxi(a, b)))


func harbor(pid: int, fallback: Vector2) -> Vector2:
	return harbors.get(pid, fallback)


## The polyline from a to b (in that direction), or an empty array.
func route(a: int, b: int) -> PackedVector2Array:
	var r: PackedVector2Array = routes.get(Vector2i(mini(a, b), maxi(a, b)), PackedVector2Array())
	if a > b and not r.is_empty():
		var rev := r.duplicate()
		rev.reverse()
		return rev
	return r


## Point at fraction t (0..1, by length) along the lane from a to b. The lane may
## run past the map edge (x < 0 or > width); callers wrap like other positions.
func point_on(a: int, b: int, t: float, fallback: Vector2) -> Vector2:
	var r: PackedVector2Array = routes.get(Vector2i(mini(a, b), maxi(a, b)), PackedVector2Array())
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
	var r: PackedVector2Array = routes.get(Vector2i(mini(a, b), maxi(a, b)), PackedVector2Array())
	if r.is_empty():
		return fallback
	return r[0] if a < b else r[r.size() - 1]
