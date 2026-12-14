class_name UiTheme
extends RefCounted
## The look of Blüte: the map is the painting, the interface is gilt-framed
## museum placards hung on dark walnut. Frames are drawn into small images at
## start-up and nine-sliced, so no image files are needed.

const WALNUT := Color("241811")      ## panel ground
const UMBER := Color("35251a")       ## raised areas, tabs, inputs
const GILT := Color("c8a04f")        ## frames, highlights, headings
const GILT_DARK := Color("7a5a24")
const IVORY := Color("eadfc6")       ## text
const IVORY_DIM := Color("b5a789")   ## secondary text
const VERDIGRIS := Color("5e8f7f")   ## good news, own things, progress
const LAKE := Color("9a3030")        ## war, danger, losses

const FONT_REGULAR := "res://assets/fonts/NanumMyeongjo-Regular.ttf"
const FONT_BOLD := "res://assets/fonts/NanumMyeongjo-Bold.ttf"

## Type scale (px): caption, body, lead, heading, title.
const SIZE_SMALL := 13
const SIZE_BODY := 15
const SIZE_LEAD := 18
const SIZE_HEADING := 22
const SIZE_TITLE := 40

static var regular: Font
static var bold: Font


static func build() -> Theme:
	regular = load(FONT_REGULAR)
	bold = load(FONT_BOLD)
	var t := Theme.new()
	t.default_font = regular
	t.default_font_size = SIZE_BODY

	var panel := _frame(WALNUT, 2, true)
	t.set_stylebox("panel", "PanelContainer", panel)
	t.set_stylebox("panel", "Panel", panel)
	t.set_stylebox("panel", "PopupPanel", panel)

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
	t.set_font("font", "Heading", bold)
	t.set_font_size("font_size", "Heading", SIZE_HEADING)
	t.set_color("font_color", "Heading", GILT)
	t.set_type_variation("Title", "Label")
	t.set_font("font", "Title", bold)
	t.set_font_size("font_size", "Title", SIZE_TITLE)
	t.set_color("font_color", "Title", GILT)
	t.set_type_variation("Lead", "Label")
	t.set_font_size("font_size", "Lead", SIZE_LEAD)
	t.set_type_variation("Caption", "Label")
	t.set_font_size("font_size", "Caption", SIZE_SMALL)
	t.set_color("font_color", "Caption", IVORY_DIM)

	# Buttons: a small gilt bevel; pressed sinks in.
	t.set_stylebox("normal", "Button", _button(UMBER, GILT_DARK, false))
	t.set_stylebox("hover", "Button", _button(UMBER.lightened(0.08), GILT, false))
	t.set_stylebox("pressed", "Button", _button(WALNUT, GILT, true))
	t.set_stylebox("hover_pressed", "Button", _button(WALNUT, GILT, true))
	t.set_stylebox("disabled", "Button", _button(WALNUT, UMBER.lightened(0.15), false))
	t.set_stylebox("focus", "Button", _focus())
	t.set_color("font_color", "Button", IVORY)
	t.set_color("font_hover_color", "Button", Color.WHITE)
	t.set_color("font_pressed_color", "Button", GILT)
	t.set_color("font_hover_pressed_color", "Button", GILT)
	t.set_color("font_disabled_color", "Button", IVORY_DIM.darkened(0.35))
	t.set_color("font_focus_color", "Button", IVORY)
	# The one strong action on a screen (end turn, start game).
	t.set_type_variation("PrimaryButton", "Button")
	t.set_stylebox("normal", "PrimaryButton", _button(GILT_DARK, GILT, false))
	t.set_stylebox("hover", "PrimaryButton", _button(GILT_DARK.lightened(0.12), GILT.lightened(0.2), false))
	t.set_font("font", "PrimaryButton", bold)
	t.set_font_size("font_size", "PrimaryButton", SIZE_LEAD)
	t.set_color("font_color", "PrimaryButton", IVORY)
	t.set_type_variation("DangerButton", "Button")
	t.set_stylebox("normal", "DangerButton", _button(LAKE.darkened(0.45), LAKE, false))
	t.set_stylebox("hover", "DangerButton", _button(LAKE.darkened(0.3), LAKE.lightened(0.2), false))

	# Tabs read as the labels on a drawer front.
	var tab_sel := StyleBoxFlat.new()
	tab_sel.bg_color = WALNUT
	tab_sel.border_color = GILT
	tab_sel.border_width_top = 2
	tab_sel.set_content_margin_all(6)
	tab_sel.content_margin_left = 10
	tab_sel.content_margin_right = 10
	var tab_un := tab_sel.duplicate()
	tab_un.bg_color = UMBER.darkened(0.2)
	tab_un.border_color = GILT_DARK
	tab_un.border_width_top = 1
	t.set_stylebox("tab_selected", "TabContainer", tab_sel)
	t.set_stylebox("tab_unselected", "TabContainer", tab_un)
	t.set_stylebox("tab_hovered", "TabContainer", tab_un)
	var tc_panel := StyleBoxFlat.new()
	tc_panel.bg_color = WALNUT
	tc_panel.set_content_margin_all(10)
	t.set_stylebox("panel", "TabContainer", tc_panel)
	t.set_color("font_selected_color", "TabContainer", GILT)
	t.set_color("font_unselected_color", "TabContainer", IVORY_DIM)
	t.set_color("font_hovered_color", "TabContainer", IVORY)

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


static func _button(fill: Color, edge: Color, sunk: bool) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = fill
	sb.border_color = edge
	sb.set_border_width_all(1)
	if sunk:
		sb.border_width_top = 2
	else:
		sb.border_width_bottom = 2
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 5
	sb.content_margin_bottom = 5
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
static func placard() -> PanelContainer:
	return PanelContainer.new()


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
