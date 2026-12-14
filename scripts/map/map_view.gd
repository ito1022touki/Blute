class_name MapView
extends Node2D
## Draws the world map with one quad and the province shader.
## Map modes only rewrite a small lookup texture (one texel per province).

enum Mode { POLITICAL, TERRAIN, PROVINCE }

const LOOKUP_WIDTH := 256
const SHADER := preload("res://shaders/province_map.gdshader")
const UNOWNED_COLOR := Color(0.55, 0.53, 0.49)

var map_data: MapData
var nations: NationRegistry
var mode: Mode = Mode.POLITICAL
var selected_id := 0
var hovered_id := 0

var _color_img: Image
var _color_tex: ImageTexture
var _owner_img: Image
var _owner_tex: ImageTexture
var _shader_mat: ShaderMaterial


func setup(data: MapData, registry: NationRegistry) -> void:
	map_data = data
	nations = registry
	var rows := ceili(float(data.max_id + 1) / LOOKUP_WIDTH)
	_color_img = Image.create(LOOKUP_WIDTH, rows, false, Image.FORMAT_RGBA8)
	_owner_img = Image.create(LOOKUP_WIDTH, rows, false, Image.FORMAT_RGBA8)
	_color_tex = ImageTexture.create_from_image(_color_img)
	_owner_tex = ImageTexture.create_from_image(_owner_img)

	_shader_mat = ShaderMaterial.new()
	_shader_mat.shader = SHADER
	_shader_mat.set_shader_parameter("id_map", data.id_texture)
	_shader_mat.set_shader_parameter("color_lookup", _color_tex)
	_shader_mat.set_shader_parameter("owner_lookup", _owner_tex)
	_shader_mat.set_shader_parameter("map_size", Vector2i(data.width, data.height))
	_shader_mat.set_shader_parameter("lookup_width", LOOKUP_WIDTH)
	material = _shader_mat

	nations.ownership_changed.connect(_on_ownership_changed)
	refresh_owners()
	refresh_colors()
	queue_redraw()


func _draw() -> void:
	if map_data == null:
		return
	# Three copies wide so the camera can wrap east-west without a seam.
	draw_rect(Rect2(-map_data.width, 0, map_data.width * 3, map_data.height), Color.WHITE)


func set_mode(new_mode: Mode) -> void:
	mode = new_mode
	_shader_mat.set_shader_parameter("show_nation_borders", mode == Mode.POLITICAL)
	refresh_colors()


func set_selected(id: int) -> void:
	selected_id = id
	_shader_mat.set_shader_parameter("selected_id", id)


func set_hovered(id: int) -> void:
	if id == hovered_id:
		return
	hovered_id = id
	_shader_mat.set_shader_parameter("hovered_id", id)


## Province id under a world position (0 = water).
func province_at_world(world_pos: Vector2) -> int:
	return map_data.province_at(to_local(world_pos))


func refresh_colors() -> void:
	for id in range(1, map_data.max_id + 1):
		_write(_color_img, id, _color_for(id))
	_color_tex.update(_color_img)


func refresh_owners() -> void:
	for id in range(1, map_data.max_id + 1):
		_write(_owner_img, id, _encode(nations.owner_of[id]))
	_owner_tex.update(_owner_img)


func _on_ownership_changed(province_ids: PackedInt32Array) -> void:
	for id in province_ids:
		_write(_owner_img, id, _encode(nations.owner_of[id]))
		if mode == Mode.POLITICAL:
			_write(_color_img, id, _color_for(id))
	_owner_tex.update(_owner_img)
	_color_tex.update(_color_img)


func _color_for(id: int) -> Color:
	if map_data.get_province(id).is_empty():
		return Color.BLACK
	match mode:
		Mode.POLITICAL:
			var n := nations.owner_nation(id)
			return n.color if n != null else UNOWNED_COLOR
		Mode.TERRAIN:
			return map_data.terrain_of(id)["color"]
		_:
			var h := hash(id * 7919)
			return Color.from_hsv(float(h % 360) / 360.0, 0.45, 0.65 + float((h >> 10) % 25) / 100.0)


func _write(img: Image, id: int, c: Color) -> void:
	img.set_pixel(id % LOOKUP_WIDTH, id / LOOKUP_WIDTH, c)


func _encode(value: int) -> Color:
	return Color8(value & 255, (value >> 8) & 255, (value >> 16) & 255, 255)
