class_name UiAudit
extends RefCounted
## Looks over the screen's panels for the faults a player notices first:
## a panel running off the edge of the window, two panels lying on top of
## each other, a child spilling out of its panel, a caption cut short.
## Used by the screenshot tool (--uicheck=1) at many window sizes and scales.
## A panel meant to sit on another (a tab on its frame, a toast) carries the
## meta "ui_overlay_ok".

const TOL := 2.0


static func _name(c: Control) -> String:
	if c.has_meta("ui_name"):
		return String(c.get_meta("ui_name"))
	var t := _first_text(c, 0)
	return "%s%s" % [c.get_class(), (" '" + t + "'") if t != "" else ""]


static func _first_text(c: Node, depth: int) -> String:
	if depth > 6:
		return ""
	if c is Label and String((c as Label).text).strip_edges() != "":
		return String((c as Label).text).strip_edges().left(14)
	if c is Button and String((c as Button).text).strip_edges() != "":
		return String((c as Button).text).strip_edges().left(14)
	for k in c.get_children():
		var t := _first_text(k, depth + 1)
		if t != "":
			return t
	return ""


## What a panel really covers: an invisible box that only lays out its
## children (mouse passes through it) covers just what those children cover.
static func _visible_rect(c: Control) -> Rect2:
	if c.mouse_filter != Control.MOUSE_FILTER_IGNORE or not (c is Container):
		return c.get_global_rect()
	var r := Rect2()
	var any := false
	for k in c.get_children():
		if k is Control and (k as Control).is_visible_in_tree():
			var kr := _visible_rect(k as Control)
			if kr.size.x < 1.0 or kr.size.y < 1.0:
				continue
			r = kr if not any else r.merge(kr)
			any = true
	return r


## The panels laid straight on the HUD, without full-screen overlays.
static func _tops(hud: Control) -> Array:
	var vp := hud.get_viewport_rect().size
	var out := []
	for k in hud.get_children():
		if not (k is Control) or not (k as Control).is_visible_in_tree():
			continue
		var c := k as Control
		var r := _visible_rect(c)
		if r.size.x < 3.0 or r.size.y < 3.0:
			continue
		if r.size.x * r.size.y > vp.x * vp.y * 0.5:
			continue    # a full-screen layer
		if c.mouse_filter == Control.MOUSE_FILTER_IGNORE and not (c is Container):
			continue
		out.append(c)
	return out


static func run(hud: Control) -> Array:
	var vp := Rect2(Vector2.ZERO, hud.get_viewport_rect().size)
	var out := []
	var tops := _tops(hud)
	for c in tops:
		var r: Rect2 = _visible_rect(c)
		if r.position.x < -TOL or r.position.y < -TOL or r.end.x > vp.end.x + TOL or r.end.y > vp.end.y + TOL:
			out.append("화면 밖: %s %s" % [_name(c), _rs(r)])
	for i in tops.size():
		for j in range(i + 1, tops.size()):
			var a: Control = tops[i]
			var b: Control = tops[j]
			if a.has_meta("ui_overlay_ok") or b.has_meta("ui_overlay_ok"):
				continue
			var ov := _visible_rect(a).intersection(_visible_rect(b))
			if ov.size.x > TOL * 2 and ov.size.y > TOL * 2:
				out.append("겹침: %s / %s (%dx%d)" % [_name(a), _name(b), int(ov.size.x), int(ov.size.y)])
	for c in tops:
		if (c as Control).mouse_filter != Control.MOUSE_FILTER_IGNORE:
			_inside(c, (c as Control).get_global_rect(), out, _name(c), 0)
	return out


## Children spilling out of their top panel, and captions cut short.
static func _inside(n: Node, frame: Rect2, out: Array, top: String, depth: int) -> void:
	if depth > 12:
		return
	for k in n.get_children():
		if not (k is Control) or not (k as Control).is_visible_in_tree():
			continue
		var c := k as Control
		if c is ScrollContainer:
			continue    # scrolls on purpose
		var r := c.get_global_rect()
		if r.size.x > 1.0 and r.size.y > 1.0:
			if r.end.x > frame.end.x + TOL * 2 or r.end.y > frame.end.y + TOL * 2 or r.position.x < frame.position.x - TOL * 2 or r.position.y < frame.position.y - TOL * 2:
				out.append("넘침: %s 안의 %s %s > %s" % [top, _name(c), _rs(r), _rs(frame)])
				continue
		var mt: Texture2D = null
		if c is Button:
			mt = (c as Button).icon
		elif c is TextureRect:
			mt = (c as TextureRect).texture
		if mt != null and mt.has_meta("medal"):
			var why := medal_fault(mt)
			if why != "":
				out.append("그림 어긋남: %s 안의 %s (%s)" % [top, _name(c), why])
		if c is Label:
			var l := c as Label
			# cut hard, with no "…" to show there is more
			if l.autowrap_mode == TextServer.AUTOWRAP_OFF and l.text != "" and l.clip_text and l.text_overrun_behavior == TextServer.OVERRUN_NO_TRIMMING:
				var f := l.get_theme_font("font")
				var fs := l.get_theme_font_size("font_size")
				var w := 0.0
				for line in l.text.split("\n"):
					w = maxf(w, f.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x)
				if w > l.size.x + 1.0:
					out.append("글자 잘림: %s 안의 '%s'" % [top, l.text.left(16)])
		_inside(c, frame, out, top, depth + 1)


## A medal must be one round shape centred in its square. "" when it is.
static func medal_fault(t: Texture2D) -> String:
	var img := t.get_image()
	if img == null:
		return ""
	var bb := img.get_used_rect()
	var w := float(img.get_width())
	if bb.size.x <= 0:
		return "비어 있음"
	var off := (Vector2(bb.position) + Vector2(bb.size) / 2.0) - Vector2(w, float(img.get_height())) / 2.0
	if off.length() > maxf(1.5, w * 0.04):
		return "가운데서 %.0f,%.0f 벗어남" % [off.x / w * 38.0, off.y / w * 38.0]
	if float(bb.size.x) < w * 0.8 or float(bb.size.y) < w * 0.8:
		return "너무 작음"
	# the picture on the coin: where the medal differs from a blank coin, its
	# middle must be the coin's middle
	var blank := UiMaterial.coin(int(w), Color("c29550"), Color("221c16")).get_image()
	if blank != null and blank.get_width() == img.get_width():
		var a := img.duplicate() as Image
		a.convert(Image.FORMAT_RGBA8)
		blank = blank.duplicate() as Image
		blank.convert(Image.FORMAT_RGBA8)
		var sum := Vector2.ZERO
		var n := 0.0
		for y in img.get_height():
			for x in img.get_width():
				var d := a.get_pixel(x, y) - blank.get_pixel(x, y)
				var m := absf(d.r) + absf(d.g) + absf(d.b) + absf(d.a)
				if m > 0.3:
					sum += Vector2(x + 0.5, y + 0.5) * m
					n += m
		if n > 0.0:
			var c := sum / n - Vector2(w, w) / 2.0
			if c.length() > w * 0.145:     # a drawn icon leans a little (sling, levy); a slipped one is 6+ px off on 38
				return "그림이 가운데서 %.0f,%.0f 벗어남" % [c.x / w * 38.0, c.y / w * 38.0]
	return ""


static func _rs(r: Rect2) -> String:
	return "[%d,%d %dx%d]" % [int(r.position.x), int(r.position.y), int(r.size.x), int(r.size.y)]


## The tree under one panel with each control's size and least size (debugging).
static func dump(hud: Control, name: String) -> void:
	for k in hud.get_children():
		if k is Control and String((k as Control).get_meta("ui_name", "")) == name:
			_dump(k, 0)


static func _dump(c: Node, depth: int) -> void:
	if depth > 8 or not (c is Control) or not (c as Control).visible:
		return
	var x := c as Control
	print("UIDUMP %s%s %s min=%dx%d %s" % ["  ".repeat(depth), x.get_class(), _rs(x.get_global_rect()), int(x.get_combined_minimum_size().x), int(x.get_combined_minimum_size().y), _first_text(x, 4)])
	for k in c.get_children():
		_dump(k, depth + 1)
