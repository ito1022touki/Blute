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
	var art := Art.box("frame_l" if ornate else "frame_s", Vector4(18, 14, 18, 14) if ornate else Vector4(12, 10, 12, 10), 0.14)
	if art != null:
		art.modulate_color.a = alpha
		return art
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
	var art := Art.box("btn_" + ("normal" if state == "disabled" else state), Vector4(10, 6, 10, 6), 0.3)
	if art != null:
		if state == "disabled":
			art.modulate_color = Color(0.55, 0.55, 0.55, 0.9)
		return art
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


## A ruler's portrait, painted from who they are: culture sets the dress,
## hair and headgear, the government the mark of office, age greys the hair
## and lines the face, and the seed gives each person their own features.
## look: {robe: Color, culture, gov, age, seed}
static func ruler_portrait(look: Dictionary, px_w: int) -> Texture2D:
	var robe: Color = look.get("robe", Color("6a4a3a"))
	var culture := String(look.get("culture", "generic"))
	var gov := String(look.get("gov", "monarchy"))
	var age := int(look.get("age", 40))
	var seed_v := int(look.get("seed", 1))
	var painted := Art.face(culture, age, px_w)
	if painted != null:
		return painted
	var key := "ruler|%s|%s|%s|%d|%d|%d" % [robe.to_html(false), culture, gov, age / 10, seed_v, px_w]
	var k := "tex|" + key
	if _cache.has(k):
		return _cache[k]
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var skins_by := {"mediterranean": ["#e2b48c", "#d29f76", "#c48a60"], "european_tribal": ["#efcfb0", "#e6bf9c", "#e0b48e"],
		"middle_east": ["#c99266", "#b98258", "#d6a37a"], "steppe": ["#d6a67c", "#c89468", "#e0b48e"],
		"east_asia": ["#e6c39a", "#dcb48a", "#d2a87e"], "south_asia": ["#a8744a", "#96643e", "#b8845a"],
		"african": ["#7a4a2a", "#6a3e22", "#8a5a36"], "american": ["#a8744a", "#9a6a42", "#b07a50"]}
	var skins: Array = skins_by.get(culture, ["#e0b48e", "#c99266", "#a8744a"])
	var skin: String = skins[rng.randi() % skins.size()]
	var skin_c := Color(skin)
	var shade := "#" + skin_c.darkened(0.28).to_html(false)
	var hairs := ["#1a1410", "#2a1c12", "#3b2a1c"]
	if culture == "european_tribal":
		hairs = ["#6b4a2a", "#8a5a2a", "#a87a3a", "#3b2a1c"]
	var hair: String = hairs[rng.randi() % hairs.size()]
	if age >= 64:
		hair = "#d8d2c6"
	elif age >= 50:
		hair = "#" + Color(hair).lerp(Color("bdb6aa"), 0.55).to_html(false)
	# features
	var fw := 16.5 + rng.randf() * 4.0          # half face width
	var jaw := rng.randf()                      # 0 narrow chin .. 1 square jaw
	var nose := rng.randi() % 3                 # straight, aquiline, broad
	var brow := 1.6 + rng.randf() * 1.6
	var beard_style := rng.randi() % 4          # 0 none, 1 short, 2 full, 3 long
	match culture:
		"mediterranean":
			beard_style = 0 if rng.randf() < 0.55 else 1
			if gov == "theocracy":
				beard_style = 2
		"middle_east", "south_asia":
			beard_style = 2 + rng.randi() % 2
		"european_tribal":
			beard_style = 4 if rng.randf() < 0.6 else 2    # 4 = drooping moustache
		"east_asia":
			beard_style = 5 if age >= 30 else 0            # 5 = thin moustache and goatee
		"steppe":
			beard_style = 4 if rng.randf() < 0.5 else 1
		"african", "american":
			beard_style = 0 if rng.randf() < 0.6 else 1
	if age < 20:
		beard_style = 0
	var r := "#" + robe.to_html(false)
	var rd := "#" + robe.darkened(0.5).to_html(false)
	var rl := "#" + robe.lightened(0.18).to_html(false)
	var cy := 56.0
	var chin := 80.0 + jaw * 2.0
	var face := "M%.1f %.1f Q%.1f %.1f %.1f %.1f Q%.1f %.1f 60 %.1f Q%.1f %.1f %.1f %.1f Q%.1f %.1f %.1f %.1f Q60 %.1f %.1f %.1f Z" % [
		60 - fw, cy - 4, 60 - fw, cy + 14, 60 - fw * (0.55 + jaw * 0.25), chin - 6,
		60 - fw * 0.35, chin, chin, 60 + fw * 0.35, chin, 60 + fw * (0.55 + jaw * 0.25), chin - 6,
		60 + fw, cy + 14, 60 + fw, cy - 4, cy - 30, 60 - fw, cy - 4]
	var body := ""
	# shoulders and dress by culture
	match culture:
		"mediterranean":
			body += "<path d=\"M10 140 Q14 100 44 92 Q60 100 76 92 Q106 100 110 140 Z\" fill=\"#e8e0cc\"/>"
			body += "<path d=\"M10 140 Q16 104 46 94 Q52 118 40 140 Z\" fill=\"%s\"/>" % r
			body += "<path d=\"M46 94 Q60 112 80 96\" fill=\"none\" stroke=\"#b8ad94\" stroke-width=\"2\"/><path d=\"M70 140 Q78 110 92 98\" fill=\"none\" stroke=\"#c8bea6\" stroke-width=\"2\"/>"
		"european_tribal":
			body += "<path d=\"M10 140 Q14 98 44 92 Q60 102 76 92 Q106 98 110 140 Z\" fill=\"%s\"/>" % r
			body += "<path d=\"M22 112 l8 -6 l8 6 l8 -6 l8 6 l8 -6 l8 6 l8 -6 l8 6 l8 -6\" fill=\"none\" stroke=\"%s\" stroke-width=\"2\" opacity=\".7\"/>" % rl
			body += "<path d=\"M46 92 Q60 102 74 92\" fill=\"none\" stroke=\"url(#b)\" stroke-width=\"4.5\" stroke-linecap=\"round\"/><circle cx=\"46\" cy=\"92\" r=\"3\" fill=\"url(#b)\"/><circle cx=\"74\" cy=\"92\" r=\"3\" fill=\"url(#b)\"/>"
		"steppe":
			body += "<path d=\"M10 140 Q14 98 44 92 Q60 102 76 92 Q106 98 110 140 Z\" fill=\"%s\"/>" % r
			body += "<path d=\"M44 92 Q52 116 60 140 M76 92 Q70 116 66 140\" fill=\"none\" stroke=\"#8a6a4a\" stroke-width=\"7\"/>"
		"east_asia":
			body += "<path d=\"M8 140 Q12 98 44 92 L60 112 L76 92 Q108 98 112 140 Z\" fill=\"%s\"/>" % r
			body += "<path d=\"M44 92 L60 120 L76 92\" fill=\"none\" stroke=\"#e8dcc0\" stroke-width=\"3\"/><path d=\"M60 120 V140\" stroke=\"%s\" stroke-width=\"2\"/>" % rd
		"south_asia":
			body += "<path d=\"M10 140 Q14 100 44 92 Q60 98 76 92 Q106 100 110 140 Z\" fill=\"%s\"/>" % r
			body += "<path d=\"M40 96 Q60 120 80 96\" fill=\"none\" stroke=\"url(#b)\" stroke-width=\"3\"/><path d=\"M44 100 Q60 128 76 100\" fill=\"none\" stroke=\"#e9e2d2\" stroke-width=\"2\" stroke-dasharray=\"2 3\"/>"
		"african":
			body += "<path d=\"M10 140 Q14 100 44 92 Q60 98 76 92 Q106 100 110 140 Z\" fill=\"%s\"/>" % r
			body += "<path d=\"M42 94 Q60 116 78 94\" fill=\"none\" stroke=\"url(#b)\" stroke-width=\"6\"/><path d=\"M42 94 Q60 116 78 94\" fill=\"none\" stroke=\"#3a6a8a\" stroke-width=\"2\" stroke-dasharray=\"3 3\"/>"
		"american":
			body += "<path d=\"M10 140 Q14 100 44 92 Q60 98 76 92 Q106 100 110 140 Z\" fill=\"%s\"/>" % r
			body += "<path d=\"M38 96 Q60 124 82 96 L76 92 Q60 108 44 92 Z\" fill=\"#3f8a6a\" stroke=\"url(#b)\" stroke-width=\"1.5\"/>"
		_:
			body += "<path d=\"M10 140 Q14 100 44 92 Q60 102 76 92 Q106 100 110 140 Z\" fill=\"%s\"/>" % r
			body += "<path d=\"M44 92 Q60 108 76 92\" fill=\"none\" stroke=\"url(#b)\" stroke-width=\"3\"/>"
	# fold shadows for weight
	body += "<path d=\"M22 140 Q26 116 36 104 M98 140 Q94 116 84 104\" fill=\"none\" stroke=\"%s\" stroke-width=\"3\" opacity=\".45\"/>" % rd
	# neck
	body += "<path d=\"M51 74 L51 94 Q60 99 69 94 L69 74 Z\" fill=\"%s\"/><path d=\"M51 82 Q60 90 69 82 L69 74 L51 74 Z\" fill=\"%s\" opacity=\".6\"/>" % [skin, shade]
	# hair at the back (long styles)
	var long_hair := culture in ["european_tribal", "steppe", "american"] or (culture == "middle_east" and rng.randf() < 0.6)
	if long_hair:
		body += "<path d=\"M%.1f 46 Q%.1f 84 %.1f 92 L%.1f 92 Q%.1f 84 %.1f 46 Z\" fill=\"%s\"/>" % [60 - fw - 3, 60 - fw - 6, 60 - fw + 2, 60 + fw - 2, 60 + fw + 6, 60 + fw + 3, hair]
	# ears and face
	body += "<ellipse cx=\"%.1f\" cy=\"58\" rx=\"3.2\" ry=\"6\" fill=\"%s\"/><ellipse cx=\"%.1f\" cy=\"58\" rx=\"3.2\" ry=\"6\" fill=\"%s\"/>" % [60 - fw, shade, 60 + fw, shade]
	if culture in ["south_asia", "middle_east", "african"]:
		body += "<circle cx=\"%.1f\" cy=\"66\" r=\"2\" fill=\"url(#b)\"/><circle cx=\"%.1f\" cy=\"66\" r=\"2\" fill=\"url(#b)\"/>" % [60 - fw, 60 + fw]
	body += "<path d=\"%s\" fill=\"url(#sk)\"/>" % face
	# cheek and jaw shading on the side away from the light
	body += "<path d=\"M%.1f 50 Q%.1f 70 %.1f %.1f Q%.1f 70 %.1f 50 Z\" fill=\"%s\" opacity=\".35\"/>" % [60 + fw * 0.55, 60 + fw * 0.95, 60 + fw * 0.4, chin - 2, 60 + fw * 0.7, 60 + fw * 0.55, shade]
	# eyes, brows, nose, mouth
	var ey := 55.0
	body += "<ellipse cx=\"52.5\" cy=\"%.1f\" rx=\"3.4\" ry=\"1.8\" fill=\"#efe6d6\"/><ellipse cx=\"67.5\" cy=\"%.1f\" rx=\"3.4\" ry=\"1.8\" fill=\"#efe6d6\"/>" % [ey, ey]
	body += "<circle cx=\"53\" cy=\"%.1f\" r=\"1.6\" fill=\"#20140c\"/><circle cx=\"68\" cy=\"%.1f\" r=\"1.6\" fill=\"#20140c\"/>" % [ey, ey]
	var bc := "#" + Color(hair).darkened(0.25).to_html(false) if age < 64 else "#a8a296"
	body += "<path d=\"M47 %.1f Q52 %.1f 57 %.1f M63 %.1f Q68 %.1f 73 %.1f\" fill=\"none\" stroke=\"%s\" stroke-width=\"%.1f\" stroke-linecap=\"round\"/>" % [ey - 4, ey - 6.5, ey - 4.5, ey - 4.5, ey - 6.5, ey - 4, bc, brow]
	match nose:
		0: body += "<path d=\"M60 56 L58.5 67 Q60 68.5 62 67\" fill=\"none\" stroke=\"%s\" stroke-width=\"1.4\"/>" % shade
		1: body += "<path d=\"M60 55 Q63.5 61 61.5 67 Q60 68.5 58 67\" fill=\"none\" stroke=\"%s\" stroke-width=\"1.5\"/>" % shade
		_: body += "<path d=\"M59.5 56 L57 66 Q60 69.5 63 66\" fill=\"none\" stroke=\"%s\" stroke-width=\"1.6\"/>" % shade
	body += "<path d=\"M55 73 Q60 75 65 73\" fill=\"none\" stroke=\"#6a3a28\" stroke-width=\"1.5\" stroke-linecap=\"round\"/>"
	if age >= 45:
		body += "<path d=\"M47 58.5 l-2 1.5 M73 58.5 l2 1.5 M52 42 q8 -2 16 0\" fill=\"none\" stroke=\"%s\" stroke-width=\".9\" opacity=\".8\"/>" % shade
	if age >= 58:
		body += "<path d=\"M54 70 q-3 4 -2 8 M66 70 q3 4 2 8 M51 46 q9 -2 18 0\" fill=\"none\" stroke=\"%s\" stroke-width=\".9\" opacity=\".8\"/>" % shade
	# beard
	match beard_style:
		1: body += "<path d=\"M%.1f 64 Q%.1f %.1f 60 %.1f Q%.1f %.1f %.1f 64 Q66 72 60 72 Q54 72 %.1f 64 Z\" fill=\"%s\" opacity=\".55\"/>" % [60 - fw * 0.9, 60 - fw * 0.6, chin - 2, chin + 1, 60 + fw * 0.6, chin - 2, 60 + fw * 0.9, 60 - fw * 0.9, hair]
		2: body += "<path d=\"M%.1f 60 Q%.1f %.1f 60 %.1f Q%.1f %.1f %.1f 60 Q68 76 60 75 Q52 76 %.1f 60 Z\" fill=\"%s\"/>" % [60 - fw, 60 - fw * 0.7, chin + 4, chin + 6, 60 + fw * 0.7, chin + 4, 60 + fw, 60 - fw, hair]
		3: body += "<path d=\"M%.1f 60 Q%.1f %.1f 60 %.1f Q%.1f %.1f %.1f 60 Q68 76 60 75 Q52 76 %.1f 60 Z\" fill=\"%s\"/><path d=\"M52 86 q8 8 16 0 M54 92 q6 6 12 0\" fill=\"none\" stroke=\"%s\" stroke-width=\"1.2\" opacity=\".5\"/>" % [60 - fw, 60 - fw * 0.6, chin + 12, chin + 16, 60 + fw * 0.6, chin + 12, 60 + fw, 60 - fw, hair, shade]
		4: body += "<path d=\"M52 71.5 Q60 68 68 71.5 Q70 78 68 84 L66 84 Q66 76 60 73.5 Q54 76 54 84 L52 84 Q50 78 52 71.5 Z\" fill=\"%s\"/>" % hair
		5: body += "<path d=\"M53 71.5 Q60 69 67 71.5\" fill=\"none\" stroke=\"%s\" stroke-width=\"1.6\"/><path d=\"M60 %.1f l-1.5 9 l3 0 z\" fill=\"%s\"/>" % [hair, chin - 1, hair]
	# hair on top
	match culture:
		"east_asia":
			body += "<path d=\"M%.1f 50 Q%.1f 30 60 29 Q%.1f 30 %.1f 50 Q%.1f 38 60 37 Q%.1f 38 %.1f 50 Z\" fill=\"%s\"/>" % [60 - fw, 60 - fw, 60 + fw, 60 + fw, 60 + fw - 4, 60 - fw + 4, 60 - fw, hair]
			body += "<ellipse cx=\"60\" cy=\"25\" rx=\"6\" ry=\"5\" fill=\"%s\"/>" % hair
		"african":
			body += "<path d=\"M%.1f 48 Q%.1f 28 60 28 Q%.1f 28 %.1f 48 Q%.1f 38 60 38 Q%.1f 38 %.1f 48 Z\" fill=\"%s\"/>" % [60 - fw, 60 - fw, 60 + fw, 60 + fw, 60 + fw - 6, 60 - fw + 6, 60 - fw, hair]
			for i in 7:
				body += "<circle cx=\"%.1f\" cy=\"%.1f\" r=\"3.2\" fill=\"%s\"/>" % [60 - fw + 2 + i * (fw * 2 - 4) / 6.0, 34 - sin(i / 6.0 * PI) * 5.0, hair]
		_:
			var bald := age >= 55 and rng.randf() < 0.4 and not long_hair
			if bald:
				body += "<path d=\"M%.1f 52 Q%.1f 40 %.1f 40 M%.1f 52 Q%.1f 40 %.1f 40\" fill=\"none\" stroke=\"%s\" stroke-width=\"4\"/>" % [60 - fw, 60 - fw, 60 - fw + 6, 60 + fw, 60 + fw, 60 + fw - 6, hair]
			else:
				body += "<path d=\"M%.1f 52 Q%.1f 28 60 28 Q%.1f 28 %.1f 52 Q%.1f 38 66 39 Q60 36 54 39 Q%.1f 38 %.1f 52 Z\" fill=\"%s\"/>" % [60 - fw - 1, 60 - fw, 60 + fw, 60 + fw + 1, 60 + fw - 3, 60 - fw + 3, 60 - fw - 1, hair]
				if culture == "mediterranean":
					# short curls over the brow
					for i in 6:
						body += "<circle cx=\"%.1f\" cy=\"%.1f\" r=\"2.6\" fill=\"%s\"/>" % [48 + i * 4.8, 37.5 + absf(i - 2.5) * 0.8, hair]
	# headgear: office first, then culture
	var hat := ""
	var hk := gov + "|" + culture
	match gov:
		"monarchy":
			match culture:
				"mediterranean", "african":
					hat = "<path d=\"M%.1f 43 q5 8 3 20 M%.1f 43 q8 6 9 18\" fill=\"none\" stroke=\"#d8ccb4\" stroke-width=\"2\"/><path d=\"M%.1f 41 Q60 35 %.1f 41\" fill=\"none\" stroke=\"#f4ecdc\" stroke-width=\"2.6\"/>" % [60 + fw - 1, 60 + fw - 1, 60 - fw, 60 + fw]
				"middle_east":
					hat = "<path d=\"M%.1f 42 Q%.1f 10 60 8 Q%.1f 10 %.1f 42 Z\" fill=\"%s\" stroke=\"url(#b)\" stroke-width=\"2\"/><path d=\"M%.1f 40 H%.1f\" stroke=\"url(#b)\" stroke-width=\"4\"/><circle cx=\"60\" cy=\"24\" r=\"3\" fill=\"url(#b)\"/><path d=\"M50 30 l4 4 l-4 4 M70 30 l-4 4 l4 4\" fill=\"none\" stroke=\"url(#b)\" stroke-width=\"1.4\"/>" % [60 - fw + 1, 60 - fw, 60 + fw, 60 + fw - 1, rd, 60 - fw, 60 + fw]
				"east_asia":
					hat = "<path d=\"M44 30 L76 30 L74 36 L46 36 Z\" fill=\"#1a1410\"/><path d=\"M40 20 H80 L78 25 H42 Z\" fill=\"#1a1410\" stroke=\"url(#b)\" stroke-width=\"1.2\"/><path d=\"M60 25 V30\" stroke=\"#1a1410\" stroke-width=\"6\"/>"
					for i in 6:
						hat += "<path d=\"M%d 25 v10\" stroke=\"#c8a03a\" stroke-width=\"1\"/><circle cx=\"%d\" cy=\"36\" r=\"1.4\" fill=\"#b0221c\"/>" % [43 + i * 2, 43 + i * 2]
						hat += "<path d=\"M%d 25 v10\" stroke=\"#c8a03a\" stroke-width=\"1\"/><circle cx=\"%d\" cy=\"36\" r=\"1.4\" fill=\"#b0221c\"/>" % [67 + i * 2, 67 + i * 2]
				"south_asia":
					hat = "<path d=\"M%.1f 44 Q%.1f 22 60 20 Q%.1f 22 %.1f 44 Q60 36 %.1f 44 Z\" fill=\"#e8d8b0\" stroke=\"#a08850\" stroke-width=\"1.5\"/><path d=\"M%.1f 38 Q60 28 %.1f 38\" fill=\"none\" stroke=\"#c8b888\" stroke-width=\"1.5\"/><circle cx=\"60\" cy=\"30\" r=\"3.4\" fill=\"#b0221c\" stroke=\"url(#b)\" stroke-width=\"1.4\"/><path d=\"M60 27 q4 -10 10 -12\" fill=\"none\" stroke=\"#e9e2d2\" stroke-width=\"2\"/>" % [60 - fw - 2, 60 - fw, 60 + fw, 60 + fw + 2, 60 - fw - 2, 60 - fw, 60 + fw]
				"steppe":
					hat = "<path d=\"M%.1f 44 Q%.1f 26 60 10 Q%.1f 26 %.1f 44 Z\" fill=\"%s\"/><path d=\"M%.1f 44 H%.1f\" stroke=\"#8a6a4a\" stroke-width=\"6\" stroke-linecap=\"round\"/><path d=\"M%.1f 44 H%.1f\" stroke=\"url(#b)\" stroke-width=\"2\"/>" % [60 - fw, 60 - fw + 4, 60 + fw - 4, 60 + fw, r, 60 - fw - 1, 60 + fw + 1, 60 - fw, 60 + fw]
				_:
					hat = "<path d=\"M%.1f 38 L%.1f 26 L52 33 L60 22 L68 33 L%.1f 26 L%.1f 38 Z\" fill=\"url(#b)\" stroke=\"#3a2810\" stroke-width=\"1.2\"/><circle cx=\"60\" cy=\"32\" r=\"2.4\" fill=\"#b0221c\"/>" % [60 - fw + 1, 60 - fw + 3, 60 + fw - 3, 60 + fw - 1]
		"republic":
			if culture == "mediterranean":
				hat = ""
			else:
				hat = "<path d=\"M%.1f 41 Q60 35 %.1f 41\" fill=\"none\" stroke=\"url(#b)\" stroke-width=\"2\"/>" % [60 - fw, 60 + fw]
		"theocracy":
			match culture:
				"american":
					hat = "<path d=\"M%.1f 42 Q60 30 %.1f 42 L%.1f 34 Q60 22 %.1f 34 Z\" fill=\"#c8a03a\" stroke=\"#3a2810\"/>" % [60 - fw, 60 + fw, 60 + fw, 60 - fw]
					for i in 7:
						var a := -1.2 + i * 0.4
						hat += "<path d=\"M60 32 L%.1f %.1f\" stroke=\"%s\" stroke-width=\"5\" stroke-linecap=\"round\"/>" % [60 + sin(a) * 34, 32 - cos(a) * 26, ["#3f9a6a", "#2f7a8a", "#3f9a6a", "#c8a03a", "#3f9a6a", "#2f7a8a", "#3f9a6a"][i]]
				"african":
					hat = "<path d=\"M%.1f 44 Q%.1f 26 60 24 Q%.1f 26 %.1f 44 Z\" fill=\"#c8a03a\" stroke=\"#3a2810\"/><path d=\"M58 24 q2 -8 4 0 q-2 4 -4 0\" fill=\"#b0221c\"/><path d=\"M%.1f 44 Q%.1f 60 %.1f 74 M%.1f 44 Q%.1f 60 %.1f 74\" fill=\"none\" stroke=\"#3a6a8a\" stroke-width=\"6\"/>" % [60 - fw, 60 - fw, 60 + fw, 60 + fw, 60 - fw, 60 - fw - 3, 60 - fw - 2, 60 + fw, 60 + fw + 3, 60 + fw + 2]
				"east_asia":
					hat = "<path d=\"M%.1f 40 Q60 18 %.1f 40 Z\" fill=\"#1a1410\"/><path d=\"M%.1f 40 H%.1f\" stroke=\"url(#b)\" stroke-width=\"2\"/>" % [60 - fw, 60 + fw, 60 - fw, 60 + fw]
				_:
					# a veil drawn over the head, as at a sacrifice
					hat = "<path d=\"M%.1f 92 Q%.1f 60 %.1f 44 Q%.1f 22 60 22 Q%.1f 22 %.1f 44 Q%.1f 60 %.1f 92 L%.1f 88 Q%.1f 62 %.1f 46 Q%.1f 32 60 32 Q%.1f 32 %.1f 46 Q%.1f 62 %.1f 88 Z\" fill=\"%s\"/>" % [60 - fw - 8, 60 - fw - 7, 60 - fw - 3, 60 - fw - 2, 60 + fw + 2, 60 + fw + 3, 60 + fw + 7, 60 + fw + 8, 60 + fw + 2, 60 + fw + 1, 60 + fw, 60 + fw - 2, 60 - fw + 2, 60 - fw, 60 - fw - 1, 60 - fw - 2, rl]
		"tribal":
			match culture:
				"steppe":
					hat = "<path d=\"M%.1f 44 Q%.1f 26 62 6 Q%.1f 26 %.1f 44 Z\" fill=\"#7a5a3a\"/><path d=\"M%.1f 44 H%.1f\" stroke=\"#c8b08a\" stroke-width=\"5\" stroke-linecap=\"round\"/>" % [60 - fw, 60 - fw + 2, 60 + fw - 2, 60 + fw, 60 - fw - 1, 60 + fw + 1]
				"european_tribal":
					hat = "<path d=\"M%.1f 42 Q60 36 %.1f 42\" fill=\"none\" stroke=\"url(#b)\" stroke-width=\"3\"/>" % [60 - fw, 60 + fw]
				"american":
					hat = "<path d=\"M%.1f 40 Q60 32 %.1f 40\" fill=\"none\" stroke=\"#3f9a6a\" stroke-width=\"4\"/><path d=\"M70 38 q8 -16 4 -28 q-6 12 -8 26\" fill=\"#3f9a6a\"/>"
				"east_asia":
					hat = ""
				_:
					hat = "<path d=\"M%.1f 41 Q60 35 %.1f 41\" fill=\"none\" stroke=\"#8a6a3a\" stroke-width=\"3\"/><path d=\"M%.1f 38 q10 -14 6 -30 q-8 14 -10 28\" fill=\"#c8b08a\"/>" % [60 - fw, 60 + fw, 60 + fw - 6]
	var _unused := hk
	var svg := """<svg xmlns="http://www.w3.org/2000/svg" width="120" height="140" viewBox="13 8 94 110"><defs>%s
<radialGradient id="bg" cx="38%%" cy="30%%" r="85%%"><stop offset="0" stop-color="#6a5a42"/><stop offset=".6" stop-color="#3a3024"/><stop offset="1" stop-color="#16120c"/></radialGradient>
<radialGradient id="sk" cx="40%%" cy="38%%" r="70%%"><stop offset="0" stop-color="%s"/><stop offset=".7" stop-color="%s"/><stop offset="1" stop-color="%s"/></radialGradient></defs>
<rect width="120" height="140" fill="url(#bg)"/>
%s%s
<rect x="13" y="8" width="94" height="110" fill="none" stroke="#000" stroke-opacity=".35" stroke-width="8"/>
</svg>""" % [_grad(), "#" + skin_c.lightened(0.12).to_html(false), skin, shade, body, hat]
	var t := ImageTexture.create_from_image(_paint(_img(key, svg, float(px_w) / 120.0, 0.0), seed_v))
	_cache[k] = t
	return t


## Turns a flat vector bust into something closer to an oil sketch, to sit with
## the painted map: edges wobble as if laid with a brush, light falls from the
## upper left, colours drift toward umber, a canvas weave shows through and the
## corners sink into shadow.
static func _paint(src: Image, seed_v: int) -> Image:
	var img := src.duplicate() as Image
	img.convert(Image.FORMAT_RGBA8)
	var w := img.get_width()
	var h := img.get_height()
	var k := float(w) / 120.0
	var smear := _n(seed_v, 0.09 / k)
	var smear2 := _n(seed_v + 7, 0.09 / k)
	var grain := _n(seed_v + 13, 0.6 / k, FastNoiseLite.TYPE_VALUE, 1)
	var amp := 1.1 * k
	for y in h:
		var v := float(y) / h
		for x in w:
			var u := float(x) / w
			var fx := clampf(x + smear.get_noise_2d(x, y) * amp, 0.0, w - 1.001)
			var fy := clampf(y + smear2.get_noise_2d(x, y) * amp, 0.0, h - 1.001)
			var ix := int(fx)
			var iy := int(fy)
			var tx := fx - ix
			var ty := fy - iy
			var c := src.get_pixel(ix, iy).lerp(src.get_pixel(ix + 1, iy), tx).lerp(
				src.get_pixel(ix, iy + 1).lerp(src.get_pixel(ix + 1, iy + 1), tx), ty)
			var luma := c.r * 0.3 + c.g * 0.59 + c.b * 0.11
			c = c.lerp(Color(luma * 1.06, luma * 0.93, luma * 0.74, c.a), 0.2)
			var light := 1.1 - 0.2 * u - 0.12 * v
			var weave := 1.0 + 0.03 * sin(x * 2.2 / k) * sin(y * 2.2 / k) + 0.05 * grain.get_noise_2d(x, y)
			var d := Vector2(u - 0.45, v - 0.42).length()
			var vig := 1.0 - 0.4 * smoothstep(0.42, 0.8, d)
			var f := light * weave * vig
			img.set_pixel(x, y, Color(clampf(c.r * f, 0.0, 1.0), clampf(c.g * f * 0.98, 0.0, 1.0), clampf(c.b * f * 0.92, 0.0, 1.0), c.a))
	return img


static func _n(seed_v: int, freq: float, kind := FastNoiseLite.TYPE_SIMPLEX_SMOOTH, octaves := 2) -> FastNoiseLite:
	var f := FastNoiseLite.new()
	f.seed = seed_v
	f.frequency = freq
	f.noise_type = kind
	f.fractal_octaves = octaves
	return f


## Speed-control glyphs: pause, play, next.
static func glyph(kind: String, px: int, col: Color) -> Texture2D:
	var c := "#" + col.to_html(false)
	var body := ""
	match kind:
		"pause": body = "<rect x=\"5\" y=\"4\" width=\"5\" height=\"16\" rx=\"1\"/><rect x=\"14\" y=\"4\" width=\"5\" height=\"16\" rx=\"1\"/>"
		"play": body = "<path d=\"M6 3 L20 12 L6 21 Z\"/>"
		"fast": body = "<path d=\"M2 4 L12 12 L2 20 Z\"/><path d=\"M12 4 L22 12 L12 20 Z\"/>"
		"minus": body = "<rect x=\"4\" y=\"10\" width=\"16\" height=\"4\" rx=\"1\"/>"
		"plus": body = "<rect x=\"4\" y=\"10\" width=\"16\" height=\"4\" rx=\"1\"/><rect x=\"10\" y=\"4\" width=\"4\" height=\"16\" rx=\"1\"/>"
		_: body = "<path d=\"M2 4 L11 12 L2 20 Z\"/><path d=\"M11 4 L20 12 L11 20 Z\"/><rect x=\"20\" y=\"4\" width=\"3\" height=\"16\"/>"
	var svg := "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"24\" height=\"24\" viewBox=\"0 0 24 24\"><g fill=\"%s\" stroke=\"#0d0a06\" stroke-width=\"1\" stroke-linejoin=\"round\">%s</g></svg>" % [c, body]
	return _tex("glyph|%s|%d|%s" % [kind, px, c], svg, float(px) / 24.0)


## An icon struck on a brass medallion, for the big menu and the round buttons.
static func medal(kind: String, px: int) -> Texture2D:
	var key := "medal|%s|%d" % [kind, px]
	if _cache.has(key):
		return _cache[key]
	var t: Texture2D
	var painted := Art.icon(kind, px)
	if painted != null:
		# a painted icon is already a whole medallion with its own brass rim:
		# it is the medal, never a picture set inside another coin. Its stored
		# pixels can be larger than px, so they are scaled to fit exactly.
		var pimg: Image = painted.get_image().duplicate()
		pimg.convert(Image.FORMAT_RGBA8)
		var side := px * 2 if pimg.get_width() >= px * 2 else px      # 2x keeps it sharp on a scaled-up screen
		pimg.resize(side, side, Image.INTERPOLATE_LANCZOS)
		var it := ImageTexture.create_from_image(pimg)
		it.set_size_override(Vector2i(px, px))
		t = it
	else:
		var base: Image = UiMaterial.coin(px, Color("c29550"), Color("221c16")).get_image()
		base = base.duplicate()
		base.convert(Image.FORMAT_RGBA8)
		var ipx := int(px * 0.56)
		var icon: Image = UiIcons.tex(kind, ipx, Color("e6d3a4")).get_image()
		icon.convert(Image.FORMAT_RGBA8)
		if icon.get_width() != ipx or icon.get_height() != ipx:
			icon.resize(ipx, ipx, Image.INTERPOLATE_LANCZOS)
		var o := (px - ipx) / 2
		base.blend_rect(icon, Rect2i(0, 0, ipx, ipx), Vector2i(o, o))
		t = ImageTexture.create_from_image(base)
	t.set_meta("medal", true)      # the screen check (UiAudit) holds these to a centred round shape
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
