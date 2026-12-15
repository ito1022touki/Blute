class_name MapView
extends Node2D
## Draws the world map with one quad and the province shader.
## Map modes only rewrite a small lookup texture (one texel per province).

enum Mode { POLITICAL, TERRAIN, PROVINCE, IDEOLOGY, DIPLOMACY, POPULATION, MILITARY, PEOPLE }

const LOOKUP_WIDTH := 256
const SHADER := preload("res://shaders/province_map.gdshader")
const UNOWNED_COLOR := Color(0.55, 0.53, 0.49)
const TERRAIN_PATH := "res://assets/map/terrain.webp"

var map_data: MapData
var nations: NationRegistry
var sim: Simulation              ## optional: needed for the ideology, diplomacy and population modes
var focus_nation := 0            ## diplomacy mode is drawn from this nation's point of view
var mode: Mode = Mode.POLITICAL
var selected_id := 0
var hovered_id := 0

var _color_img: Image
var _color_tex: ImageTexture
var _owner_img: Image
var _owner_tex: ImageTexture
var _ctrl_img: Image
var _ctrl_tex: ImageTexture
var _shader_mat: ShaderMaterial
var _field_vp: SubViewport           ## half-size bake of distances to borders and coasts
var _field_mat: ShaderMaterial


func setup(data: MapData, registry: NationRegistry) -> void:
	map_data = data
	nations = registry
	var rows := ceili(float(data.max_id + 1) / LOOKUP_WIDTH)
	_color_img = Image.create(LOOKUP_WIDTH, rows, false, Image.FORMAT_RGBA8)
	_owner_img = Image.create(LOOKUP_WIDTH, rows, false, Image.FORMAT_RGBA8)
	_color_tex = ImageTexture.create_from_image(_color_img)
	_owner_tex = ImageTexture.create_from_image(_owner_img)
	_ctrl_img = Image.create(LOOKUP_WIDTH, rows, false, Image.FORMAT_RGBA8)
	_ctrl_tex = ImageTexture.create_from_image(_ctrl_img)

	_shader_mat = ShaderMaterial.new()
	_shader_mat.shader = SHADER
	_shader_mat.set_shader_parameter("id_map", data.id_texture)
	_shader_mat.set_shader_parameter("color_lookup", _color_tex)
	_shader_mat.set_shader_parameter("owner_lookup", _owner_tex)
	_shader_mat.set_shader_parameter("ctrl_lookup", _ctrl_tex)
	_shader_mat.set_shader_parameter("map_size", Vector2i(data.width, data.height))
	_shader_mat.set_shader_parameter("lookup_width", LOOKUP_WIDTH)
	if ResourceLoader.exists(TERRAIN_PATH):
		_shader_mat.set_shader_parameter("terrain_tex", load(TERRAIN_PATH))
		_shader_mat.set_shader_parameter("has_terrain", true)
	_make_ground(data)
	material = _shader_mat
	_make_field(data)

	nations.ownership_changed.connect(_on_ownership_changed)
	refresh_owners()
	refresh_colors()
	queue_redraw()


## Painted ground textures that repeat across each province by its terrain
## (assets/art/terrain, from tools/import_art.py). Layers follow GROUND_LAYERS;
## the shader blends plains toward forest, jungle or steppe where the relief
## underneath is green, tropical or dry. Without the files the map keeps the relief alone.
const GROUND_LAYERS := ["plains", "forest", "hills", "mountains", "desert", "steppe", "jungle", "tundra", "marsh"]
const GROUND_OF := {"plains": 0, "hills": 2, "mountains": 3, "desert": 4, "tundra": 7, "ice": 7, "marsh": 8}


func _make_ground(data: MapData) -> void:
	if "--noground" in OS.get_cmdline_user_args():
		return
	var imgs: Array[Image] = []
	var means := PackedVector3Array()
	for k in GROUND_LAYERS:
		var t := Art.terrain(k)
		if t == null:
			return
		var im := t.get_image()
		if im == null:
			return
		if im.is_compressed():
			im.decompress()
		im.convert(Image.FORMAT_RGBA8)
		if im.get_width() != 512 or im.get_height() != 512:
			im.resize(512, 512, Image.INTERPOLATE_LANCZOS)
		var small := im.duplicate() as Image
		small.resize(1, 1, Image.INTERPOLATE_BILINEAR)
		var c := small.get_pixel(0, 0)
		means.append(Vector3(c.r, c.g, c.b))
		im.clear_mipmaps()
		im.generate_mipmaps()
		imgs.append(im)
	var arr := Texture2DArray.new()
	if arr.create_from_images(imgs) != OK:
		return
	var kind_img := Image.create(LOOKUP_WIDTH, _color_img.get_height(), false, Image.FORMAT_RGBA8)
	for id in range(1, data.max_id + 1):
		var pr := data.get_province(id)
		if pr.is_empty():
			continue
		kind_img.set_pixel(id % LOOKUP_WIDTH, id / LOOKUP_WIDTH, Color8(int(GROUND_OF.get(pr["terrain"], 0)), 0, 0, 255))
	_shader_mat.set_shader_parameter("ground_tex", arr)
	_shader_mat.set_shader_parameter("kind_lookup", ImageTexture.create_from_image(kind_img))
	_shader_mat.set_shader_parameter("ground_mean", means)
	_shader_mat.set_shader_parameter("has_ground", true)
	_shader_mat.set_shader_parameter("equator_y", 84.0 / 0.0439453125 * float(data.height) / 3277.0)


## Painted ground textures on or off (the setting; off falls back to the relief alone).
func set_ground(on: bool) -> void:
	if _shader_mat.get_shader_parameter("ground_tex") != null:
		_shader_mat.set_shader_parameter("has_ground", on)


## The soft effects along borders and coasts (border wash, the gilt rim of
## the player's realm, shallow water and ripple lines) used to search up to
## sixty neighbours per pixel every frame. Their distances are baked here into
## a half-size picture once per change of borders; the map shader reads one texel.
func _make_field(data: MapData) -> void:
	if DisplayServer.get_name() == "headless" or "--nofield" in OS.get_cmdline_user_args():
		return
	_field_vp = SubViewport.new()
	_field_vp.size = Vector2i(data.width / 2, data.height / 2)
	_field_vp.disable_3d = true
	_field_vp.transparent_bg = false
	_field_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	var rect := ColorRect.new()
	rect.size = Vector2(_field_vp.size)
	_field_mat = ShaderMaterial.new()
	_field_mat.shader = preload("res://shaders/map_field.gdshader")
	_field_mat.set_shader_parameter("id_map", data.id_texture)
	_field_mat.set_shader_parameter("owner_lookup", _owner_tex)
	_field_mat.set_shader_parameter("map_size", Vector2i(data.width, data.height))
	_field_mat.set_shader_parameter("lookup_width", LOOKUP_WIDTH)
	rect.material = _field_mat
	_field_vp.add_child(rect)
	add_child(_field_vp)
	_shader_mat.set_shader_parameter("field_tex", _field_vp.get_texture())
	_shader_mat.set_shader_parameter("has_field", true)


func _rebake_field() -> void:
	if _field_vp != null:
		_field_vp.render_target_update_mode = SubViewport.UPDATE_ONCE


func _draw() -> void:
	var _pt := Prof.t()
	_draw_body()
	Prof.add("map draw", _pt)


func _draw_body() -> void:
	if map_data == null:
		return
	# Three copies wide so the camera can wrap east-west without a seam.
	draw_rect(Rect2(-map_data.width, 0, map_data.width * 3, map_data.height), Color.WHITE)


func set_mode(new_mode: Mode) -> void:
	mode = new_mode
	_shader_mat.set_shader_parameter("show_nation_borders", mode in [Mode.POLITICAL, Mode.IDEOLOGY, Mode.DIPLOMACY, Mode.MILITARY, Mode.PEOPLE])
	_shader_mat.set_shader_parameter("map_style", 0 if mode == Mode.POLITICAL else (2 if mode == Mode.TERRAIN else 1))
	refresh_colors()


## Water glints cost a little GPU time every frame; the settings can switch them off.
func set_animate_water(on: bool) -> void:
	_shader_mat.set_shader_parameter("animate_water", on)


## Map effects setting: 0 low, 1 normal, 2 high (see the shader's quality).
func set_quality(q: int) -> void:
	_shader_mat.set_shader_parameter("quality", q)


## Full refresh after a turn: owners are already live, colours and occupation may have changed.
func refresh_all() -> void:
	refresh_owners()
	refresh_colors()
	refresh_controllers()


func refresh_controllers() -> void:
	if sim == null or sim.controller.is_empty():
		return
	for id in range(1, map_data.max_id + 1):
		var c := sim.controller[id]
		var o := nations.owner_of[id]
		if c != o and c != 0:
			var n := nations.get_nation(c)
			_write(_ctrl_img, id, Color(n.color.r, n.color.g, n.color.b, 1.0) if n else Color(0, 0, 0, 1))
		else:
			_write(_ctrl_img, id, Color(0, 0, 0, 0))
	_ctrl_tex.update(_ctrl_img)


## The player's own land gets a thin gilt band inside its border, so "where am I"
## is answered at a glance on every map.
func set_player(nid: int) -> void:
	_shader_mat.set_shader_parameter("player_owner", nid)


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
	set_player(sim.player if sim != null else 0)
	for id in range(1, map_data.max_id + 1):
		_write(_owner_img, id, _encode(nations.owner_of[id]))
	_owner_tex.update(_owner_img)
	_rebake_field()


func _on_ownership_changed(province_ids: PackedInt32Array) -> void:
	for id in province_ids:
		_write(_owner_img, id, _encode(nations.owner_of[id]))
		if mode == Mode.POLITICAL:
			_write(_color_img, id, _color_for(id))
	_owner_tex.update(_owner_img)
	_color_tex.update(_color_img)
	_rebake_field()


func _color_for(id: int) -> Color:
	if map_data.get_province(id).is_empty():
		return Color.BLACK
	match mode:
		Mode.POLITICAL:
			var n := nations.owner_nation(id)
			return n.color if n != null else UNOWNED_COLOR
		Mode.TERRAIN:
			return map_data.terrain_of(id)["color"]
		Mode.IDEOLOGY:
			var n2 := nations.owner_nation(id)
			if n2 == null or sim == null:
				return UNOWNED_COLOR
			return Color(sim.rules.ideologies.get(n2.gov, {}).get("color", "#777777"))
		Mode.DIPLOMACY:
			var o := nations.owner_of[id]
			if o == 0 or sim == null or focus_nation == 0:
				return UNOWNED_COLOR
			if o == focus_nation:
				return Color("5e8f7f")
			if sim.diplomacy.at_war_with(focus_nation, o):
				return Color("9a3030")
			if sim.diplomacy.allied(focus_nation, o):
				return Color("4a7fa8")
			var r := sim.diplomacy.relation(focus_nation, o)
			return Color("6b5f50").lerp(Color("c8a04f") if r > 0 else Color("6e3b2b"), clampf(absf(r) / 80.0, 0.0, 1.0))
		Mode.POPULATION:
			if sim == null:
				return UNOWNED_COLOR
			var dens := sim.pop[id] / maxf(float(map_data.get_province(id)["area_km2"]) / 1000.0, 0.05)
			var t := clampf(log(1.0 + dens) / log(1.0 + 400.0), 0.0, 1.0)
			return Color("3a3026").lerp(Color("e8c870"), t)
		Mode.MILITARY:
			return _military_color(id)
		Mode.PEOPLE:
			return _people_color(id)
		_:
			var h := hash(id * 7919)
			return Color.from_hsv(float(h % 360) / 360.0, 0.45, 0.65 + float((h >> 10) % 25) / 100.0)


func _write(img: Image, id: int, c: Color) -> void:
	img.set_pixel(id % LOOKUP_WIDTH, id / LOOKUP_WIDTH, c)


func _encode(value: int) -> Color:
	return Color8(value & 255, (value >> 8) & 255, (value >> 16) & 255, 255)


## Military mode, from the focus nation's side: who holds each province now,
## with the front (land touching the enemy) drawn brighter than the rear.
func _military_color(id: int) -> Color:
	if sim == null or focus_nation == 0:
		return UNOWNED_COLOR
	var o := nations.owner_of[id]
	var c := sim.controller[id] if not sim.controller.is_empty() else o
	if o == 0 and c == 0:
		return UNOWNED_COLOR
	var me := focus_nation
	var ours := c == me or (c != 0 and sim.diplomacy.allied(me, c))
	var hostile := c != 0 and sim.diplomacy.at_war_with(me, c)
	var front := false
	if ours or hostile:
		for q in map_data.get_province(id)["neighbors"]:
			var cq := sim.controller[int(q)]
			if cq == 0:
				continue
			if ours and sim.diplomacy.at_war_with(me, cq):
				front = true
				break
			if hostile and (cq == me or sim.diplomacy.allied(me, cq)):
				front = true
				break
	if ours:
		if o != me and o != 0 and not sim.diplomacy.allied(me, o):
			return Color("9fc46a")          # taken from the enemy
		if c != me:
			return Color("4a7fa8")          # allied
		return Color("5fae5a") if front else Color("3f6e43")
	if hostile:
		if o == me:
			return Color("e0862e")          # our land under enemy boots
		return Color("d23a2a") if front else Color("7c2620")
	return Color("5a5248")



## People mode (민족): the colour of the people most of the province belongs to,
## blended towards the second people where they are mixed; unrecorded land grey.
func _people_color(id: int) -> Color:
	if sim == null or sim.ethnicity == null:
		return UNOWNED_COLOR
	var r := Ethnicity.ranked(sim.ethnicity.people_at(id))
	if r.is_empty():
		return UNOWNED_COLOR
	var c: Color = sim.ethnicity.color_of(String(r[0][0]))
	if r.size() > 1 and float(r[0][1]) < 0.8:
		c = c.lerp(sim.ethnicity.color_of(String(r[1][0])), clampf((1.0 - float(r[0][1])) * 0.7, 0.0, 0.5))
	return c
