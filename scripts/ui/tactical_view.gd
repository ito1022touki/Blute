class_name TacticalView
extends Control
## A field battle seen from above, painted like the campaign map it comes from:
## the ground takes the map's own colours around the province, and each unit is
## a little formation of painted soldiers in its nation's colours, with a small
## name plate. Ink arrows show every order. The player's army stands at the bottom.
##
## The one loud thing is the field and its soldiers; the side panel and buttons
## stay in the game's quiet walnut-and-gilt.

signal finished(tb: TacticalBattle)

const PANEL_W := 404.0
const HEAD_H := 70.0
const FOOT_H := 66.0
const BAND_H := 92.0          ## reserve strip at the top (enemy) and bottom (us)
const BW := 116.0             ## a unit's footprint: soldiers above, name plate below
const BH := 88.0
const FIG_H := 66.0           ## height of the soldiers' part
const FEAT := {"": 0, "hill": 1, "forest": 2, "marsh": 3, "river": 4, "town": 5}
const ROUND_T := 1.5          ## seconds the picture of a round takes
const INK := Color("23170c")
const PAPER := Color("efe2c2")

const GROUND := {"plains": Color("8f9a5e"), "desert": Color("cdb37c"), "hills": Color("8b8a5c"),
	"mountains": Color("85806a"), "marsh": Color("6f7d5d"), "tundra": Color("a3a58f"), "ice": Color("c9cfc9")}
const FORM_GLYPH := {"line": "횡대", "deep": "종대", "wedge": "쐐기", "testudo": "방패벽", "skirmish": "산개"}
const UNIT_ICON := {"spearman": "spear", "archer": "bow", "chariot": "chariot", "swordsman": "army",
	"cavalry": "horse", "siege": "siege", "levy": "levy", "slinger": "sling", "light_cav": "horse",
	"horse_archer": "horse_archer", "elephant": "elephant", "trireme": "ship"}

var tb: TacticalBattle
var sim: Simulation
var me := "a"
var foe := "d"
var sel := -1

var field_rect: ColorRect
var ground: Control
var overlay: Control
var map_center := Vector2(-1, -1)   ## the province on the campaign map, in map pixels
var fx := {}                  ## block id -> {"charge", "clash", "rout"} for the round's picture
var panel_box: VBoxContainer
var log_rt: RichTextLabel
var head_box: HBoxContainer
var foot_box: HBoxContainer

var anim := 1.0               ## 0..1 through the current round's picture
var prev_pos := {}            ## block id -> Vector2 (top-left) before the round
var cur_pos := {}             ## block id -> Vector2 after it
var shots: Array = []         ## [from, to] screen points
var bursts: Array = []        ## [point, strength]
var floats: Array = []        ## [point, text, colour]
var _clock := 0.0
var widths := {}               ## block id -> width: a lone unit spreads to fill its sector
var hold_frame := false        ## screenshots: keep the round's picture where it is


func open(battle: TacticalBattle, s: Simulation) -> void:
	tb = battle
	sim = s
	me = tb.player_side if tb.player_side != "" else "a"
	foe = "d" if me == "a" else "a"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_ALL
	var back := ColorRect.new()
	back.color = Color("14110d")
	back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(back)
	field_rect = ColorRect.new()
	field_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/battle_field.gdshader")
	field_rect.material = mat
	add_child(field_rect)
	_setup_field(mat)
	ground = Control.new()
	ground.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ground.draw.connect(_draw_ground)
	add_child(ground)
	overlay = Control.new()
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.draw.connect(_draw_overlay)
	add_child(overlay)
	_build_chrome()
	resized.connect(_layout)
	_layout.call_deferred()
	_place_all(true)
	_refresh()
	grab_focus.call_deferred()


# ------------------------------------------------------------------ geometry

func _field() -> Rect2:
	return Rect2(0, HEAD_H, size.x - PANEL_W, size.y - HEAD_H - FOOT_H)


func _col(s: int) -> Rect2:
	var f := _field()
	var w := f.size.x / 3.0
	return Rect2(f.position.x + w * s, f.position.y + BAND_H, w, f.size.y - BAND_H * 2.0)


func _gap_px() -> float:
	return _field().size.y * 0.048


## Y of a side's front row in a sector (top-left corner of the counters).
func _front_y(side: String, s: int) -> float:
	var c := _col(s)
	var mid := c.position.y + c.size.y * 0.5
	var g := float(tb.gaps[s]) * _gap_px() + 6.0
	if String(tb.field[s]) == "river":
		# the lines meet on the two banks, never standing in the water
		g = maxf(g, _field().size.y * 0.082)
	return mid + g if side == me else mid - g - BH


func _row_y(side: String, s: int, row: int) -> float:
	var y := _front_y(side, s)
	var step := BH + 8.0
	if row == 1:
		return y + step if side == me else y - step
	return y


func _setup_field(mat: ShaderMaterial) -> void:
	var fe := Vector3i(int(FEAT.get(String(tb.field[0]), 0)), int(FEAT.get(String(tb.field[1]), 0)), int(FEAT.get(String(tb.field[2]), 0)))
	mat.set_shader_parameter("feat", fe)
	mat.set_shader_parameter("ford", tb.ford)
	mat.set_shader_parameter("def_top", me == "a")
	mat.set_shader_parameter("seed", float(tb.pid % 97) * 0.37)
	mat.set_shader_parameter("land", GROUND.get(tb.terr, GROUND["plains"]))
	if map_center.x >= 0.0 and ResourceLoader.exists(MapView.TERRAIN_PATH):
		var tex: Texture2D = load(MapView.TERRAIN_PATH)
		var msz := Vector2(tex.get_size())
		mat.set_shader_parameter("terrain_tex", tex)
		mat.set_shader_parameter("has_terrain", true)
		mat.set_shader_parameter("map_uv", map_center / msz)
		mat.set_shader_parameter("span", Vector2(46.0, 30.0) / msz)


func _layout() -> void:
	var fr := _field()
	field_rect.position = fr.position
	field_rect.size = fr.size
	var mat := field_rect.material as ShaderMaterial
	mat.set_shader_parameter("field_px", fr.size)
	mat.set_shader_parameter("band", BAND_H / maxf(fr.size.y, 1.0))
	ground.position = Vector2.ZERO
	ground.size = size
	overlay.position = Vector2.ZERO
	overlay.size = size
	# a resize snaps the counters into place but lets a round's picture play out
	var keep := anim
	_place_all(true)
	anim = keep
	ground.queue_redraw()
	overlay.queue_redraw()


## Where every counter stands now.
func _positions() -> Dictionary:
	var out := {}
	widths.clear()
	for side in ["a", "d"]:
		var groups := {}
		for b in tb.side_blocks(side, true):
			var s := int(b["sector"])
			var r := int(b["row"])
			var key := "%d:%d" % [s, r]
			if not groups.has(key):
				groups[key] = []
			groups[key].append(b)
		for key in groups:
			var list: Array = groups[key]
			var s := int(String(key).get_slice(":", 0))
			var r := int(String(key).get_slice(":", 1))
			if s == 3:
				# reserve strip across the whole field
				var f := _field()
				var y := f.end.y - BAND_H + (BAND_H - BH) * 0.5 if side == me else f.position.y + (BAND_H - BH) * 0.5
				var tw := list.size() * (BW + 10.0) - 10.0
				var x0 := f.position.x + (f.size.x - tw) * 0.5
				for i in list.size():
					out[int(list[i]["id"])] = Vector2(x0 + i * (BW + 10.0), y)
				continue
			var c := _col(s)
			if r == 2:
				# flankers stand beside the enemy's line, at the edge of the sector
				var oy := _front_y(_other(side), s)
				for i in list.size():
					var left := s == 0 or (s == 1 and i % 2 == 0)
					var x := c.position.x + 4.0 if left else c.end.x - BW - 4.0
					out[int(list[i]["id"])] = Vector2(x, oy + (BH * 0.45 if side == me else -BH * 0.45) + i * 6.0)
				continue
			var gapx := 12.0
			var per := maxi(1, int((c.size.x - 24.0 + gapx) / (BW + gapx)))
			for i in list.size():
				var line := i / per
				var k := i % per
				var n_here := mini(per, list.size() - line * per)
				# a thin line spreads out so the army fills the ground it holds
				var w := clampf((c.size.x - 28.0 - gapx * float(n_here - 1)) / float(n_here), BW, 196.0)
				var x0 := c.position.x + (c.size.x - (n_here * (w + gapx) - gapx)) * 0.5
				var y := _row_y(side, s, r)
				var dy := float(line) * (BH * 0.45)
				widths[int(list[i]["id"])] = w
				out[int(list[i]["id"])] = Vector2(x0 + k * (w + gapx) + float(line) * BW * 0.3, y + (dy if side == me else -dy))
	return out


func _bw(bid: int) -> float:
	return float(widths.get(bid, BW))


func _other(side: String) -> String:
	return "d" if side == "a" else "a"


func _place_all(snap: bool) -> void:
	if tb == null or size.x < 10.0:
		return
	cur_pos = _positions()
	if snap:
		prev_pos = cur_pos.duplicate()
		anim = 1.0


func _pos_of(bid: int) -> Vector2:
	var to: Vector2 = cur_pos.get(bid, Vector2.ZERO)
	var from: Vector2 = prev_pos.get(bid, to)
	var t := clampf(anim / 0.55, 0.0, 1.0)
	t = t * t * (3.0 - 2.0 * t)
	var p := from.lerp(to, t)
	if anim >= 1.0 or not fx.has(bid):
		return p
	var e: Dictionary = fx[bid]
	var b := tb.block_by_id(bid)
	var toward := -1.0 if String(b.get("side", me)) == me else 1.0
	# a charge lunges at the enemy and settles back
	if bool(e.get("charge", false)):
		var k := clampf((anim - 0.15) / 0.55, 0.0, 1.0)
		p.y += toward * sin(k * PI) * 18.0
	# a clash shoves both lines to and fro
	if bool(e.get("clash", false)) and anim > 0.42 and anim < 0.9:
		var k2 := (anim - 0.42) / 0.48
		p.x += sin(_clock * 55.0 + float(bid)) * 2.4 * (1.0 - k2)
		p.y += toward * sin(k2 * PI) * 6.0
	return p


func _block_at(p: Vector2) -> Dictionary:
	# topmost first: own counters win
	for side in [me, foe]:
		for b in tb.side_blocks(side, true):
			if bool(b["gone"]):
				continue
			var r := Rect2(_pos_of(int(b["id"])), Vector2(_bw(int(b["id"])), BH))
			if r.has_point(p):
				return b
	return {}


# ------------------------------------------------------------------ the ground

func _draw_ground() -> void:
	if tb == null:
		return
	var f := _field()
	var lf: Font = UiTheme.regular if UiTheme.regular else get_theme_default_font()
	for pr in [[f.position.y + 18.0, "적 예비대"], [f.end.y - BAND_H + 18.0, "우리 예비대"]]:
		ground.draw_string_outline(lf, Vector2(f.position.x + 12.0, pr[0]), pr[1], HORIZONTAL_ALIGNMENT_LEFT, -1, 13, 4, Color(INK, 0.6))
		ground.draw_string(lf, Vector2(f.position.x + 12.0, pr[0]), pr[1], HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(PAPER, 0.85))
	for s in 3:
		if String(tb.field[s]) == "town":
			_draw_town(s)
	# sector names, and what the ground there does, green when it helps us
	var font: Font = UiTheme.bold if UiTheme.bold else get_theme_default_font()
	for s in 3:
		var c := _col(s)
		var at := Vector2(c.position.x + 12.0, c.position.y + 22.0)
		ground.draw_string_outline(font, at, TacticalBattle.SECTOR_NAME[s], HORIZONTAL_ALIGNMENT_LEFT, -1, 15, 5, Color(PAPER, 0.85))
		ground.draw_string(font, at, TacticalBattle.SECTOR_NAME[s], HORIZONTAL_ALIGNMENT_LEFT, -1, 15, INK)
		var eff := _ground_effect(s)
		if eff.is_empty():
			continue
		var tw := font.get_string_size(TacticalBattle.SECTOR_NAME[s], HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
		_chip(ground, Vector2(at.x + tw + 10.0, at.y - 15.0), String(eff[0]), eff[1])
	# frame of the field
	ground.draw_rect(f, INK, false, 3.0)
	ground.draw_rect(f.grow(-5.0), Color(INK, 0.4), false, 1.0)


## What the ground of a sector does, and for whom: [text, colour], or [].
func _ground_effect(s: int) -> Array:
	var we_defend := me == "d"
	var good := UiTheme.GOOD
	var bad := UiTheme.BAD
	var amber := Color("e6b450")
	# always from our side: who gains, who pays
	var who := "우리" if we_defend else "적"
	var them := "적" if we_defend else "우리"
	var mark := "▲" if we_defend else "▼"
	var tone := good if we_defend else bad
	match String(tb.field[s]):
		"hill":
			return ["%s 언덕: %s 방어 +18%%, 사격 +20%%" % [mark, who], tone]
		"river":
			if s == tb.ford:
				return ["%s 여울: %s 건넘, %s -7%%" % [mark, Simulation.jo(them, "가"), them], tone]
			return ["%s 강: %s 건너야 함, %s -20%%, 느림" % [mark, Simulation.jo(them, "가"), them], tone]
		"town":
			return ["%s 마을 어귀: %s 방어 +20%%" % [mark, who], tone]
		"forest":
			return ["숲: 양쪽 화살, 말 -40%", amber]
		"marsh":
			return ["늪: 양쪽 모두 -15%, 말 -40%", amber]
	return []


func _chip(cv: CanvasItem, at: Vector2, text: String, col: Color) -> void:
	var rf: Font = UiTheme.regular if UiTheme.regular else get_theme_default_font()
	var w := rf.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x + 14.0
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(INK, 0.82)
	sb.set_corner_radius_all(9)
	sb.border_color = Color(col, 0.7)
	sb.set_border_width_all(1)
	cv.draw_style_box(sb, Rect2(at, Vector2(w, 19.0)))
	cv.draw_string(rf, at + Vector2(7.0, 14.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, col)


func _draw_town(s: int) -> void:
	var c := _col(s)
	var on_top := me == "a"
	var y := c.position.y + (-6.0 if on_top else c.size.y - 70.0)
	var tex := MapSprites.town(3)
	if tex == null:
		return
	for i in 3:
		var x := c.position.x + c.size.x * (0.22 + 0.28 * i) - 34.0
		ground.draw_texture_rect(tex, Rect2(x, y + (8.0 if i == 1 else 0.0), 68.0, 68.0), false)


# ------------------------------------------------------------------ counters, arrows, numbers

func _draw_overlay() -> void:
	if tb == null:
		return
	var font: Font = UiTheme.bold if UiTheme.bold else get_theme_default_font()
	var reg: Font = UiTheme.regular if UiTheme.regular else font
	# distance between the lines in each sector
	for s in 3:
		var c := _col(s)
		var g := int(tb.gaps[s])
		var ya := _front_y(foe, s) + BH
		var yb := _front_y(me, s)
		var x := c.position.x + c.size.x - 22.0
		if g > 0:
			overlay.draw_line(Vector2(x, ya + 4.0), Vector2(x, yb - 4.0), Color(INK, 0.6), 1.5)
			overlay.draw_line(Vector2(x - 5, ya + 4.0), Vector2(x + 5, ya + 4.0), Color(INK, 0.6), 1.5)
			overlay.draw_line(Vector2(x - 5, yb - 4.0), Vector2(x + 5, yb - 4.0), Color(INK, 0.6), 1.5)
			var t := "화살 거리" if g == 1 else "멀리"
			var tw := reg.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
			var at := Vector2(x - tw - 8.0, ya + 22.0)
			overlay.draw_string_outline(reg, at, t, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, 4, Color(PAPER, 0.8))
			overlay.draw_string(reg, at, t, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, INK)
	# counters: the enemy first, ours on top
	for side in [foe, me]:
		for b in tb.side_blocks(side, true):
			if bool(b["gone"]) and anim >= 1.0:
				continue
			_draw_block(b, font, reg)
	# volleys: dotted ink arcs
	var t_shot := clampf((anim - 0.25) / 0.35, 0.0, 1.0)
	if anim < 1.0 and t_shot > 0.0:
		for sh in shots:
			var a: Vector2 = sh[0]
			var b2: Vector2 = sh[1]
			var lift := Vector2(0, -minf(a.distance_to(b2) * 0.25, 60.0))
			var prev := a
			var n := 14
			for i in range(1, n + 1):
				var tt := float(i) / float(n)
				if tt > t_shot:
					break
				var p := a.lerp(b2, tt) + lift * 4.0 * tt * (1.0 - tt)
				if i % 2 == 0:
					overlay.draw_line(prev, p, Color(INK, 0.85), 2.0)
				prev = p
	# clashes: an ink starburst where the lines meet
	var t_clash := clampf((anim - 0.45) / 0.4, 0.0, 1.0)
	if anim < 1.0 and t_clash > 0.0:
		for bu in bursts:
			var p: Vector2 = bu[0]
			var r := 30.0 + 26.0 * t_clash * float(bu[1])
			var fade := 1.0 - t_clash * 0.55
			for i in 12:
				var ang := TAU * float(i) / 12.0 + 0.13
				var a0 := p + Vector2(cos(ang), sin(ang)) * r * 0.3
				var a1 := p + Vector2(cos(ang), sin(ang)) * r * (1.0 if i % 2 == 0 else 0.7)
				overlay.draw_line(a0, a1, Color(INK, 0.9 * fade), 7.0)
				overlay.draw_line(a0, a1, Color(PAPER, fade), 3.0)
			overlay.draw_circle(p, r * 0.26, Color(INK, 0.9 * fade))
			overlay.draw_circle(p, r * 0.2, Color("c8321f", fade))
	# losses rising off the field: ours red, theirs green
	var t_num := clampf((anim - 0.45) / 0.55, 0.0, 1.0)
	if t_num > 0.0:
		for fl in floats:
			var p: Vector2 = fl[0] + Vector2(0, -18.0 * t_num)
			var col: Color = fl[2]
			col.a = 1.0 if anim < 1.0 else 0.85
			overlay.draw_string_outline(font, p, fl[1], HORIZONTAL_ALIGNMENT_CENTER, 80, 22, 6, Color(INK, 0.9))
			overlay.draw_string(font, p, fl[1], HORIZONTAL_ALIGNMENT_CENTER, 80, 22, col)


func _draw_block(b: Dictionary, font: Font, reg: Font) -> void:
	var bid := int(b["id"])
	var p := _pos_of(bid)
	var bw := _bw(bid)
	var side := String(b["side"])
	var n := sim.nation(tb.a_nid if side == "a" else tb.d_nid)
	var tint: Color = n.color if n else Color("777777")
	var alpha := 1.0
	if bool(b["gone"]):
		alpha = 1.0 - anim
	var r := Rect2(p, Vector2(bw, BH))
	# how far a broken unit has scattered
	var scatter := 0.0
	if bool(b["routed"]):
		scatter = anim if bool(fx.get(bid, {}).get("rout", false)) and anim < 1.0 else 1.0
	# dust behind a charge
	if bool(fx.get(bid, {}).get("charge", false)) and anim < 0.9:
		var back_y := r.end.y - 18.0 if side == me else r.position.y + 10.0
		for i in int(bw / 19.0):
			var dp := Vector2(r.position.x + 12.0 + i * 18.0, back_y + sin(float(i) * 2.1) * 4.0)
			overlay.draw_circle(dp, 7.0 + anim * 8.0, Color(0.78, 0.68, 0.48, 0.32 * (1.0 - anim)))
	# the ground they stand on, a little trodden
	var foot := Rect2(p + Vector2(2.0, 8.0), Vector2(bw - 4.0, FIG_H - 6.0))
	if scatter < 1.0:
		var sbg := StyleBoxFlat.new()
		sbg.bg_color = Color(0, 0, 0, 0.16 * alpha * (1.0 - scatter))
		sbg.set_corner_radius_all(14)
		overlay.draw_style_box(sbg, foot)
	# the soldiers
	var kind := BattleSprites.kind_of(String(b["type"]))
	var lay: Array = BattleSprites.layers(kind)
	var fs := BattleSprites.draw_size(kind)
	var pts := _figures(b, kind, foot)
	var rng := RandomNumberGenerator.new()
	rng.seed = bid * 7919
	var away := 1.0 if side == me else -1.0
	var fig_a := alpha * (1.0 - scatter * 0.55)
	for q in pts:
		var fp: Vector2 = q
		if scatter > 0.0:
			var dir := Vector2(rng.randf_range(-1.0, 1.0), rng.randf_range(-0.3, 1.0) * away)
			fp += dir * scatter * 26.0
		var at := Rect2(fp - Vector2(fs.x * 0.5, fs.y), fs)
		if lay[0]:
			overlay.draw_texture_rect(lay[0], at, false, Color(1, 1, 1, fig_a))
		if lay[1]:
			overlay.draw_texture_rect(lay[1], at, false, Color(tint.r, tint.g, tint.b, fig_a))
	if String(b["formation"]) == "testudo" and scatter == 0.0:
		var roof := Rect2(foot.position + Vector2(foot.size.x * 0.12, 8.0), Vector2(foot.size.x * 0.76, foot.size.y - 14.0))
		overlay.draw_rect(roof, Color(tint.darkened(0.15), 0.9 * alpha))
		var x := roof.position.x + 9.0
		while x < roof.end.x:
			overlay.draw_line(Vector2(x, roof.position.y), Vector2(x, roof.end.y), Color(INK, 0.6 * alpha), 1.0)
			x += 9.0
		overlay.draw_rect(roof, Color(INK, alpha), false, 1.2)
	# standard at the back corner: the nation's colour, gilt for the general
	if scatter < 1.0:
		var pole := Vector2(r.end.x - 8.0, p.y + 4.0)
		overlay.draw_line(pole, pole + Vector2(0, FIG_H - 6.0), Color(INK, alpha), 1.6)
		var flag := PackedVector2Array([pole, pole + Vector2(-16.0, 3.0), pole + Vector2(-13.0, 7.0), pole + Vector2(-16.0, 11.0), pole + Vector2(0, 12.0)])
		overlay.draw_colored_polygon(flag, Color(tint, alpha))
		overlay.draw_polyline(flag + PackedVector2Array([pole]), Color(INK, alpha), 1.0)
		if bool(b["gen"]):
			overlay.draw_circle(pole + Vector2(0, -2.0), 3.6, Color(UiTheme.GILT, alpha))
			overlay.draw_arc(pole + Vector2(0, -2.0), 3.6, 0.0, TAU, 12, Color(INK, alpha), 1.0)
	# name plate
	var plate := Rect2(p.x, p.y + FIG_H, bw, BH - FIG_H)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(INK, 0.86 * alpha)
	sb.set_corner_radius_all(4)
	sb.border_color = Color(tint, alpha)
	sb.border_width_left = 5
	if bid == sel:
		sb.border_color = UiTheme.GILT
		sb.set_border_width_all(2)
		sb.border_width_left = 5
	overlay.draw_style_box(sb, plate)
	var ink := Color(UiTheme.IVORY, alpha)
	var nm := String(b["name"])
	overlay.draw_string(font, plate.position + Vector2(9, 13), nm, HORIZONTAL_ALIGNMENT_LEFT, bw - 50, 12, ink)
	var sub := String(FORM_GLYPH.get(String(b["formation"]), ""))
	var sub_col := Color(PAPER, 0.7 * alpha)
	if bool(b["routed"]):
		sub = "무너짐"
		sub_col = Color(UiTheme.BAD, alpha)
	overlay.draw_string(reg, plate.position + Vector2(bw - 46, 13), sub, HORIZONTAL_ALIGNMENT_RIGHT, 40, 11, sub_col)
	# where the ground helps or hurts this unit
	var mark := _ground_mark(b)
	if not mark.is_empty():
		var mw := font.get_string_size(nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
		overlay.draw_string(font, plate.position + Vector2(13.0 + mw, 13), String(mark[0]), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(mark[1], alpha))
	var bx := plate.position.x + 9.0
	var bwid := bw - 16.0
	var sy := plate.end.y - 6.0
	overlay.draw_rect(Rect2(bx, sy - 3.0, bwid, 2.5), Color(1, 1, 1, 0.12 * alpha))
	overlay.draw_rect(Rect2(bx, sy - 3.0, bwid * clampf(float(b["str"]) / 100.0, 0.0, 1.0), 2.5), Color(UiTheme.IVORY, alpha))
	var mor := clampf(float(b["morale"]) / 100.0, 0.0, 1.2)
	var mcol := Color("e6c15a") if mor >= 0.4 else UiTheme.BAD
	overlay.draw_rect(Rect2(bx, sy + 0.5, bwid, 2.5), Color(1, 1, 1, 0.12 * alpha))
	overlay.draw_rect(Rect2(bx, sy + 0.5, bwid * minf(mor, 1.0), 2.5), Color(mcol, alpha))
	if bid == sel:
		_sel_ring(r.grow(4.0))
	# the order, in ink
	if not bool(b["routed"]) and not bool(b["gone"]):
		_draw_order(b, r)


## Where each soldier of a block stands (feet), by its formation and strength.
func _figures(b: Dictionary, kind: String, area: Rect2) -> Array:
	var full := int(round(float(BattleSprites.FULL.get(kind, 12)) * clampf(area.size.x / (BW - 4.0), 1.0, 1.7)))
	var n := maxi(1, int(round(float(full) * clampf(float(b["str"]) / 100.0, 0.0, 1.0))))
	var form := String(b["formation"])
	var side := String(b["side"])
	var front_low := side == foe     # the enemy faces down, we face up
	var out := []
	var rng := RandomNumberGenerator.new()
	rng.seed = int(b["id"]) * 104729
	var big := kind in ["horse", "light_horse", "horse_bow", "chariot", "elephant", "siege"]
	var ranks := 2 if big else 3
	var width := 1.0
	match form:
		"deep":
			ranks = 3 if big else 5
			width = 0.62
		"testudo":
			ranks = 4
			width = 0.74
		"wedge":
			ranks = 3 if big else 4
	if kind in ["elephant", "siege"]:
		ranks = 1
	if kind == "chariot":
		ranks = 2
	var top := area.position.y + BattleSprites.draw_size(kind).y * 0.75
	var bottom := area.end.y
	if form == "skirmish":
		for i in n:
			out.append(Vector2(area.position.x + rng.randf_range(0.1, 0.9) * area.size.x, rng.randf_range(top, bottom)))
	elif form == "wedge":
		# rows widen away from the enemy
		var rows := []
		var left := n
		var k := 1
		while left > 0:
			var m := mini(left, k)
			rows.append(m)
			left -= m
			k += 2 if not big else 1
		for ri in rows.size():
			var m: int = rows[ri]
			var t := float(ri) / maxf(float(rows.size() - 1), 1.0)
			var y := lerpf(bottom, top, t) if front_low else lerpf(top, bottom, t)
			var span := area.size.x * (0.25 + 0.7 * t)
			for j in m:
				var x := area.get_center().x + (float(j) - float(m - 1) * 0.5) * (span / maxf(float(m), 1.0))
				out.append(Vector2(x, y))
	else:
		var per := int(ceil(float(n) / float(ranks)))
		var w := area.size.x * width
		var x0 := area.get_center().x - w * 0.5
		for i in n:
			var rk := i / per
			var j := i % per
			var t := float(rk) / maxf(float(ranks - 1), 1.0)
			var y := lerpf(top, bottom, t)
			var dx := w / float(per)
			out.append(Vector2(x0 + dx * (float(j) + 0.5 + (0.5 if rk % 2 == 1 else 0.0) * 0.5), y + rng.randf_range(-1.0, 1.0)))
	out.sort_custom(func(u, v): return u.y < v.y)
	return out


## [glyph, colour] when the ground in a block's sector helps or hurts it.
func _ground_mark(b: Dictionary) -> Array:
	var s := int(b["sector"])
	if s > 2:
		return []
	var mine := String(b["side"]) == me
	var helps := false
	var hurts := false
	match String(tb.field[s]):
		"hill", "town":
			helps = String(b["side"]) == "d"
		"river":
			hurts = String(b["side"]) == "a" and s != tb.ford
		"forest":
			hurts = tb.is_horse(b) or String(b["cls"]) in ["missile", "elephant"]
		"marsh":
			hurts = true
	if not helps and not hurts:
		return []
	var good_for_us := (helps and mine) or (hurts and not mine)
	return ["▲" if helps else "▼", UiTheme.GOOD if good_for_us else UiTheme.BAD]


func _sel_ring(r: Rect2) -> void:
	var col := UiTheme.GILT
	var k := 12.0
	for c in [[r.position, Vector2(1, 0), Vector2(0, 1)], [Vector2(r.end.x, r.position.y), Vector2(-1, 0), Vector2(0, 1)],
			[Vector2(r.position.x, r.end.y), Vector2(1, 0), Vector2(0, -1)], [r.end, Vector2(-1, 0), Vector2(0, -1)]]:
		overlay.draw_line(c[0], c[0] + c[1] * k, col, 2.5)
		overlay.draw_line(c[0], c[0] + c[2] * k, col, 2.5)


func _draw_order(b: Dictionary, r: Rect2) -> void:
	var side := String(b["side"])
	var up := -1.0 if side == me else 1.0
	var o := String(b["order"])
	var c := r.get_center()
	var edge := Vector2(c.x, r.position.y if up < 0.0 else r.end.y)
	var col := Color(INK, 0.9)
	match o:
		"advance":
			_arrow(edge, edge + Vector2(0, up * 34.0), col, 3.0)
		"charge":
			_arrow(edge, edge + Vector2(0, up * 46.0), Color("8e1c14"), 5.0)
		"fall_back":
			var back := Vector2(c.x, r.end.y if up < 0.0 else r.position.y)
			_arrow(back, back + Vector2(0, -up * 26.0), col, 2.5)
		"hold":
			overlay.draw_line(edge + Vector2(-22, up * 6.0), edge + Vector2(22, up * 6.0), col, 3.0)
			overlay.draw_line(edge + Vector2(-22, up * 6.0), edge + Vector2(-22, 0), col, 3.0)
			overlay.draw_line(edge + Vector2(22, up * 6.0), edge + Vector2(22, 0), col, 3.0)
		"shoot":
			for i in 4:
				var p := edge + Vector2(-12.0 + i * 8.0, up * (6.0 + i % 2 * 6.0))
				overlay.draw_circle(p, 2.2, col)
		"flank":
			var t := int(b["flank_to"])
			var dx := -1.0 if t < int(b["sector"]) else 1.0
			var a := Vector2(r.end.x if dx > 0.0 else r.position.x, c.y)
			var pts := PackedVector2Array()
			for i in 9:
				var tt := float(i) / 8.0
				pts.append(a + Vector2(dx * 40.0 * tt, up * 40.0 * tt * tt))
			overlay.draw_polyline(pts, col, 3.0, true)
			_arrow(pts[7], pts[8], col, 3.0)
		"rally":
			overlay.draw_arc(c, r.size.x * 0.62, 0.0, TAU, 28, Color(UiTheme.GILT, 0.8), 2.0)


func _arrow(a: Vector2, b: Vector2, col: Color, w: float) -> void:
	overlay.draw_line(a, b, col, w, true)
	var d := (b - a).normalized()
	var n := Vector2(-d.y, d.x)
	var head := PackedVector2Array([b + d * (w * 2.2), b - d * (w * 2.0) + n * (w * 2.2), b - d * (w * 2.0) - n * (w * 2.2)])
	overlay.draw_colored_polygon(head, col)


# ------------------------------------------------------------------ chrome: header, side panel, footer

func _build_chrome() -> void:
	var head := PanelContainer.new()
	head.add_theme_stylebox_override("panel", UiFrames.panel(false, false, 0.97))
	head.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	head.offset_bottom = HEAD_H
	add_child(head)
	head_box = HBoxContainer.new()
	head_box.add_theme_constant_override("separation", 18)
	head.add_child(head_box)

	var side := PanelContainer.new()
	side.add_theme_stylebox_override("panel", UiFrames.panel(false, true, 0.97))
	side.set_anchors_and_offsets_preset(Control.PRESET_RIGHT_WIDE)
	side.offset_left = -PANEL_W
	side.offset_top = HEAD_H
	side.offset_bottom = -FOOT_H
	add_child(side)
	var sv := VBoxContainer.new()
	sv.add_theme_constant_override("separation", 8)
	sv.custom_minimum_size = Vector2(PANEL_W - 48.0, 0)
	side.add_child(sv)
	panel_box = VBoxContainer.new()
	panel_box.add_theme_constant_override("separation", 6)
	sv.add_child(panel_box)
	var lh := UiTheme.label("전투 기록", "Lead")
	sv.add_child(lh)
	log_rt = RichTextLabel.new()
	log_rt.bbcode_enabled = true
	log_rt.scroll_following = true
	log_rt.size_flags_vertical = Control.SIZE_EXPAND_FILL
	log_rt.custom_minimum_size = Vector2(0, 120)
	log_rt.add_theme_font_size_override("normal_font_size", 14)
	log_rt.add_theme_color_override("default_color", UiTheme.IVORY_DIM)
	if UiTheme.regular:
		log_rt.add_theme_font_override("normal_font", UiTheme.regular)
	sv.add_child(log_rt)

	var foot := PanelContainer.new()
	foot.add_theme_stylebox_override("panel", UiFrames.panel(false, false, 0.97))
	foot.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	foot.offset_top = -FOOT_H
	add_child(foot)
	foot_box = HBoxContainer.new()
	foot_box.alignment = BoxContainer.ALIGNMENT_CENTER
	foot_box.add_theme_constant_override("separation", 14)
	foot.add_child(foot_box)


func _refresh() -> void:
	_fill_head()
	_fill_panel()
	_fill_foot()
	_fill_log()
	overlay.queue_redraw()


func _fill_head() -> void:
	for c in head_box.get_children():
		c.queue_free()
	var title := Label.new()
	var place: String = sim.place_name(tb.pid)
	title.text = "%s 전투" % place
	if UiTheme.display:
		title.add_theme_font_override("font", UiTheme.display)
	title.add_theme_font_size_override("font_size", 28)
	title.add_theme_color_override("font_color", UiTheme.GILT)
	head_box.add_child(title)
	var rd := UiTheme.label("배치" if tb.phase == "deploy" else ("%d / %d 라운드" % [tb.round_no, TacticalBattle.MAX_ROUNDS] if tb.phase == "fight" else "끝남"))
	rd.add_theme_font_size_override("font_size", 18)
	rd.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head_box.add_child(rd)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head_box.add_child(sp)
	for side in [me, foe]:
		head_box.add_child(_side_gauge(side))
	var doc := UiTheme.label("적의 작전: %s" % tb.doctrine_name(foe))
	doc.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	doc.tooltip_text = {"hammer": "보병으로 붙잡고 기병으로 옆을 칩니다.", "hill": "높은 곳에 버티며 화살을 쏩니다.",
		"envelop": "가운데를 버티고 양쪽 날개로 감쌉니다.", "line": "정면으로 밀어붙입니다."}.get(String(tb.doctrine[foe]), "")
	doc.mouse_filter = Control.MOUSE_FILTER_PASS
	head_box.add_child(doc)


func _side_gauge(side: String) -> Control:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	v.custom_minimum_size = Vector2(230, 0)
	var n := sim.nation(tb.a_nid if side == "a" else tb.d_nid)
	var nm := UiTheme.label(("우리 " if side == me else "") + (n.name if n else "?"))
	nm.add_theme_color_override("font_color", UiTheme.GOOD if side == me else UiTheme.BAD)
	v.add_child(nm)
	var s0 := maxf(tb.strength0(side), 1.0)
	var str_pct := tb.strength_of(side) / s0
	v.add_child(_bar("병력 %d%%" % int(round(str_pct * 100.0)), str_pct, UiTheme.IVORY))
	var mor := tb.morale_of(side) / 100.0
	v.add_child(_bar("사기 %d" % int(round(tb.morale_of(side))), mor, Color("e6c15a") if mor >= 0.4 else UiTheme.BAD))
	return v


func _bar(text: String, frac: float, col: Color) -> Control:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 6)
	var pb := ProgressBar.new()
	pb.show_percentage = false
	pb.max_value = 1.0
	pb.value = clampf(frac, 0.0, 1.0)
	pb.custom_minimum_size = Vector2(130, 8)
	pb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pb.add_theme_stylebox_override("background", UiFrames.bar_track())
	pb.add_theme_stylebox_override("fill", UiFrames.bar_fill("#" + col.to_html(false)))
	h.add_child(pb)
	var l := UiTheme.label(text)
	l.add_theme_font_size_override("font_size", 13)
	h.add_child(l)
	return h


func _fill_panel() -> void:
	for c in panel_box.get_children():
		c.queue_free()
	var b := tb.block_by_id(sel)
	if b.is_empty() or String(b["side"]) != me or bool(b["gone"]):
		if not b.is_empty() and String(b["side"]) == foe:
			panel_box.add_child(UiTheme.label("적 %s" % b["name"], "Lead"))
			panel_box.add_child(UiTheme.label("병력 %d, 사기 %d, %s" % [int(b["str"]), int(b["morale"]), FORM_GLYPH.get(String(b["formation"]), "")]))
		var hint := UiTheme.label("우리 부대를 눌러 고른 뒤 대형과 명령을 정하세요. 빈 구역을 누르면 그리로 옮깁니다." if tb.phase == "deploy" \
				else "우리 부대를 눌러 명령을 바꿀 수 있습니다. 명령은 다음 라운드부터 따릅니다.", "", true)
		hint.add_theme_color_override("font_color", UiTheme.IVORY_DIM)
		panel_box.add_child(hint)
		for s in 3:
			if String(tb.field[s]) != "":
				var fl := UiTheme.label("%s, %s: %s" % [TacticalBattle.SECTOR_NAME[s], tb.feature_name(String(tb.field[s])), tb.feature_desc(String(tb.field[s]))], "", true)
				fl.add_theme_font_size_override("font_size", 13)
				panel_box.add_child(fl)
		_fill_odds()
		return
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 8)
	hb.add_child(UiTheme.icon_rect(String(UNIT_ICON.get(String(b["type"]), "army")), 30))
	var t := UiTheme.label(String(b["name"]) + ("  (장군)" if bool(b["gen"]) else ""), "Lead")
	hb.add_child(t)
	panel_box.add_child(hb)
	panel_box.add_child(UiTheme.label("병력 %d, 사기 %d, %s, %s" % [int(b["str"]), int(b["morale"]),
		TacticalBattle.SECTOR_NAME[int(b["sector"])], "앞줄" if int(b["row"]) == 0 else ("뒷줄" if int(b["row"]) == 1 else "적의 옆")]))
	# formations
	panel_box.add_child(_section("대형"))
	var fg := GridContainer.new()
	fg.columns = 3
	fg.add_theme_constant_override("h_separation", 6)
	fg.add_theme_constant_override("v_separation", 6)
	for f in TacticalBattle.FORMATIONS:
		var fd: Dictionary = TacticalBattle.FORMATIONS[f]
		var btn := _choice(String(fd["name"]), String(b["formation"]) == f, tb.can_formation(b, f) and not bool(b["routed"]))
		btn.tooltip_text = String(fd["desc"])
		btn.pressed.connect(func():
			b["formation"] = f
			_refresh())
		fg.add_child(btn)
	panel_box.add_child(fg)
	# orders
	panel_box.add_child(_section("명령"))
	var og := GridContainer.new()
	og.columns = 3
	og.add_theme_constant_override("h_separation", 6)
	og.add_theme_constant_override("v_separation", 6)
	for o in TacticalBattle.ORDERS:
		var od: Dictionary = TacticalBattle.ORDERS[o]
		var ok := tb.can_order(b, o)
		if o == "flank" and ok and tb._flank_target(me, int(b["sector"])) < 0 and int(b["sector"]) == 1:
			ok = true
		var btn := _choice(String(od["name"]), String(b["order"]) == o, ok)
		btn.tooltip_text = String(od["desc"])
		btn.pressed.connect(func():
			b["order"] = o
			if o == "flank":
				var tgt := tb._flank_target(me, int(b["sector"]))
				if tgt < 0:
					tgt = 0 if int(b["sector"]) > 0 else 1
				b["flank_to"] = tgt
			_refresh())
		og.add_child(btn)
	panel_box.add_child(og)
	# where it stands
	var can_move := tb.phase == "deploy" or int(b["sector"]) == 3 or int(b["row"]) == 1 \
			or (int(b["sector"]) < 3 and tb.in_sector(foe, int(b["sector"]), false).is_empty())
	if can_move and not bool(b["routed"]):
		panel_box.add_child(_section("자리"))
		var sh := HBoxContainer.new()
		sh.add_theme_constant_override("separation", 6)
		for s in 4:
			var btn := _choice(TacticalBattle.SECTOR_NAME[s], int(b["sector"]) == s, true)
			btn.pressed.connect(func():
				tb.place(b, s)
				_place_all(true)
				_refresh())
			sh.add_child(btn)
		panel_box.add_child(sh)
	if tb.phase == "deploy" and tb._gen_alive(me) and not bool(b["gen"]):
		var gb := _choice("장군을 이 부대로", false, true)
		gb.tooltip_text = "장군이 함께 싸우는 부대는 사기가 오르지만, 장군이 다치거나 죽을 수 있습니다."
		gb.pressed.connect(func():
			tb.move_general(b)
			_refresh())
		panel_box.add_child(gb)


## Power on the field: strength times the soldiers' quality, morale counted in.
func _power(side: String) -> float:
	var t := 0.0
	for b in tb.side_blocks(side):
		if bool(b["gone"]) or bool(b["routed"]):
			continue
		t += float(b["str"]) * (float(b["att"]) + float(b["def"])) * 0.5 * (0.5 + float(b["morale"]) / 200.0)
	return t


## With nothing picked, the panel shows how the fight stands and lists our units to pick.
func _fill_odds() -> void:
	panel_box.add_child(_section("판세"))
	var ours := _power(me)
	var theirs := maxf(_power(foe), 1.0)
	var r := ours / theirs
	var line := ""
	var col := UiTheme.IVORY
	if r >= 1.25:
		line = "▲ 우리가 앞섭니다 (%d 대 %d)" % [int(ours / 10.0), int(theirs / 10.0)]
		col = UiTheme.GOOD
	elif r <= 0.8:
		line = "▼ 적이 앞섭니다 (%d 대 %d). 땅의 이점과 대형으로 버티거나 물러나세요" % [int(ours / 10.0), int(theirs / 10.0)]
		col = UiTheme.BAD
	else:
		line = "엇비슷합니다 (%d 대 %d). 측면과 땅이 승부를 가릅니다" % [int(ours / 10.0), int(theirs / 10.0)]
	var ol := UiTheme.label(line, "", true)
	ol.add_theme_color_override("font_color", col)
	ol.tooltip_text = "병력 × 공격과 방어 × 사기로 어림한 전투력입니다."
	ol.mouse_filter = Control.MOUSE_FILTER_PASS
	panel_box.add_child(ol)
	var mix := HBoxContainer.new()
	mix.custom_minimum_size = Vector2(0, 10)
	var a := ProgressBar.new()
	a.show_percentage = false
	a.max_value = 1.0
	a.value = ours / (ours + theirs)
	a.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	a.custom_minimum_size = Vector2(0, 10)
	a.add_theme_stylebox_override("background", UiFrames.bar_fill("#" + UiTheme.BAD.to_html(false)))
	a.add_theme_stylebox_override("fill", UiFrames.bar_fill("#" + UiTheme.GOOD.to_html(false)))
	mix.add_child(a)
	panel_box.add_child(mix)
	panel_box.add_child(_section("우리 부대"))
	for b in tb.side_blocks(me):
		if bool(b["gone"]):
			continue
		var bid := int(b["id"])
		var where: String = TacticalBattle.SECTOR_NAME[int(b["sector"])]
		var state := "무너짐" if bool(b["routed"]) else "병력 %d, 사기 %d" % [int(b["str"]), int(b["morale"])]
		var btn := UiTheme.icon_button(String(UNIT_ICON.get(String(b["type"]), "army")), "%s%s  %s  %s" % [b["name"], " (장군)" if bool(b["gen"]) else "", where, state], 18)
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.focus_mode = Control.FOCUS_NONE
		if bool(b["routed"]) or float(b["morale"]) < 35.0:
			btn.add_theme_color_override("font_color", UiTheme.BAD)
		btn.pressed.connect(func():
			sel = bid
			_refresh())
		panel_box.add_child(btn)


func _section(text: String) -> Label:
	var l := UiTheme.label(text)
	l.add_theme_color_override("font_color", UiTheme.GILT)
	l.add_theme_font_size_override("font_size", 14)
	return l


func _choice(text: String, on: bool, enabled: bool) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.focus_mode = Control.FOCUS_NONE
	btn.custom_minimum_size = Vector2(0, 34)
	btn.clip_text = true
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.disabled = not enabled
	btn.add_theme_stylebox_override("normal", UiFrames.plate("pressed" if on else "normal", 3.0))
	btn.add_theme_stylebox_override("hover", UiFrames.plate("hover", 3.0))
	btn.add_theme_stylebox_override("pressed", UiFrames.plate("pressed", 3.0))
	btn.add_theme_stylebox_override("disabled", UiFrames.plate("disabled", 3.0))
	btn.add_theme_color_override("font_color", Color("ffe7a6") if on else Color("efe3c8"))
	btn.add_theme_font_size_override("font_size", 14)
	return btn


func _fill_foot() -> void:
	for c in foot_box.get_children():
		c.queue_free()
	if tb.phase == "deploy":
		foot_box.add_child(_foot_btn("전투 시작", "war", _next_round, true))
		foot_box.add_child(_foot_btn("자동으로 끝내기", "auto", _auto_finish))
	elif tb.phase == "fight":
		foot_box.add_child(_foot_btn("다음 라운드 (스페이스)", "war", _next_round, true))
		foot_box.add_child(_foot_btn("자동으로 끝내기", "auto", _auto_finish))
		foot_box.add_child(_foot_btn("물러나기", "hold", _withdraw))
	else:
		var won := tb.winner == me
		var l := UiTheme.label("우리가 이겼습니다" if won else "졌습니다", "Lead")
		l.add_theme_color_override("font_color", UiTheme.GOOD if won else UiTheme.BAD)
		foot_box.add_child(l)
		foot_box.add_child(_foot_btn("결과 보기", "chronicle", _done, true))


func _foot_btn(text: String, icon: String, cb: Callable, primary := false) -> Button:
	var b := UiTheme.icon_button(icon, text, 22)
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(210 if primary else 180, 44)
	b.add_theme_stylebox_override("normal", UiFrames.plate("normal", 4.0, primary))
	b.add_theme_stylebox_override("hover", UiFrames.plate("hover", 4.0, primary))
	b.add_theme_stylebox_override("pressed", UiFrames.plate("pressed", 4.0, primary))
	b.add_theme_font_size_override("font_size", 16)
	b.pressed.connect(cb)
	return b


func _fill_log() -> void:
	var lines := []
	for l in tb.log_lines:
		var col := "c3bcad"
		if String(l["side"]) == me:
			col = "8fd9a0"
		elif String(l["side"]) == foe:
			col = "ff8f86"
		var pre := "" if int(l["round"]) == 0 else "%d. " % int(l["round"])
		lines.append("[color=#%s]%s%s[/color]" % [col, pre, String(l["text"]).replace("[", "[lb]")])
	log_rt.text = "\n".join(lines)


# ------------------------------------------------------------------ playing it

func _next_round() -> void:
	if tb.phase == "done" or anim < 1.0:
		return
	_play_round()


func _play_round() -> void:
	var before := _positions()
	var str_before := {}
	for b in tb.blocks:
		str_before[int(b["id"])] = float(b["str"])
	tb.step()
	prev_pos = before
	cur_pos = _positions()
	_round_sound()
	shots.clear()
	bursts.clear()
	floats.clear()
	fx.clear()
	for e in tb.events:
		match String(e["kind"]):
			"charge":
				_fx(int(e["block"]), "charge")
			"rout":
				_fx(int(e["block"]), "rout")
			"clash":
				for sd in ["a", "d"]:
					for b in tb.in_sector(sd, int(e["sector"])):
						_fx(int(b["id"]), "clash")
	for e in tb.events:
		match String(e["kind"]):
			"volley":
				var a: Vector2 = cur_pos.get(int(e["block"]), Vector2.ZERO) + Vector2(_bw(int(e["block"])) * 0.5, BH * 0.5)
				var t: Vector2 = cur_pos.get(int(e["target"]), Vector2.ZERO) + Vector2(_bw(int(e["target"])) * 0.5, BH * 0.5)
				shots.append([a, t])
			"clash":
				var s := int(e["sector"])
				var c := _col(s)
				var y := (_front_y(me, s) + _front_y(foe, s) + BH) * 0.5
				bursts.append([Vector2(c.get_center().x, y), clampf((float(e["to_a"]) + float(e["to_d"])) / 20.0, 0.5, 2.0)])
	# what each counter lost this round, over the counter
	for b in tb.blocks:
		var lost := float(str_before[int(b["id"])]) - float(b["str"])
		if lost >= 0.5:
			var p: Vector2 = cur_pos.get(int(b["id"]), Vector2.ZERO) + Vector2(_bw(int(b["id"])) * 0.5 - 40.0, BH + 30.0 if String(b["side"]) == me else -4.0)
			var col := UiTheme.BAD if String(b["side"]) == me else UiTheme.GOOD
			floats.append([p, "-%d" % int(round(lost)), col])
	anim = 0.0
	_refresh()


## The round heard: arrows, a cavalry charge, bronze on bronze, then the outcome.
func _round_sound() -> void:
	var kinds := {}
	for e in tb.events:
		kinds[String(e["kind"])] = true
	if kinds.has("volley"):
		Sfx.play("arrows")
	if kinds.has("charge"):
		Sfx.play("charge", -2.0)
	if kinds.has("clash"):
		Sfx.play("clash%d" % (randi() % 3 + 1))
	if tb.phase == "done":
		Sfx.play("win" if tb.winner == me else "loss")


func _fx(bid: int, what: String) -> void:
	if not fx.has(bid):
		fx[bid] = {}
	fx[bid][what] = true


func _auto_finish() -> void:
	if anim < 1.0:
		return
	var keep := tb.player_side
	tb.player_side = ""
	while tb.phase != "done":
		tb.step()
	tb.player_side = keep
	Sfx.play("win" if tb.winner == me else "loss")
	floats.clear()
	shots.clear()
	bursts.clear()
	_place_all(true)
	_refresh()


func _withdraw() -> void:
	if anim < 1.0:
		return
	tb.withdraw(me)
	_place_all(true)
	_refresh()


func _done() -> void:
	finished.emit(tb)


func _process(delta: float) -> void:
	_clock += delta
	if anim < 1.0 and not hold_frame:
		anim = minf(1.0, anim + delta / ROUND_T)
		overlay.queue_redraw()
		if anim >= 1.0:
			_fill_head()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var p: Vector2 = event.position
		if not _field().has_point(p):
			return
		var b := _block_at(p)
		if not b.is_empty():
			sel = int(b["id"])
			_refresh()
			accept_event()
			return
		# an empty place in a sector: move the chosen counter there
		var mine := tb.block_by_id(sel)
		if not mine.is_empty() and String(mine["side"]) == me and not bool(mine["routed"]) \
				and (tb.phase == "deploy" or int(mine["sector"]) == 3 or int(mine["row"]) == 1 \
				or (int(mine["sector"]) < 3 and tb.in_sector(foe, int(mine["sector"]), false).is_empty())):
			var f := _field()
			var to := 3 if p.y > f.end.y - BAND_H else int(clampf((p.x - f.position.x) / (f.size.x / 3.0), 0.0, 2.0))
			if p.y < f.position.y + BAND_H:
				return
			tb.place(mine, to)
			_place_all(true)
			_refresh()
		accept_event()


func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_SPACE:
		if tb.phase == "done":
			_done()
		else:
			_next_round()
		get_viewport().set_input_as_handled()
