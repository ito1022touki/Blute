class_name UnitLayer
extends Node2D
## Draws ancient armies as small banners at province centres: one banner per
## nation per province, with the number of units. Selected units show their path.

var sim: Simulation
var map_data: MapData
var selected_ids := {}       ## unit id -> true
var fog_nation := 0          ## armies far from this nation's land and troops are hidden (0 = see all)
var font: Font
## Unit-per-province war: what the selected unit can reach and strike this turn.
var reach := {}
var hover_pid := 0
## blows being shown: streak from attacker to target, then the damage rising
var _fx := []
var _hits_seen := 0
var _fx_next := 0.0
var fx_freeze := -1.0           ## screenshots: show every blow at this age (seconds)
const FX_LIFE := 1.9


func setup(s: Simulation, data: MapData) -> void:
	sim = s
	map_data = data
	font = UiTheme.bold if UiTheme.bold != null else ThemeDB.fallback_font
	sim.units_changed.connect(_on_units_changed)


const NEUTRAL_ZOOM := 1.4      ## below this zoom an exiled player sees only armies at war with it or friendly


func _draw() -> void:
	if sim == null or sim.era_rule("war_mode") != "units":
		return
	if sim.civ.on():
		_draw_civ()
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
	if not _slide.is_empty():
		var now0 := Time.get_ticks_msec() / 1000.0
		for id in _slide.keys():
			var sl: Array = _slide[id]
			if now0 - float(sl[1]) > float(sl[2]) and slide_freeze < 0.0:
				_slide.erase(id)
		queue_redraw()
	if not _fx.is_empty():
		var now := Time.get_ticks_msec() / 1000.0
		if fx_freeze < 0.0:
			for f in _fx:
				if not bool(f.get("snd", true)) and now >= float(f["t0"]):
					f["snd"] = true
					if now - _snd_at > 0.22:
						_snd_at = now
						var k := String(f["kind"])
						Sfx.play("arrows" if k == "ranged" or k == "city_strike" else ["clash1", "clash2", "clash3"][int(now * 10.0) % 3], -4.0)
			_fx = _fx.filter(func(f): return now - float(f["t0"]) < FX_LIFE)
		queue_redraw()
	# keep banner size steady while zooming
	var z := get_viewport().get_canvas_transform().get_scale().x
	if absf(z - float(get_meta("z", 0.0))) > 0.001:
		set_meta("z", z)
		queue_redraw()


# ================================================================== one unit to a province

## The unit the player has picked (the first selected id), or {}.
func selected_unit() -> Dictionary:
	for uid in selected_ids:
		var u := sim.military.find_unit(int(uid))
		if not u.is_empty():
			return u
	return {}


func _on_units_changed() -> void:
	pull_hits()
	_note_moves()
	if sim.civ.on():
		refresh_reach()
	else:
		queue_redraw()


## Units walk from the old province to the new one instead of jumping there.
var _last_pid := {}    # unit id -> province it was drawn in
var _slide := {}       # unit id -> [from, t0, seconds]
var slide_freeze := -1.0
var _snd_at := 0.0   ## screenshots: hold every walk at this fraction
const SLIDE_MAX := 320.0   ## map px; farther (a landing, a load) just appears


## A new game or a loaded one: nothing has walked anywhere yet.
func forget_moves() -> void:
	_slide.clear()
	_last_pid.clear()
	for u in sim.units if sim != null else []:
		_last_pid[int(u["id"])] = int(u["p"])


func _note_moves() -> void:
	if sim == null or not sim.civ.on():
		return
	var now := Time.get_ticks_msec() / 1000.0
	var seen := {}
	for u in sim.units:
		var id := int(u["id"])
		var p := int(u["p"])
		seen[id] = p
		if not _last_pid.has(id) or int(_last_pid[id]) == p:
			continue
		var q := int(_last_pid[id])
		if fog_nation != 0 and not (is_seen(p) or is_seen(q)):
			continue
		var a: Vector2 = map_data.get_province(q)["center"]
		var b: Vector2 = map_data.get_province(p)["center"]
		var d := a.distance_to(b)
		if d < 1.0 or d > SLIDE_MAX:
			continue
		var at := a
		if _slide.has(id):   # still walking: start from where it stands now
			at = _slide_pos(id, a, now)
		_slide[id] = [at, now, clampf(0.22 + d / 260.0, 0.3, 0.75)]
	_last_pid = seen


func _slide_pos(id: int, to: Vector2, now: float) -> Vector2:
	var sl: Array = _slide[id]
	var k := clampf((now - float(sl[1])) / float(sl[2]), 0.0, 1.0) if slide_freeze < 0.0 else slide_freeze
	k = 1.0 - pow(1.0 - k, 3.0)   # quick start, gentle arrival
	return (sl[0] as Vector2).lerp(to, k)


## New blows the player can see start their little show; the computer's blows of
## one turn follow each other a moment apart, at most a few seconds in all.
func pull_hits() -> void:
	if sim == null or not sim.civ.on():
		return
	var total := sim.civ.hit_base + sim.civ.hits.size()
	if _hits_seen < sim.civ.hit_base or _hits_seen > total:
		_hits_seen = sim.civ.hit_base
	var now := Time.get_ticks_msec() / 1000.0
	for i in range(_hits_seen - sim.civ.hit_base, sim.civ.hits.size()):
		var h: Dictionary = sim.civ.hits[i]
		if fog_nation != 0 and not (is_seen(int(h["to"])) or is_seen(int(h["from"]))):
			continue
		if _fx.size() >= 40:
			break
		var f := h.duplicate()
		var t0 := clampf(_fx_next, now, now + 3.0)
		f["t0"] = t0
		# our own strikes already sound when ordered; the others' sound as they land
		f["snd"] = int(h.get("an", 0)) == fog_nation
		_fx_next = t0 + 0.14
		_fx.append(f)
	_hits_seen = total
	if not _fx.is_empty():
		queue_redraw()


func refresh_reach() -> void:
	var u := selected_unit()
	reach = {} if u.is_empty() or int(u["n"]) != fog_nation and fog_nation != 0 else sim.civ.reachable(u)
	queue_redraw()


const CHIP_ZOOM := 0.75          ## below this zoom a unit is a round chip in the nation colour
const GROUP_ZOOM := 1.2          ## below this zoom a realm's nearby units fold into one token with a count
const BYSTANDER_ZOOM := 2.4      ## below this, realms that are neither us nor our foes fold too: late on the map was a crowd
const GROUP_PX := 30.0           ## how close, on screen, units must stand to fold together
const ART_SCALE := {"elephant": 1.25, "trireme": 1.3, "siege": 1.1, "chariot": 1.2, "cavalry": 1.15,
	"light_cav": 1.1, "horse_archer": 1.1}


func _view_rect() -> Rect2:
	var inv := get_viewport().get_canvas_transform().affine_inverse()
	var vs := get_viewport_rect().size
	var a: Vector2 = inv * Vector2.ZERO
	var b: Vector2 = inv * vs
	return Rect2(a, b - a).grow(60.0)


func _draw_civ() -> void:
	var zoom := get_viewport().get_canvas_transform().get_scale().x
	var view := _view_rect()
	var seen := _visible_provinces()
	var w := float(map_data.width)
	var shifts := []
	for dx in [-w, 0.0, w]:
		shifts.append(dx)
	# damaged city walls
	for pid in sim.civ.city_hp:
		if not seen.is_empty() and not seen.has(int(pid)):
			continue
		var c: Vector2 = map_data.get_province(int(pid))["center"]
		var frac := clampf(float(sim.civ.city_hp[pid]) / sim.civ.city_max_hp(int(pid)), 0.0, 1.0)
		for dx in shifts:
			var at := c + Vector2(dx, 0)
			if view.has_point(at):
				_city_bar(at, frac, zoom)
	# what the selected unit can do
	var su := selected_unit()
	if not su.is_empty() and not reach.is_empty():
		var ends: Dictionary = reach.get("ends", {})
		for q in ends:
			if int(q) == int(su["p"]):
				continue
			var c2: Vector2 = map_data.get_province(int(q))["center"]
			for dx in shifts:
				var at2 := c2 + Vector2(dx, 0)
				if view.has_point(at2):
					_reach_mark(at2, zoom, float(ends[q]) > 0.0)
		# the road to the hovered province
		var pts := PackedVector2Array()
		if hover_pid > 0 and ends.has(hover_pid):
			pts.append(map_data.get_province(int(su["p"]))["center"])
			for q in sim.civ.path_to(reach, hover_pid):
				pts.append(map_data.get_province(int(q))["center"])
		elif not (su["path"] as Array).is_empty():
			pts.append(map_data.get_province(int(su["p"]))["center"])
			for q in su["path"]:
				pts.append(map_data.get_province(int(q))["center"])
		if pts.size() > 1:
			for dx in shifts:
				var sh := PackedVector2Array()
				for p in pts:
					sh.append(p + Vector2(dx, 0))
				draw_polyline(sh, Color(UiTheme.GILT, 0.9), maxf(2.2 / zoom, 0.5), true)
	# the units, back to front so lower ones overlap upper ones
	var list := []
	for u in sim.units:
		var pid := int(u["p"])
		if not seen.is_empty() and not seen.has(pid) and not _friendly(int(u["n"])):
			continue
		list.append(u)
	list.sort_custom(func(a, b): return float(map_data.get_province(int(a["p"]))["center"].y) < float(map_data.get_province(int(b["p"]))["center"].y))
	var spots := []   # [unit, nation, where drawn, province centre]
	for u in list:
		var n := sim.nation(int(u["n"]))
		if n == null:
			continue
		var c4: Vector2 = map_data.get_province(int(u["p"]))["center"]
		var uid := int(u["id"])
		if _slide.has(uid):
			c4 = _slide_pos(uid, c4, Time.get_ticks_msec() / 1000.0)
		if sim.civ.is_naval(u):
			c4 += Vector2(0, 9.0 / zoom)
		for dx in shifts:
			var at4 := c4 + Vector2(dx, 0)
			if view.has_point(at4):
				spots.append([u, n, at4, at4])
	if zoom < GROUP_ZOOM:
		spots = _group(spots, zoom)
	elif zoom < BYSTANDER_ZOOM and sim.player != 0:
		# our own armies and our enemies' stay one token each, as the player
		# moves and counts them; everyone else's stand as armies with a count
		var near := []
		var far := []
		for e in spots:
			var on := int((e[0] as Dictionary)["n"])
			if on == sim.player or sim.diplomacy.at_war_with(sim.player, on):
				near.append(e)
			else:
				far.append(e)
		spots = near + _group(far, zoom, 2.2)   # a province or two apart: one army
	_spread(spots, zoom)
	spots.sort_custom(func(a, b): return (a[2] as Vector2).y < (b[2] as Vector2).y)
	for e in spots:
		if zoom < CHIP_ZOOM:
			_chip(e[2], e[0], e[1], zoom)
		else:
			_token(e[2], e[0], e[1], zoom)
		if e.size() > 4 and int(e[4]) > 1:
			_count_badge(e[2], int(e[4]), zoom)
	if not su.is_empty() and not reach.is_empty():
		for q in reach.get("attack", {}):
			var c3: Vector2 = map_data.get_province(int(q))["center"]
			for dx in shifts:
				var at3 := c3 + Vector2(dx, 0)
				if view.has_point(at3):
					_attack_mark(at3, zoom, int(q) == hover_pid)
	_draw_fx(zoom, view)


## Far out, a realm's units that stand close together are drawn as one token
## (its best unit) with a count, the way a strategy map shows an army: Italy
## with eleven figures was a red smear. The selected unit and units on the
## move are never folded in, so orders and marches stay visible.
func _group(spots: Array, zoom: float, reach := 1.0) -> Array:
	if spots.size() < 2:
		return spots
	var r := GROUP_PX * reach / zoom
	var order := range(spots.size())
	order.sort_custom(func(a, b):
		var ua: Dictionary = spots[a][0]
		var ub: Dictionary = spots[b][0]
		if int(ua.get("lvl", 0)) != int(ub.get("lvl", 0)):
			return int(ua.get("lvl", 0)) > int(ub.get("lvl", 0))
		return float(ua["hp"]) > float(ub["hp"]))
	var grid := {}
	for i in spots.size():
		var c: Vector2 = spots[i][2]
		var key := Vector2i(floori(c.x / r), floori(c.y / r))
		if grid.has(key):
			(grid[key] as Array).append(i)
		else:
			grid[key] = [i]
	var taken := {}
	var out := []
	for i in order:
		if taken.has(i):
			continue
		taken[i] = true
		var u: Dictionary = spots[i][0]
		var lone := selected_ids.has(int(u["id"])) or _slide.has(int(u["id"]))
		var members := [i]
		if not lone:
			var ci: Vector2 = spots[i][2]
			var k0 := Vector2i(floori(ci.x / r), floori(ci.y / r))
			for gx in range(k0.x - 1, k0.x + 2):
				for gy in range(k0.y - 1, k0.y + 2):
					for j in grid.get(Vector2i(gx, gy), []):
						if taken.has(j):
							continue
						var uj: Dictionary = spots[j][0]
						if int(uj["n"]) != int(u["n"]) or selected_ids.has(int(uj["id"])) or _slide.has(int(uj["id"])):
							continue
						if (spots[j][2] as Vector2).distance_to(ci) <= r:
							taken[j] = true
							members.append(j)
		var at := Vector2.ZERO
		for m in members:
			at += spots[m][2]
		at /= float(members.size())
		out.append([u, spots[i][1], at, at, members.size()])
	return out


## The number of units a folded token stands for, on a small medallion.
func _count_badge(at: Vector2, count: int, zoom: float) -> void:
	var off := Vector2(8.0, -9.0) if zoom < CHIP_ZOOM else Vector2(clampf(24.0 * zoom, 30.0, 60.0) * 0.36, -clampf(24.0 * zoom, 30.0, 60.0) * 0.62)
	var c := at + off / zoom
	# drawn at screen size, so the number is crisp at any zoom (a 7-unit font
	# scaled up read as a smudge)
	draw_set_transform(c, 0.0, Vector2.ONE / zoom)
	var rr := 10.0
	draw_circle(Vector2(0.8, 1.2), rr, Color(0, 0, 0, 0.5))
	draw_circle(Vector2.ZERO, rr, UiTheme.GILT)
	draw_circle(Vector2.ZERO, rr - 1.8, UiTheme.WALNUT)
	var fs := 13
	var txt := str(count)
	var tw := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	draw_string(font, Vector2(-tw * 0.5, fs * 0.36), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, UiTheme.IVORY)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## Small provinces (Greece, the Levant) put tokens on top of each other.
## Nudge touching tokens apart a little, never far from their own province.
func _spread(spots: Array, zoom: float) -> void:
	if spots.size() < 2 or spots.size() > 400:
		return
	var px := (clampf(24.0 * zoom, 30.0, 60.0) if zoom >= CHIP_ZOOM else 19.0) / zoom
	var rx := px * 0.8
	var ry := px * (0.95 if zoom >= CHIP_ZOOM else 0.8)
	var reach := px * 0.75
	var cell := maxf(rx, ry)
	for _it in 6:
		# only tokens in the same or a touching grid cell can overlap
		var grid := {}
		for i in spots.size():
			var c: Vector2 = spots[i][2]
			var key := Vector2i(floori(c.x / cell), floori(c.y / cell))
			if grid.has(key):
				(grid[key] as Array).append(i)
			else:
				grid[key] = [i]
		var moved := false
		for i in spots.size():
			var ci: Vector2 = spots[i][2]
			var k0 := Vector2i(floori(ci.x / cell), floori(ci.y / cell))
			for gx in range(k0.x - 1, k0.x + 2):
				for gy in range(k0.y - 1, k0.y + 2):
					var bucket = grid.get(Vector2i(gx, gy))
					if bucket == null:
						continue
					for j in bucket:
						if j <= i:
							continue
						var a: Vector2 = spots[i][2]
						var b: Vector2 = spots[j][2]
						var nx := (b.x - a.x) / rx
						var ny := (b.y - a.y) / ry
						var d2 := nx * nx + ny * ny
						if d2 >= 1.0:
							continue
						var dd := sqrt(d2)
						var dir := Vector2(nx, ny) / dd if dd > 0.001 else Vector2(1.0, 0.0)
						var off := Vector2(dir.x * rx, dir.y * ry) * (1.0 - dd) * 0.5
						spots[i][2] = _tether(a - off, spots[i][3], reach)
						spots[j][2] = _tether(b + off, spots[j][3], reach)
						moved = true
		if not moved:
			break


func _tether(p: Vector2, home: Vector2, reach: float) -> Vector2:
	var v := p - home
	return home + v.limit_length(reach)


## One blow: a streak (a volley arcs, a charge runs straight), a flash where it
## lands, then the damage rising and fading. Our losses red, the foe's gold.
func _draw_fx(zoom: float, view: Rect2) -> void:
	if _fx.is_empty():
		return
	var now := Time.get_ticks_msec() / 1000.0
	var me := sim.player
	for f in _fx:
		var age := fx_freeze if fx_freeze >= 0.0 else now - float(f["t0"])
		if age < 0.0 or age > FX_LIFE:
			continue
		var a: Vector2 = map_data.get_province(int(f["from"]))["center"]
		var b: Vector2 = map_data.get_province(int(f["to"]))["center"]
		if not view.grow(200.0 / zoom).has_point(b):
			continue
		var kind := String(f["kind"])
		var volley := kind == "ranged" or kind == "city_strike"
		var travel := 0.45
		var p := clampf(age / travel, 0.0, 1.0)
		var px := 1.0 / zoom
		if p < 1.0 or age < travel + 0.15:
			var hot := Color(1.0, 0.86, 0.45)
			if volley:
				# a few arrows on an arc
				for j in 3:
					var pj := clampf(p - j * 0.08, 0.0, 1.0)
					var mid := a.lerp(b, pj)
					mid.y -= sin(pj * PI) * a.distance_to(b) * 0.28
					var back := a.lerp(b, maxf(pj - 0.06, 0.0))
					back.y -= sin(maxf(pj - 0.06, 0.0) * PI) * a.distance_to(b) * 0.28
					draw_line(back, mid, Color(hot, 0.9 * (1.0 - p * 0.4)), 2.2 * px, true)
			else:
				var tip := a.lerp(b, p)
				draw_line(a.lerp(b, maxf(p - 0.35, 0.0)), tip, Color(UiTheme.BAD.lightened(0.2), 0.85), 4.0 * px, true)
		if age >= travel:
			var t := age - travel
			# the flash where it lands
			if t < 0.35:
				var r := (10.0 + 26.0 * t / 0.35) * px
				draw_circle(b, r, Color(1.0, 0.9, 0.6, 0.55 * (1.0 - t / 0.35)))
				draw_arc(b, r * 1.2, 0, TAU, 24, Color(1.0, 0.75, 0.3, 0.8 * (1.0 - t / 0.35)), 2.0 * px, true)
			var fade := clampf(1.0 - (t - 0.8) / 0.65, 0.0, 1.0)
			var rise := 34.0 * minf(t / 1.2, 1.0)
			var ours_hit := int(f["dn"]) == me
			_float_text(b, rise, "-%d" % int(round(float(f["dd"]))), UiTheme.BAD if ours_hit else Color("ffd36b"), fade, zoom, 26)
			if bool(f["killed"]):
				_float_text(b, rise + 26.0, "격파", UiTheme.BAD if ours_hit else Color("ffd36b"), fade, zoom, 20)
			if float(f["da"]) >= 0.5:
				var ours_att := int(f["an"]) == me
				_float_text(a, rise * 0.8, "-%d" % int(round(float(f["da"]))), UiTheme.BAD if ours_att else Color("ffd36b"), fade, zoom, 20)


func _float_text(at: Vector2, rise: float, txt: String, col: Color, alpha: float, zoom: float, size: int) -> void:
	if alpha <= 0.0:
		return
	draw_set_transform(at, 0.0, Vector2.ONE / zoom)
	var tw := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var pos := Vector2(-tw * 0.5, -28.0 - rise)
	draw_string_outline(font, pos, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 6, Color(0.05, 0.03, 0.02, 0.9 * alpha))
	draw_string(font, pos, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(col, alpha))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _city_bar(at: Vector2, frac: float, zoom: float) -> void:
	var bw := 34.0 / zoom
	var bh := 5.0 / zoom
	var r := Rect2(at + Vector2(-bw * 0.5, -30.0 / zoom), Vector2(bw, bh))
	draw_rect(r.grow(1.2 / zoom), Color(0.05, 0.04, 0.03, 0.9))
	draw_rect(Rect2(r.position, Vector2(bw * frac, bh)), UiTheme.BAD if frac < 0.5 else Color("e0b14a"))


func _reach_mark(at: Vector2, zoom: float, more: bool) -> void:
	var r := 6.5 / zoom
	draw_circle(at, r, Color(0.06, 0.05, 0.03, 0.55))
	draw_arc(at, r, 0, TAU, 20, UiTheme.GILT if more else UiTheme.GILT_DARK, 1.6 / zoom, true)


func _attack_mark(at: Vector2, zoom: float, hot: bool) -> void:
	var r := (15.0 if hot else 12.0) / zoom
	draw_arc(at, r, 0, TAU, 28, UiTheme.BAD, (3.0 if hot else 2.0) / zoom, true)
	var k := r * 0.45
	draw_line(at + Vector2(-k, -k), at + Vector2(k, k), UiTheme.BAD, 2.0 / zoom, true)
	draw_line(at + Vector2(-k, k), at + Vector2(k, -k), UiTheme.BAD, 2.0 / zoom, true)


func _hp_color(hp: float) -> Color:
	if hp >= 66.0:
		return UiTheme.GOOD
	if hp >= 33.0:
		return Color("e0b14a")
	return UiTheme.BAD


func _chip(at: Vector2, u: Dictionary, n: NationRegistry.Nation, zoom: float) -> void:
	var r := 8.5 / zoom
	var sel := selected_ids.has(int(u["id"]))
	draw_circle(at + Vector2(0.8, 1.2) / zoom, r, Color(0, 0, 0, 0.45))
	var foe := not sel and fog_nation > 0 and sim.diplomacy.at_war_with(fog_nation, int(u["n"]))
	draw_circle(at, r * (1.1 if foe else 1.0), UiTheme.GILT if sel else (UiTheme.BAD if foe else Color(0.07, 0.05, 0.03)))
	draw_circle(at, r * 0.84, n.color)
	var tex := UnitArt.tex(String(sim.military.unit_def(u)["id"]))
	if tex != null:
		var k := r * 1.45 / maxf(tex.get_width(), tex.get_height())
		var sz := Vector2(tex.get_width(), tex.get_height()) * k
		draw_texture_rect(tex, Rect2(at - sz * 0.5, sz), false)
	var hp := float(u["hp"])
	if hp < 100.0:
		draw_arc(at, r * 1.05, -PI * 0.5, -PI * 0.5 + TAU * hp / 100.0, 24, _hp_color(hp), 1.6 / zoom, true)


func _token(at: Vector2, u: Dictionary, n: NationRegistry.Nation, zoom: float) -> void:
	var sel := selected_ids.has(int(u["id"]))
	var d: Dictionary = sim.military.unit_def(u)
	var uid := String(d["id"])
	# a token grows as the map comes closer: about 24 px tall far out, up to 60 px close in
	var px := clampf(24.0 * zoom, 30.0, 60.0)
	var base_r := px * 0.36 / zoom
	# the round stand in the nation colour
	var foot := at + Vector2(0, 4.0 / zoom)
	_ellipse(foot + Vector2(1.0, 1.5) / zoom, base_r * 1.08, base_r * 0.5, Color(0, 0, 0, 0.45))
	var foe := not sel and fog_nation > 0 and sim.diplomacy.at_war_with(fog_nation, int(u["n"]))
	var rim := UiTheme.GILT if sel else (UiTheme.BAD if foe else Color(0.07, 0.05, 0.03))
	_ellipse(foot, base_r * (1.12 if foe else 1.05), base_r * (0.53 if foe else 0.48), rim)
	_ellipse(foot, base_r * 0.92, base_r * 0.40, n.color)
	_ellipse(foot + Vector2(0, -base_r * 0.06), base_r * 0.70, base_r * 0.24, n.color.lightened(0.18))
	# the figure stands on it
	var tex := UnitArt.tex(uid)
	var h := px / zoom * float(ART_SCALE.get(uid, 1.0))
	if tex != null:
		var k := h / float(tex.get_height())
		var sz := Vector2(tex.get_width(), tex.get_height()) * k
		var maxw := base_r * 3.2
		if sz.x > maxw:
			sz *= maxw / sz.x
		var spent := float(u.get("mv", 0.0)) <= 0.0 and int(u["n"]) == fog_nation
		draw_texture_rect(tex, Rect2(foot - Vector2(sz.x * 0.5, sz.y * 0.94), sz), false,
			Color(0.78, 0.76, 0.72) if spent else Color.WHITE)
	# the banner: health bar and rank
	var bw := px * 0.75 / zoom
	var bh := maxf(4.0, px * 0.11) / zoom
	var bp := foot + Vector2(-bw * 0.5, base_r * 0.62)
	draw_rect(Rect2(bp, Vector2(bw, bh)).grow(1.1 / zoom), Color(0.06, 0.045, 0.03, 0.92))
	var hp := float(u["hp"])
	draw_rect(Rect2(bp, Vector2(bw * clampf(hp / 100.0, 0.0, 1.0), bh)), _hp_color(hp))
	var lvl := int(u.get("lvl", 0))
	for i in lvl:
		var sp := bp + Vector2(bw + (3.2 + i * 4.4) / zoom, bh * 0.5)
		draw_circle(sp, 1.8 / zoom, UiTheme.GILT)
	if int(u["n"]) == fog_nation and sim.civ.promo_left(u) > 0:
		# a rank to spend: a green chevron above the figure
		var top := foot - Vector2(0, h * 0.98 + 6.0 / zoom)
		var cw := 7.0 / zoom
		var chev := PackedVector2Array([top + Vector2(-cw, cw * 0.6), top + Vector2(0, -cw * 0.4), top + Vector2(cw, cw * 0.6),
			top + Vector2(cw, cw * 1.3), top + Vector2(0, cw * 0.3), top + Vector2(-cw, cw * 1.3)])
		draw_colored_polygon(chev, UiTheme.GOOD)
		draw_polyline(chev + PackedVector2Array([chev[0]]), Color(0.05, 0.04, 0.02), 1.2 / zoom, true)
	if int(u.get("dug", 0)) > 0 and not sim.civ.is_naval(u):
		# fortified: a small palisade mark at the left of the bar
		var fp := bp + Vector2(-4.0 / zoom, bh * 0.5)
		draw_rect(Rect2(fp - Vector2(2.2, 2.2) / zoom, Vector2(4.4, 4.4) / zoom), UiTheme.IVORY_DIM)


func _ellipse(c: Vector2, rx: float, ry: float, col: Color) -> void:
	var pts := PackedVector2Array()
	for i in 24:
		var a := TAU * i / 24.0
		pts.append(c + Vector2(cos(a) * rx, sin(a) * ry))
	draw_colored_polygon(pts, col)
