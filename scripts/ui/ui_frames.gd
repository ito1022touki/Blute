class_name UiFrames
extends RefCounted
## The court furniture of the playing screen: dark slate panels in brass frames
## with cast corner pieces, brass-rimmed buttons, a parchment scroll on wooden
## rollers, a crimson banner and ribbon. All drawn here as SVG and nine-sliced,
## so there are no image files to license.

const BRASS_HI := "#f2d68e"
const BRASS := "#c29550"
const BRASS_LO := "#6a4a20"
const SLATE_TOP := "#283035"
const SLATE_BOT := "#1a2023"
const CRIMSON := "#9c1f1f"
const PARCHMENT := Color("e9dcb7")
const INK := Color("2b2116")
const INK_SOFT := Color("4f4030")

static var _cache := {}


static func _img(key: String, svg: String, scale := 1.0, grain := 0.0) -> Image:
	if _cache.has(key):
		return _cache[key]
	var img := Image.new()
	if img.load_svg_from_string(svg, scale) != OK:
		img = Image.create(8, 8, false, Image.FORMAT_RGBA8)
	if grain > 0.0:
		var rng := RandomNumberGenerator.new()
		rng.seed = key.hash()
		img.convert(Image.FORMAT_RGBA8)
		for y in img.get_height():
			for x in img.get_width():
				var c := img.get_pixel(x, y)
				if c.a > 0.99:
					var g := 1.0 + rng.randf_range(-grain, grain)
					img.set_pixel(x, y, Color(c.r * g, c.g * g, c.b * g, c.a))
	_cache[key] = img
	return img


static func _tex(key: String, svg: String, scale := 1.0, grain := 0.0) -> Texture2D:
	var k := "tex|" + key
	if _cache.has(k):
		return _cache[k]
	var t := ImageTexture.create_from_image(_img(key, svg, scale, grain))
	_cache[k] = t
	return t


static func _box(tex: Texture2D, margin: float, content: Vector4) -> StyleBoxTexture:
	var sb := StyleBoxTexture.new()
	sb.texture = tex
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		sb.set_texture_margin(side, margin)
	sb.content_margin_left = content.x
	sb.content_margin_top = content.y
	sb.content_margin_right = content.z
	sb.content_margin_bottom = content.w
	return sb


static func _grad() -> String:
	return """<linearGradient id="b" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="%s"/><stop offset=".45" stop-color="%s"/><stop offset="1" stop-color="%s"/></linearGradient>""" % [BRASS_HI, BRASS, BRASS_LO]


## A cast corner piece for the top-left corner of a 96-unit frame.
static func _corner() -> String:
	return """<path d="M1 1 H26 C19 3 15 6 13 10 C10 14 9 18 9 26 H1 Z" fill="url(#b)" stroke="#20160a" stroke-width=".9"/>
<path d="M26 1 C30 4 31 8 28 10 C25 12 22 9 24 7" fill="none" stroke="url(#b)" stroke-width="1.6"/>
<path d="M1 26 C4 30 8 31 10 28 C12 25 9 22 7 24" fill="none" stroke="url(#b)" stroke-width="1.6"/>
<circle cx="7.5" cy="7.5" r="3.2" fill="%s" stroke="#20160a" stroke-width=".8"/>
<circle cx="6.7" cy="6.6" r="1.1" fill="#fff4cf" opacity=".8"/>""" % BRASS_HI


static func _corners() -> String:
	var c := ""
	for t in ["", "translate(96 0) scale(-1 1)", "translate(0 96) scale(1 -1)", "translate(96 96) scale(-1 -1)"]:
		c += "<g transform=\"%s\">%s</g>" % [t, _corner()]
	return c


## The main panel: slate inside a brass moulding, cast corners. `warm` = brown wood ground.
static func panel(warm := false, ornate := true, alpha := 0.95) -> StyleBoxTexture:
	var top := "#2c2721" if warm else SLATE_TOP
	var bot := "#1b1815" if warm else SLATE_BOT
	var svg := """<svg xmlns="http://www.w3.org/2000/svg" width="96" height="96" viewBox="0 0 96 96"><defs>%s
<linearGradient id="f" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="%s"/><stop offset="1" stop-color="%s"/></linearGradient></defs>
<rect x="0.5" y="0.5" width="95" height="95" rx="3" fill="#0a0806"/>
<rect x="2.5" y="2.5" width="91" height="91" rx="2" fill="none" stroke="url(#b)" stroke-width="3.2"/>
<rect x="5" y="5" width="86" height="86" fill="url(#f)" fill-opacity="%.2f"/>
<rect x="5.5" y="5.5" width="85" height="85" fill="none" stroke="#000" stroke-opacity=".7"/>
<rect x="8" y="8" width="80" height="80" fill="none" stroke="%s" stroke-opacity=".45" stroke-width=".9"/>
%s</svg>""" % [_grad(), top, bot, alpha, BRASS, _corners() if ornate else ""]
	var key := "panel|%s|%s|%.2f" % [warm, ornate, alpha]
	return _box(_tex(key, svg, 1.0, 0.035), 24.0 if ornate else 10.0, Vector4(18, 14, 18, 14) if ornate else Vector4(12, 10, 12, 10))


## A brass-rimmed plate for buttons. state: normal, hover, pressed, disabled.
static func plate(state: String, radius := 4.0, wood := false) -> StyleBoxTexture:
	var fill_top: String = {"normal": "#2e2924", "hover": "#3b342b", "pressed": "#4a3b25", "disabled": "#1f1c19"}[state]
	var fill_bot: String = {"normal": "#1b1815", "hover": "#231f1a", "pressed": "#2a2116", "disabled": "#151311"}[state]
	if wood:
		# polished walnut, lighter than the slate, for the big menu
		fill_top = {"normal": "#6a4a2a", "hover": "#7d5832", "pressed": "#8a6233", "disabled": "#3a2a1a"}[state]
		fill_bot = {"normal": "#3a2814", "hover": "#47301a", "pressed": "#4f361b", "disabled": "#24190e"}[state]
	var rim: String = {"normal": "url(#b)", "hover": BRASS_HI, "pressed": BRASS_HI, "disabled": "#5a4a33"}[state]
	var glow := "<rect x=\"4\" y=\"4\" width=\"56\" height=\"40\" rx=\"%.1f\" fill=\"none\" stroke=\"%s\" stroke-opacity=\".35\" stroke-width=\"3\"/>" % [radius, BRASS_HI] if state == "pressed" else ""
	var svg := """<svg xmlns="http://www.w3.org/2000/svg" width="64" height="48" viewBox="0 0 64 48"><defs>%s
<linearGradient id="f" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="%s"/><stop offset="1" stop-color="%s"/></linearGradient></defs>
<rect x="0.5" y="0.5" width="63" height="47" rx="%.1f" fill="#090706"/>
<rect x="2" y="2" width="60" height="44" rx="%.1f" fill="url(#f)" stroke="%s" stroke-width="1.8"/>
<path d="M5 4.5 H59" stroke="#fff3d0" stroke-opacity=".12"/>
<rect x="4.2" y="4.2" width="55.6" height="39.6" rx="%.1f" fill="none" stroke="#000" stroke-opacity=".55" stroke-width=".8"/>
%s</svg>""" % [_grad(), fill_top, fill_bot, radius + 1.0, radius, rim, maxf(radius - 1.0, 0.0), glow]
	return _box(_tex("plate|%s|%.1f|%s" % [state, radius, wood], svg, 1.0, 0.05 if wood else 0.03), 9.0, Vector4(10, 6, 10, 6))


## A gilt progress fill and its sunken track.
static func bar_fill(col := "#d9ae55") -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(col)
	sb.border_color = Color(col).lightened(0.3)
	sb.border_width_top = 1
	sb.set_corner_radius_all(2)
	return sb


static func bar_track() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("0f0d0b")
	sb.border_color = Color(BRASS_LO)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(2)
	return sb


## Parchment on two wooden rollers with brass end knobs.
static func scroll() -> StyleBoxTexture:
	var svg := """<svg xmlns="http://www.w3.org/2000/svg" width="200" height="200" viewBox="0 0 200 200"><defs>%s
<radialGradient id="p" cx="50%%" cy="50%%" r="70%%"><stop offset="0" stop-color="#efe3c1"/><stop offset=".7" stop-color="#e3d2a5"/><stop offset="1" stop-color="#b99b62"/></radialGradient>
<linearGradient id="w" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#8a5a2e"/><stop offset=".35" stop-color="#c08a4f"/><stop offset=".6" stop-color="#6e4421"/><stop offset="1" stop-color="#2e1b0c"/></linearGradient></defs>
<rect x="12" y="16" width="176" height="168" fill="url(#p)"/>
<path d="M12 16 V184 M188 16 V184" stroke="#8a6c3c" stroke-width="1.2" opacity=".7"/>
<rect x="12" y="24" width="176" height="4" fill="#5a4020" opacity=".25"/>
<rect x="12" y="172" width="176" height="4" fill="#5a4020" opacity=".25"/>
<rect x="6" y="5" width="188" height="19" rx="9" fill="url(#w)" stroke="#1d1006" stroke-width="1"/>
<rect x="6" y="176" width="188" height="19" rx="9" fill="url(#w)" stroke="#1d1006" stroke-width="1"/>
<g fill="url(#b)" stroke="#1d1006" stroke-width="1"><rect x="0" y="7" width="9" height="15" rx="3"/><rect x="191" y="7" width="9" height="15" rx="3"/><rect x="0" y="178" width="9" height="15" rx="3"/><rect x="191" y="178" width="9" height="15" rx="3"/></g>
</svg>""" % _grad()
	var sb := _box(_tex("scroll", svg, 1.0, 0.03), 30.0, Vector4(34, 40, 34, 40))
	sb.texture_margin_left = 16
	sb.texture_margin_right = 16
	return sb


## A crimson ribbon for a name plate.
static func ribbon() -> StyleBoxTexture:
	var svg := """<svg xmlns="http://www.w3.org/2000/svg" width="64" height="28" viewBox="0 0 64 28"><defs>
<linearGradient id="r" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#b52a24"/><stop offset=".5" stop-color="%s"/><stop offset="1" stop-color="#5e1210"/></linearGradient></defs>
<rect x="0" y="1" width="64" height="26" fill="url(#r)"/>
<path d="M0 3.5 H64 M0 24.5 H64" stroke="%s" stroke-width="1" opacity=".85"/>
</svg>""" % [CRIMSON, BRASS]
	return _box(_tex("ribbon", svg), 6.0, Vector4(12, 3, 12, 3))


## A dark list row for the news feed.
static func row(hover := false) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("2a2621") if hover else Color("1e1b18")
	sb.border_color = Color(BRASS_LO)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(3)
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	return sb


## The hanging banner of the player's realm: crimson cloth on a brass rod.
static func banner(col: Color, px_h: int) -> Texture2D:
	var c := "#" + col.to_html(false)
	var d := "#" + col.darkened(0.45).to_html(false)
	var svg := """<svg xmlns="http://www.w3.org/2000/svg" width="64" height="104" viewBox="0 0 64 104"><defs>%s
<linearGradient id="c" x1="0" y1="0" x2="1" y2="0"><stop offset="0" stop-color="%s"/><stop offset=".25" stop-color="%s"/><stop offset=".7" stop-color="%s"/><stop offset="1" stop-color="%s"/></linearGradient></defs>
<path d="M8 6 H56 V96 L32 82 L8 96 Z" fill="#000" opacity=".45" transform="translate(2 2)"/>
<path d="M8 6 H56 V96 L32 82 L8 96 Z" fill="url(#c)"/>
<path d="M11 9 H53 V90 L32 78 L11 90 Z" fill="none" stroke="%s" stroke-width="2"/>
<rect x="3" y="2" width="58" height="7" rx="3" fill="url(#b)" stroke="#1d1006"/>
<circle cx="4" cy="5.5" r="3.5" fill="url(#b)" stroke="#1d1006"/><circle cx="60" cy="5.5" r="3.5" fill="url(#b)" stroke="#1d1006"/>
</svg>""" % [_grad(), d, c, c, d, BRASS_HI]
	return _tex("banner|%s|%d" % [c, px_h], svg, float(px_h) / 104.0)


## A hanging ribbon bookmark for the top corner of the event scroll.
static func bookmark(px_h: int) -> Texture2D:
	var svg := """<svg xmlns="http://www.w3.org/2000/svg" width="24" height="56" viewBox="0 0 24 56">
<path d="M2 0 H22 V54 L12 46 L2 54 Z" fill="%s" stroke="#4a0d0b"/>
<path d="M5 0 V48 M19 0 V48" stroke="%s" stroke-width=".9" opacity=".7"/>
<circle cx="12" cy="14" r="5" fill="%s" stroke="#4a0d0b"/></svg>""" % [CRIMSON, BRASS, BRASS]
	return _tex("bookmark|%d" % px_h, svg, float(px_h) / 56.0)


## A painted-bust stand-in for a ruler portrait, until real portraits arrive.
## headgear: crown, laurel, diadem, mitre, plume, none.
static func portrait(robe: Color, headgear: String, seed_v: int, px_w: int) -> Texture2D:
	var r := "#" + robe.to_html(false)
	var rd := "#" + robe.darkened(0.45).to_html(false)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var skins := ["#e0b48e", "#c99266", "#a8744a", "#8a5a36", "#e8c3a0"]
	var skin: String = skins[rng.randi() % skins.size()]
	var hair: String = ["#2a1c12", "#3b2a1c", "#1a1410", "#6b4a2a", "#8a8278"][rng.randi() % 5]
	var beard := rng.randf() < 0.55
	var hat := ""
	match headgear:
		"crown": hat = "<path d=\"M40 30 L44 16 L52 26 L60 12 L68 26 L76 16 L80 30 Z\" fill=\"url(#b)\" stroke=\"#3a2810\" stroke-width=\"1.2\"/><circle cx=\"60\" cy=\"24\" r=\"2.6\" fill=\"#b0221c\"/>"
		"laurel": hat = "<path d=\"M38 34 Q60 14 82 34\" fill=\"none\" stroke=\"#6f8a3a\" stroke-width=\"5\" stroke-dasharray=\"5 2\"/>"
		"diadem": hat = "<path d=\"M40 31 Q60 25 80 31\" fill=\"none\" stroke=\"url(#b)\" stroke-width=\"3.5\"/>"
		"mitre": hat = "<path d=\"M44 32 Q46 10 60 6 Q74 10 76 32 Z\" fill=\"#e6dcc4\" stroke=\"#6a5a40\"/><path d=\"M60 8 V30\" stroke=\"url(#b)\" stroke-width=\"3\"/>"
		"plume": hat = "<path d=\"M42 32 Q44 16 60 14 Q76 16 78 32 Z\" fill=\"url(#b)\" stroke=\"#3a2810\"/><path d=\"M60 14 Q56 2 68 0 Q66 8 60 14\" fill=\"#a51e1e\"/>"
	var svg := """<svg xmlns="http://www.w3.org/2000/svg" width="120" height="140" viewBox="0 0 120 140"><defs>%s
<radialGradient id="bg" cx="50%%" cy="35%%" r="75%%"><stop offset="0" stop-color="#5a4a36"/><stop offset="1" stop-color="#1c1712"/></radialGradient>
<radialGradient id="sk" cx="45%%" cy="40%%" r="60%%"><stop offset="0" stop-color="%s"/><stop offset="1" stop-color="%s" stop-opacity=".85"/></radialGradient>
<linearGradient id="rb" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="%s"/><stop offset="1" stop-color="%s"/></linearGradient></defs>
<rect width="120" height="140" fill="url(#bg)"/>
<path d="M14 140 Q16 96 44 88 Q60 98 76 88 Q104 96 106 140 Z" fill="url(#rb)"/>
<path d="M44 88 Q60 108 76 88" fill="none" stroke="url(#b)" stroke-width="3"/>
<rect x="52" y="72" width="16" height="18" fill="%s"/>
<ellipse cx="60" cy="52" rx="19" ry="24" fill="url(#sk)"/>
<path d="M41 48 Q42 26 60 26 Q78 26 79 48 Q76 36 60 34 Q44 36 41 48 Z" fill="%s"/>
%s
<circle cx="53" cy="52" r="1.7" fill="#1a120c"/><circle cx="67" cy="52" r="1.7" fill="#1a120c"/>
<path d="M60 54 v8 M55 67 q5 2 10 0" stroke="#5a3a24" stroke-width="1.3" fill="none"/>
%s
</svg>""" % [_grad(), skin, skin, r, rd, skin, hair,
		("<path d=\"M44 60 Q46 82 60 84 Q74 82 76 60 Q70 70 60 70 Q50 70 44 60 Z\" fill=\"%s\"/>" % hair) if beard else "", hat]
	return _tex("portrait|%s|%s|%d|%d" % [r, headgear, seed_v, px_w], svg, float(px_w) / 120.0, 0.04)


## Speed-control glyphs: pause, play, next.
static func glyph(kind: String, px: int, col: Color) -> Texture2D:
	var c := "#" + col.to_html(false)
	var body := ""
	match kind:
		"pause": body = "<rect x=\"5\" y=\"4\" width=\"5\" height=\"16\" rx=\"1\"/><rect x=\"14\" y=\"4\" width=\"5\" height=\"16\" rx=\"1\"/>"
		"play": body = "<path d=\"M6 3 L20 12 L6 21 Z\"/>"
		"fast": body = "<path d=\"M2 4 L12 12 L2 20 Z\"/><path d=\"M12 4 L22 12 L12 20 Z\"/>"
		_: body = "<path d=\"M2 4 L11 12 L2 20 Z\"/><path d=\"M11 4 L20 12 L11 20 Z\"/><rect x=\"20\" y=\"4\" width=\"3\" height=\"16\"/>"
	var svg := "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"24\" height=\"24\" viewBox=\"0 0 24 24\"><g fill=\"%s\" stroke=\"#0d0a06\" stroke-width=\"1\" stroke-linejoin=\"round\">%s</g></svg>" % [c, body]
	return _tex("glyph|%s|%d|%s" % [kind, px, c], svg, float(px) / 24.0)


## An icon struck on a brass medallion, for the big menu and the round buttons.
static func medal(kind: String, px: int) -> Texture2D:
	var key := "medal|%s|%d" % [kind, px]
	if _cache.has(key):
		return _cache[key]
	var base: Image = UiMaterial.coin(px, Color("c29550"), Color("221c16")).get_image()
	base = base.duplicate()
	base.convert(Image.FORMAT_RGBA8)
	var ipx := int(px * 0.56)
	var icon: Image = UiIcons.tex(kind, ipx, Color("e6d3a4")).get_image()
	icon.convert(Image.FORMAT_RGBA8)
	var o := (px - ipx) / 2
	base.blend_rect(icon, Rect2i(0, 0, icon.get_width(), icon.get_height()), Vector2i(o, o))
	var t := ImageTexture.create_from_image(base)
	_cache[key] = t
	return t


## The game's seal: a five-petalled blossom (Blüte) in crimson and brass, for the
## title page.
static func blossom(px: int) -> Texture2D:
	var svg := """<svg xmlns="http://www.w3.org/2000/svg" width="120" height="120" viewBox="-60 -60 120 120"><defs>%s
<radialGradient id="pe" cx="50%%" cy="85%%" r="80%%"><stop offset="0" stop-color="#5e1210"/><stop offset=".55" stop-color="#9c1f1f"/><stop offset="1" stop-color="#c8443a"/></radialGradient></defs>
<circle r="57" fill="none" stroke="#6a4a20" stroke-width="2.5"/>
<circle r="53" fill="none" stroke="#c29550" stroke-width="1.2" stroke-dasharray="2 4"/>
<g><path d="M0 0 C-14 -10 -16 -34 0 -44 C16 -34 14 -10 0 0 Z" transform="rotate(0)" fill="url(#pe)" stroke="#f2d68e" stroke-width="2"/><path d="M0 0 C-14 -10 -16 -34 0 -44 C16 -34 14 -10 0 0 Z" transform="rotate(72)" fill="url(#pe)" stroke="#f2d68e" stroke-width="2"/><path d="M0 0 C-14 -10 -16 -34 0 -44 C16 -34 14 -10 0 0 Z" transform="rotate(144)" fill="url(#pe)" stroke="#f2d68e" stroke-width="2"/><path d="M0 0 C-14 -10 -16 -34 0 -44 C16 -34 14 -10 0 0 Z" transform="rotate(216)" fill="url(#pe)" stroke="#f2d68e" stroke-width="2"/><path d="M0 0 C-14 -10 -16 -34 0 -44 C16 -34 14 -10 0 0 Z" transform="rotate(288)" fill="url(#pe)" stroke="#f2d68e" stroke-width="2"/><path d="M0 -6 L0 -30" transform="rotate(0)" stroke="#5e1210" stroke-width="1.4" opacity=".7"/><path d="M0 -6 L0 -30" transform="rotate(72)" stroke="#5e1210" stroke-width="1.4" opacity=".7"/><path d="M0 -6 L0 -30" transform="rotate(144)" stroke="#5e1210" stroke-width="1.4" opacity=".7"/><path d="M0 -6 L0 -30" transform="rotate(216)" stroke="#5e1210" stroke-width="1.4" opacity=".7"/><path d="M0 -6 L0 -30" transform="rotate(288)" stroke="#5e1210" stroke-width="1.4" opacity=".7"/></g>
<circle r="11" fill="url(#b)" stroke="#3a2410" stroke-width="1.5"/>
<circle r="4" fill="#6a4a20"/></svg>""" % _grad()
	return _tex("blossom|%d" % px, svg, float(px) / 120.0)
