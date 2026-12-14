class_name UiIcon
extends Control
## Small engraved glyphs drawn with lines, so they stay sharp at any size and
## need no image files: coin, anvil, figure, book, column, swords, chevron...

@export var kind := "gold"
@export var tint := Color("c8a04f")


static func make(k: String, px := 18.0, col := Color("c8a04f")) -> UiIcon:
	var i := UiIcon.new()
	i.kind = k
	i.tint = col
	i.custom_minimum_size = Vector2(px, px)
	i.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return i


func _draw() -> void:
	var s := minf(size.x, size.y)
	var o := (size - Vector2(s, s)) * 0.5
	var c := o + Vector2(s, s) * 0.5
	var lw := maxf(1.2, s * 0.08)
	var dark := tint.darkened(0.55)
	match kind:
		"gold":
			draw_circle(c, s * 0.42, tint)
			draw_arc(c, s * 0.42, 0, TAU, 24, dark, lw * 0.7)
			draw_arc(c, s * 0.26, 0, TAU, 20, dark, lw * 0.7)
		"production":
			# anvil
			var top := PackedVector2Array([o + Vector2(s * 0.08, s * 0.30), o + Vector2(s * 0.92, s * 0.30),
				o + Vector2(s * 0.80, s * 0.46), o + Vector2(s * 0.62, s * 0.50), o + Vector2(s * 0.62, s * 0.66),
				o + Vector2(s * 0.38, s * 0.66), o + Vector2(s * 0.38, s * 0.50), o + Vector2(s * 0.20, s * 0.44)])
			draw_colored_polygon(top, tint)
			draw_rect(Rect2(o + Vector2(s * 0.24, s * 0.70), Vector2(s * 0.52, s * 0.14)), tint)
		"manpower":
			draw_circle(o + Vector2(s * 0.5, s * 0.26), s * 0.16, tint)
			draw_colored_polygon(PackedVector2Array([o + Vector2(s * 0.22, s * 0.90), o + Vector2(s * 0.30, s * 0.50),
				o + Vector2(s * 0.70, s * 0.50), o + Vector2(s * 0.78, s * 0.90)]), tint)
		"research":
			# open book
			draw_colored_polygon(PackedVector2Array([o + Vector2(s * 0.08, s * 0.28), o + Vector2(s * 0.48, s * 0.36),
				o + Vector2(s * 0.48, s * 0.84), o + Vector2(s * 0.08, s * 0.76)]), tint)
			draw_colored_polygon(PackedVector2Array([o + Vector2(s * 0.52, s * 0.36), o + Vector2(s * 0.92, s * 0.28),
				o + Vector2(s * 0.92, s * 0.76), o + Vector2(s * 0.52, s * 0.84)]), tint)
			for k in 3:
				var y := s * (0.46 + k * 0.1)
				draw_line(o + Vector2(s * 0.16, y), o + Vector2(s * 0.40, y + s * 0.04), dark, lw * 0.5)
				draw_line(o + Vector2(s * 0.60, y + s * 0.04), o + Vector2(s * 0.84, y), dark, lw * 0.5)
		"stability":
			# column
			draw_rect(Rect2(o + Vector2(s * 0.18, s * 0.12), Vector2(s * 0.64, s * 0.12)), tint)
			draw_rect(Rect2(o + Vector2(s * 0.14, s * 0.78), Vector2(s * 0.72, s * 0.12)), tint)
			for k in 3:
				draw_rect(Rect2(o + Vector2(s * (0.28 + k * 0.16), s * 0.26), Vector2(s * 0.10, s * 0.50)), tint)
		"army":
			# crossed swords
			for sgn in [-1.0, 1.0]:
				var a := o + Vector2(s * (0.5 - 0.36 * sgn), s * 0.12)
				var b := o + Vector2(s * (0.5 + 0.30 * sgn), s * 0.84)
				draw_line(a, b, tint, lw * 1.3)
				var g := a.lerp(b, 0.72)
				var gd := (b - a).normalized().orthogonal() * s * 0.14
				draw_line(g - gd, g + gd, tint, lw * 1.3)
		"division":
			for k in 2:
				var y := s * (0.30 + k * 0.26)
				draw_polyline(PackedVector2Array([o + Vector2(s * 0.14, y + s * 0.22), o + Vector2(s * 0.5, y),
					o + Vector2(s * 0.86, y + s * 0.22)]), tint, lw * 1.6)
		"menu":
			for k in 3:
				draw_line(o + Vector2(s * 0.18, s * (0.28 + k * 0.22)), o + Vector2(s * 0.82, s * (0.28 + k * 0.22)), tint, lw * 1.2)
		"collapse":
			draw_polyline(PackedVector2Array([o + Vector2(s * 0.36, s * 0.2), o + Vector2(s * 0.66, s * 0.5), o + Vector2(s * 0.36, s * 0.8)]), tint, lw * 1.4)
		"expand":
			draw_polyline(PackedVector2Array([o + Vector2(s * 0.64, s * 0.2), o + Vector2(s * 0.34, s * 0.5), o + Vector2(s * 0.64, s * 0.8)]), tint, lw * 1.4)
		_:
			draw_circle(c, s * 0.2, tint)


func _make_custom_tooltip(for_text: String) -> Object:
	return RichTip.make(for_text)
