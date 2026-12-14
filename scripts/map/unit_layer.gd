class_name UnitLayer
extends Node2D
## Draws ancient armies as small banners at province centres: one banner per
## nation per province, with the number of units. Selected units show their path.

var sim: Simulation
var map_data: MapData
var selected_ids := {}       ## unit id -> true
var fog_nation := 0          ## armies far from this nation's land and troops are hidden (0 = see all)
var font: Font


func setup(s: Simulation, data: MapData) -> void:
	sim = s
	map_data = data
	font = UiTheme.bold if UiTheme.bold != null else ThemeDB.fallback_font
	sim.units_changed.connect(queue_redraw)


const NEUTRAL_ZOOM := 1.4      ## below this zoom an exiled player sees only armies at war with it or friendly


func _draw() -> void:
	if sim == null or sim.era_rule("war_mode") != "units":
		return
	var zoom := get_viewport().get_canvas_transform().get_scale().x
	var s := clampf(17.0 / zoom, 3.5, 34.0)          # banner size in map texels
	var stacks := {}                                   # "pid:n" -> [units]
	for u in sim.units:
		var k := "%d:%d" % [int(u["p"]), int(u["n"])]
		if not stacks.has(k):
			stacks[k] = []
		stacks[k].append(u)
	var seen := _visible_provinces()
	# A realm in exile has no land to see from, so every army in the world was
	# drawn and the map was all flags. Zoomed out, it sees only its enemies and
	# friends; closer in, everyone. The hover card still names any army.
	var calm := zoom < NEUTRAL_ZOOM and seen.is_empty() and fog_nation != 0 and sim.nation(fog_nation) != null
	var offset_in_prov := {}
	for k in stacks:
		var list: Array = stacks[k]
		var pid := int(list[0]["p"])
		var nid := int(list[0]["n"])
		var n := sim.nation(nid)
		if n == null:
			continue
		if not seen.is_empty() and not seen.has(pid) and not _friendly(nid):
			continue
		if calm and not _friendly(nid) and not sim.diplomacy.at_war_with(fog_nation, nid):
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


func _visible_provinces() -> Dictionary:
	if fog_nation == 0 or sim.nation(fog_nation) == null:
		return {}
	return sim.military.visible_provinces(fog_nation)


func _friendly(nid: int) -> bool:
	return nid == fog_nation or sim.diplomacy.allied(fog_nation, nid)


func is_seen(pid: int) -> bool:
	var s := _visible_provinces()
	return s.is_empty() or s.has(pid)


func _banner(at: Vector2, s: float, col: Color, count: int, hp: float, selected: bool) -> void:
	# A standard: dark pole, swallowtail flag in the nation colour with a gilt
	# hem, and a round medallion at the foot carrying the number of units.
	var ink := Color(0.07, 0.045, 0.03)
	# a few soldiers stand with the standard, so an army reads as an army
	var ss := s * 2.3
	draw_texture_rect(MapSprites.soldiers(), Rect2(at + Vector2(-ss * 0.18, -ss * 0.80), Vector2(ss, ss)), false)
	var top := at + Vector2(-s * 0.35, -s * 1.25)
	var foot := at + Vector2(-s * 0.35, s * 0.15)
	if selected:
		draw_circle(foot, s * 0.75, Color(UiTheme.GILT, 0.35))
	draw_line(top, foot, ink, s * 0.14)
	var w := s * 1.15
	var h := s * 0.72
	var flag := PackedVector2Array([top + Vector2(s * 0.05, 0), top + Vector2(w, 0),
		top + Vector2(w * 0.78, h * 0.5), top + Vector2(w, h), top + Vector2(s * 0.05, h)])
	var shadow := PackedVector2Array()
	for p in flag:
		shadow.append(p + Vector2(s * 0.08, s * 0.08))
	draw_colored_polygon(shadow, Color(0, 0, 0, 0.35))
	draw_colored_polygon(flag, col.darkened(0.1))
	var hem := flag.duplicate()
	hem.append(flag[0])
	draw_polyline(hem, UiTheme.GILT if selected else UiTheme.GILT.darkened(0.3), maxf(s * 0.07, 0.4))
	# health as a band across the flag
	var band := Rect2(top + Vector2(s * 0.1, h * 0.78), Vector2((w * 0.72) * clampf(hp / 100.0, 0.0, 1.0), h * 0.12))
	draw_rect(band, UiTheme.IVORY if hp > 50.0 else UiTheme.LAKE.lightened(0.3))
	# medallion
	draw_circle(foot, s * 0.48, ink)
	draw_circle(foot, s * 0.40, UiTheme.GILT if selected else UiTheme.GILT.darkened(0.15))
	draw_circle(foot, s * 0.32, UiTheme.WALNUT)
	var fs := int(maxf(s * 0.5, 5.0))
	var txt := str(count)
	var tw := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	draw_string(font, foot + Vector2(-tw * 0.5, fs * 0.36), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, UiTheme.IVORY)


func _process(_d: float) -> void:
	# keep banner size steady while zooming
	var z := get_viewport().get_canvas_transform().get_scale().x
	if absf(z - float(get_meta("z", 0.0))) > 0.001:
		set_meta("z", z)
		queue_redraw()
