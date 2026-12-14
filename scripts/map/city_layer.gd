class_name CityLayer
extends Node2D
## Cities on the map, Civilization-style: a small banner in the owner's colour
## with the town's size and name. Great cities show from afar; ordinary towns
## appear as you zoom in, so the world view stays clean.
##
## Banners are drawn at a fixed size on screen (the drawing is scaled by the
## inverse of the zoom), so their lettering stays sharp at every zoom.

const SHOW_GREAT := 0.32      ## screen px per map texel at which great cities appear
const SHOW_BIG := 0.9         ## ...the biggest towns (size 5)
const SHOW_MAIN := 1.6        ## ...every province's main town
const SHOW_EXTRA := 2.6       ## ...the other notable towns

const MIN_GAP_PX := 46.0      ## towns closer than this on screen to one already shown are skipped

var sim: Simulation
var labels: NationLabels       ## nation names; banners keep off their letters
var font: Font
var bold: Font


var map_data: MapData        ## for where army standards stand; banners keep off them


func setup(s: Simulation, l: NationLabels = null, data: MapData = null) -> void:
	sim = s
	labels = l
	map_data = data
	font = UiTheme.regular if UiTheme.regular != null else ThemeDB.fallback_font
	bold = UiTheme.bold if UiTheme.bold != null else font
	queue_redraw()


func _process(_d: float) -> void:
	var t := get_viewport().get_canvas_transform()
	var key := Vector3(t.get_scale().x, t.origin.x, t.origin.y)
	if key != get_meta("k", Vector3.ZERO):
		set_meta("k", key)
		queue_redraw()


func _draw() -> void:
	if sim == null or sim.cities == null or sim.urban.is_empty():
		return
	var t := get_viewport().get_canvas_transform()
	var z := t.get_scale().x
	if z < SHOW_GREAT:
		return
	var view := Rect2(-t.origin / z, get_viewport_rect().size / z).grow(60.0 / z)
	var drawn := []           ## screen-space rects already used, to avoid piling banners
	var dots := []            ## screen positions of towns already shown
	# letters of nation names readable at this zoom, in screen space
	var glyphs := []
	if labels != null:
		for g in labels.visible_glyphs(z):
			var gp: Vector2 = g[0] * z + t.origin
			if Rect2(Vector2.ZERO, get_viewport_rect().size).grow(80).has_point(gp):
				glyphs.append([gp, float(g[1]) * z * 0.8])
	var obst := []            ## army standards: other towns give way, a great city may overlap a little
	# army standards (drawn by the unit layer at province centres) are obstacles too
	if map_data != null and sim.era_rule("war_mode") == "units":
		var us := 17.0                       ## the unit layer's standard size on screen
		var slots := {}
		var seen := {}
		for u in sim.units:
			var k := "%d:%d" % [int(u["p"]), int(u["n"])]
			if seen.has(k):
				continue
			seen[k] = true
			var pid := int(u["p"])
			var slot := int(slots.get(pid, 0))
			slots[pid] = slot + 1
			var cp: Vector2 = map_data.get_province(pid)["center"] * z + t.origin
			cp += Vector2(slot * us * 1.3, -slot * us * 0.4)
			obst.append(Rect2(cp + Vector2(-us * 0.75, -us * 1.35), Vector2(us * 1.9, us * 2.0)))
	# great cities first, then bigger towns, so they win any overlap
	var order: Array = sim.cities.list.filter(func(c): return view.has_point(c["pos"]))
	order.sort_custom(func(a, b): return (1 if a["great"] else 0) * 1e9 + sim.cities.city_pop(a) > (1 if b["great"] else 0) * 1e9 + sim.cities.city_pop(b))
	# fewer banners when zoomed out: the world view shows only the famous
	var budget := int(clampf(14.0 + z * 40.0, 14.0, 90.0))
	var gap := MIN_GAP_PX if z < SHOW_MAIN else MIN_GAP_PX * 0.7
	var placements: Array = []
	for c in order:
		if budget <= 0:
			break
		var great: bool = c["great"]
		if not great:
			if z < SHOW_BIG:
				continue
			if c["main"] and z < SHOW_MAIN and sim.cities.size_class(c["pid"]) < 5:
				continue
			if not c["main"] and z < SHOW_EXTRA:
				continue
		var pid: int = c["pid"]
		var sc := sim.cities.size_class(pid) if c["main"] else maxi(1, sim.cities.size_class(pid) - 1)
		var name: String = c["name"]
		var fs := 13 if not great else 15
		var f := bold if great else font
		var tw := f.get_string_size(name, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var h := 20.0 if not great else 24.0
		var w := tw + h + 12.0
		var sp: Vector2 = c["pos"] * z + t.origin      # screen position of the town
		var near := false
		for d in dots:
			if sp.distance_to(d) < gap:
				near = true
				break
		if near and not great:
			continue
		# try the banner above the town, then below, then to the right
		var offs := [Vector2(-w * 0.5, -h - 7.0), Vector2(-w * 0.5, 8.0), Vector2(9.0, -h * 0.5),
				Vector2(-w - 9.0, -h * 0.5), Vector2(9.0, -h - 4.0), Vector2(-w - 9.0, -h - 4.0),
				Vector2(9.0, 4.0), Vector2(-w - 9.0, 4.0)]
		var chosen = null
		var best := INF
		for o in offs:
			var rect := Rect2(sp + o, Vector2(w, h))
			var clash := false
			for r in drawn:
				if r.intersects(rect):
					clash = true
					break
			if clash:
				continue
			var cost := 0.0
			for r in obst:
				if r.intersects(rect):
					cost += r.intersection(rect).get_area()
			var gr := rect.grow(3.0)
			for g in glyphs:
				var q: Vector2 = g[0]
				var cx := clampf(q.x, gr.position.x, gr.end.x)
				var cy := clampf(q.y, gr.position.y, gr.end.y)
				if q.distance_to(Vector2(cx, cy)) < g[1]:
					cost += 150.0
			if cost == 0.0:
				chosen = o
				break
			# a great city may sit on a name or a standard if nothing else fits; other towns give way
			if great and cost < best:
				best = cost
				chosen = o
		if chosen == null:
			continue
		drawn.append(Rect2(sp + chosen, Vector2(w, h)).grow(3.0))
		dots.append(sp)
		placements.append([c, chosen, w, h, fs, f, sc, great])
		budget -= 1
	for pl in placements:
		_banner(pl, z)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _banner(pl: Array, z: float) -> void:
		var c: Dictionary = pl[0]
		var o: Vector2 = pl[1]
		var w: float = pl[2]
		var h: float = pl[3]
		var fs: int = pl[4]
		var f: Font = pl[5]
		var sc: int = pl[6]
		var great: bool = pl[7]
		var pid: int = c["pid"]
		var name: String = c["name"]
		var owner := sim.nation(sim.nations.owner_of[pid])
		var ctrl := sim.nation(sim.controller[pid])
		draw_set_transform(c["pos"], 0.0, Vector2.ONE / z)
		var col := owner.color if owner != null else Color(0.45, 0.42, 0.38)
		var ground := col.darkened(0.55)
		# the town itself: a dot, ringed in gilt for a great city
		draw_circle(Vector2.ZERO, 3.5 + sc * 0.6, Color(0.08, 0.06, 0.05))
		draw_circle(Vector2.ZERO, 2.2 + sc * 0.6, col.lightened(0.25))
		if great:
			draw_arc(Vector2.ZERO, 5.0 + sc * 0.6, 0, TAU, 20, UiTheme.GILT, 1.5, true)
		# the banner
		var r0 := Rect2(o, Vector2(w, h))
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(ground, 0.92)
		sb.border_color = UiTheme.GILT if great else col.lightened(0.2)
		sb.set_border_width_all(1)
		sb.border_width_bottom = 2
		sb.set_corner_radius_all(int(h * 0.5))
		draw_style_box(sb, r0)
		# size medallion
		var mc := r0.position + Vector2(h * 0.5, h * 0.5)
		draw_circle(mc, h * 0.5 - 2.0, col.lightened(0.1))
		var st := str(sc)
		var sw := bold.get_string_size(st, HORIZONTAL_ALIGNMENT_LEFT, -1, fs - 2).x
		draw_string(bold, mc + Vector2(-sw * 0.5, (fs - 2) * 0.36), st, HORIZONTAL_ALIGNMENT_LEFT, -1, fs - 2, Color(0.08, 0.06, 0.05))
		var tc := UiTheme.IVORY
		if ctrl != null and owner != null and ctrl.id != owner.id:
			tc = UiTheme.BAD.lightened(0.2)
		draw_string(f, r0.position + Vector2(h + 4.0, h * 0.5 + fs * 0.36), name, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, tc)
