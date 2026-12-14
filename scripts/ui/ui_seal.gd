class_name UiSeal
extends Button
## The end-turn button is a wax seal: you seal the year's orders and send them.
## Oxblood wax, a gilt rim, the date the turn will bring stamped beneath.

var title := "턴 넘기기"
var date_text := ""
var subtitle := ""      ## what is still open this turn, drawn above the title
var _hover := 0.0


func _ready() -> void:
	flat = true
	focus_mode = Control.FOCUS_NONE
	custom_minimum_size = Vector2(118, 118)
	mouse_entered.connect(func(): _tween_hover(1.0))
	mouse_exited.connect(func(): _tween_hover(0.0))


func _tween_hover(to: float) -> void:
	var tw := create_tween()
	tw.tween_method(func(v): _hover = v; queue_redraw(), _hover, to, 0.12)


func _draw() -> void:
	var c := size * 0.5
	var r := minf(size.x, size.y) * 0.5 - 4.0
	var press := 0.04 if button_pressed or (is_hovered() and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)) else 0.0
	r *= 1.0 - press + _hover * 0.03
	var wax := Color("6e1f1a").lerp(Color("8a2a22"), _hover)
	if disabled:
		wax = Color("3a2a24")
	# irregular wax edge
	var pts := PackedVector2Array()
	for i in 36:
		var a := TAU * i / 36.0
		var wob := 1.0 + 0.045 * sin(a * 5.0 + 1.3) + 0.03 * sin(a * 9.0)
		pts.append(c + Vector2(cos(a), sin(a)) * r * wob)
	draw_colored_polygon(pts, wax.darkened(0.35))
	draw_circle(c, r * 0.9, wax)
	draw_arc(c, r * 0.78, 0, TAU, 48, UiTheme.GILT.darkened(0.15), 2.0, true)
	draw_arc(c, r * 0.72, 0, TAU, 48, wax.darkened(0.4), 1.0, true)
	# highlight
	draw_arc(c + Vector2(-r * 0.1, -r * 0.1), r * 0.62, deg_to_rad(200), deg_to_rad(260), 12, Color(1, 1, 1, 0.12), r * 0.08, true)
	var f := UiTheme.display
	var t1 := title
	var fs := int(r * 0.30)
	var w1 := f.get_string_size(t1, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	draw_string(f, Vector2(c.x - w1 * 0.5, c.y + fs * 0.15), t1, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, UiTheme.IVORY)
	var f2 := UiTheme.regular
	var fs2 := int(r * 0.17)
	var w2 := f2.get_string_size(date_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs2).x
	draw_string(f2, Vector2(c.x - w2 * 0.5, c.y + r * 0.42), date_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs2, UiTheme.GILT.lightened(0.1))
	if subtitle != "":
		var w3 := f2.get_string_size(subtitle, HORIZONTAL_ALIGNMENT_LEFT, -1, fs2).x
		draw_string(f2, Vector2(c.x - w3 * 0.5, c.y - r * 0.30), subtitle, HORIZONTAL_ALIGNMENT_LEFT, -1, fs2, UiTheme.IVORY_DIM)


func _make_custom_tooltip(for_text: String) -> Object:
	return RichTip.make(for_text)
