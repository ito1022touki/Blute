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

var sim: Simulation
var font: Font
var bold: Font


func setup(s: Simulation) -> void:
	sim = s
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
	# great cities first, then bigger towns, so they win any overlap
	var order: Array = sim.cities.list.filter(func(c): return view.has_point(c["pos"]))
	order.sort_custom(func(a, b): return (1 if a["great"] else 0) * 1e9 + sim.cities.city_pop(a) > (1 if b["great"] else 0) * 1e9 + sim.cities.city_pop(b))
	var budget := 90
	for c in order:
		if budget <= 0:
			break
		var great: bool = c["great"]
		if not great:
			if c["main"] and z < SHOW_MAIN and not (z >= SHOW_BIG and sim.cities.size_class(c["pid"]) >= 5):
				continue
			if not c["main"] and z < SHOW_EXTRA:
				continue
		var pid: int = c["pid"]
		var owner := sim.nation(sim.nations.owner_of[pid])
		var ctrl := sim.nation(sim.controller[pid])
		var sc := sim.cities.size_class(pid) if c["main"] else maxi(1, sim.cities.size_class(pid) - 1)
		var name: String = c["name"]
		var fs := 13 if not great else 15
		var f := bold if great else font
		var tw := f.get_string_size(name, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var h := 20.0 if not great else 24.0
		var w := tw + h + 12.0
		var sp: Vector2 = c["pos"] * z + t.origin      # screen position of the town
		var rect := Rect2(sp + Vector2(-w * 0.5, -h - 7.0), Vector2(w, h))
		var clash := false
		for r in drawn:
			if r.intersects(rect):
				clash = true
				break
		if clash:
			continue
		drawn.append(rect.grow(2.0))
		budget -= 1
		draw_set_transform(c["pos"], 0.0, Vector2.ONE / z)
		var col := owner.color if owner != null else Color(0.45, 0.42, 0.38)
		var ground := col.darkened(0.55)
		# the town itself: a dot, ringed in gilt for a great city
		draw_circle(Vector2.ZERO, 3.5 + sc * 0.6, Color(0.08, 0.06, 0.05))
		draw_circle(Vector2.ZERO, 2.2 + sc * 0.6, col.lightened(0.25))
		if great:
			draw_arc(Vector2.ZERO, 5.0 + sc * 0.6, 0, TAU, 20, UiTheme.GILT, 1.5, true)
		# the banner
		var r0 := Rect2(Vector2(-w * 0.5, -h - 7.0), Vector2(w, h))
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
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
