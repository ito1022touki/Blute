class_name UnitLayer
extends Node2D
## Draws ancient armies as small banners at province centres: one banner per
## nation per province, with the number of units. Selected units show their path.

var sim: Simulation
var map_data: MapData
var selected_ids := {}       ## unit id -> true
var font: Font


func setup(s: Simulation, data: MapData) -> void:
	sim = s
	map_data = data
	font = UiTheme.bold if UiTheme.bold != null else ThemeDB.fallback_font
	sim.units_changed.connect(queue_redraw)


func _draw() -> void:
	if sim == null or sim.era_rule("war_mode") != "units":
		return
	var zoom := get_viewport().get_canvas_transform().get_scale().x
	var s := clampf(14.0 / zoom, 3.0, 28.0)          # banner size in map texels
	var stacks := {}                                   # "pid:n" -> [units]
	for u in sim.units:
		var k := "%d:%d" % [int(u["p"]), int(u["n"])]
		if not stacks.has(k):
			stacks[k] = []
		stacks[k].append(u)
	var offset_in_prov := {}
	for k in stacks:
		var list: Array = stacks[k]
		var pid := int(list[0]["p"])
		var nid := int(list[0]["n"])
		var n := sim.nation(nid)
		if n == null:
			continue
		var c: Vector2 = map_data.get_province(pid)["center"]
		var slot := int(offset_in_prov.get(pid, 0))
		offset_in_prov[pid] = slot + 1
		c += Vector2(slot * s * 1.3, -slot * s * 0.4)
		var sel := false
		var hp := 0.0
		for u in list:
			hp += float(u["hp"])
			if selected_ids.has(int(u["id"])):
				sel = true
		hp /= list.size()
		for dx in [-map_data.width, 0, map_data.width]:
			_banner(c + Vector2(dx, 0), s, n.color, list.size(), hp, sel)
	# paths of selected units
	for u in sim.units:
		if not selected_ids.has(int(u["id"])):
			continue
		var pts := PackedVector2Array([map_data.get_province(int(u["p"]))["center"]])
		for q in u["path"]:
			pts.append(map_data.get_province(int(q))["center"])
		if pts.size() > 1:
			for dx in [-map_data.width, 0, map_data.width]:
				var shifted := PackedVector2Array()
				for p in pts:
					shifted.append(p + Vector2(dx, 0))
				draw_polyline(shifted, UiTheme.GILT, maxf(1.5 / zoom, 0.4) * 2.0)
				draw_circle(shifted[-1], s * 0.25, UiTheme.GILT)


func _banner(at: Vector2, s: float, col: Color, count: int, hp: float, selected: bool) -> void:
	var r := Rect2(at - Vector2(s * 0.55, s * 0.9), Vector2(s * 1.1, s * 1.1))
	draw_rect(r.grow(s * 0.12), UiTheme.GILT if selected else Color(0.08, 0.05, 0.03))
	draw_rect(r, col.darkened(0.15))
	# health along the bottom edge
	draw_rect(Rect2(r.position + Vector2(0, r.size.y - s * 0.14), Vector2(r.size.x * hp / 100.0, s * 0.14)),
		UiTheme.VERDIGRIS if hp > 50.0 else UiTheme.LAKE)
	# pole
	draw_line(at + Vector2(-s * 0.55, s * 0.2), at + Vector2(-s * 0.55, s * 0.6), Color(0.08, 0.05, 0.03), s * 0.12)
	var fs := int(maxf(s * 0.8, 6.0))
	var txt := str(count)
	var w := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_CENTER, -1, fs).x
	draw_string(font, Vector2(at.x - w * 0.5, r.position.y + r.size.y * 0.72), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, UiTheme.IVORY)


func _process(_d: float) -> void:
	# keep banner size steady while zooming
	var z := get_viewport().get_canvas_transform().get_scale().x
	if absf(z - float(get_meta("z", 0.0))) > 0.001:
		set_meta("z", z)
		queue_redraw()
