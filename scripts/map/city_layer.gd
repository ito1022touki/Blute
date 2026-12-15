class_name CityLayer
extends Node2D
## Cities on the map as little painted models (houses, walls, towers, a
## temple for a great city) with the name lettered beneath, and the owner's
## pennant over capitals and great cities. Great cities show from afar; ordinary towns
## appear as you zoom in, so the world view stays clean.
##
## Banners are drawn at a fixed size on screen (the drawing is scaled by the
## inverse of the zoom), so their lettering stays sharp at every zoom.

const SHOW_GREAT := 0.32      ## screen px per map texel at which great cities appear
const SHOW_CAPITALS := 1.3     ## ...every nation's capital (the player's is always shown)
const SHOW_BIG := 2.0         ## ...the biggest towns (size 5)
const SHOW_MAIN := 2.8        ## ...every province's main town
const SHOW_EXTRA := 4.0       ## ...the other notable towns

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


var _wind := 0.0
var _wind_acc := 0.0


func _process(d: float) -> void:
	var _pt := Prof.t()
	_process_body(d)
	Prof.add("city process", _pt)


var _laid := Rect2()           ## world area the banners were last laid out for
var _laid_z := -1.0


## Banners are drawn in map coordinates, so panning moves them for free; they
## are laid out again only when the zoom changes, the view leaves the area
## laid out last time, or the pennants need a new frame of wind.
func _process_body(d: float) -> void:
	var t := get_viewport().get_canvas_transform()
	var z := t.get_scale().x
	_wind += d
	_wind_acc += d
	var view := Rect2(-t.origin / z, get_viewport_rect().size / z)
	if not is_equal_approx(z, _laid_z) or (z >= SHOW_GREAT and not _laid.encloses(view)):
		queue_redraw()
		return
	_army_acc += d
	if _army_acc >= 0.3 and z >= SHOW_GREAT:
		# names make room for the armies standing still; when one settles elsewhere, lay out again
		_army_acc = 0.0
		var sig := _army_sig()
		if sig != _army_seen:
			_army_seen = sig
			queue_redraw()
			return
	var fx := DisplayPrefs.effects()
	var rate := 15.0 if fx >= 2 else 6.0
	if fx > 0 and _wind_acc >= 1.0 / rate and z >= SHOW_GREAT:
		# pennants stir in the wind; a few frames a second is enough for cloth
		_wind_acc = 0.0
		queue_redraw()


func _draw() -> void:
	var _pt := Prof.t()
	_draw_body()
	Prof.add("city draw", _pt)


func _draw_body() -> void:
	if sim == null or sim.cities == null or sim.urban.is_empty():
		return
	var t := get_viewport().get_canvas_transform()
	var z := t.get_scale().x
	_laid_z = z
	if z < SHOW_GREAT:
		return
	# lay out half a screen beyond each edge, so a pan does not need a new layout
	var vs := get_viewport_rect().size
	var view := Rect2(-t.origin / z, vs / z).grow_individual(vs.x * 0.5 / z, vs.y * 0.5 / z, vs.x * 0.5 / z, vs.y * 0.5 / z)
	_laid = view
	var screen_area := Rect2(-vs * 0.5, vs * 2.0)
	view = view.grow(60.0 / z)
	var drawn := []           ## screen-space rects already used, to avoid piling banners
	var dots := []            ## screen positions of towns already shown
	# letters of nation names readable at this zoom, in screen space
	var glyphs := []
	if labels != null:
		for g in labels.visible_glyphs(z):
			var gp: Vector2 = g[0] * z + t.origin
			if screen_area.grow(80).has_point(gp):
				glyphs.append([gp, float(g[1]) * z * 0.8])
	var obst := _army_marks(z, t)   ## army marks on screen: other towns give way, a great city may overlap a little
	army_rects = obst
	name_rects.clear()
	# great cities first, then bigger towns, so they win any overlap
	var order: Array = sim.cities.list.filter(func(c): return view.has_point(c["pos"]))
	order.sort_custom(func(a, b): return (1 if a["great"] else 0) * 1e9 + sim.cities.city_pop(a) > (1 if b["great"] else 0) * 1e9 + sim.cities.city_pop(b))
	# fewer banners when zoomed out: the world view shows only the famous
	# in the overview a capital only shows once it is close enough to read,
	# except the player's own, so the eye finds home and the famous cities
	# the laid-out area is four screens, so four screens' worth of banners
	var dens: float = [0.6, 1.0, 1.5][DisplayPrefs.label_density()]
	var budget := int(clampf(4.0 + z * 22.0, 12.0, 90.0) * dens) * 4
	var gap := (MIN_GAP_PX if z < SHOW_MAIN else MIN_GAP_PX * 0.7) / sqrt(dens)
	var placements: Array = []
	for c in order:
		if budget <= 0:
			break
		var great: bool = c["great"]
		var own_c := sim.nation(sim.nations.owner_of[int(c["pid"])])
		var capital: bool = c["main"] and own_c != null and own_c.capital == int(c["pid"])
		var mine := capital and own_c.id == sim.player
		if not great and not (capital and (mine or z >= SHOW_CAPITALS)):
			if z < SHOW_BIG:
				continue
			if c["main"] and z < SHOW_MAIN and sim.cities.size_class(c["pid"]) < 5:
				continue
			if not c["main"] and z < SHOW_EXTRA:
				continue
		var pid: int = c["pid"]
		var sc := sim.cities.size_class(pid) if c["main"] else maxi(1, sim.cities.size_class(pid) - 1)
		var name: String = c["name"]
		var fs := 12 if not great else 14
		var f := bold if great else font
		var tw := f.get_string_size(name, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var h := float(fs) + 4.0
		var w := tw + 8.0
		var isz := icon_px(sc, great)
		var sp: Vector2 = c["pos"] * z + t.origin      # screen position of the town
		var near := false
		for d in dots:
			if sp.distance_to(d) < gap:
				near = true
				break
		# at the overview a great city also gives way, so a cluster like the Aegean shows its biggest few
		var crowd_ok := great and (mine or z >= SHOW_MAIN)
		if near and not crowd_ok:
			continue
		var icon_r := Rect2(sp + Vector2(-isz * 0.42, -isz * 0.62), Vector2(isz * 0.84, isz * 0.66))
		var icon_clash := false
		for r in drawn:
			if r.intersects(icon_r):
				icon_clash = true
				break
		if icon_clash and not crowd_ok:
			continue
		# an ordinary town gives way to the letters of a nation's name
		if not great and not (c["main"] and _is_capital(c)):
			var on_name := false
			for g in glyphs:
				var q: Vector2 = g[0]
				var cx := clampf(q.x, icon_r.position.x, icon_r.end.x)
				var cy := clampf(q.y, icon_r.position.y, icon_r.end.y)
				if q.distance_to(Vector2(cx, cy)) < float(g[1]):
					on_name = true
					break
			if on_name:
				continue
		# the name: under the town, then above it, then to either side
		var offs := [Vector2(-w * 0.5, 5.0), Vector2(-w * 0.5, -isz * 0.62 - h - 1.0),
				Vector2(isz * 0.45, -h * 0.5 - 4.0), Vector2(-w - isz * 0.45, -h * 0.5 - 4.0),
				Vector2(isz * 0.45, 2.0), Vector2(-w - isz * 0.45, 2.0)]
		# an army standing in the town: the name may also go just under or over its mark
		for r in obst:
			if absf(r.get_center().x - sp.x) < w * 0.5 + r.size.x * 0.5 and absf(r.get_center().y - sp.y) < isz + 30.0:
				offs.append(Vector2(-w * 0.5, r.end.y + 2.0 - sp.y))
				offs.append(Vector2(-w * 0.5, r.position.y - h - 2.0 - sp.y))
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
			if (great or capital) and cost < best:
				best = cost
				chosen = o
		if chosen == null:
			continue
		drawn.append(icon_r)
		drawn.append(Rect2(sp + chosen, Vector2(w, h)).grow(3.0))
		name_rects[pid] = Rect2(sp + chosen, Vector2(w, h))
		dots.append(sp)
		placements.append([c, chosen, w, h, fs, f, sc, great])
		budget -= 1
	# the player's provinces with soldiers in training get a little banner
	_training_at.clear()
	for r in sim.recruit_queue:
		if int(r["n"]) == sim.player:
			_training_at[int(r["p"])] = true
	# one kind of thing at a time (towns, pennants, letter edges, letters), so
	# the graphics card draws each kind in a few batches, not four per town
	for phase in 4:
		for pl in placements:
			_banner(pl, z, phase)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


var _army_acc := 0.0
var _army_seen := 0
var name_rects := {}      ## province id -> the screen rect of its town's name, as last laid out (tests read it)
var army_rects: Array = []   ## the army marks the names kept off, as last laid out


## Where armies stand still, folded to one number: it changes when one arrives or leaves.
func _army_sig() -> int:
	if sim == null or sim.era_rule("war_mode") != "units":
		return 0
	var sig := 0
	for u in sim.units:
		if (u["path"] as Array).is_empty():
			sig = (sig * 31 + int(u["p"]) * 7 + int(u["n"])) % 1000000007
	return sig


## The marks the unit layer draws for armies standing in a province, as
## screen rects, so a town's name keeps off them. The sizes follow the unit
## layer's drawing (chip, counter plate or figure) at this zoom; armies on
## the march are left out (they pass by).
func _army_marks(z: float, t: Transform2D) -> Array:
	var obst := []
	if map_data == null or sim.era_rule("war_mode") != "units":
		return obst
	var slots := {}
	var seen := {}
	var vs := get_viewport_rect().size
	var area := Rect2(-vs * 0.6, vs * 2.2)       ## the laid-out area (half a screen past each edge)
	for u in sim.units:
		if sim.realtime and not (u["path"] as Array).is_empty():
			continue
		var k := "%d:%d" % [int(u["p"]), int(u["n"])]
		if seen.has(k):
			continue
		seen[k] = true
		var pid := int(u["p"])
		var slot := int(slots.get(pid, 0))
		slots[pid] = slot + 1
		var cp: Vector2 = map_data.get_province(pid)["center"] * z + t.origin
		if not area.has_point(cp):
			continue
		if not sim.realtime:
			# the turn-based standard: a flag on a pole, stacks stepped to the right
			var us := 17.0
			cp += Vector2(slot * us * 1.3, -slot * us * 0.4)
			obst.append(Rect2(cp + Vector2(-us * 0.75, -us * 1.35), Vector2(us * 1.9, us * 2.0)))
			continue
		var r: Rect2
		if z < UnitLayer.CHIP_ZOOM:
			r = Rect2(cp - Vector2(11, 11), Vector2(22, 22))
		elif DisplayPrefs.counters():
			r = Rect2(cp - Vector2(29, 14), Vector2(58, 29))
		else:
			var px := clampf(24.0 * z, 30.0, 60.0)
			r = Rect2(cp + Vector2(-px * 0.55, -px), Vector2(px * 1.1, px * 1.22 + 14.0))
		# a second realm's army in the same place is nudged aside a little
		obst.append(r.grow(1.0) if slot == 0 else r.grow(12.0))
	return obst


func _is_capital(c: Dictionary) -> bool:
	var own := sim.nation(sim.nations.owner_of[int(c["pid"])])
	return own != null and own.capital == int(c["pid"])


## How big a town is drawn on screen, by its size.
static func icon_px(sc: int, great: bool) -> float:
	if great:
		return 46.0
	return [26.0, 28.0, 31.0, 35.0, 39.0, 42.0][clampi(sc, 0, 5)]


static func icon_tier(sc: int, great: bool) -> int:
	if great:
		return 3
	if sc >= 5:
		return 2
	if sc >= 3:
		return 1
	return 0


func _banner(pl: Array, z: float, phase := -1) -> void:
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
	# the town as a little model standing on the map
	var isz := icon_px(sc, great)
	if phase <= 0:
		var tex: Texture2D = Art.town(String(Art.CULTURE.get(owner.culture, "")), icon_tier(sc, great), isz) if owner != null else null
		if tex == null:
			tex = MapSprites.town(icon_tier(sc, great), MapSprites.style_at(c["pos"], float(map_data.width), float(map_data.height)) if map_data != null else 0)
		draw_texture_rect(tex, Rect2(Vector2(-isz * 0.5, -isz * 57.0 / 64.0), Vector2(isz, isz)), false)
	# the owner's pennant over a capital or a great city
	var is_cap := owner != null and owner.capital == pid
	if (great or is_cap) and (phase < 0 or phase == 1):
		var top := Vector2(-isz * 0.34, -isz * 0.86)
		var foot := Vector2(-isz * 0.34, -isz * 0.18)
		draw_line(top, foot, Color(0.12, 0.08, 0.05), 1.6, true)
		var fw := isz * 0.30
		var fh := isz * 0.20
		# a swallow-tailed pennant whose cloth ripples more toward the fly
		var ph := float(pid % 97) * 0.7
		var upper := PackedVector2Array()
		var lower := PackedVector2Array()
		for k in 5:
			var u := float(k) / 4.0
			var wave := sin(_wind * 3.2 + ph - u * 4.0) * fh * 0.16 * u
			upper.append(top + Vector2(fw * u, fh * 0.15 * u + wave))
			lower.append(top + Vector2(fw * u, fh - fh * 0.0 * u + wave))
		var flag := PackedVector2Array(upper)
		flag.append(top + Vector2(fw * 0.8, fh * 0.55 + sin(_wind * 3.2 + ph - 3.2) * fh * 0.13))
		for k in range(4, -1, -1):
			flag.append(lower[k])
		draw_colored_polygon(flag, col)
		var hem := flag.duplicate()
		hem.append(flag[0])
		draw_polyline(hem, UiTheme.GILT.darkened(0.2), 1.0, true)
	if c["main"] and (phase < 0 or phase == 1):
		if sim.build_item[pid] != -1:
			_scaffold(isz, pid)
		if _training_at.has(pid):
			_drill_banner(isz, col)
	# the name, lettered on the map with a dark edge
	var tc := UiTheme.IVORY
	if ctrl != null and owner != null and ctrl.id != owner.id:
		tc = UiTheme.BAD.lightened(0.15)
	var at := o + Vector2(4.0, h * 0.5 + fs * 0.36)
	if phase < 0 or phase == 2:
		draw_string_outline(f, at, name, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 5, Color(0.07, 0.05, 0.03, 0.9))
	if phase < 0 or phase == 3:
		draw_string(f, at, name, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, tc)


var _training_at := {}        ## pid -> true: the player's recruits are training there

const WOOD := Color(0.36, 0.24, 0.12)
const WOOD_LIGHT := Color(0.62, 0.45, 0.24)
const AMBER := Color("e0a63a")


## Work going on in a town: a wooden crane and scaffold poles on its left,
## with a small amber ring for how far along the work is. Drawn in the town's
## own (screen-sized) space, a handful of lines.
func _scaffold(isz: float, pid: int) -> void:
	var x0 := -isz * 0.62
	var foot := -isz * 0.12
	var top := -isz * 0.95
	var ink := Color(0.06, 0.04, 0.02, 0.85)
	# scaffold: two poles and three boards
	var sx := x0 + isz * 0.16
	for px in [sx, sx + isz * 0.18]:
		draw_line(Vector2(px, foot), Vector2(px, top + isz * 0.3), ink, 3.0)
		draw_line(Vector2(px, foot), Vector2(px, top + isz * 0.3), WOOD_LIGHT, 1.4)
	for k in 3:
		var y := foot - isz * 0.16 * float(k + 1)
		draw_line(Vector2(sx - 2.0, y), Vector2(sx + isz * 0.18 + 2.0, y), ink, 3.0)
		draw_line(Vector2(sx - 2.0, y), Vector2(sx + isz * 0.18 + 2.0, y), WOOD_LIGHT, 1.4)
	# crane: mast, jib, rope and hook
	var mast_top := Vector2(x0, top)
	draw_line(Vector2(x0, foot), mast_top, ink, 3.4)
	draw_line(Vector2(x0, foot), mast_top, WOOD, 1.8)
	var jib := mast_top + Vector2(isz * 0.42, isz * 0.08)
	draw_line(mast_top, jib, ink, 3.0)
	draw_line(mast_top, jib, WOOD_LIGHT, 1.5)
	draw_line(jib, jib + Vector2(0, isz * 0.22), Color(0.9, 0.85, 0.7, 0.9), 1.0)
	draw_rect(Rect2(jib + Vector2(-2.5, isz * 0.22), Vector2(5, 4)), AMBER)
	# progress ring at the crane's foot
	var st := ProgressChip.build_state(sim, pid)
	if not st.is_empty():
		var c := Vector2(x0, foot + 6.0)
		draw_circle(c, 6.0, Color(0.07, 0.06, 0.05, 0.85))
		draw_arc(c, 5.0, -PI * 0.5, -PI * 0.5 + TAU * clampf(float(st["frac"]), 0.02, 1.0), 16, AMBER, 2.0, true)


## Soldiers drilling in a town: a small swallow-tail banner on the right.
func _drill_banner(isz: float, col: Color) -> void:
	var foot := Vector2(isz * 0.5, -isz * 0.1)
	var top := Vector2(isz * 0.5, -isz * 0.82)
	draw_line(foot, top, Color(0.06, 0.04, 0.02, 0.9), 2.6)
	draw_line(foot, top, WOOD_LIGHT, 1.2)
	var fw := isz * 0.26
	var fh := isz * 0.2
	var flag := PackedVector2Array([top, top + Vector2(fw, 0), top + Vector2(fw * 0.72, fh * 0.5), top + Vector2(fw, fh), top + Vector2(0, fh)])
	draw_colored_polygon(flag, col.lerp(Color(0.85, 0.2, 0.15), 0.35))
	var hem := flag.duplicate()
	hem.append(top)
	draw_polyline(hem, AMBER, 1.0, true)
	# crossed spears on the cloth
	var m := top + Vector2(fw * 0.36, fh * 0.5)
	draw_line(m + Vector2(-fh * 0.3, -fh * 0.3), m + Vector2(fh * 0.3, fh * 0.3), Color(1, 0.95, 0.85), 1.0)
	draw_line(m + Vector2(-fh * 0.3, fh * 0.3), m + Vector2(fh * 0.3, -fh * 0.3), Color(1, 0.95, 0.85), 1.0)
