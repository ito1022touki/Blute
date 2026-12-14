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


static var _white := {}


## The figure as a plain white shape, for the flash of a unit being struck.
## Made once per figure from the painting, at a small size.
static func silhouette(uid: String) -> Texture2D:
	if _white.has(uid):
		return _white[uid]
	var t := tex(uid)
	var out: Texture2D = null
	var img: Image = t.get_image() if t != null else null
	if img != null and not img.is_empty():
		img = img.duplicate()
		if img.is_compressed():
			img.decompress()
		img.convert(Image.FORMAT_RGBA8)
		var w := img.get_width()
		var h := img.get_height()
		if h > 128:
			img.resize(maxi(1, int(w * 128.0 / h)), 128, Image.INTERPOLATE_BILINEAR)
		for y in img.get_height():
			for x in img.get_width():
				var a := img.get_pixel(x, y).a
				img.set_pixel(x, y, Color(1, 1, 1, a))
		out = ImageTexture.create_from_image(img)
	_white[uid] = out
	return out
