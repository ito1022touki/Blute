class_name RichTip
extends Control
## Attach to any control with a tooltip: the tooltip is drawn with colour.
## Signed figures read green when they help and red when they hurt, and the
## first line is the title. Lines that start with "!" are warnings (red).

const SCRIPT_PATH := "res://scripts/ui/rich_tip.gd"
static var _re: RegEx


## Give a control (and everything under it that has a tooltip) coloured tooltips.
static func apply_tree(node: Node) -> void:
	if node is Control and node.get_script() == null and String(node.tooltip_text) != "":
		var tip: String = node.tooltip_text
		node.set_script(load(SCRIPT_PATH))
		node.tooltip_text = tip
	for c in node.get_children():
		apply_tree(c)


static func colorize(text: String, title_line := true) -> String:
	if _re == null:
		_re = RegEx.new()
		_re.compile("(?<![0-9A-Za-z가-힣.])([+\\-−▲▼][0-9]+(?:[.,][0-9]+)*%?)")
	var good := UiTheme.GOOD.to_html(false)
	var bad := UiTheme.BAD.to_html(false)
	var out := []
	var lines := text.split("\n")
	for i in lines.size():
		var l: String = lines[i].replace("[", "[lb]")
		if l.begins_with("!"):
			out.append("[color=#%s]%s[/color]" % [bad, l.substr(1)])
			continue
		var res := ""
		var pos := 0
		for m in _re.search_all(l):
			res += l.substr(pos, m.get_start() - pos)
			var s := m.get_string()
			var neg := s.begins_with("-") or s.begins_with("−") or s.begins_with("▼")
			# more of it is worse (군 불만 +6): UiText.WORSE stands just before the figure
			if m.get_start() > 0 and l.substr(m.get_start() - 1, 1) == UiText.WORSE:
				neg = not neg
			var digits := s.substr(1).replace(",", "").replace("%", "")
			if digits.is_valid_float() and digits.to_float() == 0.0:
				res += "[color=#9c9484]%s[/color]" % s      # nothing gained or lost: plain
			else:
				res += "[b][color=#%s]%s[/color][/b]" % [bad if neg else good, s]
			pos = m.get_end()
		res += l.substr(pos)
		if i == 0 and title_line:
			res = "[b][color=#%s]%s[/color][/b]" % [UiTheme.GILT.lightened(0.25).to_html(false), res]
		out.append(res)
	return "\n".join(out)


func _make_custom_tooltip(for_text: String) -> Object:
	return make(for_text)


## The coloured tooltip itself, for controls that have a script of their own
## (they call this from their own _make_custom_tooltip).
static func make(for_text: String) -> Control:
	var r := RichTextLabel.new()
	r.bbcode_enabled = true
	r.fit_content = true
	r.scroll_active = false
	r.autowrap_mode = TextServer.AUTOWRAP_OFF
	r.add_theme_color_override("default_color", UiTheme.IVORY)
	if UiTheme.regular != null:
		r.add_theme_font_override("normal_font", UiTheme.regular)
	if UiTheme.bold != null:
		r.add_theme_font_override("bold_font", UiTheme.bold)
	r.add_theme_font_size_override("normal_font_size", 15)
	r.add_theme_font_size_override("bold_font_size", 15)
	r.text = colorize(for_text)
	# width of the longest line, so the box hugs the text without wrapping
	var f: Font = UiTheme.regular if UiTheme.regular != null else ThemeDB.fallback_font
	var w := 0.0
	for l in for_text.split("\n"):
		w = maxf(w, f.get_string_size(l, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x)
	r.custom_minimum_size = Vector2(minf(w + 24.0, 560.0), 0)
	if w + 24.0 > 560.0:
		r.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return r
