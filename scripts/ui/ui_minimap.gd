class_name UiMinimap
extends Control
## The whole world in small: the painted relief, each realm's colour washed over
## it, and a box for what the camera shows. Click or drag to move the view.

const STEP := 16                  ## map texels per sample of the realm wash

var sim: Simulation
var map_data: MapData
var camera: Camera2D
var _terrain: Texture2D
var _owners: ImageTexture
var _owner_img: Image
var _ids := PackedInt32Array()
var _cw := 0
var _ch := 0


func setup(s: Simulation, data: MapData, cam: Camera2D) -> void:
	sim = s
	map_data = data
	camera = cam
	mouse_filter = Control.MOUSE_FILTER_STOP
	tooltip_text = "세계 지도: 눌러서 그곳으로 갑니다"
	if ResourceLoader.exists(MapView.TERRAIN_PATH):
		_terrain = load(MapView.TERRAIN_PATH)
	if map_data == null or map_data.id_image == null:
		return
	_cw = map_data.width / STEP
	_ch = map_data.height / STEP
	_ids.resize(_cw * _ch)
	for y in _ch:
		for x in _cw:
			var c := map_data.id_image.get_pixel(x * STEP + STEP / 2, y * STEP + STEP / 2)
			_ids[y * _cw + x] = c.r8 + c.g8 * 256 + c.b8 * 65536
	_owner_img = Image.create(_cw, _ch, false, Image.FORMAT_RGBA8)
	_owners = ImageTexture.create_from_image(_owner_img)
	refresh_owners()


var _drawn_ver := -1
var _drawn_msec := 0


func refresh_owners() -> void:
	if _owner_img == null or sim == null:
		return
	# the land has not changed hands since the last picture (colours too: the
	# version also moves when a nation is renamed or recoloured by a transfer)
	var ver := sim.nations.owner_ver * 1000 + sim.nations.nations.size()
	if ver == _drawn_ver:
		return
	# in a war the land changes hands every month: repaint (about 15 ms) at most
	# every few seconds, the next call after that catches up
	var now := Time.get_ticks_msec()
	if sim.realtime and _drawn_ver != -1 and now - _drawn_msec < 3000:
		return
	_drawn_msec = now
	_drawn_ver = ver
	# one colour per province, then the bytes in one go: set_pixel on every
	# sample cost about 20 ms each turn
	var cols := {}
	var bytes := PackedByteArray()
	bytes.resize(_cw * _ch * 4)
	for i in _ids.size():
		var id := _ids[i]
		if id <= 0:
			continue
		var c: Variant = cols.get(id)
		if c == null:
			var n := sim.nations.owner_nation(id)
			c = PackedByteArray([n.color.r8, n.color.g8, n.color.b8, 140]) if n != null else PackedByteArray([0, 0, 0, 0])
			cols[id] = c
		var pb: PackedByteArray = c
		var o := i * 4
		bytes[o] = pb[0]
		bytes[o + 1] = pb[1]
		bytes[o + 2] = pb[2]
		bytes[o + 3] = pb[3]
	_owner_img.set_data(_cw, _ch, false, Image.FORMAT_RGBA8, bytes)
	_owners.update(_owner_img)
	queue_redraw()


var _last_view := Vector4()


func _process(_d: float) -> void:
	# redraw only when the camera box moved
	if is_visible_in_tree() and camera != null:
		var t := Vector4(camera.position.x, camera.position.y, camera.zoom.x, size.x)
		if t != _last_view:
			_last_view = t
			queue_redraw()


## The world drawn into the control, keeping the map's proportions.
func _world_rect() -> Rect2:
	if map_data == null:
		return Rect2(Vector2.ZERO, size)
	var aspect := float(map_data.width) / float(map_data.height)
	var w := size.x
	var h := w / aspect
	if h > size.y:
		h = size.y
		w = h * aspect
	return Rect2((size - Vector2(w, h)) * 0.5, Vector2(w, h))


func _draw() -> void:
	var r := _world_rect()
	draw_rect(Rect2(Vector2.ZERO, size), Color("0c1418"))
	if _terrain != null:
		draw_texture_rect(_terrain, r, false)
	if _owners != null:
		draw_texture_rect(_owners, r, false)
	draw_rect(r, Color("c29550"), false, 1.0)
	if camera == null or map_data == null:
		return
	var vp := get_viewport_rect().size / camera.zoom
	var tl := camera.position - vp * 0.5
	var sx := r.size.x / map_data.width
	var sy := r.size.y / map_data.height
	var x := posmod(int(tl.x), map_data.width) * sx + r.position.x
	var box := Rect2(Vector2(x, tl.y * sy + r.position.y), Vector2(vp.x * sx, vp.y * sy))
	draw_rect(box, Color(1, 0.95, 0.75, 0.95), false, 1.5)
	if box.end.x > r.end.x:
		draw_rect(Rect2(box.position - Vector2(r.size.x, 0), box.size), Color(1, 0.95, 0.75, 0.95), false, 1.5)


func _gui_input(e: InputEvent) -> void:
	var press: bool = e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT
	var drag: bool = e is InputEventMouseMotion and (e.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0
	if (press or drag) and camera != null and map_data != null:
		var r := _world_rect()
		var p: Vector2 = (e.position - r.position) / r.size
		camera.position = Vector2(clampf(p.x, 0, 1) * map_data.width, clampf(p.y, 0, 1) * map_data.height)
		if camera.has_method("clamp_view"):
			camera.clamp_view()
		accept_event()


func _make_custom_tooltip(for_text: String) -> Object:
	return RichTip.make(for_text)
