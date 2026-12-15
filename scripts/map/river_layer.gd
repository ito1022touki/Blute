class_name RiverLayer
extends Node2D
## The great rivers drawn over the painted ground, under towns, names and armies:
## a blue line that starts thin at the source and widens toward the mouth
## (the big rivers wider). The strips are built once into a mesh and only
## rebuilt when the zoom changes enough to need other widths; panning is free.

const BIG_PX := 4.6        ## screen width of a big river's mouth at zoom 1
const SMALL_PX := 3.4        ## (was 2.9: Korea's short rivers were hard to see at the opening zoom)
const SOURCE := 0.3         ## share of the mouth's width at the source
const BANK := Color(0.08, 0.16, 0.25, 0.85)
const WATER := Color(0.40, 0.65, 0.84, 1.0)

var map_width := 8192.0
var _mesh: ArrayMesh
var _built_z := -1.0


var _map: MapData
var _note: RiverNote
var _note_key := -1


func setup(data: MapData) -> void:
	_map = data
	if data != null:
		map_width = float(data.width)
	_built_z = -1.0
	if _note == null:
		_note = RiverNote.new()
		_note.z_index = 60          # over the armies' marks
		add_child(_note)
	queue_redraw()


func _process(_d: float) -> void:
	var z := get_viewport().get_canvas_transform().get_scale().x
	if _built_z <= 0.0 or absf(z / _built_z - 1.0) > 0.18:
		_build(z)
		queue_redraw()
	_watch_march()


## The march preview (the unit layer's dashed line): when its last step is an
## attack across a river, say so beside the target.
func _watch_march() -> void:
	var units := get_parent().get_node_or_null("UnitLayer")
	var path: Array = []
	var fight := false
	if units != null and units.visible:
		path = units.get("preview_path") if units.get("preview_path") != null else []
		fight = bool(units.get("preview_fight"))
	var key := -1
	if fight and path.size() >= 2:
		key = int(path[path.size() - 2]) * 65536 + int(path[path.size() - 1])
	if key == _note_key:
		return
	_note_key = key
	var show := key >= 0 and Rivers.between(int(path[path.size() - 2]), int(path[path.size() - 1]))
	_note.at = _map.get_province(int(path[path.size() - 1]))["center"] if show and _map != null else Vector2.ZERO
	_note.text = Rivers.LABEL if show else ""
	_note.queue_redraw()


## On screen a river is a little wider close up and thinner from afar, never vanishing.
func _width_scale(z: float) -> float:
	return clampf(sqrt(z), 0.7, 2.2) / maxf(z, 0.01)


func _build(z: float) -> void:
	_built_z = z
	var k := _width_scale(z)
	var verts := PackedVector2Array()
	var cols := PackedColorArray()
	for pass_i in 2:
		for r in Rivers.all():
			var pts: Array = r["pts"]
			var n := pts.size()
			if n < 2:
				continue
			var w_mouth := (BIG_PX if String(r["size"]) == "big" else SMALL_PX) * k
			var bank := 1.0 if pass_i == 1 else 1.0 + 1.1 / maxf(w_mouth * z, 0.5)
			var col := WATER if pass_i == 1 else BANK
			var left := PackedVector2Array()
			var right := PackedVector2Array()
			left.resize(n)
			right.resize(n)
			for i in n:
				var p := Vector2(pts[i][0], pts[i][1])
				var a := Vector2(pts[maxi(i - 1, 0)][0], pts[maxi(i - 1, 0)][1])
				var b := Vector2(pts[mini(i + 1, n - 1)][0], pts[mini(i + 1, n - 1)][1])
				var dir := (b - a).normalized()
				var nrm := Vector2(-dir.y, dir.x)
				var t := float(i) / float(n - 1)
				var half := 0.5 * w_mouth * bank * lerpf(SOURCE, 1.0, sqrt(t))
				left[i] = p + nrm * half
				right[i] = p - nrm * half
			for i in n - 1:
				verts.append_array([left[i], right[i], left[i + 1], right[i], right[i + 1], left[i + 1]])
				for _j in 6:
					cols.append(col)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_COLOR] = cols
	_mesh = ArrayMesh.new()
	if verts.size() > 0:
		_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)


func _draw() -> void:
	if _mesh == null or _mesh.get_surface_count() == 0:
		return
	# three copies wide, as the map itself, so the camera can wrap east-west
	for off in [-map_width, 0.0, map_width]:
		draw_mesh(_mesh, null, Transform2D(0.0, Vector2(off, 0.0)))


## "강 건너 공격: 불리" beside the target of a march that ends in a fight across a river.
## Drawn at a fixed size on screen.
class RiverNote extends Node2D:
	var at := Vector2.ZERO
	var text := ""
	var _z := 0.0

	func _process(_d: float) -> void:
		if text == "":
			return
		var z := get_viewport().get_canvas_transform().get_scale().x
		if not is_equal_approx(z, _z):
			_z = z
			queue_redraw()

	func _draw() -> void:
		if text == "":
			return
		var z := maxf(get_viewport().get_canvas_transform().get_scale().x, 0.01)
		var font: Font = UiTheme.bold if UiTheme.bold != null else ThemeDB.fallback_font
		var fs := 15
		var sz := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
		draw_set_transform(at, 0.0, Vector2.ONE / z)
		var box := Rect2(Vector2(-sz.x * 0.5 - 8.0, 22.0), Vector2(sz.x + 16.0, sz.y + 6.0))
		draw_rect(box, Color(0.12, 0.08, 0.06, 0.88))
		draw_rect(box, Color(0.85, 0.3, 0.25, 1.0), false, 1.5)
		draw_string(font, Vector2(box.position.x + 8.0, box.position.y + 3.0 + font.get_ascent(fs)), text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1.0, 0.55, 0.5))
		draw_set_transform(Vector2.ZERO)
