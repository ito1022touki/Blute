class_name NationLabels
extends Node2D
## Nation names written across their land, the way an engraver letters an old
## map: spaced capitals that follow the long axis of the country and bend with it.
## Size comes from the land's extent, so empires shout and city states whisper.

const MIN_SCREEN_PX := 13.0      ## smaller than this on screen: hidden (too small to read)
const IMPORTANT_PX := 15.0       ## our own nation, neighbours and enemies never shrink below this
const FADE_FROM_PX := 100.0      ## bigger than this on screen: fades out (you are zoomed in)
const FADE_TO_PX := 170.0
const BASE_PX := 96             ## glyphs are rasterised once at this size and scaled

var sim: Simulation
var map_data: MapData
var font: Font
var ink := Color(0.11, 0.065, 0.03, 0.96)       ## iron-gall ink, near black-brown
var halo := Color(0.95, 0.89, 0.74, 0.78)       ## a parchment edge, so the name reads on any ground
var focus := 0                                   ## the player's nation: it and its neighbours are always named
var _important := {}
var _labels: Array = []          ## {text, origin, angle, half_len, curve, size}


func setup(s: Simulation, data: MapData) -> void:
	sim = s
	map_data = data
	font = UiTheme.bold if UiTheme.bold != null else ThemeDB.fallback_font
	rebuild()


func rebuild() -> void:
	_labels.clear()
	if sim == null:
		return
	_important.clear()
	if focus != 0 and sim.nation(focus) != null:
		_important[focus] = true
		for o in sim.neighbor_nations(focus):
			_important[int(o)] = true
		for o in sim.diplomacy.at_war_with_list(focus):
			_important[int(o)] = true
	var all := []
	for n in sim.alive_nations():
		var l := _layout(n)
		if not l.is_empty():
			all.append(l)
	# Bigger names win; a smaller name that would sit on top of one is left out.
	all.sort_custom(func(a, b): return (1e6 if a["important"] else 0.0) + a["size"] > (1e6 if b["important"] else 0.0) + b["size"])
	var taken := []          ## [point, radius] of every glyph placed so far
	for l in all:
		var pts := _glyph_points(l)
		var clash := false
		for p in pts:
			for t in taken:
				if p[0].distance_to(t[0]) < (p[1] + t[1]) * 0.85:
					clash = true
					break
			if clash:
				break
		if clash:
			continue
		taken.append_array(pts)
		_labels.append(l)
	queue_redraw()


## Letters that are readable at this zoom, as [map point, radius in map px].
## The city layer keeps its banners off them, so names stay legible.
func visible_glyphs(zoom: float) -> Array:
	var out := []
	for l in _labels:
		var px: float = _eff_size(l, zoom) * zoom
		if px < MIN_SCREEN_PX or px > FADE_TO_PX - 20.0:
			continue
		out.append_array(_glyph_points(l, _eff_size(l, zoom)))
	return out


func _glyph_points(l: Dictionary, size := -1.0) -> Array:
	if size < 0.0:
		size = float(l["size"])
	var n: int = l["text"].length()
	var spread := _spread(l, size)
	var axis := Vector2(cos(l["angle"]), sin(l["angle"]))
	var normal := Vector2(-axis.y, axis.x)
	var out := []
	for i in n:
		var t := 0.0 if n == 1 else (float(i) / float(n - 1)) * 2.0 - 1.0
		var u: float = t * spread
		out.append([l["origin"] + axis * u + normal * (l["curve"] * u * u), size * 0.6])
	return out


## Half the length of the drawn name. Hangul syllables are wide, square blocks:
## a little air between them (about 0.15 em) reads as one word, a full letter's
## gap reads as scattered syllables. So the step between letters stays between
## 1.1 and 1.35 letter widths, whatever the size of the land.
func _spread(l: Dictionary, size: float) -> float:
	var n: int = l["text"].length()
	if n <= 1:
		return 0.0
	var steps := float(n - 1) * 0.5
	return clampf(float(l["spread"]), size * steps * 1.1, size * steps * 1.35)


func _main_piece(nid: int) -> Array:
	var owned := {}
	for pid in sim.provinces_of(nid):
		owned[pid] = true
	var seen := {}
	var best: Array = []
	var best_area := 0.0
	var w := float(map_data.width)
	for start in owned:
		if seen.has(start):
			continue
		var piece := []
		var area := 0.0
		var queue := [[start, 0.0]]
		seen[start] = true
		while not queue.is_empty():
			var item: Array = queue.pop_back()
			var pid: int = item[0]
			var shift: float = item[1]
			var p := map_data.get_province(pid)
			var c: Vector2 = p["center"]
			piece.append([c + Vector2(shift, 0), float(p.get("area_km2", 1.0))])
			area += float(p.get("area_km2", 1.0))
			for nb in p.get("neighbors", []):
				var q := int(nb)
				if owned.has(q) and not seen.has(q):
					seen[q] = true
					var cq: Vector2 = map_data.get_province(q)["center"]
					var s2 := shift
					if cq.x + shift - (c.x + shift) > w * 0.5:
						s2 -= w
					elif (c.x + shift) - (cq.x + shift) > w * 0.5:
						s2 += w
					queue.append([q, s2])
		if area > best_area:
			best_area = area
			best = piece
	return best


func _layout(n: NationRegistry.Nation) -> Dictionary:
	var piece := _main_piece(n.id)
	if piece.is_empty():
		return {}
	# area-weighted centre and principal axis
	var total := 0.0
	var mean := Vector2.ZERO
	for it in piece:
		mean += it[0] * it[1]
		total += it[1]
	mean /= total
	var sxx := 0.0
	var syy := 0.0
	var sxy := 0.0
	for it in piece:
		var d: Vector2 = it[0] - mean
		sxx += d.x * d.x * it[1]
		syy += d.y * d.y * it[1]
		sxy += d.x * d.y * it[1]
	var angle := 0.5 * atan2(2.0 * sxy, sxx - syy)
	# Tall, narrow lands are lettered top to bottom with upright glyphs, as Korean
	# is written in vertical script; everything else follows its long axis.
	var vertical := absf(angle) > 1.05 and sxx < syy * 0.6
	if vertical:
		angle = angle if angle > 0.0 else angle + PI
	else:
		angle = clampf(angle, -0.75, 0.75)      # keep names readable
	var axis := Vector2(cos(angle), sin(angle))
	var normal := Vector2(-axis.y, axis.x)
	# extent along the axis and across it, plus a parabola for the bend
	var us := []
	var vs := []
	var umin := INF
	var umax := -INF
	var vmin := INF
	var vmax := -INF
	for it in piece:
		var d: Vector2 = it[0] - mean
		var u := d.dot(axis)
		var v := d.dot(normal)
		us.append(u)
		vs.append(v)
		umin = minf(umin, u)
		umax = maxf(umax, u)
		vmin = minf(vmin, v)
		vmax = maxf(vmax, v)
	# a single province: give it a little room around its centre
	# typical province width in map pixels (area is km², the map is ~40,000 km wide)
	var px_per_km := float(map_data.width) / 40075.0 * 1.2
	var cell := sqrt(total / maxf(piece.size(), 1.0)) * px_per_km + 4.0
	var half_len := maxf((umax - umin) * 0.5 + cell * 0.6, cell)
	var thick := maxf(vmax - vmin + cell, cell * 1.4)
	var curve := 0.0
	if piece.size() >= 4:
		# least squares v = a u^2 + c (centred, so no linear term worth keeping)
		var su4 := 0.0
		var su2 := 0.0
		var sv := 0.0
		var su2v := 0.0
		for i in us.size():
			var u2: float = us[i] * us[i]
			su4 += u2 * u2
			su2 += u2
			sv += vs[i]
			su2v += u2 * vs[i]
		var k := float(us.size())
		var den := su4 * k - su2 * su2
		if absf(den) > 0.0001:
			curve = (su2v * k - su2 * sv) / den
		curve = clampf(curve, -0.35 / half_len, 0.35 / half_len)
	if vertical:
		curve = 0.0
	var mid := Vector2((umax + umin) * 0.5, 0.0)
	var text := n.name
	var chars := text.length()
	# engraved, not shouted: smaller letters spaced wide along the long axis
	var size := minf(half_len * 2.0 * 0.72 / maxf(chars * 1.35, 1.0), thick * 0.40) * 0.85
	size = clampf(size, 5.0, 150.0)
	var l := {"text": text, "origin": mean + axis * mid.x, "angle": angle, "vertical": vertical, "half_len": half_len, "important": _important.has(n.id),
		"curve": curve, "size": size, "spread": minf(half_len * 0.75, size * maxf(chars - 1, 0) * 1.0)}
	# Pull the letters in until every one of them sits over the nation's own land
	# (long thin countries at a steep angle, like Chile, would otherwise spill into the sea).
	var reach := cell * 1.1
	for _i in 8:
		var off := false
		for g in _glyph_points(l):
			var best := INF
			for it in piece:
				best = minf(best, (it[0] as Vector2).distance_squared_to(g[0]))
			if best > reach * reach:
				off = true
				break
		if not off:
			break
		l["spread"] *= 0.8
		l["size"] = maxf(l["size"] * 0.88, 6.0)
		l["curve"] *= 0.5
	_slide_off_towns(l, n, piece, reach)
	return l


## The capital and great cities always show, so a name slides along (or a little
## across) its axis until no letter sits on one of them, as long as every letter
## stays over the nation's own land.
func _slide_off_towns(l: Dictionary, n: NationRegistry.Nation, piece: Array, reach: float) -> void:
	if sim == null or sim.cities == null:
		return
	var towns := []
	for c in sim.cities.list:
		var cpid := int(c["pid"])
		if sim.nations.owner_of[cpid] != n.id:
			continue
		if bool(c["great"]) or (bool(c["main"]) and n.capital == cpid):
			towns.append(c["pos"])
	if towns.is_empty():
		return
	var size: float = l["size"]
	var axis := Vector2(cos(l["angle"]), sin(l["angle"]))
	var normal := Vector2(-axis.y, axis.x)
	var base: Vector2 = l["origin"]
	var best_cost := INF
	var best_o := base
	for along in [0.0, 0.6, -0.6, 1.2, -1.2, 1.8, -1.8, 2.4, -2.4]:
		for across in [0.0, 0.7, -0.7]:
			l["origin"] = base + axis * (along * size) + normal * (across * size)
			var cost := absf(along) * 0.05 + absf(across) * 0.08
			var on_land := true
			for g in _glyph_points(l):
				var near := INF
				for it in piece:
					near = minf(near, (it[0] as Vector2).distance_squared_to(g[0]))
				if near > reach * reach:
					on_land = false
					break
				for tp in towns:
					if (tp as Vector2).distance_to(g[0]) < size * 0.95:
						cost += 1.0
			if on_land and cost < best_cost:
				best_cost = cost
				best_o = l["origin"]
		if best_cost < 0.2:
			break
	l["origin"] = best_o


## Size on the map: important names are never drawn smaller than IMPORTANT_PX on screen.
func _eff_size(l: Dictionary, zoom: float) -> float:
	var size: float = l["size"]
	if bool(l.get("important", false)):
		size = maxf(size, IMPORTANT_PX / maxf(zoom, 0.0001))
	return size


func _draw() -> void:
	if font == null:
		return
	var zoom := get_viewport().get_canvas_transform().get_scale().x
	var w := float(map_data.width)
	for l in _labels:
		var size := _eff_size(l, zoom)
		var px: float = size * zoom
		if px < MIN_SCREEN_PX:
			continue
		var alpha := 1.0 - smoothstep(FADE_FROM_PX, FADE_TO_PX, px)
		if alpha <= 0.02:
			continue
		var text: String = l["text"]
		var n := text.length()
		var k := size / BASE_PX
		# letters stay apart when an important name is drawn larger than its land
		var spread := _spread(l, size)
		var axis := Vector2(cos(l["angle"]), sin(l["angle"]))
		var normal := Vector2(-axis.y, axis.x)
		var ink_c := Color(ink, ink.a * alpha)
		var halo_c := Color(halo, halo.a * alpha)
		var outline := int(BASE_PX * 0.2)
		for dx in [-w, 0.0, w]:
			for i in n:
				var t := 0.0 if n == 1 else (float(i) / float(n - 1)) * 2.0 - 1.0
				var u := t * spread
				var v: float = l["curve"] * u * u
				var slope: float = 2.0 * l["curve"] * u
				var pos: Vector2 = l["origin"] + axis * u + normal * v + Vector2(dx, 0)
				var ch := text.substr(i, 1)
				var cw := font.get_string_size(ch, HORIZONTAL_ALIGNMENT_LEFT, -1, BASE_PX).x
				var rot: float = 0.0 if l["vertical"] else l["angle"] + atan(slope)
				draw_set_transform(pos, rot, Vector2(k, k))
				var at := Vector2(-cw * 0.5, BASE_PX * 0.35)
				draw_string_outline(font, at, ch, HORIZONTAL_ALIGNMENT_LEFT, -1, BASE_PX, outline, halo_c)
				draw_string(font, at, ch, HORIZONTAL_ALIGNMENT_LEFT, -1, BASE_PX, ink_c)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _process(_d: float) -> void:
	var z := get_viewport().get_canvas_transform().get_scale().x
	if absf(z - float(get_meta("z", 0.0))) > 0.0005:
		set_meta("z", z)
		queue_redraw()
