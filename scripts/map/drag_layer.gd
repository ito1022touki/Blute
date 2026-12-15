class_name DragLayer
extends Node2D
## What a left-button drag on the map will do, drawn while the button is held:
## the box that picks divisions, the front or fallback line being painted, or
## the offensive arrow being pulled to its target. Draws in map coordinates.

const GILT := Color("ffd27a")
const FRONT := Color("e8743c")
const BACK := Color("7fb2ff")
const GOOD := Color("7cd67c")
const BAD := Color("e05a4a")

var map_data: MapData
var font: Font

var kind := ""                 ## "", "box", "front", "fallback", "arrow", "move"
var box := Rect2()             ## screen pixels
var trail := PackedVector2Array()   ## map points the mouse passed (front, fallback)
var marked: Array = []         ## provinces the stroke will give the army
var from := Vector2.ZERO       ## map point the arrow starts at
var to := Vector2.ZERO         ## map point under the mouse
var target := 0                ## province under the mouse (arrow, move)
var ok := false                ## the target can take the order
var label := ""                ## a short line by the mouse


func clear() -> void:
	kind = ""
	trail = PackedVector2Array()
	marked = []
	target = 0
	label = ""
	queue_redraw()


func _draw() -> void:
	if kind == "":
		return
	var zoom := get_viewport().get_canvas_transform().get_scale().x
	var px := 1.0 / maxf(zoom, 0.0001)
	match kind:
		"box":
			var inv := get_viewport().get_canvas_transform().affine_inverse()
			var a: Vector2 = inv * box.position
			var b: Vector2 = inv * box.end
			var r := Rect2(a, b - a).abs()
			draw_rect(r, Color(GILT, 0.12), true)
			draw_rect(r, Color(0, 0, 0, 0.55), false, 4.0 * px)
			draw_rect(r, GILT, false, 2.0 * px)
		"front", "fallback":
			var col := FRONT if kind == "front" else BACK
			if trail.size() >= 2:
				draw_polyline(trail, Color(0, 0, 0, 0.55), 9.0 * px, true)
				draw_polyline(trail, col, 5.0 * px, true)
			# the provinces the order will take: rings that sit above the stroke
			for p in marked:
				var c: Vector2 = map_data.get_province(int(p))["center"]
				draw_arc(c, 14.0 * px, 0.0, TAU, 32, Color(0, 0, 0, 0.6), 6.0 * px, true)
				draw_arc(c, 14.0 * px, 0.0, TAU, 32, col, 3.5 * px, true)
				draw_circle(c, 5.0 * px, col)
		"arrow", "move":
			var col2 := (GOOD if ok else BAD) if kind == "arrow" else (GILT if ok else BAD)
			if target > 0:
				var tc: Vector2 = map_data.get_province(target)["center"]
				draw_arc(tc, 16.0 * px, 0.0, TAU, 28, Color(0, 0, 0, 0.55), 6.0 * px, true)
				draw_arc(tc, 16.0 * px, 0.0, TAU, 28, col2, 3.0 * px, true)
			var d := to - from
			if d.length() > 4.0 * px:
				var dir := d.normalized()
				var head := 26.0 * px
				var tip := to
				var base := tip - dir * head
				var side := Vector2(-dir.y, dir.x) * head * 0.6
				var w := (11.0 if kind == "arrow" else 4.0) * px
				draw_line(from, base, Color(0, 0, 0, 0.55), w + 4.0 * px, true)
				draw_line(from, base, col2, w, true)
				var tri := PackedVector2Array([tip, base + side, base - side])
				draw_colored_polygon(tri, col2)
				draw_polyline(PackedVector2Array([tip, base + side, base - side, tip]), Color(0, 0, 0, 0.6), 2.0 * px, true)
	if label != "" and font != null:
		var at := to + Vector2(18, 28) * px
		var fs := 15
		var sz := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs) * px
		draw_set_transform(at, 0.0, Vector2(px, px))
		draw_rect(Rect2(Vector2(-8, -fs - 4), sz / px + Vector2(16, 12)), Color(0.06, 0.04, 0.02, 0.82), true)
		draw_string(font, Vector2.ZERO, label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color("f4e6c8"))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
