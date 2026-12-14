class_name WarBar
extends Control
## A tug of war from -100 (they are winning) to +100 (we are): the fill runs
## from the middle toward whoever leads, green for us and red for them.

var value := 0.0:
	set(v):
		value = clampf(v, -100.0, 100.0)
		queue_redraw()


func _init() -> void:
	custom_minimum_size = Vector2(100, 12)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	draw_rect(r, Color(0.07, 0.05, 0.03, 0.9))
	var mid := size.x * 0.5
	var w := mid * absf(value) / 100.0
	if w > 0.5:
		var fill := UiTheme.GOOD if value > 0.0 else UiTheme.BAD
		var x := mid if value > 0.0 else mid - w
		draw_rect(Rect2(x, 1.0, w, size.y - 2.0), Color(fill, 0.85))
	# quarter marks: where a demand gets heard
	for f in [0.25, 0.75]:
		draw_line(Vector2(size.x * f, size.y - 3.0), Vector2(size.x * f, size.y), Color(UiTheme.GILT_DARK, 0.9), 1.0)
	draw_line(Vector2(mid, -1.0), Vector2(mid, size.y + 1.0), UiTheme.GILT, 2.0)
	draw_rect(r, UiTheme.GILT_DARK, false, 1.0)
