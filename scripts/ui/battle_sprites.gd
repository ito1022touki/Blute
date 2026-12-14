class_name BattleSprites
extends RefCounted
## Little painted soldiers for the tactical battlefield, one figure per texture.
## Each kind comes in two layers: the figure itself (skin, bronze, wood, horse)
## and its colours (tunic, shield, cloak, howdah) in white and grey, which the
## field tints with the nation's colour. The figures stand in the same raised
## three-quarter view as the towns and armies on the campaign map.

const INK := "#24180f"
const SKIN := "#d9b48a"
const BRONZE := "#c49a3c"
const BRONZE_SH := "#7d5e1f"
const WOOD := "#6b4422"
const HORSE := "#7a5232"
const HORSE_SH := "#4a2f1b"
const IRON := "#9aa0a2"
const WHITE := "#f4f1ea"
const SHADE := "#b9b4aa"

## Texture size per kind (pixels) and the size the field draws a figure at.
const KINDS := {
	"spear": [Vector2(32, 48), Vector2(18, 27)],
	"sword": [Vector2(32, 48), Vector2(18, 27)],
	"levy": [Vector2(32, 48), Vector2(16, 25)],
	"bow": [Vector2(32, 48), Vector2(17, 26)],
	"sling": [Vector2(32, 48), Vector2(17, 26)],
	"horse": [Vector2(48, 44), Vector2(33, 30)],
	"light_horse": [Vector2(48, 44), Vector2(31, 28)],
	"horse_bow": [Vector2(48, 44), Vector2(31, 28)],
	"chariot": [Vector2(60, 44), Vector2(46, 34)],
	"elephant": [Vector2(64, 60), Vector2(54, 50)],
	"siege": [Vector2(52, 44), Vector2(44, 37)],
}

## Unit type -> figure kind.
const OF_TYPE := {"spearman": "spear", "swordsman": "sword", "levy": "levy", "archer": "bow", "slinger": "sling",
	"cavalry": "horse", "light_cav": "light_horse", "horse_archer": "horse_bow", "chariot": "chariot",
	"elephant": "elephant", "siege": "siege"}

## Figures in a block at full strength.
const FULL := {"spear": 18, "sword": 18, "levy": 21, "bow": 15, "sling": 15, "horse": 9, "light_horse": 9,
	"horse_bow": 9, "chariot": 4, "elephant": 3, "siege": 3}

static var _cache := {}


static func kind_of(unit_type: String) -> String:
	return String(OF_TYPE.get(unit_type, "spear"))


static func draw_size(kind: String) -> Vector2:
	return KINDS.get(kind, KINDS["spear"])[1] * 1.12


## [figure, colours] textures for a kind.
static func layers(kind: String) -> Array:
	if not _cache.has(kind):
		var sz: Vector2 = KINDS.get(kind, KINDS["spear"])[0]
		var parts: Array = _svg(kind)
		_cache[kind] = [_tex(parts[0], sz), _tex(parts[1], sz)]
	return _cache[kind]


static func _tex(body: String, sz: Vector2) -> Texture2D:
	var svg := "<svg xmlns='http://www.w3.org/2000/svg' width='%d' height='%d' viewBox='0 0 %d %d'>%s</svg>" % [sz.x * 2, sz.y * 2, sz.x, sz.y, body]
	var img := Image.new()
	if img.load_svg_from_string(svg, 1.0) != OK:
		return null
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


static func _poly(pts: Array, fill: String, stroke := INK, sw := 0.6) -> String:
	var s := ""
	for p in pts:
		s += "%.2f,%.2f " % [p.x, p.y]
	return "<polygon points='%s' fill='%s' stroke='%s' stroke-width='%.2f' stroke-linejoin='round'/>" % [s, fill, stroke, sw]


static func _line(a: Vector2, b: Vector2, col: String, w: float) -> String:
	return "<line x1='%.2f' y1='%.2f' x2='%.2f' y2='%.2f' stroke='%s' stroke-width='%.2f' stroke-linecap='round'/>" % [a.x, a.y, b.x, b.y, col, w]


static func _circle(c: Vector2, r: float, fill: String, stroke := INK, sw := 0.5) -> String:
	return "<circle cx='%.2f' cy='%.2f' r='%.2f' fill='%s' stroke='%s' stroke-width='%.2f'/>" % [c.x, c.y, r, fill, stroke, sw]


static func _ellipse(c: Vector2, rx: float, ry: float, fill: String, stroke := INK, sw := 0.5) -> String:
	return "<ellipse cx='%.2f' cy='%.2f' rx='%.2f' ry='%.2f' fill='%s' stroke='%s' stroke-width='%.2f'/>" % [c.x, c.y, rx, ry, fill, stroke, sw]


## A man on foot at x (centre), standing on y. Returns [figure, colours].
static func _man(x: float, y: float, helmet: bool, crest: bool) -> Array:
	var f := ""
	var t := ""
	# legs
	f += "<rect x='%.2f' y='%.2f' width='2.2' height='9' fill='%s'/>" % [x - 3.2, y - 9.0, INK]
	f += "<rect x='%.2f' y='%.2f' width='2.2' height='9' fill='%s'/>" % [x + 1.0, y - 9.0, INK]
	# tunic, lit on the left
	t += _poly([Vector2(x - 5.0, y - 8.0), Vector2(x + 5.0, y - 8.0), Vector2(x + 4.0, y - 22.0), Vector2(x - 4.0, y - 22.0)], WHITE)
	t += _poly([Vector2(x + 1.5, y - 8.0), Vector2(x + 5.0, y - 8.0), Vector2(x + 4.0, y - 22.0), Vector2(x + 1.0, y - 22.0)], SHADE, INK, 0.0)
	# belt
	f += "<rect x='%.2f' y='%.2f' width='9' height='1.4' fill='%s'/>" % [x - 4.5, y - 14.0, WOOD]
	# head
	f += _circle(Vector2(x, y - 26.0), 3.6, SKIN)
	if helmet:
		f += "<path d='M%.2f %.2f a3.8 3.8 0 0 1 7.6 0 z' fill='%s' stroke='%s' stroke-width='0.5'/>" % [x - 3.8, y - 26.4, BRONZE, INK]
		if crest:
			f += "<path d='M%.2f %.2f q3.8 -5 7.6 0' fill='none' stroke='#8a1d14' stroke-width='1.6'/>" % [x - 3.8, y - 29.0]
	return [f, t]


static func _svg(kind: String) -> Array:
	var f := ""
	var t := ""
	var shadow := "<ellipse cx='%.2f' cy='%.2f' rx='%.2f' ry='%.2f' fill='#000' opacity='0.28'/>"
	match kind:
		"spear", "sword", "levy", "bow", "sling":
			f += shadow % [16.0, 45.0, 8.0, 2.4]
			var m := _man(16.0, 45.0, kind != "levy", kind == "sword")
			if kind == "spear":
				f += _line(Vector2(22.0, 46.0), Vector2(22.0, 4.0), WOOD, 1.3)
				f += _poly([Vector2(21.0, 5.0), Vector2(23.0, 5.0), Vector2(22.0, 0.5)], IRON, INK, 0.4)
			f += m[0]
			t += m[1]
			match kind:
				"spear":
					t += _circle(Vector2(11.0, 32.0), 6.2, WHITE, INK, 0.7)
					t += _circle(Vector2(11.0, 32.0), 2.0, SHADE, INK, 0.0)
					f += _circle(Vector2(11.0, 32.0), 1.0, BRONZE, INK, 0.3)
				"sword":
					t += "<rect x='5.5' y='24' width='9' height='15' rx='2' fill='%s' stroke='%s' stroke-width='0.7'/>" % [WHITE, INK]
					t += "<rect x='9.5' y='24' width='1.2' height='15' fill='%s'/>" % SHADE
					f += _circle(Vector2(10.1, 31.5), 1.4, BRONZE, INK, 0.3)
					f += _line(Vector2(21.0, 34.0), Vector2(26.0, 27.0), IRON, 1.4)
				"levy":
					f += _line(Vector2(21.0, 44.0), Vector2(23.0, 12.0), WOOD, 1.4)
					f += _line(Vector2(21.0, 13.0), Vector2(25.0, 11.0), IRON, 1.0)
				"bow":
					f += "<path d='M23 14 Q30 27 23 40' fill='none' stroke='%s' stroke-width='1.4'/>" % WOOD
					f += _line(Vector2(23.0, 14.0), Vector2(23.0, 40.0), "#e8dcc0", 0.4)
					f += "<rect x='8' y='20' width='3' height='10' fill='%s' stroke='%s' stroke-width='0.4'/>" % [WOOD, INK]
				"sling":
					f += "<path d='M20 24 Q26 8 30 14' fill='none' stroke='%s' stroke-width='0.9'/>" % WOOD
					f += _circle(Vector2(30.0, 14.0), 1.4, "#8c8478", INK, 0.3)
		"horse", "light_horse", "horse_bow":
			f += shadow % [24.0, 41.0, 17.0, 2.8]
			var dark := HORSE if kind == "horse" else "#9a6c42"
			# legs
			for lx in [10.0, 15.0, 31.0, 36.0]:
				f += "<rect x='%.2f' y='30' width='2.4' height='11' fill='%s'/>" % [lx, HORSE_SH]
			# body, neck, head
			f += _ellipse(Vector2(23.0, 27.0), 15.0, 6.5, dark)
			f += _poly([Vector2(33.0, 24.0), Vector2(38.0, 13.0), Vector2(43.0, 13.0), Vector2(45.0, 17.0), Vector2(40.0, 19.0), Vector2(37.0, 28.0)], dark)
			f += _line(Vector2(9.0, 25.0), Vector2(4.0, 33.0), HORSE_SH, 2.0)
			# rider
			t += _poly([Vector2(18.0, 24.0), Vector2(28.0, 24.0), Vector2(27.0, 11.0), Vector2(19.0, 11.0)], WHITE)
			t += _poly([Vector2(23.5, 24.0), Vector2(28.0, 24.0), Vector2(27.0, 11.0), Vector2(23.5, 11.0)], SHADE, INK, 0.0)
			# saddle cloth
			t += _poly([Vector2(14.0, 22.0), Vector2(31.0, 22.0), Vector2(30.0, 31.0), Vector2(15.0, 31.0)], WHITE)
			f += _circle(Vector2(23.0, 7.5), 3.4, SKIN)
			if kind == "horse":
				f += "<path d='M19.4 7.2 a3.6 3.6 0 0 1 7.2 0 z' fill='%s' stroke='%s' stroke-width='0.5'/>" % [BRONZE, INK]
				f += _line(Vector2(16.0, 22.0), Vector2(44.0, 3.0), WOOD, 1.3)
				f += _poly([Vector2(42.5, 3.0), Vector2(45.5, 2.5), Vector2(44.5, 5.0)], IRON, INK, 0.4)
			elif kind == "light_horse":
				f += _line(Vector2(30.0, 18.0), Vector2(36.0, 4.0), WOOD, 1.0)
				f += _line(Vector2(32.0, 18.0), Vector2(39.0, 6.0), WOOD, 1.0)
			else:
				f += "<path d='M30 6 Q38 15 30 24' fill='none' stroke='%s' stroke-width='1.3'/>" % WOOD
		"chariot":
			f += shadow % [30.0, 41.0, 26.0, 3.0]
			for hx in [32.0, 44.0]:
				for lx in [hx - 7.0, hx - 3.0, hx + 3.0]:
					f += "<rect x='%.2f' y='28' width='2' height='11' fill='%s'/>" % [lx, HORSE_SH]
				f += _ellipse(Vector2(hx, 26.0), 8.0, 4.5, HORSE)
				f += _poly([Vector2(hx + 5.0, 24.0), Vector2(hx + 8.0, 15.0), Vector2(hx + 11.5, 16.0), Vector2(hx + 9.0, 27.0)], HORSE)
			f += _line(Vector2(20.0, 30.0), Vector2(32.0, 26.0), WOOD, 1.4)
			f += _circle(Vector2(13.0, 34.0), 6.5, "none", WOOD, 1.6)
			f += _line(Vector2(13.0, 27.5), Vector2(13.0, 40.5), WOOD, 0.8)
			f += _line(Vector2(6.5, 34.0), Vector2(19.5, 34.0), WOOD, 0.8)
			t += _poly([Vector2(6.0, 33.0), Vector2(21.0, 33.0), Vector2(20.0, 21.0), Vector2(7.0, 21.0)], WHITE)
			f += _circle(Vector2(13.0, 13.0), 3.2, SKIN)
			f += "<path d='M9.8 12.7 a3.2 3.2 0 0 1 6.4 0 z' fill='%s' stroke='%s' stroke-width='0.5'/>" % [BRONZE, INK]
			t += _poly([Vector2(9.0, 21.0), Vector2(17.0, 21.0), Vector2(16.0, 16.0), Vector2(10.0, 16.0)], SHADE)
		"elephant":
			f += shadow % [32.0, 57.0, 26.0, 3.4]
			var grey := "#8e8a84"
			for lx in [14.0, 22.0, 40.0, 48.0]:
				f += "<rect x='%.2f' y='40' width='6' height='16' rx='2' fill='%s' stroke='%s' stroke-width='0.5'/>" % [lx, "#6f6b66", INK]
			f += _ellipse(Vector2(32.0, 36.0), 22.0, 12.0, grey)
			f += _ellipse(Vector2(52.0, 30.0), 9.0, 9.5, grey)
			f += _ellipse(Vector2(47.0, 30.0), 5.0, 7.5, "#7a7670")
			f += "<path d='M58 33 Q63 44 57 52' fill='none' stroke='%s' stroke-width='3.4' stroke-linecap='round'/>" % grey
			f += "<path d='M57 36 Q63 37 64 33' fill='none' stroke='#efe6d2' stroke-width='1.6' stroke-linecap='round'/>"
			# howdah with a driver and a bowman
			t += _poly([Vector2(18.0, 26.0), Vector2(42.0, 26.0), Vector2(41.0, 14.0), Vector2(19.0, 14.0)], WHITE)
			t += _poly([Vector2(32.0, 26.0), Vector2(42.0, 26.0), Vector2(41.0, 14.0), Vector2(32.0, 14.0)], SHADE, INK, 0.0)
			f += _circle(Vector2(26.0, 10.0), 3.0, SKIN)
			f += _circle(Vector2(36.0, 10.5), 3.0, SKIN)
			f += _circle(Vector2(50.0, 20.0), 2.6, SKIN)
		"siege":
			f += shadow % [26.0, 41.0, 20.0, 3.0]
			f += _poly([Vector2(6.0, 36.0), Vector2(46.0, 36.0), Vector2(44.0, 31.0), Vector2(8.0, 31.0)], WOOD)
			f += _circle(Vector2(12.0, 37.0), 4.5, "#5a3a1c")
			f += _circle(Vector2(40.0, 37.0), 4.5, "#5a3a1c")
			f += _line(Vector2(16.0, 31.0), Vector2(26.0, 12.0), WOOD, 2.2)
			f += _line(Vector2(36.0, 31.0), Vector2(26.0, 12.0), WOOD, 2.2)
			f += _line(Vector2(26.0, 30.0), Vector2(8.0, 6.0), "#8a5a2e", 2.0)
			f += _circle(Vector2(8.0, 6.0), 3.0, "#8c8478")
			t += _poly([Vector2(26.0, 12.0), Vector2(26.0, 2.0), Vector2(35.0, 5.0), Vector2(26.0, 8.0)], WHITE)
	return [f, t]
