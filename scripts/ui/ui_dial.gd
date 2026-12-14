class_name UiDial
extends Control
## A gauge like the face of a brass instrument: a 240 degree arc, a needle,
## the value in the middle and a name underneath. Used for crises and stability.

var value := 0.0
var label_text := ""
var good_high := false          ## stability: high is good; crises: high is bad
var danger_at := 65.0


static func make(v: float, text: String, high_is_good := false) -> UiDial:
	var d := UiDial.new()
	d.value = v
	d.label_text = text
	d.good_high = high_is_good
	d.custom_minimum_size = Vector2(84, 92)
	d.mouse_filter = Control.MOUSE_FILTER_PASS
	return d


func _color() -> Color:
	var bad := (100.0 - value) if good_high else value
	if bad >= danger_at:
		return UiTheme.BAD
	if bad >= 45.0:
		return UiTheme.GILT.lightened(0.15)
	return UiTheme.GOOD


func _draw() -> void:
	var r := minf(size.x * 0.5, size.y * 0.5) - 6.0
	var c := Vector2(size.x * 0.5, r + 6.0)
	var a0 := deg_to_rad(150.0)
	var a1 := deg_to_rad(390.0)
	var w := maxf(3.0, r * 0.16)
	draw_arc(c, r, a0, a1, 48, UiTheme.WALNUT.darkened(0.4), w + 2.0, true)
	draw_arc(c, r, a0, a1, 48, UiTheme.GILT_DARK.darkened(0.25), w, true)
	# danger zone marked on the scale
	var dz := (100.0 - danger_at) if good_high else danger_at
	var dz_a := a0 + (a1 - a0) * dz / 100.0
	if good_high:
		draw_arc(c, r + w * 0.75, a0, dz_a, 16, UiTheme.LAKE.darkened(0.1), 2.0, true)
	else:
		draw_arc(c, r + w * 0.75, dz_a, a1, 16, UiTheme.LAKE.darkened(0.1), 2.0, true)
	var t := clampf(value / 100.0, 0.0, 1.0)
	var col := _color()
	if t > 0.005:
		draw_arc(c, r, a0, a0 + (a1 - a0) * t, 48, col, w, true)
	var na := a0 + (a1 - a0) * t
	draw_line(c, c + Vector2(cos(na), sin(na)) * (r - w), UiTheme.IVORY, 1.5, true)
	draw_circle(c, 3.0, UiTheme.GILT)
	var f := UiTheme.numeric
	var num := str(int(round(value)))
	var fs := int(r * 0.62)
	var nw := f.get_string_size(num, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	draw_string(f, Vector2(c.x - nw * 0.5, c.y + r * 0.62), num, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col.lightened(0.25))
	var lf := UiTheme.regular
	var ls := UiTheme.SIZE_SMALL
	var lw := lf.get_string_size(label_text, HORIZONTAL_ALIGNMENT_LEFT, -1, ls).x
	draw_string(lf, Vector2(c.x - lw * 0.5, size.y - 4.0), label_text, HORIZONTAL_ALIGNMENT_LEFT, -1, ls, UiTheme.IVORY_DIM)


func _make_custom_tooltip(for_text: String) -> Object:
	return RichTip.make(for_text)
