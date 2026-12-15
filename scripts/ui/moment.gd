class_name MomentView
extends Control
## A big moment: a war declared, a capital fallen, a nation gone, a wonder raised.
## For under three seconds the map darkens behind black bars, the camera pushes in
## on the place, and a painted plate comes up with a Latin word cut in gilt over
## the Korean headline. A click or any key ends it at once.
##
## A painting for a moment, when one is added, is assets/art/events/moment_<kind>.png;
## otherwise the event scene of the same mood, otherwise its ink sketch.

signal finished

const LIFE := 2.8          ## seconds on screen
const FADE_OUT := 0.35
const INK := Color(0.035, 0.027, 0.02)
const ASH := Color("b9b0a0")
## the sky behind an ink sketch: dusk red for war and loss, smoke for other
## powers' ruin, gold for our glories
const SKY := {"bad": Color("b85a40"), "ash": Color("8a8378"), "gilt": Color("d4a24c")}

## kind -> [latin word, event scene, sting, accent]
const LOOK := {
	"war": ["BELLVM", "army", "sting_war", "bad"],
	"war_ours": ["BELLVM", "army", "sting_war", "gilt"],
	"capital_lost": ["VRBS CAPTA", "ruins", "sting_doom", "bad"],
	"capital_taken": ["VRBS CAPTA", "triumph", "sting_glory", "gilt"],
	"capital_world": ["VRBS CAPTA", "ruins", "sting_doom", "ash"],
	"fallen": ["FINIS", "ruins", "sting_doom", "bad"],
	"collapse": ["FINIS", "ruins", "sting_doom", "ash"],
	"collapse_ours": ["VICTORIA", "triumph", "sting_glory", "gilt"],
	"wonder": ["OPVS MAGNVM", "temple", "sting_glory", "gilt"],
	"wonder_world": ["OPVS MAGNVM", "temple", "sting_doom", "ash"],
	"union": ["FOEDVS", "procession", "sting_glory", "gilt"],
	"ambition": ["GLORIA", "triumph", "sting_glory", "gilt"],
}

var m: Dictionary = {}
var _t := 0.0
var _frozen := false
var _leaving := -1.0
var _cam: Camera2D = null
var _from_pos := Vector2.ZERO
var _to_pos := Vector2.ZERO
var _from_zoom := 1.0
var _to_zoom := 1.0
var _world := Vector2.ZERO
var _has_place := false
## Where the player was looking before the moment moved the map; the map goes back there.
var _home_pos := Vector2.ZERO
var _home_zoom := Vector2.ONE

var _vig: GradientTexture2D
var _band: GradientTexture2D
var _dim_a := 0.0
var _plate: Control
var _art: TextureRect
var _kicker: Label
var _title: Label
var _rule: ColorRect
var _sub: Label
var _hint: Label


## What a line of the chronicle is worth as a moment, if anything:
## {kind, pri, title, sub, pid, major}. Higher pri wins a crowded turn; `major`
## marks news about other great powers, which is rationed.
static func classify(l: Dictionary, sim: Simulation) -> Dictionary:
	var me := sim.player
	if me == 0:
		return {}
	var tag := String(l.get("tag", ""))
	var about: Array = l.get("about", [])
	var pid := int(l.get("pid", -1))
	var text := String(l.get("text", ""))
	var ours := me in about
	match tag:
		"war_declared":
			if not ours or about.size() < 2:
				return {}
			var a := sim.nation(int(about[0]))
			var b := sim.nation(int(about[1]))
			if a == null or b == null:
				return {}
			if int(about[0]) == me:
				return {"kind": "war_ours", "pri": 55, "title": "%s에 선전포고" % b.name, "sub": text, "pid": pid}
			return {"kind": "war", "pri": 90, "title": "%s의 선전포고" % a.name, "sub": text, "pid": pid}
		"capital_fall":
			if about.size() < 2:
				return {}
			var loser := sim.nation(int(about[0]))
			var taker := sim.nation(int(about[1]))
			var place := sim.place_name(pid)
			if int(about[0]) == me:
				return {"kind": "capital_lost", "pri": 100, "title": "수도 %s 함락" % place,
					"sub": "%s에게 빼앗겼습니다. 되찾을 때까지 나라가 흔들립니다" % (taker.name if taker else "적"), "pid": pid}
			if int(about[1]) == me:
				return {"kind": "capital_taken", "pri": 80, "title": "%s 함락" % place,
					"sub": "%s의 수도가 우리 손에 들어왔습니다" % (loser.name if loser else "적"), "pid": pid}
			return {"kind": "capital_world", "pri": 40, "title": "%s 함락" % place, "sub": text, "pid": pid, "major": true}
		"collapse":
			var gone := sim.nation(int(about[0])) if not about.is_empty() else null
			var name: String = gone.name if gone else "한 나라"
			if not about.is_empty() and int(about[0]) == me:
				return {"kind": "fallen", "pri": 95, "title": "%s 멸망" % name, "sub": text, "pid": pid}
			if ours:
				return {"kind": "collapse_ours", "pri": 75, "title": "%s 멸망" % name, "sub": text, "pid": pid}
			# a great power falling: was it great a moment ago? its land is gone now,
			# so judge by who took it
			for nid in about.slice(1):
				if sim.is_major(int(nid)):
					return {"kind": "collapse", "pri": 35, "title": "%s 멸망" % name, "sub": text, "pid": pid, "major": true}
			return {}
		"wonder":
			var by := int(about[0]) if not about.is_empty() else 0
			var wname := ""
			for bid in sim.wonder_at:
				if int(sim.wonder_at[bid]) == pid:
					wname = String(sim.rules.building(bid).get("name", ""))
			if wname == "":
				return {}
			if by == me:
				return {"kind": "wonder", "pri": 70, "title": "%s 완성" % wname, "sub": text, "pid": pid}
			if sim.is_major(by):
				return {"kind": "wonder_world", "pri": 30, "title": "%s 완성" % wname, "sub": text, "pid": pid, "major": true}
			return {}
		"union":
			if ours:
				return {"kind": "union", "pri": 65, "title": "두 나라가 하나로", "sub": text, "pid": pid}
		"ambition":
			if ours:
				var nm := me
				var n := sim.nation(nm)
				return {"kind": "ambition", "pri": 60, "title": "야망을 이루다", "sub": text, "pid": n.capital if n else -1}
	return {}


static func accent_of(kind: String) -> Color:
	match String(LOOK.get(kind, LOOK["war"])[3]):
		"bad": return UiTheme.BAD
		"ash": return ASH
	return UiTheme.GILT


## The picture: a painting made for the moment, the event scene of that mood,
## or the ink sketch of it.
static func art_for(kind: String, seed: int) -> Texture2D:
	var t := EventArt.painting("moment_" + kind.trim_suffix("_ours").trim_suffix("_world"))
	if t != null:
		return t
	var scene := String(LOOK.get(kind, LOOK["war"])[1])
	t = EventArt.painting(scene)
	if t != null:
		return t
	return EventArt.tex(scene, seed)


func play(moment: Dictionary, cam: Camera2D, world_pos = null) -> void:
	m = moment
	_cam = cam
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_ALL
	_build()
	if cam != null and world_pos != null:
		_has_place = true
		_world = world_pos
		_home_pos = cam.position
		_home_zoom = cam.zoom
		# an event scene (EventCamera) already gliding: home is where it started
		var ec: Node = cam.get_tree().get_first_node_in_group(&"event_cam") if cam.is_inside_tree() else null
		if ec != null and ec.has_method("take_home"):
			var h: Array = ec.call("take_home")
			if not h.is_empty():
				_home_pos = h[0]
				_home_zoom = h[1]
		var vp := get_viewport_rect().size
		_to_zoom = clampf(maxf(cam.zoom.x, 2.4), 1.0, 6.0)
		_from_zoom = _to_zoom * 0.86
		# the place sits low on the screen, under the plate and the headline
		_to_pos = _world - Vector2(0, vp.y * 0.27 / _to_zoom)
		_from_pos = _to_pos + (cam.position - _to_pos).limit_length(vp.x * 0.06 / _from_zoom)
	var look: Array = LOOK.get(String(m.get("kind", "war")), LOOK["war"])
	Sfx.play(String(look[2]))
	_apply()


func freeze_at(t: float) -> void:
	_frozen = true
	_t = t
	_apply()


func _build() -> void:
	var kind := String(m.get("kind", "war"))
	var look: Array = LOOK.get(kind, LOOK["war"])
	var accent := accent_of(kind)
	var vp := get_viewport_rect().size
	size = vp
	# the dark falls hardest at the edges and under the words, and leaves the
	# place itself (low in the middle) in the light
	_vig = GradientTexture2D.new()
	var vg := Gradient.new()
	vg.set_offset(0, 0.0)
	vg.set_color(0, Color(INK, 0.0))
	vg.set_offset(1, 1.0)
	vg.set_color(1, Color(INK, 0.85))
	vg.add_point(0.45, Color(INK, 0.25))
	_vig.gradient = vg
	_vig.fill = GradientTexture2D.FILL_RADIAL
	_vig.fill_from = Vector2(0.5, 0.77)
	_vig.fill_to = Vector2(1.08, 0.77)
	_vig.width = 256
	_vig.height = 144
	_band = GradientTexture2D.new()
	var bg := Gradient.new()
	bg.set_color(0, Color(INK, 0.0))
	bg.set_color(1, Color(INK, 0.0))
	bg.add_point(0.22, Color(INK, 0.82))
	bg.add_point(0.78, Color(INK, 0.82))
	_band.gradient = bg
	_band.fill_from = Vector2(0, 0)
	_band.fill_to = Vector2(0, 1)
	_band.width = 4
	_band.height = 64
	var pw := minf(660.0, vp.x - 120.0)
	var ph := roundf(pw / 2.48)
	var top := vp.y * 0.12 + 22.0
	# the plate: the picture behind a thin gilt double rule
	_plate = Control.new()
	_plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_plate.position = Vector2((vp.x - pw) * 0.5, top)
	_plate.size = Vector2(pw, ph)
	_plate.pivot_offset = _plate.size * 0.5
	add_child(_plate)
	var clip := Control.new()
	clip.clip_contents = true
	clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip.set_anchors_preset(Control.PRESET_FULL_RECT)
	_plate.add_child(clip)
	# a lit sky behind the ink sketch, in the moment's colour, as on the event scroll
	var sky := ColorRect.new()
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/event_canvas.gdshader")
	mat.set_shader_parameter("seed", float(hash(kind) % 97))
	mat.set_shader_parameter("sky", SKY.get(String(look[3]), SKY["gilt"]))
	mat.set_shader_parameter("ink_mode", true)
	sky.material = mat
	sky.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sky.set_anchors_preset(Control.PRESET_FULL_RECT)
	clip.add_child(sky)
	_art = TextureRect.new()
	_art.texture = art_for(kind, hash(String(m.get("title", ""))) & 0xffff)
	_art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_art.size = Vector2(pw, ph)
	_art.pivot_offset = _art.size * 0.5
	clip.add_child(_art)
	# a little of the mood's colour washed over the bottom of the picture
	var wash := TextureRect.new()
	var g := Gradient.new()
	g.set_color(0, Color(INK, 0.0))
	g.set_color(1, Color(INK.lerp(accent, 0.18), 0.82))
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill_from = Vector2(0, 0.35)
	gt.fill_to = Vector2(0, 1)
	wash.texture = gt
	wash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wash.set_anchors_preset(Control.PRESET_FULL_RECT)
	clip.add_child(wash)
	var frame := Panel.new()
	var sb := StyleBoxFlat.new()
	sb.draw_center = false
	sb.border_color = UiTheme.GILT
	sb.set_border_width_all(2)
	sb.expand_margin_left = 7
	sb.expand_margin_right = 7
	sb.expand_margin_top = 7
	sb.expand_margin_bottom = 7
	sb.shadow_color = Color(0, 0, 0, 0.6)
	sb.shadow_size = 24
	frame.add_theme_stylebox_override("panel", sb)
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	_plate.add_child(frame)
	var inner := Panel.new()
	var sb2 := StyleBoxFlat.new()
	sb2.draw_center = false
	sb2.border_color = Color(UiTheme.GILT, 0.55)
	sb2.set_border_width_all(1)
	sb2.expand_margin_left = 2
	sb2.expand_margin_right = 2
	sb2.expand_margin_top = 2
	sb2.expand_margin_bottom = 2
	inner.add_theme_stylebox_override("panel", sb2)
	inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inner.set_anchors_preset(Control.PRESET_FULL_RECT)
	_plate.add_child(inner)
	var y := top + ph + 26.0
	# the Latin word, cut wide like an inscription
	_kicker = Label.new()
	var fv := FontVariation.new()
	fv.base_font = UiTheme.logo if UiTheme.logo != null else UiTheme.display
	fv.spacing_glyph = 9
	_kicker.add_theme_font_override("font", fv)
	_kicker.add_theme_font_size_override("font_size", 24)
	_kicker.add_theme_color_override("font_color", accent.lerp(UiTheme.GILT, 0.35))
	_kicker.text = String(look[0])
	_center(_kicker, y, vp.x)
	add_child(_kicker)
	_title = Label.new()
	_title.add_theme_font_override("font", UiTheme.display)
	_title.add_theme_font_size_override("font_size", 66 if String(m.get("title", "")).length() <= 12 else 54)
	_title.add_theme_color_override("font_color", UiTheme.IVORY)
	_title.add_theme_color_override("font_outline_color", INK)
	_title.add_theme_constant_override("outline_size", 12)
	_title.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.55))
	_title.add_theme_constant_override("shadow_offset_y", 4)
	_title.text = String(m.get("title", ""))
	_center(_title, y + 30.0, vp.x)
	add_child(_title)
	_rule = ColorRect.new()
	_rule.color = accent
	_rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rule.size = Vector2(0, 2)
	_rule.position = Vector2(vp.x * 0.5, y + 134.0)
	add_child(_rule)
	_sub = Label.new()
	_sub.add_theme_font_override("font", UiTheme.regular)
	_sub.add_theme_font_size_override("font_size", 19)
	_sub.add_theme_color_override("font_color", UiTheme.IVORY_DIM)
	_sub.add_theme_color_override("font_outline_color", INK)
	_sub.add_theme_constant_override("outline_size", 6)
	_sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_sub.text = String(m.get("sub", ""))
	_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_sub.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sub.size = Vector2(minf(760.0, vp.x - 80.0), 60)
	_sub.position = Vector2((vp.x - _sub.size.x) * 0.5, y + 146.0)
	add_child(_sub)
	_hint = Label.new()
	_hint.add_theme_font_override("font", UiTheme.regular)
	_hint.add_theme_font_size_override("font_size", UiTheme.SIZE_SMALL)
	_hint.add_theme_color_override("font_color", Color(UiTheme.IVORY_DIM, 0.7))
	_hint.text = "클릭하면 넘어갑니다"
	_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_hint.size = Vector2(300, 20)
	_hint.position = Vector2(vp.x - 330.0, vp.y - vp.y * 0.12 * 0.5 - 10.0)
	add_child(_hint)


func _center(l: Label, y: float, w: float) -> void:
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.size = Vector2(w, 0)
	l.position = Vector2(0, y)


static func _ease(x: float) -> float:
	x = clampf(x, 0.0, 1.0)
	return 1.0 - pow(1.0 - x, 3.0)


static func _win(t: float, a: float, d: float) -> float:
	return _ease((t - a) / d)


func _process(delta: float) -> void:
	if not _frozen:
		_t += delta
		if _leaving < 0.0 and _t >= LIFE:
			_leaving = _t
		if _leaving >= 0.0 and _t >= _leaving + FADE_OUT:
			_end()
			return
	_apply()


func _apply() -> void:
	var out := 1.0 if _leaving < 0.0 else 1.0 - clampf((_t - _leaving) / FADE_OUT, 0.0, 1.0)
	var vp := get_viewport_rect().size
	_dim_a = _win(_t, 0.0, 0.35) * out
	_plate.modulate.a = _win(_t, 0.08, 0.4) * out
	var s := 0.965 + 0.035 * _win(_t, 0.08, 0.5)
	_plate.scale = Vector2(s, s)
	# a slow drift into the picture the whole time
	var k := 1.0 + 0.07 * clampf(_t / LIFE, 0.0, 1.0)
	_art.scale = Vector2(k, k)
	_kicker.modulate.a = _win(_t, 0.32, 0.3) * out
	_title.modulate.a = _win(_t, 0.42, 0.32) * out
	_title.position.y = _plate.position.y + _plate.size.y + 56.0 + 14.0 * (1.0 - _win(_t, 0.42, 0.45))
	var rw := 380.0 * _win(_t, 0.6, 0.5)
	_rule.size.x = rw
	_rule.position.x = vp.x * 0.5 - rw * 0.5
	_rule.modulate.a = out
	_sub.modulate.a = _win(_t, 0.75, 0.35) * out
	_hint.modulate.a = _win(_t, 0.9, 0.4) * out
	if _cam != null and _has_place and is_instance_valid(_cam):
		var p := _ease(_t / LIFE)
		var pos := _from_pos.lerp(_to_pos, p)
		var zm := Vector2.ONE * lerpf(_from_zoom, _to_zoom, p)
		if _leaving >= 0.0:
			# fading out: glide back to where the player was looking
			var b := _ease(1.0 - out)
			pos = pos.lerp(_home_pos, b)
			zm = zm.lerp(_home_zoom, b)
		_cam.position = pos
		_cam.zoom = zm
	queue_redraw()


func _draw() -> void:
	var vp := get_viewport_rect().size
	var out := 1.0 if _leaving < 0.0 else 1.0 - clampf((_t - _leaving) / FADE_OUT, 0.0, 1.0)
	# the map goes dark, most at the edges, with a darker band under the words
	draw_rect(Rect2(Vector2.ZERO, vp), Color(INK, 0.38 * _dim_a))
	draw_texture_rect(_vig, Rect2(Vector2.ZERO, vp), false, Color(1, 1, 1, _dim_a))
	var ty := _plate.position.y + _plate.size.y + 4.0
	draw_texture_rect(_band, Rect2(0, ty, vp.x, 210.0), false, Color(1, 1, 1, _dim_a))
	# black bars, sliding in from the edges
	var bar := vp.y * 0.12 * _win(_t, 0.0, 0.4)
	if _leaving >= 0.0:
		bar *= out
	draw_rect(Rect2(0, 0, vp.x, bar), INK)
	draw_rect(Rect2(0, vp.y - bar, vp.x, bar), INK)
	draw_line(Vector2(0, bar), Vector2(vp.x, bar), Color(UiTheme.GILT_DARK, 0.6 * out), 1.0)
	draw_line(Vector2(0, vp.y - bar), Vector2(vp.x, vp.y - bar), Color(UiTheme.GILT_DARK, 0.6 * out), 1.0)
	# the place itself: a ring that settles onto it
	if _has_place and _cam != null and is_instance_valid(_cam):
		var at: Vector2 = get_global_transform_with_canvas().affine_inverse() * (_cam.get_canvas_transform() * _world)
		var a := _win(_t, 0.5, 0.4) * out
		var r := 46.0 - 18.0 * _win(_t, 0.5, 0.7)
		var col := accent_of(String(m.get("kind", "war")))
		draw_arc(at, r, 0, TAU, 48, Color(col, 0.9 * a), 2.5, true)
		draw_arc(at, r + 7.0, 0, TAU, 48, Color(col, 0.35 * a), 1.2, true)
		for i in 4:
			var ang := TAU * i / 4.0 + PI * 0.25
			var d := Vector2.from_angle(ang)
			draw_line(at + d * (r + 10.0), at + d * (r + 22.0), Color(col, 0.8 * a), 2.0, true)


func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and (e as InputEventMouseButton).pressed:
		skip()
		accept_event()


func _unhandled_key_input(e: InputEvent) -> void:
	if e.is_pressed():
		skip()
		get_viewport().set_input_as_handled()


func skip() -> void:
	if _frozen or _leaving >= 0.0:
		return
	# finish the push at once, then fade quickly
	_t = maxf(_t, LIFE - 0.01)
	_leaving = _t
	_apply()


func _end() -> void:
	if _cam != null and _has_place and is_instance_valid(_cam):
		_cam.position = _home_pos
		_cam.zoom = _home_zoom
		if _cam.has_method("clamp_view"):
			_cam.call("clamp_view")
	finished.emit()
	queue_free()
