class_name UiTheme
extends RefCounted
## The look of Blüte: the map is the painting, the interface is gilt-framed
## museum placards hung on dark walnut. Frames are drawn into small images at
## start-up and nine-sliced, so no image files are needed.

## Readability first: panels are a cool dark ink so the coloured icons and the
## green/red figures stand out; the gilt frame stays as the historical accent.
const WALNUT := Color("1c2028")      ## panel ground (ink)
const UMBER := Color("2a303b")       ## raised areas, tabs, inputs
const GILT := Color("d2ab58")        ## frames, highlights, headings
const GILT_DARK := Color("8a6a2e")
const IVORY := Color("f4efe4")       ## text (about 15:1 on the ink)
const IVORY_DIM := Color("c3bcad")   ## secondary text (about 9:1)
const VERDIGRIS := Color("5fbf8f")   ## own things, progress
const LAKE := Color("d9534a")        ## war, danger, losses
const GOOD := Color("#3fe56f")        ## good news: saturated green, 10:1 on the ink panels
const BAD := Color("#ff5b50")         ## bad news: saturated red, 5.8:1 on the ink panels

## One colour per kind of thing, used for its icon everywhere.
const CAT := {
	"gold": Color("ffd24a"), "production": Color("f2944f"), "manpower": Color("f28b8b"),
	"research": Color("6fb1ff"), "stability": Color("8bd46a"), "food": Color("ead08a"),
	"trade": Color("46c9b6"), "population": Color("e9e2d2"), "city": Color("e0c9a0"),
	"army": Color("ff6f61"), "division": Color("ff6f61"), "war": Color("ff6f61"),
	"diplomacy": Color("b59cf2"), "politics": Color("8bd46a"), "route": Color("d58cf0"),
	"tech": Color("6fb1ff"), "nation": Color("d2ab58"), "chronicle": Color("e0c9a0"),
	"unrest": Color("ff9a4a"), "revolution": Color("ff6f61"), "coup": Color("ffb347"),
	"civil_war": Color("ff6f61"), "exhaustion": Color("f28b8b"), "discontent": Color("ffb347"),
	"repress": Color("9fb0c8"), "reform": Color("8bd46a"), "concede": Color("ead08a"), "propaganda": Color("ff9a4a"),
	"pay_army": Color("ffd24a"), "foreign_aid": Color("6fb1ff"), "alliance": Color("b59cf2"), "gift": Color("ffd24a"),
	"laurel": Color("f0c75a"), "peace": Color("8bd46a"), "break": Color("ff7b6e"), "settle": Color("e0c9a0"), "land": Color("c9b26a"), "helmet": Color("ff6f61"),
}


static func cat(kind: String) -> Color:
	return CAT.get(kind, GILT)


## "▲ +12" in green or "▼ −3" in red; `good_up` false flips which way is good.
static func delta(v: float, text: String, good_up := true) -> Array:
	if absf(v) < 0.0001:
		return ["%s" % text, IVORY_DIM]
	var up := v > 0.0
	var good := up == good_up
	return ["%s %s" % ["▲" if up else "▼", text], GOOD if good else BAD]


static func icon_button(kind: String, text: String, px := 22, variation := "") -> Button:
	var b := button(text, variation)
	b.icon = UiIcons.tex(kind, px, cat(kind))
	b.expand_icon = false
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	return b


## A picture tile: a big icon over a short name, for build and recruit choices.
static func tile(kind: String, text: String, px := 32) -> Button:
	var b := button(text, "Tile")
	b.icon = UiIcons.tex(kind, px, cat(kind) if CAT.has(kind) else GILT.lightened(0.2))
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
	b.custom_minimum_size = Vector2(76, 70)
	b.clip_text = true
	return b


static func icon_rect(kind: String, px := 20, col := Color(0, 0, 0, 0)) -> TextureRect:
	var r := TextureRect.new()
	r.texture = UiIcons.tex(kind, px, col if col.a > 0.0 else cat(kind))
	r.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	r.custom_minimum_size = Vector2(px, px)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return r

## One Hangul family, Hahmlet (a sharp, wedge-serifed old-style face, OFL), in three
## weights: medium for reading, bold for labels and buttons, extra bold for titles,
## headings and the names on the map. Cinzel (Roman inscriptional capitals, OFL)
## sets the game's own name. Each weight is a Latin file with the Hangul file and a
## sans (Pretendard) behind it, only for the arrows and stars Hahmlet lacks.
const HAHMLET := "res://assets/fonts/hahmlet/hahmlet-%s-%d-normal.woff"
const SYMBOLS := "res://assets/fonts/Pretendard-SemiBold-symbols.otf"
const CINZEL := "res://assets/fonts/cinzel/cinzel-%s-600-normal.woff"
const OXBLOOD := Color("6e1f1a")      ## the end-turn seal

## Type scale (px), roughly a major third: caption, body, lead, heading, display, title.
## Hangul needs 13 px to stay legible, so nothing reads smaller than SIZE_SMALL.
const SIZE_SMALL := 13
const SIZE_BODY := 15
const SIZE_LEAD := 18
const SIZE_HEADING := 24
const SIZE_DISPLAY := 32
const SIZE_TITLE := 64

static var regular: Font
static var bold: Font
static var display: Font          ## Hahmlet extra bold: titles, nation names, headings
static var numeric: Font          ## Hahmlet bold with tabular figures: dials, counters
static var logo: Font             ## Cinzel: the game's name


static func build() -> Theme:
	# tabular figures everywhere, so numbers in a column line up and do not jitter as they change
	regular = _figures(_hahmlet(500), 0.0)
	bold = _figures(_hahmlet(700), 0.0)
	numeric = bold
	display = _figures(_hahmlet(800), 0.0)
	var cz: FontFile = load(CINZEL % "latin")
	cz.fallbacks = [load(CINZEL % "latin-ext")]
	logo = cz
	var t := Theme.new()
	t.default_font = regular
	t.default_font_size = SIZE_BODY

	# Dialogs and the title card get the full gilt frame...
	var panel := _frame(WALNUT, 2, true)
	t.set_stylebox("panel", "PanelContainer", panel)
	t.set_stylebox("panel", "Panel", panel)
	t.set_stylebox("panel", "PopupPanel", panel)
	# ...panels that live on the map get a thin double rule, like a mount
	# behind glass, and let a little of the painting show through.
	t.set_type_variation("Mount", "PanelContainer")
	t.set_stylebox("panel", "Mount", _mount(Color(WALNUT, 0.93)))
	# resource figures sit in small cartouches
	var pill := StyleBoxFlat.new()
	pill.bg_color = Color(UMBER, 0.0)
	pill.content_margin_left = 6
	pill.content_margin_right = 6
	t.set_type_variation("Pill", "PanelContainer")
	t.set_stylebox("panel", "Pill", pill)

	# A flat, unframed ground for things inside a frame.
	var plain := StyleBoxFlat.new()
	plain.bg_color = UMBER
	plain.set_content_margin_all(8)
	t.set_type_variation("Inset", "PanelContainer")
	t.set_stylebox("panel", "Inset", plain)

	t.set_color("font_color", "Label", IVORY)
	t.set_color("font_color", "RichTextLabel", IVORY)
	t.set_color("default_color", "RichTextLabel", IVORY)
	t.set_font("normal_font", "RichTextLabel", regular)
	t.set_font("bold_font", "RichTextLabel", bold)
	t.set_font_size("normal_font_size", "RichTextLabel", SIZE_BODY)
	t.set_font_size("bold_font_size", "RichTextLabel", SIZE_BODY)

	t.set_type_variation("Heading", "Label")
	t.set_font("font", "Heading", display)
	t.set_font_size("font_size", "Heading", SIZE_HEADING)
	t.set_color("font_color", "Heading", GILT)
	t.set_type_variation("Display", "Label")
	t.set_font("font", "Display", display)
	t.set_font_size("font_size", "Display", SIZE_DISPLAY)
	t.set_color("font_color", "Display", GILT)
	t.set_type_variation("Figure", "Label")
	t.set_font("font", "Figure", numeric)
	t.set_font_size("font_size", "Figure", 20)
	t.set_color("font_color", "Figure", IVORY)
	t.set_type_variation("Title", "Label")
	t.set_font("font", "Title", display)
	t.set_font_size("font_size", "Title", SIZE_TITLE)
	t.set_color("font_color", "Title", GILT)
	t.set_type_variation("Lead", "Label")
	t.set_font_size("font_size", "Lead", SIZE_LEAD)
	t.set_type_variation("Caption", "Label")
	t.set_font_size("font_size", "Caption", SIZE_SMALL)
	t.set_color("font_color", "Caption", IVORY_DIM)

	# Buttons, three weights. Secondary (default): an outlined plate.
	t.set_stylebox("normal", "Button", _button(Color(UMBER, 0.55), GILT_DARK, false))
	t.set_stylebox("hover", "Button", _button(Color(UMBER.lightened(0.1), 0.9), GILT, false))
	t.set_stylebox("pressed", "Button", _button(WALNUT.darkened(0.2), GILT, true))
	t.set_stylebox("hover_pressed", "Button", _button(WALNUT.darkened(0.2), GILT, true))
	t.set_stylebox("disabled", "Button", _button(Color(WALNUT, 0.4), Color(GILT_DARK, 0.35), false))
	t.set_stylebox("focus", "Button", _focus())
	t.set_color("font_color", "Button", IVORY)
	t.set_color("font_hover_color", "Button", Color("fff6e0"))
	t.set_color("font_pressed_color", "Button", GILT.lightened(0.2))
	t.set_color("font_hover_pressed_color", "Button", GILT.lightened(0.2))
	t.set_color("font_disabled_color", "Button", Color(IVORY_DIM, 0.4))
	t.set_color("font_focus_color", "Button", IVORY)
	# Primary: gilt leaf with dark lettering, one per screen.
	t.set_type_variation("PrimaryButton", "Button")
	t.set_stylebox("normal", "PrimaryButton", _button(GILT.darkened(0.08), GILT.lightened(0.25), false))
	t.set_stylebox("hover", "PrimaryButton", _button(GILT.lightened(0.1), Color("f3dc9c"), false))
	t.set_stylebox("pressed", "PrimaryButton", _button(GILT_DARK, GILT, true))
	t.set_font("font", "PrimaryButton", bold)
	t.set_font_size("font_size", "PrimaryButton", SIZE_LEAD)
	t.set_color("font_color", "PrimaryButton", WALNUT)
	t.set_color("font_hover_color", "PrimaryButton", WALNUT.darkened(0.3))
	t.set_color("font_pressed_color", "PrimaryButton", IVORY)
	# Ghost: words only, for quiet choices like map modes and tab tools.
	t.set_type_variation("GhostButton", "Button")
	var ghost := StyleBoxFlat.new()
	ghost.draw_center = false
	ghost.content_margin_left = 8
	ghost.content_margin_right = 8
	ghost.content_margin_top = 4
	ghost.content_margin_bottom = 4
	var ghost_on := ghost.duplicate()
	ghost_on.border_color = GILT
	ghost_on.border_width_bottom = 2
	var ghost_hover := ghost.duplicate()
	ghost_hover.border_color = GILT_DARK
	ghost_hover.border_width_bottom = 1
	t.set_stylebox("normal", "GhostButton", ghost)
	t.set_stylebox("hover", "GhostButton", ghost_hover)
	t.set_stylebox("pressed", "GhostButton", ghost_on)
	t.set_stylebox("hover_pressed", "GhostButton", ghost_on)
	t.set_stylebox("disabled", "GhostButton", ghost)
	t.set_color("font_color", "GhostButton", IVORY_DIM)
	t.set_color("font_hover_color", "GhostButton", IVORY)
	t.set_color("font_pressed_color", "GhostButton", GILT)
	t.set_color("font_hover_pressed_color", "GhostButton", GILT)
	t.set_type_variation("DangerButton", "Button")
	t.set_stylebox("normal", "DangerButton", _button(LAKE.darkened(0.35), LAKE.lightened(0.2), false))
	t.set_stylebox("hover", "DangerButton", _button(LAKE.darkened(0.15), LAKE.lightened(0.4), false))
	t.set_font("font", "DangerButton", bold)

	# Picture tiles for building and recruiting: a raised plate, icon on top.
	t.set_type_variation("Tile", "Button")
	var tile_n := _button(Color(UMBER, 0.9), Color(GILT_DARK, 0.8), false)
	tile_n.content_margin_top = 8
	tile_n.content_margin_left = 4
	tile_n.content_margin_right = 4
	var tile_h := _button(UMBER.lightened(0.12), GILT, false)
	tile_h.content_margin_top = 8
	var tile_d := _button(Color(WALNUT, 0.6), Color(GILT_DARK, 0.3), false)
	tile_d.content_margin_top = 8
	t.set_stylebox("normal", "Tile", tile_n)
	t.set_stylebox("hover", "Tile", tile_h)
	t.set_stylebox("pressed", "Tile", _button(WALNUT.darkened(0.2), GILT, true))
	t.set_stylebox("disabled", "Tile", tile_d)
	t.set_font_size("font_size", "Tile", SIZE_SMALL + 1)
	t.set_constant("h_separation", "Tile", 2)
	t.set_color("icon_disabled_color", "Tile", Color(1, 1, 1, 0.35))
	t.set_color("icon_disabled_color", "Button", Color(1, 1, 1, 0.35))
	# Round icon buttons in the left column (the ledger's drawers).
	t.set_type_variation("RoundButton", "Button")
	for st in ["normal", "hover", "pressed", "hover_pressed"]:
		var rb := StyleBoxFlat.new()
		rb.bg_color = {"normal": Color(WALNUT, 0.94), "hover": UMBER, "pressed": UMBER.lightened(0.08), "hover_pressed": UMBER.lightened(0.08)}[st]
		rb.border_color = GILT if st in ["pressed", "hover_pressed"] else GILT_DARK
		rb.set_border_width_all(3 if st in ["pressed", "hover_pressed"] else 2)
		rb.set_corner_radius_all(30)
		rb.set_content_margin_all(8)
		rb.shadow_color = Color(0, 0, 0, 0.45)
		rb.shadow_size = 4
		t.set_stylebox(st, "RoundButton", rb)
	t.set_stylebox("focus", "RoundButton", _focus())

	# Tabs read as the labels on a drawer front.
	var tab_sel := StyleBoxFlat.new()
	tab_sel.draw_center = false
	tab_sel.border_color = GILT
	tab_sel.border_width_bottom = 2
	tab_sel.set_content_margin_all(6)
	tab_sel.content_margin_left = 9
	tab_sel.content_margin_right = 9
	var tab_un := tab_sel.duplicate()
	tab_un.border_color = Color(GILT_DARK, 0.5)
	tab_un.border_width_bottom = 1
	t.set_stylebox("tab_selected", "TabContainer", tab_sel)
	t.set_stylebox("tab_unselected", "TabContainer", tab_un)
	t.set_stylebox("tab_hovered", "TabContainer", tab_un)
	var tc_panel := StyleBoxFlat.new()
	tc_panel.draw_center = false
	tc_panel.content_margin_top = 12
	t.set_stylebox("panel", "TabContainer", tc_panel)
	t.set_color("font_selected_color", "TabContainer", GILT)
	t.set_color("font_unselected_color", "TabContainer", IVORY_DIM)
	t.set_color("font_hovered_color", "TabContainer", IVORY)
	t.set_font("font", "TabContainer", display)
	t.set_font_size("font_size", "TabContainer", SIZE_LEAD)

	var bar_bg := StyleBoxFlat.new()
	bar_bg.bg_color = WALNUT.darkened(0.3)
	bar_bg.border_color = GILT_DARK
	bar_bg.set_border_width_all(1)
	var bar_fill := StyleBoxFlat.new()
	bar_fill.bg_color = VERDIGRIS
	t.set_stylebox("background", "ProgressBar", bar_bg)
	t.set_stylebox("fill", "ProgressBar", bar_fill)
	t.set_color("font_color", "ProgressBar", IVORY)
	t.set_font_size("font_size", "ProgressBar", SIZE_SMALL)

	var sep := StyleBoxLine.new()
	sep.color = GILT_DARK
	sep.thickness = 1
	t.set_stylebox("separator", "HSeparator", sep)
	t.set_constant("separation", "HSeparator", 10)

	var tip := StyleBoxFlat.new()
	tip.bg_color = WALNUT
	tip.border_color = GILT_DARK
	tip.set_border_width_all(1)
	tip.set_content_margin_all(6)
	t.set_stylebox("panel", "TooltipPanel", tip)
	t.set_color("font_color", "TooltipLabel", IVORY)

	var sb_grab := StyleBoxFlat.new()
	sb_grab.bg_color = GILT_DARK
	var sb_bg := StyleBoxFlat.new()
	sb_bg.bg_color = WALNUT.darkened(0.2)
	t.set_stylebox("grabber", "VScrollBar", sb_grab)
	t.set_stylebox("grabber_highlight", "VScrollBar", sb_grab)
	t.set_stylebox("grabber_pressed", "VScrollBar", sb_grab)
	t.set_stylebox("scroll", "VScrollBar", sb_bg)
	return t


## A picture-frame style box: dark outer line, bevelled gilt moulding, dark inner line.
static func _frame(fill: Color, scale: int, grain: bool) -> StyleBoxTexture:
	var m := 6 * scale          # moulding width
	var size := m * 2 + 16
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for y in size:
		for x in size:
			var d := mini(mini(x, y), mini(size - 1 - x, size - 1 - y))   # distance from the edge
			var c: Color
			if d == 0:
				c = Color(0.06, 0.04, 0.02)
			elif d < m - 1:
				# light falls from the top left: upper and left sides brighter
				var lit := (x < size - 1 - x and x <= y and x <= size - 1 - y) or (y < size - 1 - y and y < x and y < size - 1 - x)
				var t := float(d) / float(m)
				c = GILT.lerp(GILT_DARK, absf(t - 0.35) * 1.4)
				c = c.lightened(0.12) if lit else c.darkened(0.25)
			elif d == m - 1:
				c = Color(0.08, 0.05, 0.03)
			else:
				c = fill
				if grain:
					c = c.lightened(rng.randf_range(-0.03, 0.03))
			img.set_pixel(x, y, c)
	var sb := StyleBoxTexture.new()
	sb.texture = ImageTexture.create_from_image(img)
	sb.texture_margin_left = m
	sb.texture_margin_right = m
	sb.texture_margin_top = m
	sb.texture_margin_bottom = m
	sb.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_TILE
	sb.axis_stretch_vertical = StyleBoxTexture.AXIS_STRETCH_MODE_TILE
	sb.set_content_margin_all(m + 10)
	return sb


## Thin double rule: gilt hairline outside, darker hairline inside, a gap between.
static func _mount(fill: Color) -> StyleBoxTexture:
	var size := 24
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	for y in size:
		for x in size:
			var d := mini(mini(x, y), mini(size - 1 - x, size - 1 - y))
			var c := fill
			if d == 0:
				c = Color(0.05, 0.03, 0.02, 0.9)
			elif d == 1:
				c = GILT.darkened(0.05)
			elif d == 4:
				c = Color(GILT_DARK, 0.9)
			img.set_pixel(x, y, c)
	var sb := StyleBoxTexture.new()
	sb.texture = ImageTexture.create_from_image(img)
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		sb.set_texture_margin(side, 6)
	sb.set_content_margin_all(16)
	return sb


static func _button(fill: Color, edge: Color, sunk: bool) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = fill
	sb.border_color = edge
	sb.set_border_width_all(1)
	if sunk:
		sb.border_width_top = 2
	else:
		sb.border_width_bottom = 2
	sb.set_corner_radius_all(2)
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	return sb


static func _focus() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.draw_center = false
	sb.border_color = IVORY
	sb.set_border_width_all(1)
	sb.expand_margin_left = 2
	sb.expand_margin_right = 2
	sb.expand_margin_top = 2
	sb.expand_margin_bottom = 2
	return sb


## Framed placard used for the main panels.
static func placard(variation := "") -> PanelContainer:
	var p := PanelContainer.new()
	if variation != "":
		p.theme_type_variation = variation
	return p


static func label(text: String, variation := "", wrap := false) -> Label:
	var l := Label.new()
	l.text = text
	if variation != "":
		l.theme_type_variation = variation
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


static func button(text: String, variation := "") -> Button:
	var b := Button.new()
	b.text = text
	if variation != "":
		b.theme_type_variation = variation
	return b


static func _figures(base: Font, spacing: float) -> Font:
	var v := FontVariation.new()
	v.base_font = base
	var ts := TextServerManager.get_primary_interface()
	v.opentype_features = {ts.name_to_tag("tnum"): 1, ts.name_to_tag("lnum"): 1}
	if spacing != 0.0:
		v.spacing_glyph = int(round(spacing))
	return v


static func _hahmlet(weight: int) -> Font:
	var latin: FontFile = load(HAHMLET % ["latin", weight])
	latin.fallbacks = [load(HAHMLET % ["latin-ext", weight]), load(HAHMLET % ["korean", weight]), load(SYMBOLS)]
	return latin
