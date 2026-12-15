class_name NationLabels
extends Node2D
## Nation names written across their land as one word: Hangul syllables at their
## natural spacing, level or tipped a little toward the land's long axis (never
## more than 15 degrees, never bent, never stacked top to bottom: letter by letter
## Hangul reads as scattered syllables, not a name). Size comes from the land's
## extent, so empires shout and city states whisper.

const MIN_SCREEN_PX := 15.0      ## smaller than this on screen: hidden (too small to read)
const IMPORTANT_PX := 15.0       ## our own nation, neighbours and enemies never shrink below this
const OWN_PX := 23.0             ## the player's own name: big enough to find at a glance, even for a small realm
const FADE_FROM_PX := 100.0      ## bigger than this on screen: fades out (you are zoomed in)
const FADE_TO_PX := 170.0
const BASE_PX := 96             ## glyphs are rasterised once at this size and scaled

var sim: Simulation
var map_data: MapData
var font: Font
var ink := Color(0.11, 0.065, 0.03, 0.96)       ## iron-gall ink, near black-brown
var own_ink := Color(0.45, 0.07, 0.05, 0.97)    ## vermilion-brown, the colour of a seal, for the player's own name
var halo := Color(0.95, 0.89, 0.74, 0.78)       ## a parchment edge, so the name reads on any ground
var focus := 0                                   ## the player's nation: it and its neighbours are always named
var _important := {}
var _labels: Array = []          ## {text, origin, angle, half_len, curve, size}
var _taken: Array = []           ## [map point, radius] of letters already placed at this zoom


var _top: Node2D


func setup(s: Simulation, data: MapData) -> void:
	sim = s
	if _top == null:
		_top = Node2D.new()
		_top.z_index = 20
		add_child(_top)
		_top.draw.connect(_draw_top)
	map_data = data
	font = UiTheme.display if UiTheme.display != null else ThemeDB.fallback_font
	rebuild()


var _cache := {}        ## nation id -> [key of its land, the name's line]


var _sig := 0


func rebuild() -> void:
	# where each name stood last time, kept on screen while the new places are
	# worked out a few names a frame (all at once froze the end of a turn)
	var was := {}
	for l in _labels:
		was[int(l.get("nid", 0))] = l
	var old_labels := _labels.duplicate()
	var old_queue := _queue.duplicate()
	var old_sig := _sig
	_labels = []
	_queue.clear()
	if sim == null:
		return
	_important.clear()
	if focus != 0 and sim.nation(focus) != null:
		_important[focus] = true
		for o in sim.neighbor_nations(focus):
			_important[int(o)] = true
		for o in sim.diplomacy.at_war_with_list(focus):
			_important[int(o)] = true
	var _pt := Prof.t()
	var all := []
	var keep := {}
	var sig := [focus]
	for n in sim.alive_nations():
		# working out a name's line takes a pass over the nation's land; most
		# turns most borders stand still, so the line is kept until they move
		var key := hash(sim.provinces_of(n.id)) ^ hash(n.name)
		var l: Dictionary
		if _cache.has(n.id) and int(_cache[n.id][0]) == key:
			l = (_cache[n.id][1] as Dictionary).duplicate(true)
			if was.has(n.id):
				for k in ["origin", "angle", "curve", "scale", "hidden", "plate"]:
					if (was[n.id] as Dictionary).has(k):
						l[k] = was[n.id][k]
		else:
			l = _layout(n)
		keep[n.id] = [key, l.duplicate(true)]
		sig.append(key)
		sig.append(_important.has(n.id))
		if not l.is_empty():
			l["important"] = _important.has(n.id)
			all.append(l)
	_cache = keep
	Prof.add("      names: layout", _pt)
	# no border, name or rival moved: every name stays where it stands
	var sh := hash(sig)
	_sig = sh
	if sh == old_sig and not old_labels.is_empty():
		_labels = old_labels
		_queue = old_queue
		_redraw()
		return
	_pt = Prof.t()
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
	Prof.add("      names: clash", _pt)
	_pt = Prof.t()
	set_meta("bucket", -9999)
	if is_inside_tree():
		_reslide(get_viewport().get_canvas_transform().get_scale().x, _budget() if not was.is_empty() else -1.0)
	Prof.add("      names: reslide", _pt)
	_redraw()


## Letters that are readable at this zoom, as [map point, radius in map px].
## The city layer keeps its banners off them, so names stay legible.
func visible_glyphs(zoom: float) -> Array:
	var out := []
	for l in _labels:
		if bool(l.get("hidden", false)):
			continue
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
	# a space is half a step, so "왕국" stays with its name
	var adv := [0.0]
	for i in range(1, n):
		var half: bool = l["text"][i] == " " or l["text"][i - 1] == " "
		adv.append(float(adv[-1]) + (0.5 if half else 1.0))
	var total: float = maxf(float(adv[-1]), 0.001)
	for i in n:
		var t := 0.0 if n == 1 else (float(adv[i]) / total) * 2.0 - 1.0
		var u: float = t * spread
		out.append([l["origin"] + axis * u + normal * (l["curve"] * u * u), size * 0.6])
	return out


## Half the length of the drawn name. Hangul syllables are wide, square blocks
## (the bold Myeongjo advances 0.95 em, its ink about 0.8 em): a sliver of air
## between them reads as one word, more than a third of a letter reads as
## scattered syllables. So the step stays at 0.98 em, whatever the
## size of the land: a big realm gets bigger letters, not wider gaps.
const STEP_MIN := 0.98
const STEP_MAX := 0.98
const MAX_TILT := 0.26           ## 15 degrees


func _spread(l: Dictionary, size: float) -> float:
	var n: int = l["text"].length()
	if n <= 1:
		return 0.0
	var steps := float(n - 1) * 0.5 - 0.5 * float(l["text"].count(" "))
	return clampf(float(l["spread"]), size * steps * STEP_MIN, size * steps * STEP_MAX)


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
			piece.append([c + Vector2(shift, 0), float(p.get("area_km2", 1.0)), pid])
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
	# a name tips toward the land's long axis, but only a little: it is read, not traced
	var vertical := false
	angle = clampf(angle, -MAX_TILT, MAX_TILT)
	var raw_angle := angle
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
		curve = 0.0                       # Hangul on a curve breaks into syllables
	var mid := Vector2((umax + umin) * 0.5, 0.0)
	var text := n.name
	var chars := text.length()
	# engraved, not shouted: the name runs along most of the long axis, letters close
	var size := minf(half_len * 2.0 * 0.62 / maxf(chars * STEP_MAX, 1.0), thick * 0.55) * 0.85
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
	l["piece"] = piece
	var main := {}
	for it in piece:
		main[int(it[2])] = true
	l["main"] = main
	l["nid"] = n.id
	l["angle_raw"] = raw_angle if not vertical else angle
	l["reach"] = reach
	l["origin0"] = l["origin"]
	return l


## Where the name sits at this zoom. Great cities and capitals always keep their
## banner and name, and those are drawn at a fixed size on screen, so the room
## they take on the map grows as the view zooms out. The name slides along or
## across its land, and shrinks a little if it must, until no letter covers a
## banner or a town name and every letter stays on the nation's own land.
func _place(l: Dictionary, zoom: float) -> void:
	if sim == null or sim.cities == null or not l.has("origin0"):
		return
	var nid := int(l["nid"])
	var z := maxf(zoom, 0.0001)
	var base_size := _eff_size(l, zoom, false)
	var base: Vector2 = l["origin0"]
	# the player looks for their name near their capital, where the camera starts
	var me := sim.nation(nid)
	if me == null or not me.is_alive():
		l["hidden"] = true        # a court in exile has no land to write its name on
		l["plate"] = false
		return
	if nid == focus and me != null and me.capital > 0 and (l["main"] as Dictionary).has(me.capital):
		var cap: Vector2 = map_data.get_province(me.capital)["center"]
		if absf(cap.x - base.x) < float(map_data.width) * 0.5:
			base = base.lerp(cap, 0.6)
	var reach_r := float(l["half_len"]) + base_size * 4.0
	var boxes := []               ## map-space rects of banners and their town names
	for c in sim.cities.list:
		var p: Vector2 = c["pos"]
		if absf(p.x - base.x) > reach_r or absf(p.y - base.y) > reach_r:
			continue
		var cpid := int(c["pid"])
		var owner := sim.nations.owner_of[cpid]
		var cap := owner != 0 and sim.nation(owner) != null and sim.nation(owner).capital == cpid
		if not (bool(c["great"]) or (bool(c["main"]) and cap)):
			continue
		var isz := 46.0 if bool(c["great"]) else 39.0
		boxes.append(Rect2(p + Vector2(-isz * 0.45, -isz * 0.95) / z, Vector2(isz * 0.9, isz) / z))
		var tw := 14.0 * 0.95 * String(c["name"]).length() + 8.0
		boxes.append(Rect2(p + Vector2(-tw * 0.5, 4.0) / z, Vector2(tw, 18.0) / z))
	# army standards stand at province centres and are drawn above the names
	if sim.era_rule("war_mode") == "units":
		var seen := {}
		for u in sim.units:
			var up := int(u["p"])
			if seen.has(up) or up <= 0:
				continue
			seen[up] = true
			var cp: Vector2 = map_data.get_province(up)["center"]
			if absf(cp.x - base.x) > reach_r or absf(cp.y - base.y) > reach_r:
				continue
			if sim.civ.on():
				# a figure on its round base, as big as the unit layer draws it
				var fpx := clampf(24.0 * z, 30.0, 60.0)
				boxes.append(Rect2(cp + Vector2(-0.6 * fpx, -1.25 * fpx) / z, Vector2(1.2 * fpx, 1.6 * fpx) / z))
			else:
				boxes.append(Rect2(cp + Vector2(-13.0, -23.0) / z, Vector2(32.0, 34.0) / z))
	var near := []                ## letters of names placed before this one, close enough to matter
	for t in _taken:
		var tp: Vector2 = t[0]
		if absf(tp.x - base.x) <= reach_r and absf(tp.y - base.y) <= reach_r:
			near.append(t)
	if not l.has("angle0"):
		l["angle0"] = l["angle"]
		l["curve0"] = l["curve"]
	var angles := [float(l["angle0"])]
	if String(l["text"]).length() <= 3 and absf(float(l["angle0"])) > 0.15:
		angles.append(0.0)            # a short name may also lie flat
	if String(l["text"]).length() <= 3 and not bool(l.get("vertical", false)) and absf(float(l.get("angle_raw", l["angle0"])) - float(l["angle0"])) > 0.1:
		angles.append(float(l["angle_raw"]))   # or follow a steep land (Italy) more closely than the usual limit
	var best_cost := INF
	var best := [base, 1.0, 0, float(l["angle0"]), float(l["curve0"]), 0, 0]
	var owner_of := sim.nations.owner_of
	var main_pids: Dictionary = l.get("main", {})
	var floor_px := IMPORTANT_PX * 0.85 if bool(l.get("important", false)) else MIN_SCREEN_PX + 2.0
	if nid == focus:
		floor_px = OWN_PX * 0.85
	# the player's own name may brush a banner, but must sit on the homeland
	var sea_cost := 8.0 if nid == focus else 3.0
	var isle_cost := 4.0 if nid == focus else 1.5
	for scale in [1.0, 0.86, 0.74, 0.62, 0.5]:
		var size: float = base_size * float(scale)
		if scale < 1.0 and size * z < floor_px:
			break
		var r := size * 0.42
		for ang in angles:
			var flat: bool = absf(float(ang) - float(l["angle0"])) > 0.001
			l["angle"] = ang
			l["curve"] = 0.0 if flat else float(l["curve0"])
			var axis := Vector2(cos(ang), sin(ang))
			var normal := Vector2(-axis.y, axis.x)
			for along in [0.0, 0.6, -0.6, 1.2, -1.2, 1.8, -1.8, 2.6, -2.6, 3.4, -3.4, 4.4, -4.4]:
				for across in [0.0, 0.8, -0.8, 1.6, -1.6, 2.4, -2.4]:
					var cost: float = absf(along) * 0.04 + absf(across) * 0.07 + (1.0 - float(scale)) * 1.0 + (0.15 if flat else 0.0)
					if cost >= best_cost:
						continue
					l["origin"] = base + axis * (along * size) + normal * (across * size)
					var hits := 0
					var clash := 0
					var wet := 0
					for g in _glyph_points(l, size):
						var q: Vector2 = g[0]
						for t in near:
							if q.distance_to(t[0]) < r + float(t[1]):
								cost += 3.0       # two names written over each other read as neither
								clash += 1
						var pid := map_data.province_at(q)
						if pid <= 0 or pid >= owner_of.size() or owner_of[pid] != nid:
							cost += sea_cost       # a name on the sea reads as the sea's name
							wet += 1
						elif not main_pids.has(pid):
							cost += isle_cost       # an outlying island is not the realm's heart
						for bx in boxes:
							var cx := clampf(q.x, bx.position.x, bx.end.x)
							var cy := clampf(q.y, bx.position.y, bx.end.y)
							if q.distance_to(Vector2(cx, cy)) < r:
								cost += 1.0
								hits += 1
						if cost >= best_cost:
							break
					if cost < best_cost:
						best_cost = cost
						best = [l["origin"], scale, hits, ang, l["curve"], clash, wet]
		if best_cost < 0.15:
			break
	l["angle"] = best[3]
	l["curve"] = best[4]
	l["origin"] = best[0]
	l["scale"] = best[1]
	# A name that cannot keep off the banners waits for a closer zoom, where the
	# banners take less room; the player's own name is always shown.
	# Names that matter (the player's neighbours and foes, or the great realms
	# while choosing) are drawn over a banner or two rather than left out: the
	# letters sit above the banners with their parchment edge, and a missing name
	# is worse than a crowded one.
	var allowed := String(l["text"]).length() if bool(l.get("important", false)) else 1
	# a name with most of its letters on the sea or a neighbour's land is read
	# as theirs (Aetolia written down the Ionian Sea): better left to a closer zoom
	var n_letters := String(l["text"]).replace(" ", "").length()
	var adrift := int(best[6]) * 2 > n_letters
	l["hidden"] = (int(best[2]) > allowed or int(best[5]) > 0 or adrift) and nid != focus
	# A small homeland cannot hold the player's name at a readable size: it was
	# written across its own banners and armies (Macedon at the start). Then the
	# name sits flat on a small plate just above the capital's banner instead.
	l["plate"] = false
	# A name pushed far from the capital is read as a neighbour's (Rome written by Sicily).
	var cap_pos: Vector2 = map_data.get_province(me.capital)["center"] if me != null and me.capital > 0 else Vector2.ZERO
	var far := (best[0] as Vector2).distance_to(cap_pos) * z > 60.0
	# a big realm's name spans its land and may stand far from the capital (Han)
	var small := base_size * float(best[1]) * z < OWN_PX * 1.6
	if small and nid == focus and me != null and me.capital > 0 and (int(best[2]) > 2 or adrift or far):
		l["plate"] = true
		l["angle"] = 0.0
		l["curve"] = 0.0
		l["scale"] = 1.0
		l["origin"] = cap_pos + Vector2(0.0, -72.0) / z


## Size on the map: important names are never drawn smaller than IMPORTANT_PX on screen.
func _eff_size(l: Dictionary, zoom: float, scaled := true) -> float:
	if bool(l.get("plate", false)) and scaled:
		return OWN_PX / maxf(zoom, 0.0001)
	var size: float = l["size"]
	if bool(l.get("important", false)):
		size = maxf(size, IMPORTANT_PX / maxf(zoom, 0.0001))
	if int(l.get("nid", 0)) == focus and focus != 0:
		size = maxf(size, OWN_PX / maxf(zoom, 0.0001))
	return size * (float(l.get("scale", 1.0)) if scaled else 1.0)


func _draw() -> void:
	var _pt := Prof.t()
	_draw_body()
	Prof.add("labels draw", _pt)


func _draw_body() -> void:
	_paint(self, false)


## The player's own name plate stands above the armies, like a city banner:
## a crowd at the capital must not hide whose land it is.
func _draw_top() -> void:
	_paint(_top, true)


var _drawn_area := Rect2()


func _paint(ci: CanvasItem, plates: bool) -> void:
	if font == null:
		return
	var xf := get_viewport().get_canvas_transform()
	var zoom := xf.get_scale().x
	var w := float(map_data.width)
	var vs := get_viewport_rect().size
	# names are drawn for the view and a screen around it; a pan past that redraws
	var area := Rect2(-xf.origin / zoom - vs / zoom, vs * 3.0 / zoom)
	if ci == self:
		_drawn_area = area
	var halos := []
	var fills := []
	var outline_px := int(BASE_PX * 0.2)
	for l in _labels:
		if bool(l.get("hidden", false)):
			continue
		if bool(l.get("plate", false)) != plates:
			continue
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
		var base_ink := own_ink if int(l.get("nid", 0)) == focus and focus != 0 else ink
		var ink_c := Color(base_ink, base_ink.a * alpha)
		var halo_c := Color(halo, halo.a * alpha)
		if bool(l.get("plate", false)):
			var half := Vector2(spread + size * 0.75, size * 0.62)
			for dx in [-w, 0.0, w]:
				var o: Vector2 = l["origin"] + Vector2(dx, 0)
				var r := Rect2(o - half, half * 2.0)
				ci.draw_rect(r, Color(0.13, 0.10, 0.07, 0.82 * alpha))
				ci.draw_rect(r, Color(UiTheme.GILT, 0.9 * alpha), false, maxf(1.5 / zoom, 0.5))
			ink_c = Color(UiTheme.GILT.lightened(0.25), alpha)
			halo_c = Color(0, 0, 0, 0.0)
		for dx in [-w, 0.0, w]:
			# the copies across the date line only where the view reaches them
			if not area.grow(spread + size).has_point(l["origin"] + Vector2(dx, 0)):
				continue
			for i in n:
				var t := 0.0 if n == 1 else (float(i) / float(n - 1)) * 2.0 - 1.0
				var u := t * spread
				var v: float = l["curve"] * u * u
				var slope: float = 2.0 * l["curve"] * u
				var pos: Vector2 = l["origin"] + axis * u + normal * v + Vector2(dx, 0)
				var ch := text.substr(i, 1)
				var cw := font.get_string_size(ch, HORIZONTAL_ALIGNMENT_LEFT, -1, BASE_PX).x
				var rot: float = 0.0 if l["vertical"] else l["angle"] + atan(slope)
				var at := Vector2(-cw * 0.5, BASE_PX * 0.35)
				if halo_c.a > 0.0:
					halos.append([pos, rot, k, at, ch, halo_c])
				fills.append([pos, rot, k, at, ch, ink_c])
	# every halo first, then every letter: the glyphs of one kind share a
	# texture, so the graphics card draws each pass in a few batches instead
	# of two per letter
	for g in halos:
		ci.draw_set_transform(g[0], g[1], Vector2(g[2], g[2]))
		ci.draw_string_outline(font, g[3], g[4], HORIZONTAL_ALIGNMENT_LEFT, -1, BASE_PX, outline_px, g[5])
	for g in fills:
		ci.draw_set_transform(g[0], g[1], Vector2(g[2], g[2]))
		ci.draw_string(font, g[3], g[4], HORIZONTAL_ALIGNMENT_LEFT, -1, BASE_PX, g[5])
		ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _process(_d: float) -> void:
	var _pt := Prof.t()
	_process_body(_d)
	Prof.add("labels process", _pt)


func _process_body(_d: float) -> void:
	var xf := get_viewport().get_canvas_transform()
	var z := xf.get_scale().x
	var view := Rect2(-xf.origin / z, get_viewport_rect().size / z)
	if not _drawn_area.encloses(view):
		_redraw()
	if absf(z - float(get_meta("z", 0.0))) > 0.0005:
		set_meta("z", z)
		_reslide(z, _budget())
		_redraw()
	elif not _queue.is_empty():
		_drain(FRAME_BUDGET_MS)
		# the names move one by one; showing every step only costs a redraw
		_drain_frames += 1
		if _queue.is_empty() or _drain_frames % 6 == 0:
			_redraw()


## Placing every name takes 100-170 ms late in a game, which stalled the frame
## each time the zoom crossed a step. While zooming, names are placed a few
## milliseconds per frame instead, the player's own and the big ones first.
const FRAME_BUDGET_MS := 4.0
static var _shot := -1


## Screenshots are taken a few frames after a turn: there names are placed at once.
static func _budget() -> float:
	if _shot < 0:
		var args := Array(OS.get_cmdline_user_args())
		_shot = 1 if args.any(func(a): return String(a).begins_with("--screenshot")) and not args.any(func(a): return String(a).begins_with("--bench")) else 0
	return -1.0 if _shot == 1 else FRAME_BUDGET_MS
var _drain_frames := 0
var _queue: Array = []
var _queue_zoom := 1.0


## Banners keep their size on screen, so where each name sits is worked out
## again whenever the zoom moves by more than about 12%. budget_ms < 0: all now.
func _reslide(zoom: float, budget_ms := -1.0) -> void:
	var bucket := int(round(log(maxf(zoom, 0.0001)) / log(1.12)))
	if bucket == int(get_meta("bucket", -9999)):
		return
	set_meta("bucket", bucket)
	# Names grow to a readable size when zoomed out, so two neighbours can meet
	# (Buyeo written across Gojoseon). Place the player's own name first, then the
	# bigger ones, and let each later name step around the letters already down.
	_queue = _labels.duplicate()
	_queue.sort_custom(func(a, b): return _rank(a) > _rank(b))
	_queue_zoom = zoom
	_taken.clear()
	_drain(budget_ms)


func _drain(budget_ms: float) -> void:
	var start := Time.get_ticks_usec()
	var zoom := _queue_zoom
	while not _queue.is_empty():
		if budget_ms > 0.0 and float(Time.get_ticks_usec() - start) > budget_ms * 1000.0:
			return
		var l: Dictionary = _queue.pop_front()
		var px := _eff_size(l, zoom, false) * zoom
		if px < MIN_SCREEN_PX or px > FADE_TO_PX:
			continue
		_place(l, zoom)
		if bool(l.get("hidden", false)):
			continue
		var sz := _eff_size(l, zoom)
		for g in _glyph_points(l, sz):
			_taken.append([g[0], sz * 0.46])


func _rank(l: Dictionary) -> float:
	if int(l.get("nid", 0)) == focus and focus != 0:
		return 1e9
	return (1e6 if bool(l.get("important", false)) else 0.0) + float(l["size"])


func _redraw() -> void:
	queue_redraw()
	if _top != null:
		_top.queue_redraw()
