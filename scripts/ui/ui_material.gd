class_name UiMaterial
extends RefCounted
## The surfaces of the interface, as objects from an ancient desk instead of
## flat rectangles: a bronze strap for the top bar, a slate stele for the nation
## ledger, a leather folio for the province card, terracotta shards for tiles,
## papyrus for scrolls and a wax tablet for notes.
##
## Every surface is made at start-up from noise and simple geometry, so nothing
## is downloaded and nothing needs a licence. Ornaments (the Greek meander, the
## twisted guilloche) are drawn from their geometry after ancient models; both
## are motifs found on Greek vases and Roman mosaics and are in the public domain.

const SIZE := 160

static var _cache := {}


# ------------------------------------------------------------------ noise

static func _n(seed_v: int, freq: float, kind := FastNoiseLite.TYPE_SIMPLEX_SMOOTH, octaves := 3) -> FastNoiseLite:
	var f := FastNoiseLite.new()
	f.seed = seed_v
	f.frequency = freq
	f.noise_type = kind
	f.fractal_octaves = octaves
	return f


## Distance from (x, y) to the nearest edge of a w × h rectangle with rounded corners.
static func _edge(x: float, y: float, w: float, h: float, r: float) -> float:
	var dx := minf(x, w - 1.0 - x)
	var dy := minf(y, h - 1.0 - y)
	if dx < r and dy < r:
		return r - Vector2(r - dx, r - dy).length()
	return minf(dx, dy)


# ------------------------------------------------------------------ surfaces

## A surface as an image. kind: slate, leather, bronze, terracotta, papyrus, wax.
static func image(kind: String, w := SIZE, h := SIZE) -> Image:
	var key := "img|%s|%d|%d" % [kind, w, h]
	if _cache.has(key):
		return _cache[key]
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var grain := _n(kind.hash(), 0.45, FastNoiseLite.TYPE_VALUE, 1)
	var cloud := _n(kind.hash() + 7, 0.025)
	var cells := _n(kind.hash() + 13, 0.11, FastNoiseLite.TYPE_CELLULAR, 1)
	cells.cellular_return_type = FastNoiseLite.RETURN_DISTANCE
	var jag := _n(kind.hash() + 21, 0.18, FastNoiseLite.TYPE_SIMPLEX, 2)
	for y in h:
		for x in w:
			var c := Color.BLACK
			var a := 1.0
			var g := grain.get_noise_2d(x, y)
			var m := cloud.get_noise_2d(x, y)
			match kind:
				"slate":
					var e := _edge(x, y, w, h, 3.0)
					c = Color("262e2d")
					c = c.lightened(m * 0.045 + 0.03) if m > 0.0 else c.darkened(-m * 0.07)
					c = c.lightened(g * 0.03) if g > 0.0 else c.darkened(-g * 0.05)
					var vein := absf(jag.get_noise_2d(x * 0.4 + y * 0.25, y * 0.3))
					if vein < 0.025:
						c = c.lightened(0.07 * (1.0 - vein / 0.025))
					# chiselled bevel: light from the upper left
					if e < 1.0:
						c = Color("0d1010")
					elif e < 3.5:
						var lit := x < w - 4 and y < h - 4 and (minf(x, y) < 4.0)
						c = c.lightened(0.18) if lit else c.darkened(0.35)
					elif e < 5.0:
						c = c.darkened(0.12)
				"leather":
					var e := _edge(x, y, w, h, 10.0)
					if e < 0.0:
						a = 0.0
					c = Color("3e2119")
					var pore := cells.get_noise_2d(x, y)
					c = c.darkened(clampf(pore + 0.6, 0.0, 1.0) * 0.10)
					c = c.lightened(m * 0.08) if m > 0.0 else c.darkened(-m * 0.10)
					c = c.lightened(g * 0.03)
					c = c.darkened(clampf(1.0 - e / 18.0, 0.0, 1.0) * 0.45)
					# stitching, seven pixels in
					var inset := absf(e - 8.0)
					if inset < 1.1:
						var along := (x + y) if minf(x, w - 1 - x) < minf(y, h - 1 - y) else (x + y)
						var along2 := y if minf(x, w - 1 - x) < minf(y, h - 1 - y) else x
						if int(along2) % 9 < 5:
							c = Color("c9a46b").darkened(0.15 + g * 0.1)
						elif int(along2) % 9 == 6:
							c = Color("150a07")
						along = along
				"bronze":
					c = Color("3a2e21")
					var cell := cells.get_noise_2d(x, y)
					c = c.lightened(clampf(-cell, 0.0, 1.0) * 0.07)
					c = c.lightened(g * 0.03)
					if m > 0.4:
						c = c.lerp(Color("4d7663"), clampf((m - 0.4) * 1.6, 0.0, 0.3))
					if y < 2:
						c = Color("c49d60").lerp(c, 0.25 if y == 0 else 0.55)
					elif y > h - 3:
						c = Color("120d08")
				"terracotta":
					var e := _edge(x, y, w, h, 6.0) - (jag.get_noise_2d(x, y) + 1.0) * 1.6
					if e < 0.0:
						a = 0.0
					elif e < 1.0:
						a = e
					c = Color("5a3323")
					var dc := Vector2(x - w * 0.5, y - h * 0.5).length() / (w * 0.6)
					c = c.lightened(clampf(0.5 - dc, 0.0, 0.5) * 0.2)
					c = c.lightened(g * 0.06) if g > 0.0 else c.darkened(-g * 0.08)
					c = c.lightened(m * 0.05)
					if absf(e - 5.0) < 0.8:
						c = c.darkened(0.35)
					elif absf(e - 6.0) < 0.7:
						c = c.lightened(0.06)
				"papyrus":
					var e := _edge(x, y, w, h, 2.0) - (jag.get_noise_2d(x, y) + 1.0) * 2.0
					if e < 0.0:
						a = 0.0
					c = Color("e7d7ab")
					var fib := grain.get_noise_2d(x * 0.08, y * 1.6) * 0.07 + grain.get_noise_2d(x * 1.6 + 300, y * 0.08) * 0.035
					c = c.darkened(fib + 0.02) if fib > 0.0 else c.lightened(-fib * 0.5)
					c = c.darkened(clampf(m, 0.0, 1.0) * 0.06)
					c = c.lerp(Color("7d5a32"), clampf(1.0 - e / 14.0, 0.0, 1.0) * 0.75)
				"wax":
					var e := _edge(x, y, w, h, 4.0)
					if e < 7.0:
						c = Color("4b3424")
						c = c.lightened(grain.get_noise_2d(x * 0.15, y * 1.2) * 0.12)
						if e < 1.0:
							c = Color("1b120b")
						elif e > 6.0:
							c = Color("1a140f")
					else:
						c = Color("25211c")
						c = c.lightened(m * 0.05 + g * 0.015)
			c.a = a
			img.set_pixel(x, y, c)
	_cache[key] = img
	return img


static func texture(kind: String, w := SIZE, h := SIZE) -> Texture2D:
	var key := "tex|%s|%d|%d" % [kind, w, h]
	if not _cache.has(key):
		_cache[key] = ImageTexture.create_from_image(image(kind, w, h))
	return _cache[key]


## A nine-patch style for a surface. Corners keep their shape; the middle tiles.
static func style(kind: String, content := 12.0, margin := 16.0, modulate := Color.WHITE) -> StyleBoxTexture:
	var sb := StyleBoxTexture.new()
	sb.texture = texture(kind)
	sb.set_texture_margin_all(margin)
	sb.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_TILE_FIT
	sb.axis_stretch_vertical = StyleBoxTexture.AXIS_STRETCH_MODE_TILE_FIT
	sb.set_content_margin_all(content)
	sb.modulate_color = modulate
	return sb


# ------------------------------------------------------------------ ornaments (SVG)

static func _svg(key: String, svg: String, scale := 1.0) -> Texture2D:
	if _cache.has(key):
		return _cache[key]
	var img := Image.new()
	var t: Texture2D = null
	if img.load_svg_from_string(svg, scale) == OK:
		t = ImageTexture.create_from_image(img)
	_cache[key] = t
	return t


## One repeat of the Greek meander (running key), h pixels high. Tile it sideways.
static func meander(h: int, col: Color) -> Texture2D:
	var c := "#" + col.to_html(false)
	# a 12 × 12 unit cell: the line climbs, turns inward twice, and runs on along the base
	var path := "M0 11 H12 M1 11 V1 H11 V9 H4 V4 H8 V6"
	var svg := "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"12\" height=\"12\" viewBox=\"-0.5 -0.5 13 13\"><path d=\"%s\" fill=\"none\" stroke=\"%s\" stroke-width=\"1.5\" stroke-linecap=\"square\"/></svg>" % [path, c]
	return _svg("meander|%d|%s" % [h, c], svg, float(h) / 12.0)


## One twist of a guilloche (two braided bands), h pixels high.
static func guilloche(h: int, col: Color) -> Texture2D:
	var c := "#" + col.to_html(false)
	var svg := "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"16\" height=\"8\" viewBox=\"0 0 16 8\"><g fill=\"none\" stroke=\"%s\" stroke-width=\"1.3\"><path d=\"M0 6 C4 6 4 2 8 2 C12 2 12 6 16 6\"/><path d=\"M0 2 C4 2 4 6 8 6 C12 6 12 2 16 2\" opacity=\".7\"/></g><circle cx=\"4\" cy=\"4\" r=\".9\" fill=\"%s\"/><circle cx=\"12\" cy=\"4\" r=\".9\" fill=\"%s\"/></svg>" % [c, c, c]
	return _svg("guilloche|%d|%s" % [h, c], svg, float(h) / 8.0)


## A struck coin: dark field, raised rim, a ring of beads. Resources sit on these.
static func coin(px: int, metal := Color("b8925a"), field := Color("2c241b")) -> Texture2D:
	var m := "#" + metal.to_html(false)
	var hl := "#" + metal.lightened(0.35).to_html(false)
	var dk := "#" + metal.darkened(0.55).to_html(false)
	var f := "#" + field.to_html(false)
	var beads := ""
	for i in 24:
		var ang := TAU * i / 24.0
		beads += "<circle cx=\"%.2f\" cy=\"%.2f\" r=\"1.4\" fill=\"%s\"/>" % [32 + cos(ang) * 21.0, 32 + sin(ang) * 21.0, m]
	var svg := "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"64\" height=\"64\" viewBox=\"0 0 64 64\"><defs><radialGradient id=\"g\" cx=\"40%%\" cy=\"35%%\" r=\"70%%\"><stop offset=\"0\" stop-color=\"%s\"/><stop offset=\"1\" stop-color=\"%s\"/></radialGradient><linearGradient id=\"r\" x1=\"0\" y1=\"0\" x2=\"1\" y2=\"1\"><stop offset=\"0\" stop-color=\"%s\"/><stop offset=\".55\" stop-color=\"%s\"/><stop offset=\"1\" stop-color=\"%s\"/></linearGradient></defs><circle cx=\"32\" cy=\"33\" r=\"30\" fill=\"#000\" opacity=\".45\"/><circle cx=\"32\" cy=\"32\" r=\"30\" fill=\"url(#r)\"/><circle cx=\"32\" cy=\"32\" r=\"23.5\" fill=\"url(#g)\"/>%s</svg>" % [f.replace("#", "#"), "#" + field.darkened(0.45).to_html(false), hl, m, dk, beads]
	return _svg("coin|%d|%s|%s" % [px, m, f], svg, float(px) / 64.0)


## A round medallion button face (bronze), lit or not.
static func medallion(px: int, lit: bool) -> Texture2D:
	return coin(px, Color("d8b26a") if lit else Color("8f6f42"), Color("2a231b") if not lit else Color("3a2d1c"))
