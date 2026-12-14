class_name MapCamera
extends Camera2D
## Zoom toward the cursor, drag or key panning, east-west wrapping.

@export var max_zoom := 8.0
@export var zoom_step := 1.15
@export var key_pan_speed := 900.0

var map_size := Vector2(8192, 3277)
var _dragging := false


func _ready() -> void:
	anchor_mode = Camera2D.ANCHOR_MODE_DRAG_CENTER
	get_viewport().size_changed.connect(clamp_view)


func setup(size: Vector2) -> void:
	map_size = size
	position = size * 0.5
	zoom = Vector2.ONE * min_zoom() * 1.6
	clamp_view()


func min_zoom() -> float:
	var vp := get_viewport_rect().size
	# never show more than one world width or taller than the map
	return maxf(vp.y / map_size.y, vp.x / map_size.x)


func zoom_at(factor: float, screen_pos: Vector2) -> void:
	var vp := get_viewport_rect().size
	var before := position + (screen_pos - vp * 0.5) / zoom.x
	var z := clampf(zoom.x * factor, min_zoom(), max_zoom)
	zoom = Vector2(z, z)
	var after := position + (screen_pos - vp * 0.5) / zoom.x
	position += before - after
	clamp_view()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			zoom_at(zoom_step, mb.position)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			zoom_at(1.0 / zoom_step, mb.position)
		elif mb.button_index in [MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE]:
			_dragging = mb.pressed
	elif event is InputEventMouseMotion and _dragging:
		position -= (event as InputEventMouseMotion).relative / zoom.x
		clamp_view()
	elif event is InputEventMagnifyGesture:
		var g := event as InputEventMagnifyGesture
		zoom_at(g.factor, g.position)
	elif event is InputEventPanGesture:
		position += (event as InputEventPanGesture).delta * 20.0 / zoom.x
		clamp_view()


func _process(delta: float) -> void:
	var dir := Vector2.ZERO
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		dir.x -= 1
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		dir.x += 1
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		dir.y -= 1
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		dir.y += 1
	if dir != Vector2.ZERO:
		position += dir.normalized() * key_pan_speed * delta / zoom.x
		clamp_view()


func clamp_view() -> void:
	var min_z := min_zoom()
	if zoom.x < min_z:
		zoom = Vector2(min_z, min_z)
	var half_h := get_viewport_rect().size.y * 0.5 / zoom.y
	if map_size.y <= half_h * 2.0:
		position.y = map_size.y * 0.5
	else:
		position.y = clampf(position.y, half_h, map_size.y - half_h)
	position.x = fposmod(position.x, map_size.x)
