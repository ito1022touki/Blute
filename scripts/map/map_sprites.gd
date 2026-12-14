class_name MapSprites
extends RefCounted
## Small painted pieces for the map, built once from SVG: towns in four sizes
## (a few houses, a walled town, a city with a tower, a great city with a
## citadel), a pair of soldiers to stand beside an army's standard, and a
## galley. They are drawn in a raised three-quarter view with a lit front and a
## shaded side, so they read as little models on the terrain.
##
## Colours are neutral (plaster, terracotta, stone, bronze); the owner shows by
## the flag the layers draw beside them.

const PX := 96                           ## texture size; pieces are drawn smaller

const PLASTER := "#ead9b0"
const PLASTER_SH := "#a98f62"
const ROOF := "#b04a2e"
const ROOF_SH := "#6f2a1a"
const STONE := "#c7bba3"
const STONE_SH := "#7f7461"
const INK := "#24180f"

static var _cache := {}


## Roofs by region: 0 Mediterranean terracotta, 1 northern thatch and timber,
## 2 East Asian grey tile, 3 desert flat roofs.
const STYLES := [["#b04a2e", "#6f2a1a", "#8e5a2e", "#5a3519"], ["#a7833f", "#5e4620", "#7b5a2c", "#4a3418"],
	["#4f5a63", "#262d33", "#6a5a48", "#3a3027"], ["#d8c49a", "#8f7a52", "#c9b080", "#7d6a46"]]


static func town(tier: int, style := 0) -> Texture2D:
	var key := "town%d_%d" % [tier, style]
	if not _cache.has(key):
		_cache[key] = _tex(_town_svg(clampi(tier, 0, 3), clampi(style, 0, 3)))
	return _cache[key]


## Which roofs a town at this map position has.
static func style_at(pos: Vector2, map_w: float, map_h: float) -> int:
	var lon := pos.x / map_w * 360.0 - 180.0
	var lat := 84.0 - pos.y / map_h * 144.0
	if lon > 95.0:
		return 2
	if lat < 33.0 and lon > -18.0 and lon < 75.0:
		return 3
	if lat > 46.0 or (lon > 42.0 and lat > 38.0):
		return 1
	return 0


static func soldiers() -> Texture2D:
	if not _cache.has("soldiers"):
		_cache["soldiers"] = _tex(_soldiers_svg())
	return _cache["soldiers"]


static func galley() -> Texture2D:
	if not _cache.has("galley"):
		_cache["galley"] = _tex(_galley_svg())
	return _cache["galley"]


static func _tex(svg: String) -> Texture2D:
	var img := Image.new()
	img.load_svg_from_string(svg, 1.0)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


static func _wrap(body: String) -> String:
	return ("<svg xmlns='http://www.w3.org/2000/svg' width='%d' height='%d' viewBox='0 0 64 64'>" % [PX, PX]) + body + "</svg>"


static func _poly(pts: Array, fill: String, stroke := INK, sw := 0.7) -> String:
	var s := ""
	for p in pts:
		s += "%.2f,%.2f " % [p.x, p.y]
	return "<polygon points='%s' fill='%s' stroke='%s' stroke-width='%.2f' stroke-linejoin='round'/>" % [s, fill, stroke, sw]


## A house seen from the front-right: front wall, side wall, gable and roof slope.
static func _house(x: float, y: float, w: float, h: float, roof := ROOF, roof_sh := ROOF_SH) -> String:
	var d := w * 0.42          # depth going back to the right
	var up := w * 0.22         # ...and up
	var peak := w * 0.5
	var s := ""
	s += _poly([Vector2(x + w, y), Vector2(x + w + d, y - up), Vector2(x + w + d, y - h - up), Vector2(x + w, y - h)], PLASTER_SH)
	s += _poly([Vector2(x, y), Vector2(x + w, y), Vector2(x + w, y - h), Vector2(x, y - h)], PLASTER)
	# door
	s += "<rect x='%.2f' y='%.2f' width='%.2f' height='%.2f' fill='%s'/>" % [x + w * 0.38, y - h * 0.5, w * 0.24, h * 0.5, INK]
	s += _poly([Vector2(x, y - h), Vector2(x + w, y - h), Vector2(x + peak, y - h - peak * 0.9)], PLASTER)
	s += _poly([Vector2(x + peak, y - h - peak * 0.9), Vector2(x + w, y - h), Vector2(x + w + d, y - h - up),
		Vector2(x + peak + d, y - h - peak * 0.9 - up)], roof)
	s += "<line x1='%.2f' y1='%.2f' x2='%.2f' y2='%.2f' stroke='%s' stroke-width='0.9'/>" % [
		x + peak, y - h - peak * 0.9, x + peak + d, y - h - peak * 0.9 - up, roof_sh]
	return s


## A round tower with a cone roof.
static func _tower(cx: float, y: float, r: float, h: float, roof := ROOF) -> String:
	var s := ""
	s += "<rect x='%.2f' y='%.2f' width='%.2f' height='%.2f' fill='url(#stone)' stroke='%s' stroke-width='0.7'/>" % [cx - r, y - h, r * 2.0, h, INK]
	s += "<ellipse cx='%.2f' cy='%.2f' rx='%.2f' ry='%.2f' fill='%s' stroke='%s' stroke-width='0.6'/>" % [cx, y, r, r * 0.35, STONE_SH, INK]
	s += _poly([Vector2(cx - r * 1.25, y - h), Vector2(cx + r * 1.25, y - h), Vector2(cx, y - h - r * 2.6)], roof)
	s += _poly([Vector2(cx, y - h - r * 2.6), Vector2(cx + r * 1.25, y - h), Vector2(cx + r * 0.3, y - h)], ROOF_SH, INK, 0.4)
	s += "<rect x='%.2f' y='%.2f' width='%.2f' height='%.2f' fill='%s'/>" % [cx - r * 0.25, y - h * 0.62, r * 0.5, h * 0.22, INK]
	return s


## A stone wall running across the front, with battlements.
static func _wall(x0: float, x1: float, y: float, h: float) -> String:
	var s := ""
	s += _poly([Vector2(x1, y), Vector2(x1 + 5.0, y - 3.0), Vector2(x1 + 5.0, y - h - 3.0), Vector2(x1, y - h)], STONE_SH)
	s += _poly([Vector2(x0, y), Vector2(x1, y), Vector2(x1, y - h), Vector2(x0, y - h)], STONE)
	var n := int((x1 - x0) / 4.0)
	for i in n:
		if i % 2 == 0:
			var mx := x0 + float(i) * 4.0 + 0.5
			s += "<rect x='%.2f' y='%.2f' width='3' height='2.4' fill='%s' stroke='%s' stroke-width='0.5'/>" % [mx, y - h - 2.4, STONE, INK]
	# gate
	var gx := (x0 + x1) * 0.5
	s += "<path d='M%.2f %.2f v-%.2f a3 3 0 0 1 6 0 v%.2f z' fill='%s'/>" % [gx - 3.0, y, h * 0.55, h * 0.55, INK]
	return s


static func _town_svg(tier: int, style := 0) -> String:
	var rs: Array = STYLES[style]
	var defs := "<defs><linearGradient id='stone' x1='0' x2='1'><stop offset='0' stop-color='%s'/><stop offset='0.55' stop-color='%s'/><stop offset='1' stop-color='%s'/></linearGradient>" % [STONE, STONE, STONE_SH]
	defs += "<radialGradient id='sh'><stop offset='0' stop-color='#000' stop-opacity='0.55'/><stop offset='1' stop-color='#000' stop-opacity='0'/></radialGradient></defs>"
	var s := defs
	var rx: float = [14.0, 20.0, 25.0, 29.0][tier]
	s += "<ellipse cx='32' cy='55' rx='%.1f' ry='%.1f' fill='url(#sh)'/>" % [rx, rx * 0.3]
	match tier:
		0:
			s += _house(22, 54, 11, 8, rs[0], rs[1])
			s += _house(31, 57, 10, 7, rs[2], rs[3])
		1:
			s += _house(15, 52, 11, 9, rs[0], rs[1])
			s += _house(29, 50, 12, 11, rs[2], rs[3])
			s += _house(22, 58, 11, 8, rs[0], rs[1])
			s += _house(36, 58, 10, 7, rs[0], rs[1])
		2:
			s += _house(18, 47, 10, 9, rs[2], rs[3])
			s += _tower(38, 47, 4.5, 15, rs[0])
			s += _house(26, 50, 11, 10, rs[0], rs[1])
			s += _wall(10, 50, 59, 8)
		_:
			s += _tower(18, 44, 4.0, 14, rs[0])
			s += _tower(46, 44, 4.0, 14, rs[0])
			# a temple on a terrace in the middle
			s += _poly([Vector2(21, 44), Vector2(43, 44), Vector2(46, 41), Vector2(24, 41)], STONE_SH)
			s += "<rect x='21' y='36' width='22' height='8' fill='%s' stroke='%s' stroke-width='0.6'/>" % [PLASTER, INK]
			for i in 6:
				s += "<rect x='%.1f' y='36.5' width='1.4' height='7' fill='%s'/>" % [22.4 + float(i) * 3.8, PLASTER_SH]
			s += _poly([Vector2(19.5, 36), Vector2(44.5, 36), Vector2(32, 29)], rs[0])
			s += _house(13, 51, 10, 8, rs[0], rs[1])
			s += _house(38, 51, 10, 8, rs[2], rs[3])
			s += _wall(6, 54, 60, 9)
	return _wrap(s)


static func _soldier(x: float, y: float, s: float) -> String:
	var o := ""
	# legs, tunic, head with crested helmet, round shield, spear
	o += "<line x1='%.2f' y1='%.2f' x2='%.2f' y2='%.2f' stroke='%s' stroke-width='%.2f'/>" % [x + 5.0 * s, y - 34.0 * s, x + 5.0 * s, y + 1.0 * s, "#4a3420", 1.3 * s]
	o += _poly([Vector2(x + 4.3 * s, y - 34.0 * s), Vector2(x + 5.7 * s, y - 34.0 * s), Vector2(x + 5.0 * s, y - 38.0 * s)], "#d8d2c2", INK, 0.4)
	o += "<rect x='%.2f' y='%.2f' width='%.2f' height='%.2f' fill='%s'/>" % [x - 2.2 * s, y - 8.0 * s, 1.6 * s, 8.0 * s, INK]
	o += "<rect x='%.2f' y='%.2f' width='%.2f' height='%.2f' fill='%s'/>" % [x + 0.6 * s, y - 8.0 * s, 1.6 * s, 8.0 * s, INK]
	o += _poly([Vector2(x - 4.0 * s, y - 7.0 * s), Vector2(x + 4.0 * s, y - 7.0 * s), Vector2(x + 3.0 * s, y - 19.0 * s), Vector2(x - 3.0 * s, y - 19.0 * s)], "#9a3326", INK, 0.6)
	o += "<circle cx='%.2f' cy='%.2f' r='%.2f' fill='#d9b48a' stroke='%s' stroke-width='0.5'/>" % [x, y - 22.0 * s, 2.8 * s, INK]
	o += "<path d='M%.2f %.2f a3 3 0 0 1 %.2f 0 z' fill='#c49a3c' stroke='%s' stroke-width='0.5'/>" % [x - 3.0 * s, y - 22.5 * s, 6.0 * s, INK]
	o += "<path d='M%.2f %.2f q%.2f -%.2f %.2f 0' fill='none' stroke='#8a1d14' stroke-width='%.2f'/>" % [x - 3.5 * s, y - 25.0 * s, 3.5 * s, 5.0 * s, 7.0 * s, 1.4 * s]
	o += "<circle cx='%.2f' cy='%.2f' r='%.2f' fill='#c49a3c' stroke='%s' stroke-width='0.7'/>" % [x - 3.5 * s, y - 12.0 * s, 5.0 * s, INK]
	o += "<circle cx='%.2f' cy='%.2f' r='%.2f' fill='#e6c56a'/>" % [x - 3.5 * s, y - 12.0 * s, 1.4 * s]
	return o


static func _soldiers_svg() -> String:
	var s := "<defs><radialGradient id='sh'><stop offset='0' stop-color='#000' stop-opacity='0.5'/><stop offset='1' stop-color='#000' stop-opacity='0'/></radialGradient></defs>"
	s += "<ellipse cx='32' cy='57' rx='20' ry='5' fill='url(#sh)'/>"
	s += _soldier(24, 54, 1.0)
	s += _soldier(36, 57, 1.05)
	s += _soldier(46, 53, 0.95)
	return _wrap(s)


static func _galley_svg() -> String:
	var s := ""
	s += "<ellipse cx='32' cy='46' rx='24' ry='4' fill='#0b1f2e' opacity='0.45'/>"
	s += "<path d='M8 40 Q32 50 56 40 L52 36 L12 36 Z' fill='#6b4422' stroke='%s' stroke-width='0.8'/>" % INK
	s += "<path d='M12 36 L52 36' stroke='#c49a3c' stroke-width='1.2'/>"
	for i in 7:
		s += "<line x1='%d' y1='40' x2='%d' y2='47' stroke='%s' stroke-width='0.8'/>" % [16 + i * 5, 14 + i * 5, INK]
	s += "<line x1='32' y1='36' x2='32' y2='12' stroke='%s' stroke-width='1.4'/>" % INK
	s += "<path d='M21 15 Q32 13 43 15 L42 31 Q32 29 22 31 Z' fill='#ead9b0' stroke='%s' stroke-width='0.7'/>" % INK
	s += "<path d='M21 15 Q32 13 43 15' fill='none' stroke='#9a3326' stroke-width='2'/>"
	return _wrap(s)
