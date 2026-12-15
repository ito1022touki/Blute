class_name SurrenderBar
extends Control
## Two thin bars for one war, HOI style: how close the enemy is to giving up
## (top, green) and how close we are (bottom, red). A gold tick marks 80%:
## whoever reaches it surrenders.

var theirs := 0.0
var ours := 0.0
const MARK := 0.8


func set_values(t: float, o: float) -> void:
	t = clampf(t, 0.0, 100.0)
	o = clampf(o, 0.0, 100.0)
	if is_equal_approx(t, theirs) and is_equal_approx(o, ours):
		return
	theirs = t
	ours = o
	queue_redraw()


func _init() -> void:
	custom_minimum_size = Vector2(100, 12)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	draw_rect(r, Color(0.07, 0.05, 0.03, 0.9))
	var h := (size.y - 3.0) * 0.5
	var wt := size.x * theirs / 100.0
	if wt > 0.5:
		draw_rect(Rect2(0.0, 1.0, wt, h), Color(UiTheme.GOOD, 0.9))
	var wo := size.x * ours / 100.0
	if wo > 0.5:
		draw_rect(Rect2(0.0, 2.0 + h, wo, h), Color(UiTheme.BAD, 0.9))
	var x := size.x * MARK
	draw_line(Vector2(x, -1.0), Vector2(x, size.y + 1.0), UiTheme.GILT, 2.0)
	draw_rect(r, UiTheme.GILT_DARK, false, 1.0)
