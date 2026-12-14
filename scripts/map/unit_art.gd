class_name UnitArt
extends RefCounted
## Unit figures for the map: res://assets/units/<unit id>.png (alpha, cut from a
## green-screen sheet by tools/cut_units.py). A missing file falls back to the
## code-drawn soldiers, so new art can be dropped in one unit at a time.

static var _cache := {}


static func tex(uid: String) -> Texture2D:
	if _cache.has(uid):
		return _cache[uid]
	var path := "res://assets/units/%s.png" % uid
	var t: Texture2D = load(path) if ResourceLoader.exists(path) else MapSprites.soldiers()
	_cache[uid] = t
	return t
