class_name EventCamera
extends Node
## 사건 장면: when something big happens (a realm falls, a great capital is
## taken, a realm takes a new name, a revolt next door) the map glides there
## for a moment, marks the place with a pulsing ring and a short line, then
## glides back to exactly where the player was looking. Time keeps running.
## At most one scene every COOLDOWN seconds of real time; any click or key
## goes straight back. Nothing happens while the player is in the middle of
## something (a drag, a pending order, an open window): then the notice only
## goes to the chronicle as before.

const GO_TIME := 0.6
const HOLD_TIME := 2.0
const BACK_TIME := 0.6
const COOLDOWN := 30.0
const PREF := "event_scene"

## Always worth a look, wherever in the world.
const BIG_TAGS := ["collapse", "capital_fall", "union", "transform"]
## Only when the player or a neighbour is in it.
const NEAR_TAGS := ["civil_war", "revolution", "coup", "war_declared"]

enum { IDLE, GO, HOLD, BACK }

var camera: Camera2D
var sim: Simulation
var map_data: MapData
## Returns true while the player is busy (drag, pending order, open window).
var busy_check := Callable()
## Off: no scenes (screenshots, tests of other things).
var suppressed := false

var state := IDLE
var clock := 0.0                 ## real seconds since start (only advanced by step)
var last_shown := -1.0e9
var shown_count := 0
var place := Vector2.ZERO
var text := ""
var _t := 0.0
var _home_pos := Vector2.ZERO
var _home_zoom := Vector2.ONE
var _from_pos := Vector2.ZERO
var _from_zoom := Vector2.ONE
var _to_pos := Vector2.ZERO
var _to_zoom := Vector2.ONE
var _ring: _Ring
var _layer: CanvasLayer
var _banner: PanelContainer
var _label: Label
var _near_cache_day := -1
var _near_cache := {}


static func enabled() -> bool:
	return DisplayPrefs.get_int(PREF, 1, 0, 1) == 1


func setup(cam: Camera2D, s: Simulation, md: MapData, world_parent: Node) -> void:
	camera = cam
	if not is_in_group(&"event_cam"):
		add_to_group(&"event_cam")
	if sim != null and sim.notified.is_connected(_on_notified):
		sim.notified.disconnect(_on_notified)
	sim = s
	map_data = md
	if sim != null:
		sim.notified.connect(_on_notified)
	if _ring == null:
		_ring = _Ring.new()
		_ring.visible = false
		_ring.z_index = 50
		world_parent.add_child(_ring)
	if _layer == null:
		_build_banner()


func _build_banner() -> void:
	_layer = CanvasLayer.new()
	_layer.layer = 40
	add_child(_layer)
	_banner = PanelContainer.new()
	_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.1, 0.08, 0.06, 0.86)
	sb.border_color = Color("c9a45c")
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 22
	sb.content_margin_right = 22
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	_banner.add_theme_stylebox_override("panel", sb)
	_label = Label.new()
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.add_theme_font_size_override("font_size", 20)
	_label.add_theme_color_override("font_color", Color("f3e6c4"))
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner.add_child(_label)
	_banner.visible = false
	_layer.add_child(_banner)


## Is this chronicle line worth a camera move?
func wants(tag: String, about: Array) -> bool:
	if tag in BIG_TAGS:
		return true
	if tag in NEAR_TAGS and sim != null and sim.player != 0:
		if sim.player in about:
			return true
		var near := _near_nations()
		for a in about:
			if near.has(int(a)):
				return true
	return false


## The realms that touch the player's land, worked out once a game day.
func _near_nations() -> Dictionary:
	if sim.day == _near_cache_day:
		return _near_cache
	_near_cache_day = sim.day
	_near_cache = {}
	for pid in sim.provinces_of(sim.player):
		for q in sim.neighbors_of(int(pid)):
			var o := int(sim.nations.owner_of[int(q)])
			if o != 0 and o != sim.player:
				_near_cache[o] = true
	return _near_cache


func _on_notified(t: String, _kind: String) -> void:
	if sim == null or sim.log_lines.is_empty():
		return
	var line: Dictionary = sim.log_lines[-1]
	if String(line.get("text", "")) != t:
		return
	var tag := String(line.get("tag", ""))
	if tag == "" or not wants(tag, line.get("about", [])):
		return
	show_scene(int(line.get("pid", -1)), t)


## Starts a scene at province `pid` if allowed now. Returns true if it started.
func show_scene(pid: int, line: String) -> bool:
	if suppressed or camera == null or map_data == null or not enabled():
		return false
	if state != IDLE or clock - last_shown < COOLDOWN:
		return false
	if busy_check.is_valid() and bool(busy_check.call()):
		return false
	var p := map_data.get_province(pid)
	if p.is_empty():
		return false
	place = p["center"]
	text = line
	_home_pos = camera.position
	_home_zoom = camera.zoom
	_from_pos = _home_pos
	_from_zoom = _home_zoom
	var mz := 1.0
	if camera.has_method("min_zoom"):
		mz = camera.min_zoom()
	var maxz := float(camera.get("max_zoom")) if camera.get("max_zoom") != null else 8.0
	var z := clampf(maxf(_home_zoom.x, mz * 2.6), mz, maxz)
	_to_zoom = Vector2(z, z)
	_to_pos = _near_copy(place, _home_pos)
	if camera.get("map_size") != null:
		var half_h := camera.get_viewport_rect().size.y * 0.5 / z
		var mh := (camera.get("map_size") as Vector2).y
		_to_pos.y = mh * 0.5 if mh <= half_h * 2.0 else clampf(_to_pos.y, half_h, mh - half_h)
	last_shown = clock
	shown_count += 1
	_t = 0.0
	state = GO
	if _label != null:
		_label.text = line
		_banner.visible = true
		_place_banner()
	if _ring != null:
		_ring.at = place
		_ring.zoom = z
		_ring.phase = 0.0
		_ring.visible = true
		_ring.queue_redraw()
	return true


## The map wraps east-west: aim at the copy of `p` nearest the camera.
func _near_copy(p: Vector2, from: Vector2) -> Vector2:
	var w := 0.0
	if camera.get("map_size") != null:
		w = (camera.get("map_size") as Vector2).x
	if w <= 0.0:
		return p
	var dx := fposmod(p.x - from.x + w * 0.5, w) - w * 0.5
	return Vector2(from.x + dx, p.y)


func _place_banner() -> void:
	var vp := get_viewport().get_visible_rect().size if is_inside_tree() else Vector2(1600, 900)
	_banner.reset_size()
	var sz := _banner.get_combined_minimum_size()
	_banner.position = Vector2((vp.x - sz.x) * 0.5, vp.y * 0.16)


## Goes back at once (a click or key, or a new game).
func skip() -> void:
	if state == IDLE:
		return
	_finish()


## A moment window takes over the camera: hands back the place the player was
## looking at before this scene ([pos, zoom]) and ends the scene without moving
## the map. Empty when no scene is showing.
func take_home() -> Array:
	if state == IDLE:
		return []
	var h := [_home_pos, _home_zoom]
	state = IDLE
	if _banner != null:
		_banner.visible = false
	if _ring != null:
		_ring.visible = false
	return h


func _finish() -> void:
	state = IDLE
	camera.zoom = _home_zoom
	camera.position = _home_pos
	if _banner != null:
		_banner.visible = false
	if _ring != null:
		_ring.visible = false


func _process(delta: float) -> void:
	step(delta)


## Advances the clock and the scene; cheap when nothing is showing.
func step(delta: float) -> void:
	clock += delta
	if state == IDLE:
		return
	_t += delta
	match state:
		GO:
			var k := _ease(_t / GO_TIME)
			camera.position = _from_pos.lerp(_to_pos, k)
			camera.zoom = _from_zoom.lerp(_to_zoom, k)
			if _t >= GO_TIME:
				state = HOLD
				_t = 0.0
		HOLD:
			if _t >= HOLD_TIME:
				state = BACK
				_t = 0.0
				_from_pos = camera.position
				_from_zoom = camera.zoom
		BACK:
			var k := _ease(_t / BACK_TIME)
			camera.position = _from_pos.lerp(_home_pos, k)
			camera.zoom = _from_zoom.lerp(_home_zoom, k)
			if _t >= BACK_TIME:
				_finish()
				return
	if _ring != null and _ring.visible:
		_ring.phase += delta
		_ring.zoom = camera.zoom.x
		_ring.queue_redraw()
	if _banner != null:
		# a tactic card (결전 작전 카드) opened during the scene sits where the
		# banner is: the card wins, the banner stays hidden while it is up
		_banner.visible = not (is_inside_tree() and get_tree().get_first_node_in_group(&"tactic_card") != null)
		_banner.modulate.a = clampf(minf(_t * 4.0, 1.0) if state == GO else (1.0 - _t / BACK_TIME if state == BACK else 1.0), 0.0, 1.0)


static func _ease(x: float) -> float:
	x = clampf(x, 0.0, 1.0)
	return x * x * (3.0 - 2.0 * x)


func _input(event: InputEvent) -> void:
	if state == IDLE:
		return
	if (event is InputEventMouseButton and (event as InputEventMouseButton).pressed) \
			or (event is InputEventKey and (event as InputEventKey).pressed) \
			or (event is InputEventScreenTouch and (event as InputEventScreenTouch).pressed):
		skip()


func _exit_tree() -> void:
	if sim != null and sim.notified.is_connected(_on_notified):
		sim.notified.disconnect(_on_notified)


## The pulsing ring drawn on the map at the place.
class _Ring extends Node2D:
	var at := Vector2.ZERO
	var zoom := 1.0
	var phase := 0.0

	func _draw() -> void:
		var s := 1.0 / maxf(zoom, 0.01)
		var gold := Color("f0c36a")
		for i in 2:
			var f := fposmod(phase * 0.8 + i * 0.5, 1.0)
			var r := (22.0 + 90.0 * f) * s
			draw_arc(at, r, 0.0, TAU, 48, Color(gold, 0.9 * (1.0 - f)), 3.0 * s, true)
		draw_arc(at, 14.0 * s, 0.0, TAU, 32, Color(1, 1, 1, 0.95), 2.5 * s, true)
		draw_circle(at, 4.0 * s, Color(gold, 0.95))
