extends Node2D
## The big named seas on the map: faint lines between them and each sea's name
## in slanted serif letters on the water when zoomed out, like an old atlas.
## Drawn once and redrawn only when the zoom changes enough; panning is free.
## Over open water a small card names the sea and who holds it with ships.

const NAMES_UNTIL := 1.7       ## names fade out above this zoom
const BORDERS_UNTIL := 2.6     ## lines fade out above this zoom
const INK := Color(0.88, 0.94, 0.99, 0.84)
const INK_SHADE := Color(0.04, 0.11, 0.20, 0.55)
const SLANT := -0.21           ## skew of the names (radians)
const LINE := Color(0.80, 0.90, 1.0, 0.26)

var sim = null
var map_view = null
var map_width := 8192.0
var pin_tip := Vector2(-1, -1)   ## screenshots: show the card at this map point
var no_mouse := false            ## screenshots: the parked cursor shows no card
var _z := -1.0
var _font: FontVariation
var _font_wide: FontVariation
var _tip: SeaTip


func setup(s, mv, data: MapData) -> void:
	sim = s
	map_view = mv
	if data != null:
		map_width = float(data.width)
	var base: Font = UiTheme.regular if UiTheme.regular != null else ThemeDB.fallback_font
	_font = FontVariation.new()
	_font.base_font = base
	_font_wide = _font.duplicate()
	_font_wide.spacing_glyph = 6
	if _tip == null:
		_tip = SeaTip.new()
		_tip.z_index = 61
		add_child(_tip)
	_z = -1.0
	queue_redraw()


func _process(_d: float) -> void:
	if sim == null or not sim.sea_zones.loaded:
		return
	var z := get_viewport().get_canvas_transform().get_scale().x
	if _z <= 0.0 or absf(z / _z - 1.0) > 0.04:
		_z = z
		queue_redraw()
	_watch_hover()


func _watch_hover() -> void:
	var zone := -1
	var at := Vector2.ZERO
	if pin_tip.x >= 0.0:
		at = pin_tip
		zone = sim.sea_zones.zone_at(at)
	elif visible and not no_mouse and map_view != null and int(map_view.hovered_id) == 0 \
			and get_viewport().gui_get_hovered_control() == null:
		at = get_global_mouse_position()
		zone = sim.sea_zones.zone_at(at)
	_tip.show_zone(sim, zone, at)


func _draw() -> void:
	if sim == null or not sim.sea_zones.loaded:
		return
	var sz = sim.sea_zones
	var z := maxf(_z, 0.01)
	var low := DisplayPrefs.effects() == 0
	var lines_a := clampf((BORDERS_UNTIL - z) / 0.8, 0.0, 1.0)
	if lines_a > 0.0 and sz.borders.size() > 1:
		var col := Color(LINE, LINE.a * lines_a)
		for off in [-map_width, 0.0, map_width]:
			draw_set_transform(Vector2(off, 0.0))
			draw_multiline(sz.borders, col, -1.0)
		draw_set_transform(Vector2.ZERO)
	var names_a := clampf((NAMES_UNTIL - z) / 0.5, 0.0, 1.0)
	if names_a <= 0.0:
		return
	var ink := Color(INK, INK.a * names_a)
	var shade := Color(INK_SHADE, INK_SHADE.a * names_a)
	var vis := get_viewport_rect().size / z
	var cam_c := -get_viewport().get_canvas_transform().origin / z + vis * 0.5
	for i in sz.count():
		var cells := int(sz.cells[i]) if i < sz.cells.size() else 500
		# from far away only the big waters are named; low effects name fewer
		if cells < (900 if low else 500) and z < 0.42:
			continue
		if low and cells < 150:
			continue
		var big: bool = sz.is_open_sea(i) and cells >= 6000
		var fs := 22 if big else (17 if cells >= 400 else 15)
		var font: Font = _font_wide if big else _font
		var text: String = sz.zone_name(i)
		var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		for off in [-map_width, 0.0, map_width]:
			var p: Vector2 = sz.labels[i] + Vector2(off, 0.0)
			if absf(p.x - cam_c.x) > vis.x * 0.5 + 300.0 / z:
				continue
			# slanted like an atlas's sea names (a skew: the Korean fallback font has no italic)
			draw_set_transform_matrix(Transform2D(0.0, Vector2.ONE / z, SLANT, p))
			var o := Vector2(-w * 0.5, fs * 0.35)
			draw_string_outline(font, o, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 3, shade)
			draw_string(font, o, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, ink)
	draw_set_transform(Vector2.ZERO)


## The little card over open water: the sea's name and who holds it.
class SeaTip extends Node2D:
	var _zone := -2
	var _at := Vector2.ZERO
	var _lines: Array = []     ## [text, color]
	var _z := 0.0
	var _day := -1

	func show_zone(sim, zone: int, at: Vector2) -> void:
		var z := get_viewport().get_canvas_transform().get_scale().x
		if zone == _zone and int(sim.day) == _day and (zone < 0 or (at.distance_to(_at) * z < 2.0 and is_equal_approx(z, _z))):
			return
		var changed: bool = zone != _zone or int(sim.day) != _day
		_day = int(sim.day)
		_zone = zone
		_at = at
		_z = z
		if changed:
			_lines.clear()
			if zone >= 0:
				var sz = sim.sea_zones
				_lines.append([sz.zone_name(zone), Color(0.97, 0.90, 0.72)])
				if sz.is_open_sea(zone):
					_lines.append(["먼 바다: 폭풍이 잦습니다", Color(0.80, 0.80, 0.80)])
				var ctl: Dictionary = sz.control(zone)
				if ctl.is_empty():
					_lines.append(["이 바다에 배가 없습니다", Color(0.80, 0.80, 0.80)])
				else:
					var ids: Array = ctl.keys()
					ids.sort_custom(func(a, b): return float(ctl[a]) > float(ctl[b]))
					var me = sim.player_nation()
					for k in mini(ids.size(), 3):
						var nid := int(ids[k])
						var n = sim.nation(nid)
						var nm: String = n.name if n != null else "?"
						var col := Color(0.92, 0.88, 0.80)
						if me != null and nid == me.id:
							col = Color(0.55, 0.90, 0.50)
						elif me != null and sim.diplomacy.at_war_with(me.id, nid):
							col = Color(1.0, 0.55, 0.50)
						_lines.append(["바다 장악 %s %d%%" % [nm, roundi(float(ctl[ids[k]]) * 100.0)], col])
		queue_redraw()

	func _draw() -> void:
		if _zone < 0 or _lines.is_empty():
			return
		var z := maxf(get_viewport().get_canvas_transform().get_scale().x, 0.01)
		var font: Font = UiTheme.bold if UiTheme.bold != null else ThemeDB.fallback_font
		var body: Font = UiTheme.regular if UiTheme.regular != null else font
		var fs := 15
		var lh := 21.0
		var w := 0.0
		for i in _lines.size():
			w = maxf(w, (font if i == 0 else body).get_string_size(String(_lines[i][0]), HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x)
		draw_set_transform(_at, 0.0, Vector2.ONE / z)
		var box := Rect2(Vector2(18.0, 14.0), Vector2(w + 20.0, lh * _lines.size() + 10.0))
		draw_rect(box, Color(0.12, 0.08, 0.06, 0.90))
		draw_rect(box, Color(0.78, 0.62, 0.35, 1.0), false, 1.5)
		for i in _lines.size():
			draw_string(font if i == 0 else body, Vector2(box.position.x + 10.0, box.position.y + 5.0 + lh * i + font.get_ascent(fs)),
				String(_lines[i][0]), HORIZONTAL_ALIGNMENT_LEFT, -1, fs, _lines[i][1])
		draw_set_transform(Vector2.ZERO)
