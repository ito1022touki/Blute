class_name Wordmark
extends Control
## The game's name, "Blüte", in Cinzel's Roman capitals.

var text_size := 72
var ink := Color.BLACK


func _ready() -> void:
	custom_minimum_size = Vector2(0, text_size * 1.15)


func _draw() -> void:
	var f: Font = UiTheme.logo if UiTheme.logo != null else get_theme_default_font()
	var w := f.get_string_size("Blüte", HORIZONTAL_ALIGNMENT_LEFT, -1, text_size).x
	draw_string(f, Vector2((size.x - w) * 0.5, size.y * 0.5 + f.get_ascent(text_size) * 0.42), "Blüte", HORIZONTAL_ALIGNMENT_LEFT, -1, text_size, ink)
