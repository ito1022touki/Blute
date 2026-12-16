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
## Blows being played out on the map. Each one is a little scene of about a
## second: the attacker lunges (or a volley arcs over), the blow lands with a
## flash, a jolt and a short hold, the health bar drains, a beaten unit falls.
var _fx := []
var _hits_seen := 0
var _fx_next := 0.0
var fx_freeze := -1.0           ## screenshots: show the first blow at this age (seconds)
const FX_LIFE := 2.4            ## the last trace, a fallen unit's mark, is gone by then
const MELEE_IMPACT := 0.20      ## a lunge lands
const VOLLEY_IMPACT := 0.40     ## arrows come down
const HIT_STOP := 0.08          ## both sides hold still for a beat as the blow lands
const MOUNTED := ["chariot", "cavalry", "light_cav", "horse_archer", "elephant"]
## what the blows do to the units this frame
var _a_off := {}      # unit id -> offset on the map
var _a_flash := {}    # unit id -> 0..1, a white flash fading to red
var _a_hp := {}       # unit id -> [health shown, health a moment ago]
var _a_city := {}     # province -> [walls shown, walls a moment ago] as fractions
var _a_fall := {}     # unit id -> 0..1, how far a beaten unit has fallen
var _face := {}       # unit id -> 1 as drawn (facing left) or -1 mirrored
var _puffs := []      # [where, when, size]: dust kicked up by feet and blows
var _arrive := {}     # unit id -> when it arrived (a small settling bounce)
var _step_seen := {}  # unit id -> footfalls counted on this walk
var _cam_tw: Tween


func setup(s: Simulation, data: MapData) -> void:
	sim = s
	map_data = data
	font = UiTheme.bold if UiTheme.bold != null else ThemeDB.fallback_font
	sim.units_changed.connect(_on_units_changed)
	sim.civ.log_walks = true


const NEUTRAL_ZOOM := 1.4      ## below this zoom an exiled player sees only armies at war with it or friendly


var _q := 0     ## Prof timer for the benchmark


var preview_path := []      ## provinces the picked divisions would march through (mouse over the end)
var preview_fight := false  ## the end of that march is a fight
var preview_sea := {}       ## index in preview_path -> [days, lifted]: that leg crosses the sea


func _draw_preview(zoom: float) -> void:
	if preview_path.size() < 2:
		return
	var col := Color(0.91, 0.28, 0.24, 0.9) if preview_fight else Color(0.98, 0.9, 0.6, 0.9)
	var w := float(map_data.width)
	var pts := []
	for q in preview_path:
		pts.append(map_data.get_province(int(q))["center"])
	for i in range(1, pts.size()):
		var a: Vector2 = pts[i - 1]
		var b: Vector2 = pts[i]
		if absf(b.x - a.x) > w * 0.5:
			continue
		if preview_sea.has(i):
			var land_at := int(preview_path[i])
			var me := sim.player if sim.player != 0 else fog_nation
			_draw_sea_leg(a, b, preview_sea[i], zoom, me > 0 and sim.controller[land_at] != me and not sim.diplomacy.allied(me, sim.controller[land_at]))
			continue
		draw_dashed_line(a, b, Color(0, 0, 0, 0.5), 5.0 / zoom, 12.0 / zoom, true)
		draw_dashed_line(a, b, col, 3.0 / zoom, 12.0 / zoom, true)
	var end: Vector2 = pts[-1]
	draw_arc(end, 11.0 / zoom, 0.0, TAU, 24, Color(0, 0, 0, 0.5), 5.0 / zoom, true)
	draw_arc(end, 11.0 / zoom, 0.0, TAU, 24, col, 3.0 / zoom, true)
	if preview_fight:
		var k := 6.0 / zoom
		draw_line(end + Vector2(-k, -k), end + Vector2(k, k), col, 2.5 / zoom, true)
		draw_line(end + Vector2(k, -k), end + Vector2(-k, k), col, 2.5 / zoom, true)


## A sea crossing in the march preview: a dotted line, a small boat and the days.
func _draw_sea_leg(a: Vector2, b: Vector2, leg: Array, zoom: float, landing := false) -> void:
	var sea := Color(0.55, 0.82, 1.0, 0.95)
	var mid := (a + b) * 0.5
	var pts: PackedVector2Array = leg[2] if leg.size() > 2 else PackedVector2Array([a, b])
	var total := 0.0
	for j in range(1, pts.size()):
		total += pts[j - 1].distance_to(pts[j])
	var run := 0.0
	for j in range(1, pts.size()):
		var d := pts[j - 1].distance_to(pts[j])
		draw_dashed_line(pts[j - 1], pts[j], Color(0, 0, 0, 0.5), 4.0 / zoom, 4.0 / zoom, true)
		draw_dashed_line(pts[j - 1], pts[j], sea, 2.5 / zoom, 4.0 / zoom, true)
		if run <= total * 0.5 and run + d >= total * 0.5 and d > 0.0:
			mid = pts[j - 1].lerp(pts[j], (total * 0.5 - run) / d)
		run += d
	var k := 1.5 / zoom
	var hull := PackedVector2Array([mid + Vector2(-9, 1) * k, mid + Vector2(9, 1) * k, mid + Vector2(6, 6) * k, mid + Vector2(-6, 6) * k])
	var sail := PackedVector2Array([mid + Vector2(-1, -11) * k, mid + Vector2(-1, 0) * k, mid + Vector2(7, 0) * k])
	draw_circle(mid + Vector2(0, -2) * k, 13.0 * k, Color(0.05, 0.1, 0.18, 0.75))
	draw_colored_polygon(hull, Color(0.62, 0.42, 0.24))
	draw_line(mid + Vector2(-1, -11) * k, mid + Vector2(-1, 1) * k, Color(0.3, 0.2, 0.1), 1.5 * k)
	draw_colored_polygon(sail, Color(0.95, 0.93, 0.85))
	var lifted: bool = leg[1]
	var danger: bool = leg.size() > 3 and bool(leg[3])
	var txt := "%d일%s" % [roundi(float(leg[0])), " · 적 함대가 막습니다 ▼" if danger else ("" if lifted else " (배 없음)")]
	if landing:
		txt += " · 상륙: 첫 전투 불리 ▼"
	var fs := 15
	var at := mid + Vector2(-font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x * 0.5 / 1.5, -17) * k
	draw_set_transform(at, 0.0, Vector2(k, k) / 1.5)
	draw_string_outline(font, Vector2.ZERO, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 4, Color(0, 0, 0, 0.85))
	draw_string(font, Vector2.ZERO, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1.0, 0.4, 0.35) if danger else (sea if lifted and not landing else Color(1.0, 0.75, 0.45)))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## Where each mark was drawn last, for clicks: [rect in map texels, unit ids, nation].
var hits := []


## The unit ids a drawn mark stands for: itself, or everyone folded into it.
func _ids(e: Array) -> Array:
	if e.size() > 5:
		return e[5]
	return [int((e[0] as Dictionary)["id"])]


func _hit(e: Array, screen_rect: Rect2, zoom: float) -> void:
	var at: Vector2 = e[2]
	hits.append([Rect2(at + screen_rect.position / zoom, screen_rect.size / zoom), _ids(e), int((e[0] as Dictionary)["n"])])


## The units of a mark under a map point (the one drawn on top), or [] if none.
## With mine_first, a mark of nation `nid` wins over others that overlap it.
func hit_ids(world: Vector2, nid := 0) -> Array:
	var other := []
	for i in range(hits.size() - 1, -1, -1):
		var h: Array = hits[i]
		if (h[0] as Rect2).has_point(world):
			if nid == 0 or int(h[2]) == nid:
				return h[1]
			if other.is_empty():
				other = h[1]
	return other if nid == 0 else []


func _draw() -> void:
	hits.clear()
	var _pt := Prof.t()
	_draw_body()
	_draw_hover_mark()
	Prof.add("unit draw", _pt)


func _draw_body() -> void:
	if sim == null or sim.era_rule("war_mode") != "units":
		return
	if sim.realtime:
		_draw_rt()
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
	var _pt := Prof.t()
	_process_body(_d)
	Prof.add("unit process", _pt)


func _process_body(_d: float) -> void:
	var real := Time.get_ticks_msec() / 1000.0
	var now := _now()
	var busy := false
	if not _slide.is_empty():
		busy = true
		for id in _slide.keys():
			if slide_freeze < 0.0 and fx_freeze < 0.0 and real > _walk_end(id):
				_arrive[id] = _walk_end(id)
				_slide.erase(id)
				_step_seen.erase(id)
			else:
				_footfall(int(id), now)
	if not _arrive.is_empty():
		busy = true
		for id in _arrive.keys():
			if real - float(_arrive[id]) > 0.3:
				_arrive.erase(id)
	if not _puffs.is_empty():
		busy = true
		if fx_freeze < 0.0 and slide_freeze < 0.0:
			_puffs = _puffs.filter(func(pf): return real - float(pf[1]) < 0.6)
	if not _fx.is_empty():
		busy = true
		if fx_freeze < 0.0:
			_fx_sounds(now)
			_fx = _fx.filter(func(f): return _age(f, now) < FX_LIFE)
	_shake_camera(now)
	if busy:
		queue_redraw()
	# keep banner size steady while zooming
	var z := get_viewport().get_canvas_transform().get_scale().x
	if absf(z - float(get_meta("z", 0.0))) > 0.001:
		set_meta("z", z)
		queue_redraw()


## Seconds until the blows and marches now playing have landed, so a big moment
## can wait for the stroke that caused it.
func busy_for() -> float:
	var real := Time.get_ticks_msec() / 1000.0
	var end := real
	for f in _fx:
		end = maxf(end, float(f["t0"]) + (_impact(f) + 0.55) / maxf(0.1, float(f.get("spd", 1.0))))
	for id in _slide.keys():
		end = maxf(end, _walk_end(id))
	return end - real


## The clock the map is drawn by. A screenshot holds the first blow at one age.
func _now() -> float:
	if fx_freeze >= 0.0 and not _fx.is_empty():
		var f: Dictionary = _fx[0]
		return float(f["t0"]) + fx_freeze / float(f["spd"])
	return Time.get_ticks_msec() / 1000.0


func _age(f: Dictionary, now: float) -> float:
	return (now - float(f["t0"])) * float(f["spd"])


func _volley(f: Dictionary) -> bool:
	var k := String(f["kind"])
	return k == "ranged" or k == "city_strike"


func _impact(f: Dictionary) -> float:
	return VOLLEY_IMPACT if _volley(f) else MELEE_IMPACT


## How fast blows and marches play: the player's own always in full; the
## computer's as the settings say (in full, quicker, or not at all unless they
## strike us). 0 means do not show it.
func _pace(actor: int, target := 0) -> float:
	var me := sim.player
	if me != 0 and actor == me:
		return 1.0
	match DisplayPrefs.battle_fx():
		0:
			return 1.0
		1:
			return 1.7
	return 2.0 if me != 0 and target == me else 0.0


# ================================================================== one unit to a province

## The unit the player has picked (the first selected id), or {}.
func selected_unit() -> Dictionary:
	for uid in selected_ids:
		var u := sim.military.find_unit(int(uid))
		if not u.is_empty():
			return u
	return {}


func _on_units_changed() -> void:
	_note_moves()
	pull_hits()
	if sim.civ.on():
		refresh_reach()
	else:
		queue_redraw()


## Units walk from province to province along the way they went, a step at a
## time, instead of jumping there. Horsemen trot quicker; a long march is
## hurried so no walk takes more than about a second.
var _last_pid := {}    # unit id -> province it was drawn in
var _slide := {}       # unit id -> legs: [from, to, start, seconds]
var slide_freeze := -1.0   ## screenshots: hold every walk at this fraction
var _snd_at := 0.0
var _march_at := 0.0
const SLIDE_MAX := 320.0   ## map px; a longer leg (a landing, a load) just appears
const STEP_SECS := 0.25    ## one province on foot
const TROT_SECS := 0.18    ## one province on horseback
const WALK_CAP := 1.0      ## a whole march, at most


## A new game or a loaded one: nothing has walked anywhere yet.
func forget_moves() -> void:
	_slide.clear()
	_last_pid.clear()
	_arrive.clear()
	_puffs.clear()
	_step_seen.clear()
	if sim != null:
		sim.civ.log_walks = true
		sim.civ.walks.clear()
	for u in sim.units if sim != null else []:
		_last_pid[int(u["id"])] = int(u["p"])


func _mounted(u: Dictionary) -> bool:
	return MOUNTED.has(String(sim.military.unit_def(u)["id"]))


func _note_moves() -> void:
	if sim == null or not sim.civ.on():
		return
	var now := Time.get_ticks_msec() / 1000.0
	var walks: Dictionary = sim.civ.walks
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
		var pace := _pace(int(u["n"]))
		if pace <= 0.0:
			_slide.erase(id)
			continue
		var chain: Array = walks.get(id, [])
		if chain.size() < 2 or chain.size() > 14 or int(chain[0]) != q or int(chain[-1]) != p:
			chain = [q, p]
		var pts := []
		if sim.civ.is_naval(u) and sim.sea_routes.loaded:
			pts = _ship_lane(chain)
		else:
			for pid in chain:
				pts.append(map_data.get_province(int(pid))["center"])
		var far := false
		for i in range(1, pts.size()):
			if (pts[i - 1] as Vector2).distance_to(pts[i]) > SLIDE_MAX:
				far = true
		if far:
			_slide.erase(id)
			continue
		if _slide.has(id):   # still walking: start from where it stands now
			pts[0] = _slide_pos(id, now)
		var n := pts.size() - 1
		var per := minf(TROT_SECS if _mounted(u) else STEP_SECS, WALK_CAP / n) / pace
		var legs := []
		var t := now
		for i in n:
			if (pts[i] as Vector2).distance_to(pts[i + 1]) < 0.5:
				continue
			legs.append([pts[i], pts[i + 1], t, per])
			t += per
		if legs.is_empty():
			continue
		_slide[id] = legs
		_step_seen[id] = 0
		_turn_to(id, (legs[0][1] as Vector2) - (legs[0][0] as Vector2))
		if sim.player != 0 and int(u["n"]) == sim.player:
			if not sim.civ.is_naval(u) and now - _march_at > 0.3:
				_march_at = now
				Sfx.play("hooves" if _mounted(u) else "march", -6.0)
			_follow(pts[-1], t - now)
	walks.clear()
	_last_pid = seen


## Figures face left as painted; walking or striking to the right mirrors them.
func _turn_to(id: int, dir: Vector2) -> void:
	if absf(dir.x) > 0.5:
		_face[id] = -1.0 if dir.x > 0.0 else 1.0


## The player's unit marches out of sight: the camera drifts after it.
func _follow(dest: Vector2, secs: float) -> void:
	var cam := get_viewport().get_camera_2d()
	if cam == null or slide_freeze >= 0.0 or fx_freeze >= 0.0:
		return
	var z := cam.zoom.x
	var inner := _view_rect().grow(-60.0 - 140.0 / z)
	if inner.size.x <= 0.0 or inner.size.y <= 0.0 or inner.has_point(dest):
		return
	var inside := Vector2(clampf(dest.x, inner.position.x, inner.end.x), clampf(dest.y, inner.position.y, inner.end.y))
	if _cam_tw != null and _cam_tw.is_valid():
		_cam_tw.kill()
	_cam_tw = create_tween()
	_cam_tw.tween_property(cam, "position", cam.position + (dest - inside), clampf(secs, 0.3, 0.9)) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	if cam.has_method("clamp_view"):
		_cam_tw.tween_callback(Callable(cam, "clamp_view"))


func _walk_end(id) -> float:
	var legs: Array = _slide[id]
	var last: Array = legs[-1]
	return float(last[2]) + float(last[3])


## Where a walking unit stands now. A march starts gently and settles at the
## end; the provinces in between are passed at an even pace.
## A sailing ship's road ahead by the water lanes, from where it is drawn now.
func _ship_ahead(u: Dictionary, start: Vector2) -> PackedVector2Array:
	var out := PackedVector2Array([start])
	var path: Array = u["path"]
	var lane: Array = _ship_lane([int(u["p"])] + path)
	if lane.size() < 2:
		return out
	# skip the lane points the ship has already passed on its current leg
	var first: PackedVector2Array = sim.sea_routes.route(int(u["p"]), int(path[0]))
	var skip := 1
	if first.size() >= 2 and int(u.get("legto", -1)) == int(path[0]):
		var t := clampf(float(u.get("leg", 0.0)) / maxf(float(u.get("legn", 1.0)), 0.1), 0.0, 1.0)
		var total := 0.0
		for i in first.size() - 1:
			total += first[i].distance_to(first[i + 1])
		var run := 0.0
		for i in first.size() - 1:
			run += first[i].distance_to(first[i + 1])
			if run / maxf(total, 0.001) <= t:
				skip = i + 2
	var shift := Vector2(roundf((start.x - (lane[0] as Vector2).x) / float(map_data.width)) * float(map_data.width), 0.0)
	for i in range(skip, lane.size()):
		out.append((lane[i] as Vector2) + shift)
	return out


## Points a ship sails through along a chain of provinces: harbor to harbor by the water lanes.
func _ship_lane(chain: Array) -> Array:
	var pts := [sim.sea_routes.harbor(int(chain[0]), map_data.get_province(int(chain[0]))["center"])]
	for i in range(1, chain.size()):
		var a := int(chain[i - 1])
		var b := int(chain[i])
		var lane: PackedVector2Array = sim.sea_routes.route(a, b)
		var hb: Vector2 = sim.sea_routes.harbor(b, map_data.get_province(b)["center"])
		if lane.size() >= 2:
			var shift: Vector2 = (pts[-1] as Vector2) - lane[0]   # keep the chain continuous across the map edge
			for j in range(1, lane.size()):
				pts.append(lane[j] + shift)
		else:
			pts.append(hb)
	return pts


func _slide_pos(id, now: float) -> Vector2:
	var legs: Array = _slide[id]
	if slide_freeze >= 0.0:
		var a0 := float(legs[0][2])
		now = a0 + slide_freeze * (_walk_end(id) - a0)
	var n := legs.size()
	for i in n:
		var leg: Array = legs[i]
		var t0 := float(leg[2])
		var d := float(leg[3])
		if now < t0:
			return leg[0]
		if now < t0 + d:
			var k := (now - t0) / d
			if n == 1:
				k = k * k * (3.0 - 2.0 * k)
			elif i == 0:
				k = 0.5 * k * k + 0.5 * k
			elif i == n - 1:
				var r := 1.0 - k
				k = 1.0 - (0.5 * r * r + 0.5 * r)
			return (leg[0] as Vector2).lerp(leg[1], k)
	return legs[-1][1]


## The little up-and-down of feet on the march, or the settle after it, in screen px.
func _bob(id: int, now: float) -> float:
	if _slide.has(id):
		var legs: Array = _slide[id]
		if slide_freeze >= 0.0:
			var a0 := float(legs[0][2])
			now = a0 + slide_freeze * (_walk_end(id) - a0)
		for leg in legs:
			var t0 := float(leg[2])
			var d := float(leg[3])
			if now >= t0 and now < t0 + d:
				return -absf(sin((now - t0) / d * PI * 2.0)) * 4.0
		return 0.0
	if _arrive.has(id):
		var k := clampf((now - float(_arrive[id])) / 0.22, 0.0, 1.0)
		return -sin(k * PI) * 3.0 * (1.0 - k)
	return 0.0


## Feet strike the ground twice a province: a puff of dust each time.
func _footfall(id: int, now: float) -> void:
	if not _slide.has(id) or _puffs.size() > 140:
		return
	var legs: Array = _slide[id]
	var steps := 0
	for leg in legs:
		var t0 := float(leg[2])
		var d := float(leg[3])
		if now < t0:
			break
		steps += 2 if now >= t0 + d else int((now - t0) / d * 2.0)
	if steps > int(_step_seen.get(id, 0)):
		_step_seen[id] = steps
		var u := sim.military.find_unit(id)
		if u.is_empty() or sim.civ.is_naval(u):
			return
		_puffs.append([_slide_pos(id, now) + Vector2(randf_range(-3.0, 3.0), 2.0), now, 1.0 if _mounted(u) else 0.7])


## New blows the player can see start their little show; the computer's blows of
## one turn follow each other a moment apart, at most a few seconds in all.
func pull_hits() -> void:
	if sim == null or not sim.civ.on():
		return
	var total := sim.civ.hit_base + sim.civ.hits.size()
	if _hits_seen < sim.civ.hit_base or _hits_seen > total:
		_hits_seen = sim.civ.hit_base
	var now := Time.get_ticks_msec() / 1000.0
	var me := sim.player
	for i in range(_hits_seen - sim.civ.hit_base, sim.civ.hits.size()):
		var h: Dictionary = sim.civ.hits[i]
		if fog_nation != 0 and not (is_seen(int(h["to"])) or is_seen(int(h["from"]))):
			continue
		if _fx.size() >= 40:
			break
		var pace := _pace(int(h.get("an", 0)), int(h.get("dn", 0)))
		if pace <= 0.0:
			continue
		var f := h.duplicate()
		var t0 := clampf(_fx_next, now, now + 3.0)
		var aid := int(f.get("aid", -1))
		var adv := false
		if aid >= 0 and _slide.has(aid):
			var legs: Array = _slide[aid]
			var b: Vector2 = map_data.get_province(int(f["to"]))["center"]
			var last: Array = legs[-1]
			adv = bool(f["killed"]) and (last[1] as Vector2).distance_to(b) < 0.5
			# a unit that walked up to strike gets there first
			var before := legs.slice(0, legs.size() - 1) if adv else legs
			if not before.is_empty():
				var lb: Array = before[-1]
				t0 = maxf(t0, float(lb[2]) + float(lb[3]))
		f["t0"] = t0
		f["spd"] = pace
		f["s0"] = false
		f["s1"] = false
		f["s2"] = false
		var near := me != 0 and (int(f["an"]) == me or int(f["dn"]) == me)
		f["near"] = near
		f["big"] = (6.0 if bool(f["killed"]) or bool(f["died"]) else (4.0 if float(f["dd"]) >= 30.0 else 0.0)) if near else 0.0
		if adv:
			# the winner steps into the empty province once the blow has landed
			var legs2: Array = _slide[aid]
			var last2: Array = legs2[-1]
			last2[2] = t0 + (_impact(f) + HIT_STOP + 0.42) / pace
		var a: Vector2 = map_data.get_province(int(f["from"]))["center"]
		var b2: Vector2 = map_data.get_province(int(f["to"]))["center"]
		if aid >= 0:
			_turn_to(aid, b2 - a)
		if int(f.get("did", -1)) >= 0:
			_turn_to(int(f["did"]), a - b2)
		_fx_next = t0 + 0.16 / pace
		_fx.append(f)
	_hits_seen = total
	if not _fx.is_empty():
		queue_redraw()


func _fx_sounds(now: float) -> void:
	for f in _fx:
		var age := _age(f, now)
		if age < 0.0:
			continue
		var db := 0.0 if bool(f["near"]) else -8.0
		var who := String(f.get("aut", ""))
		if not bool(f["s0"]):
			f["s0"] = true
			if _volley(f) and who != "siege" and who != "trireme":
				Sfx.play("arrows", db - 4.0)
			elif MOUNTED.has(who) and not _volley(f):
				Sfx.play("hooves", db - 3.0)
		if not bool(f["s1"]) and age >= _impact(f):
			f["s1"] = true
			if bool(f["near"]) or now - _snd_at > 0.12:
				_snd_at = now
				var snd: String = "thud" if _volley(f) else ["clash1", "clash2", "clash3"][int(now * 10.0) % 3]
				if who == "siege" or who == "trireme" or String(f["kind"]) == "city":
					snd = "crash"
				Sfx.play(snd, db)
		if not bool(f["s2"]) and age >= _impact(f) + 0.3 and (bool(f["killed"]) or bool(f["died"])):
			f["s2"] = true
			Sfx.play("fall", db - 1.0)


## A heavy blow or a kill that touches the player shakes the view a little.
func _shake_camera(now: float) -> void:
	var cam := get_viewport().get_camera_2d()
	if cam == null:
		return
	var amp := 0.0
	if fx_freeze < 0.0:
		for f in _fx:
			if float(f["big"]) <= 0.0:
				continue
			var t := _age(f, now) - _impact(f)
			if t >= 0.0 and t < 0.26:
				amp = maxf(amp, float(f["big"]) * (1.0 - t / 0.26))
	if amp <= 0.0:
		if cam.offset != Vector2.ZERO:
			cam.offset = Vector2.ZERO
		return
	cam.offset = Vector2(sin(now * 91.0), cos(now * 77.0)) * amp / cam.zoom.x


## What every blow does to the units it touches at this moment: offsets for the
## lunge and the jolt, flashes, health bars draining, the fall of the beaten.
func _blow_states(now: float, zoom: float) -> void:
	_a_off.clear()
	_a_flash.clear()
	_a_hp.clear()
	_a_city.clear()
	_a_fall.clear()
	for f in _fx:
		var age := _age(f, now)
		var a: Vector2 = map_data.get_province(int(f["from"]))["center"]
		var b: Vector2 = map_data.get_province(int(f["to"]))["center"]
		var dir := (b - a).normalized() if a.distance_to(b) > 0.5 else Vector2.RIGHT
		var imp := _impact(f)
		var t := age - imp
		var aid := int(f.get("aid", -1))
		var did := int(f.get("did", -1))
		# the attacker
		if aid >= 0 and age >= 0.0:
			var off := Vector2.ZERO
			if _volley(f):
				if age < 0.14:
					off = -dir * 4.0 * sin(age / 0.14 * PI)
			else:
				var lunge := minf(a.distance_to(b) * zoom * 0.55, 58.0)
				if age < imp:
					var k := age / imp
					off = -dir * 5.0 * (k / 0.3) if k < 0.3 else dir * lerpf(-5.0, lunge, pow((k - 0.3) / 0.7, 2.0))
				elif t < HIT_STOP:
					off = dir * lunge
				elif t < HIT_STOP + 0.26:
					var r := (t - HIT_STOP) / 0.26
					off = dir * lunge * (1.0 - (1.0 - pow(1.0 - r, 3.0)))
			_a_off[aid] = (_a_off.get(aid, Vector2.ZERO) as Vector2) + off / zoom
			var da := float(f.get("da", 0.0))
			if da > 0.0 and f.has("ah0"):
				_a_hp[aid] = _drain(float(f["ah0"]), maxf(0.0, float(f["ah0"]) - da), t)
				if t >= 0.0:
					_a_flash[aid] = maxf(float(_a_flash.get(aid, 0.0)), 0.6 * _flash_k(t))
			if bool(f["died"]) and t > 0.32:
				_a_fall[aid] = clampf((t - 0.32) / 0.4, 0.0, 1.0)
		# the one struck
		if did >= 0:
			var h0 := float(f.get("dh0", 100.0))
			_a_hp[did] = _drain(h0, maxf(0.0, h0 - float(f["dd"])), t)
			if t >= 0.0:
				_a_flash[did] = maxf(float(_a_flash.get(did, 0.0)), _flash_k(t))
				if t < 0.36:
					var fade := 1.0 - t / 0.36
					var push := sin(minf(t / 0.06, 1.0) * PI * 0.5) * 8.0 * fade
					var jit := sin(t * 95.0) * 2.5 * fade
					_a_off[did] = (_a_off.get(did, Vector2.ZERO) as Vector2) + (dir * push + dir.orthogonal() * jit) / zoom
			if bool(f["killed"]) and t > 0.32:
				_a_fall[did] = clampf((t - 0.32) / 0.4, 0.0, 1.0)
		elif String(f["kind"]) == "city" or (String(f["kind"]) == "ranged" and did < 0):
			var mx := maxf(1.0, float(f.get("dmax", 100.0)))
			var c0 := float(f.get("dh0", 0.0))
			var sh := _drain(c0, maxf(0.0, c0 - float(f["dd"])), t)
			_a_city[int(f["to"])] = [float(sh[0]) / mx, float(sh[1]) / mx]


## A health bar after a blow: the bar drops fast, the part just lost stays
## behind it in red for a moment and then runs out.
func _drain(h0: float, h1: float, t: float) -> Array:
	if t < HIT_STOP:
		return [h0, h0]
	var k := clampf((t - HIT_STOP) / 0.22, 0.0, 1.0)
	k = 1.0 - pow(1.0 - k, 2.0)
	var g := clampf((t - 0.45) / 0.3, 0.0, 1.0)
	return [lerpf(h0, h1, k), lerpf(h0, h1, g)]


func _flash_k(t: float) -> float:
	if t < HIT_STOP:
		return 1.0
	return clampf(1.0 - (t - HIT_STOP) / 0.18, 0.0, 1.0)


func refresh_reach() -> void:
	var u := selected_unit()
	reach = {} if u.is_empty() or int(u["n"]) != fog_nation and fog_nation != 0 else sim.civ.reachable(u)
	queue_redraw()


const CHIP_ZOOM := 0.75          ## below this zoom a unit is a round chip in the nation colour
const GROUP_ZOOM := 1.2          ## below this zoom a realm's nearby units fold into one token with a count
const LOST := Color(1.0, 0.32, 0.26)   ## the part of a health bar a blow has just taken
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
	var now := _now()
	_blow_states(now, zoom)
	var w := float(map_data.width)
	var shifts := []
	for dx in [-w, 0.0, w]:
		shifts.append(dx)
	# damaged city walls
	var walls := sim.civ.city_hp.keys()
	for pid in _a_city:
		if not walls.has(pid):
			walls.append(pid)
	for pid in walls:
		if not seen.is_empty() and not seen.has(int(pid)):
			continue
		var c: Vector2 = map_data.get_province(int(pid))["center"]
		var frac := clampf(float(sim.civ.city_hp.get(pid, sim.civ.city_max_hp(int(pid)))) / sim.civ.city_max_hp(int(pid)), 0.0, 1.0)
		var was := frac
		if _a_city.has(pid):
			frac = clampf(float(_a_city[pid][0]), 0.0, 1.0)
			was = clampf(float(_a_city[pid][1]), 0.0, 1.0)
		for dx in shifts:
			var at := c + Vector2(dx, 0)
			if view.has_point(at):
				_city_bar(at, frac, zoom, was)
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
		# the road to the hovered province, dotted, with the moves left at each
		# step; an order for later turns shows where each turn ends
		var pts := PackedVector2Array()
		var tags := []
		if hover_pid > 0 and ends.has(hover_pid):
			pts.append(map_data.get_province(int(su["p"]))["center"])
			tags.append("")
			for q in sim.civ.path_to(reach, hover_pid):
				pts.append(map_data.get_province(int(q))["center"])
				tags.append(str(int(round(float(ends.get(q, 0.0))))))
		elif not (su["path"] as Array).is_empty():
			pts.append(map_data.get_province(int(su["p"]))["center"])
			tags.append("")
			var per := maxi(1, int(sim.civ.max_mp(su)))
			var k := 0
			for q in su["path"]:
				k += 1
				pts.append(map_data.get_province(int(q))["center"])
				tags.append(("%d턴" % ceili(float(k) / per)) if k % per == 0 or k == (su["path"] as Array).size() else "")
		if pts.size() > 1:
			for dx in shifts:
				var sh := PackedVector2Array()
				for p in pts:
					sh.append(p + Vector2(dx, 0))
				_dotted(sh, zoom, now)
				for i in range(1, sh.size()):
					if view.has_point(sh[i]):
						_step_tag(sh[i], String(tags[i]), zoom, i == sh.size() - 1)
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
		var ship := sim.civ.is_naval(u)
		if ship and sim.sea_routes.loaded:
			c4 = sim.sea_routes.harbor(int(u["p"]), c4)   # ships ride at their harbor, on the water
		if _slide.has(uid):
			c4 = _slide_pos(uid, now)
		if ship and not sim.sea_routes.loaded:
			c4 += Vector2(0, 9.0 / zoom)
		c4 += _a_off.get(uid, Vector2.ZERO) as Vector2
		c4.y += _bob(uid, now) / zoom
		for dx in shifts:
			var at4 := c4 + Vector2(dx, 0)
			if view.has_point(at4):
				spots.append([u, n, at4, at4])
	# units beaten in a blow still being played: they stand until they fall
	for g in _ghosts(now):
		var gn := sim.nation(int(g["n"]))
		if gn == null:
			continue
		var gc: Vector2 = map_data.get_province(int(g["p"]))["center"] + (_a_off.get(int(g["id"]), Vector2.ZERO) as Vector2)
		for dx in shifts:
			var at5 := gc + Vector2(dx, 0)
			if view.has_point(at5):
				spots.append([g, gn, at5, at5])
	Prof.add("ud: spots", _q)
	_q = Prof.t()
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
		spots = _stack(near) + _group(far, zoom, 2.2)   # a province or two apart: one army
	_spread(spots, zoom)
	spots.sort_custom(func(a, b): return (a[2] as Vector2).y < (b[2] as Vector2).y)
	_draw_ground(zoom, view, now)
	for e in spots:
		var fall := float(_a_fall.get(int((e[0] as Dictionary)["id"]), 0.0))
		if fall > 0.0:
			_fallen(e[2], e[0], e[1], zoom, fall)
		elif zoom < CHIP_ZOOM:
			_chip(e[2], e[0], e[1], zoom)
			_hit(e, Rect2(-14, -14, 28, 28), zoom)
		else:
			_token(e[2], e[0], e[1], zoom)
			var tpx := clampf(24.0 * zoom, 30.0, 60.0)
			_hit(e, Rect2(-tpx * 0.55, -tpx * 1.05, tpx * 1.1, tpx * 1.05 + 14.0), zoom)
		if e.size() > 4 and int(e[4]) > 1:
			_count_badge(e[2], int(e[4]), zoom)
	if not su.is_empty() and not reach.is_empty():
		for q in reach.get("attack", {}):
			var c3: Vector2 = map_data.get_province(int(q))["center"]
			for dx in shifts:
				var at3 := c3 + Vector2(dx, 0)
				if view.has_point(at3):
					_attack_mark(at3, zoom, int(q) == hover_pid)
	_draw_fx(zoom, view, now)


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
		var lone := _apart(u)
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
						if int(uj["n"]) != int(u["n"]) or _apart(uj):
							continue
						if sim.civ.is_naval(uj) != sim.civ.is_naval(u):
							continue   # a fleet and an army never merge into one mark (it would sit on the shore)
						if (spots[j][2] as Vector2).distance_to(ci) <= r:
							taken[j] = true
							members.append(j)
		var at := Vector2.ZERO
		for m in members:
			at += spots[m][2]
		at /= float(members.size())
		var gids := []
		for m in members:
			gids.append_array(_ids(spots[m]))
		out.append([u, spots[i][1], at, at, members.size(), gids])
	return out


## Three or more of one realm's divisions standing still in one province show
## as one token with a count, as a war map stacks them; marching and fighting
## ones stay apart so movement and battles still read.
func _stack(spots: Array, least := 3, all_land := false) -> Array:
	var buckets := {}
	var out := []
	for e in spots:
		var u: Dictionary = e[0]
		# counters (all_land): one plate per realm and province, marching or fighting too
		if sim.civ.is_naval(u) or (not all_land and (not (u["path"] as Array).is_empty() or sim.campaign.in_fight(u))):
			out.append(e)
			continue
		var key := "%d:%d:%d" % [int(u["n"]), int(u["p"]), int(round((e[2] as Vector2).x / 1000.0))]
		if buckets.has(key):
			(buckets[key] as Array).append(e)
		else:
			buckets[key] = [e]
	for key in buckets:
		var b: Array = buckets[key]
		if b.size() < least:
			out.append_array(b)
			continue
		b.sort_custom(func(x, y): return float(x[0]["hp"]) > float(y[0]["hp"]))
		var at := Vector2.ZERO
		var total := 0
		var sids := []
		for e in b:
			at += e[2]
			total += int(e[4]) if e.size() > 4 else 1
			sids.append_array(_ids(e))
		at /= float(b.size())
		out.append([b[0][0], b[0][1], at, at, total, sids])
	return out


## A division counter as on a war map: the realm's flag on its colour, the
## number of divisions, and under it strength (green to red) and order (blue).
## Ours are edged in gold; one picked is lit.
func _counter(at: Vector2, u: Dictionary, n: NationRegistry.Nation, count: int, zoom: float) -> void:
	draw_set_transform(at, 0.0, Vector2.ONE / zoom)
	var w := 86.0
	var h := 26.0
	var r := Rect2(Vector2(-w * 0.5, -h * 0.5), Vector2(w, h))
	var mine := int(u["n"]) == sim.player
	var foe := sim.player != 0 and sim.diplomacy.at_war_with(sim.player, int(u["n"]))
	var picked := selected_ids.has(int(u["id"]))
	draw_rect(Rect2(r.position + Vector2(1.5, 2.0), r.size + Vector2(0, 7)), Color(0, 0, 0, 0.5))
	var edge := UiTheme.GILT if mine or picked else (Color("c0392b") if foe else Color(0.08, 0.06, 0.04))
	draw_rect(r.grow(1.6), edge)
	if picked:
		draw_rect(r.grow(3.4), Color(1.0, 0.88, 0.5, 0.45), false, 2.0)
	# the plate in the realm's colour, as on a war map
	draw_rect(r, n.color.darkened(0.62))
	draw_rect(Rect2(r.position.x, r.end.y - 3.0, w, 3.0), n.color)      # the realm's colour, a stripe along the foot
	draw_rect(Rect2(r.position, Vector2(w, h * 0.45)), Color(1, 1, 1, 0.08))
	# the realm's war flag at the hoist, as on a war-game counter (UiIcons.flag:
	# the same colours and charge as its arms). Made at twice the size it is drawn,
	# so it stays crisp on a sharp screen.
	var fr := Rect2(r.position + Vector2(4, 3), Vector2(30, 20))
	draw_rect(fr.grow(1.2), Color(0.92, 0.86, 0.7))
	var ft := UiIcons.flag(n.tag, n.color, 60, 40)
	if ft != null:
		draw_texture_rect(ft, fr, false)
	else:
		draw_rect(fr, n.color)
	# the kind of troops as a map symbol: X foot, / horse, dot bows, ring engines
	var sb := Rect2(r.position + Vector2(38, 4), Vector2(22, h - 11))
	draw_rect(sb, Color(0.96, 0.93, 0.85))
	draw_rect(sb, Color(0.1, 0.07, 0.05), false, 1.4)
	var ink := Color(0.1, 0.07, 0.05)
	match _kind_mark(u):
		"horse":
			draw_line(sb.position + Vector2(0, sb.size.y), sb.position + Vector2(sb.size.x, 0), ink, 1.6, true)
		"bow":
			draw_circle(sb.get_center(), 3.0, ink)
		"engine":
			draw_arc(sb.get_center(), 4.0, 0.0, TAU, 14, ink, 1.6, true)
		"horse_bow":
			draw_line(sb.position + Vector2(0, sb.size.y), sb.position + Vector2(sb.size.x, 0), ink, 1.6, true)
			draw_circle(sb.get_center() + Vector2(5, 3), 2.2, ink)
		_:
			draw_line(sb.position, sb.end, ink, 1.6, true)
			draw_line(sb.position + Vector2(0, sb.size.y), sb.position + Vector2(sb.size.x, 0), ink, 1.6, true)
	var fs := 16
	var txt := str(count)
	var tw := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var tx := r.position.x + 60.0 + (w - 62.0 - tw) * 0.5
	draw_string_outline(font, Vector2(tx, 6.0), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 3, Color(0, 0, 0, 0.7))
	draw_string(font, Vector2(tx, 6.0), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, UiTheme.IVORY)
	if not (u["path"] as Array).is_empty():
		draw_colored_polygon(PackedVector2Array([Vector2(w * 0.5 - 8, -h * 0.5 + 3), Vector2(w * 0.5 - 2, -h * 0.5 + 7), Vector2(w * 0.5 - 8, -h * 0.5 + 11)]), UiTheme.GILT)
	# under the plate: strength (green to red) and order (green), full width
	var hp := clampf(float(u["hp"]) / 100.0, 0.0, 1.0)
	var org := clampf(sim.campaign.org(u) / maxf(sim.campaign.max_org(u), 0.01), 0.0, 1.0)
	var by := r.end.y + 1.0
	draw_rect(Rect2(r.position.x, by, w, 3.0), Color(0, 0, 0, 0.8))
	draw_rect(Rect2(r.position.x, by, w * hp, 3.0), _hp_color(hp * 100.0))
	draw_rect(Rect2(r.position.x, by + 3.5, w, 3.0), Color(0, 0, 0, 0.8))
	draw_rect(Rect2(r.position.x, by + 3.5, w * org, 3.0), Color("6fbf4a"))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## Which map symbol a counter carries, by the leading unit's kind.
func _kind_mark(u: Dictionary) -> String:
	var c := String(sim.military.unit_def(u).get("class", ""))
	if c == "horse_archer":
		return "horse_bow"
	if c in ["light_cav", "heavy_cav", "cavalry", "chariot", "elephant"]:
		return "horse"
	if c in ["missile", "archer", "slinger", "crossbow"]:
		return "bow"
	if c in ["siege", "artillery"]:
		return "engine"
	return "foot"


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


## A unit stands apart from any folded army while it marches, fights or is picked.
func _apart(u: Dictionary) -> bool:
	var id := int(u["id"])
	return u.has("ghost") or selected_ids.has(id) or _slide.has(id) or _a_off.has(id) or _a_fall.has(id)


## Units a blow being played has already taken off the board: drawn where they
## stood, with the health they had, until their fall is over.
func _ghosts(now: float) -> Array:
	var out := []
	for f in _fx:
		var t := _age(f, now) - _impact(f)
		if t > 0.72:
			continue
		if bool(f["killed"]) and int(f.get("did", -1)) >= 0 and f.has("dt") and sim.military.find_unit(int(f["did"])).is_empty():
			out.append({"id": int(f["did"]), "n": int(f["dn"]), "t": int(f["dt"]), "hp": float(f.get("dh0", 50.0)),
				"p": int(f["to"]), "lvl": int(f.get("dlvl", 0)), "mv": 1.0, "ghost": true})
		if bool(f["died"]) and int(f.get("aid", -1)) >= 0 and f.has("at") and sim.military.find_unit(int(f["aid"])).is_empty():
			out.append({"id": int(f["aid"]), "n": int(f["an"]), "t": int(f["at"]), "hp": float(f.get("ah0", 50.0)),
				"p": int(f["from"]), "lvl": int(f.get("alvl", 0)), "mv": 1.0, "ghost": true})
	return out


## A planned road: gilt dots that creep forward, so it reads as "this way".
func _dotted(pts: PackedVector2Array, zoom: float, now: float) -> void:
	var gap := 11.0 / zoom
	var r := 2.4 / zoom
	var shift := fposmod(now * 14.0 / zoom, gap)
	for i in range(1, pts.size()):
		var a := pts[i - 1]
		var b := pts[i]
		var d := a.distance_to(b)
		if d < 0.01:
			continue
		var x := shift
		while x < d:
			var p := a.lerp(b, x / d)
			draw_circle(p, r * 1.5, Color(0.05, 0.035, 0.02, 0.55))
			draw_circle(p, r, UiTheme.GILT.lightened(0.15))
			x += gap


## The moves left on arriving at a step of the road (or the turn it is reached).
func _step_tag(at: Vector2, txt: String, zoom: float, last: bool) -> void:
	draw_set_transform(at, 0.0, Vector2.ONE / zoom)
	var rr := 9.0 if last else 7.0
	draw_circle(Vector2(0.8, 1.2), rr, Color(0, 0, 0, 0.45))
	draw_circle(Vector2.ZERO, rr, UiTheme.GILT if last else UiTheme.GILT_DARK)
	draw_circle(Vector2.ZERO, rr - 1.6, UiTheme.WALNUT)
	if txt != "":
		var fs := 12 if last else 11
		var tw := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var col := UiTheme.IVORY if txt.ends_with("턴") or txt != "0" else UiTheme.IVORY_DIM
		if tw > rr * 2.0 - 3.0:
			var pill := Rect2(Vector2(-tw * 0.5 - 4.0, -rr), Vector2(tw + 8.0, rr * 2.0))
			draw_rect(pill.grow(1.4), UiTheme.GILT_DARK)
			draw_rect(pill, UiTheme.WALNUT)
		draw_string(font, Vector2(-tw * 0.5, fs * 0.36), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## Under the figures: dust from feet and from blows, and the marks the fallen leave.
func _draw_ground(zoom: float, view: Rect2, now: float) -> void:
	if zoom < CHIP_ZOOM:
		return
	var px := 1.0 / zoom
	var dust := Color(0.62, 0.52, 0.38)
	for pf in _puffs:
		var age := now - float(pf[1])
		if age < 0.0 or age > 0.6:
			continue
		var k := age / 0.6
		var p: Vector2 = pf[0]
		var sz := float(pf[2])
		for j in 2:
			var side := -1.0 if j == 0 else 1.0
			var c := p + Vector2(side * (3.0 + 7.0 * k) * sz, -4.0 * k) * px
			draw_circle(c, (2.5 + 5.0 * k) * sz * px, Color(dust, 0.45 * (1.0 - k)))
	for f in _fx:
		var t := _age(f, now) - _impact(f)
		var b: Vector2 = map_data.get_province(int(f["to"]))["center"]
		var a: Vector2 = map_data.get_province(int(f["from"]))["center"]
		if not view.grow(200.0 * px).has_point(b):
			continue
		# a cloud kicked up where the blow lands
		if t >= 0.0 and t < 0.7:
			var k2 := t / 0.7
			var heavy := String(f.get("aut", "")) == "siege" or String(f["kind"]) == "city"
			var n := 7 if heavy else 5
			var seed := int(f["from"]) * 7919 + int(f["to"]) * 131
			for j in n:
				var ang := TAU * float(j) / n + float((seed + j * 37) % 100) * 0.02
				var reach := (6.0 + 22.0 * (1.0 - pow(1.0 - k2, 2.0))) * (1.4 if heavy else 1.0)
				var c2 := b + Vector2(cos(ang) * reach, sin(ang) * reach * 0.55 - 6.0 * k2) * px + Vector2(0, 6.0 * px)
				draw_circle(c2, (4.0 + 7.0 * k2) * (1.3 if heavy else 1.0) * px, Color(dust.darkened(0.1), 0.5 * (1.0 - k2)))
		# where a unit fell: crossed spears and a scrap of its colours, fading
		if t > 0.6:
			var fade := clampf(1.0 - (_age(f, now) - 1.0) / (FX_LIFE - 1.0), 0.0, 1.0)
			if bool(f["killed"]) and int(f.get("did", -1)) >= 0:
				_fall_mark(b, sim.nation(int(f["dn"])), zoom, fade)
			if bool(f["died"]):
				_fall_mark(a, sim.nation(int(f["an"])), zoom, fade)


func _fall_mark(at: Vector2, n: NationRegistry.Nation, zoom: float, alpha: float) -> void:
	if alpha <= 0.0:
		return
	draw_set_transform(at + Vector2(0, 6.0 / zoom), 0.0, Vector2.ONE / zoom)
	var ink := Color(0.08, 0.05, 0.03, 0.85 * alpha)
	_ellipse(Vector2.ZERO, 13.0, 5.0, Color(0.25, 0.17, 0.1, 0.35 * alpha))
	draw_line(Vector2(-10, -9), Vector2(10, 5), ink, 2.2, true)
	draw_line(Vector2(10, -9), Vector2(-10, 5), ink, 2.2, true)
	if n != null:
		draw_colored_polygon(PackedVector2Array([Vector2(-10, -9), Vector2(-3, -11), Vector2(-6, -6)]), Color(n.color, alpha))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## A beaten unit topples away from the blow and fades into the ground.
func _fallen(at: Vector2, u: Dictionary, n: NationRegistry.Nation, zoom: float, k: float) -> void:
	var uid := String(sim.military.unit_def(u)["id"])
	var px := clampf(24.0 * zoom, 30.0, 60.0) if zoom >= CHIP_ZOOM else 19.0
	var base_r := px * 0.36 / zoom
	var foot := at + Vector2(0, (4.0 + 5.0 * k) / zoom)
	var gone := 1.0 - k
	_ellipse(foot, base_r * 1.05 * (1.0 - 0.4 * k), base_r * 0.48 * (1.0 - 0.4 * k), Color(n.color, 0.8 * gone))
	var tex := UnitArt.tex(uid)
	if tex == null:
		return
	var face := float(_face.get(int(u["id"]), 1.0))
	var h := px / zoom * float(ART_SCALE.get(uid, 1.0))
	var sz := Vector2(tex.get_width(), tex.get_height()) * (h / float(tex.get_height()))
	var ang := face * 1.35 * (1.0 - pow(1.0 - k, 2.0))
	draw_set_transform(foot, ang, Vector2(face, 1.0))
	draw_texture_rect(tex, Rect2(Vector2(-sz.x * 0.5, -sz.y * 0.94), sz), false, Color(0.75, 0.55, 0.5, gone))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## Over the figures: the volley or the swing, sparks where it lands, and the
## numbers (kept small: the figures tell the story, the numbers keep the score).
func _draw_fx(zoom: float, view: Rect2, now: float) -> void:
	if _fx.is_empty():
		return
	var me := sim.player
	var px := 1.0 / zoom
	var hot := Color(1.0, 0.86, 0.45)
	for f in _fx:
		var age := _age(f, now)
		if age < 0.0 or age > FX_LIFE:
			continue
		var a: Vector2 = map_data.get_province(int(f["from"]))["center"]
		var b: Vector2 = map_data.get_province(int(f["to"]))["center"]
		if not view.grow(200.0 * px).has_point(b):
			continue
		var imp := _impact(f)
		var t := age - imp
		var dir := (b - a).normalized() if a.distance_to(b) > 0.5 else Vector2.RIGHT
		var stone := String(f.get("aut", "")) == "siege"
		if _volley(f) and age < imp + 0.04:
			var p := clampf((age - 0.04) / (imp - 0.04), 0.0, 1.0)
			var lift := a.distance_to(b) * (0.35 if stone else 0.28)
			if stone:
				var c := a.lerp(b, p)
				c.y -= sin(p * PI) * lift
				draw_circle(c + Vector2(1, 1.5) * px, 4.2 * px, Color(0, 0, 0, 0.4))
				draw_circle(c, 3.6 * px, Color(0.45, 0.4, 0.34))
			else:
				for j in 5:
					var pj := clampf(p - j * 0.05, 0.0, 1.0)
					if pj <= 0.0 or pj >= 1.0:
						continue
					var off := Vector2((j - 2) * 3.0, (j % 2) * 4.0 - 2.0) * px
					var mid := a.lerp(b, pj) + off
					mid.y -= sin(pj * PI) * lift
					var pb := maxf(pj - 0.02, 0.0)
					var back := a.lerp(b, pb) + off
					back.y -= sin(pb * PI) * lift
					var along := (mid - back).normalized()
					var tail := mid - along * 13.0 * px
					draw_line(tail, mid, Color(0.05, 0.03, 0.02, 0.6), 4.2 * px, true)
					draw_line(tail, mid, Color(0.86, 0.74, 0.52), 2.2 * px, true)
					draw_line(mid, mid + along * 3.5 * px, hot, 3.0 * px, true)
					draw_line(tail, tail - along.orthogonal() * 3.0 * px - along * 2.0 * px, Color(0.95, 0.92, 0.85), 1.6 * px, true)
		if t >= 0.0 and t < 0.3:
			var k := t / 0.3
			# the flash where it lands
			var r := (8.0 + 20.0 * k) * px
			draw_circle(b, r, Color(1.0, 0.92, 0.7, 0.5 * (1.0 - k)))
			draw_arc(b, r * 1.25, 0, TAU, 24, Color(1.0, 0.75, 0.3, 0.75 * (1.0 - k)), 2.0 * px, true)
			if not _volley(f) or stone:
				# sparks of bronze on bronze, thrown forward from the blow
				var seed := int(f["from"]) * 389 + int(f["to"]) * 17
				for j in 9:
					var ang := dir.angle() + (float((seed + j * 53) % 100) / 100.0 - 0.5) * 2.6
					var v := Vector2(cos(ang), sin(ang))
					var r0 := (4.0 + 18.0 * k) * px
					var r1 := r0 + (6.0 + float((seed + j * 29) % 7)) * (1.0 - k) * px
					var c0 := b - dir * 6.0 * px
					draw_line(c0 + v * r0, c0 + v * r1, Color(1.0, 0.9 - 0.4 * k, 0.5 - 0.3 * k, 1.0 - k), 2.0 * px, true)
		if t >= 0.02:
			var tt := t - 0.02
			var fade := clampf(1.0 - (tt - 0.55) / 0.25, 0.0, 1.0)
			var rise := 22.0 * minf(tt / 0.6, 1.0)
			var ours_hit := int(f["dn"]) == me
			var col := UiTheme.BAD if ours_hit else Color("ffd36b")
			_float_text(b, rise, "-%d" % int(round(float(f["dd"]))), col, fade, zoom, 18)
			if bool(f["killed"]) and int(f.get("did", -1)) >= 0:
				_float_text(b, rise + 18.0, "격파", col, fade, zoom, 14)
			if float(f["da"]) >= 0.5:
				var ours_att := int(f["an"]) == me
				_float_text(a, rise * 0.8, "-%d" % int(round(float(f["da"]))), UiTheme.BAD if ours_att else Color("ffd36b"), fade, zoom, 15)


func _float_text(at: Vector2, rise: float, txt: String, col: Color, alpha: float, zoom: float, size: int) -> void:
	if alpha <= 0.0:
		return
	draw_set_transform(at, 0.0, Vector2.ONE / zoom)
	var tw := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var pos := Vector2(-tw * 0.5, -28.0 - rise)
	draw_string_outline(font, pos, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 6, Color(0.05, 0.03, 0.02, 0.9 * alpha))
	draw_string(font, pos, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(col, alpha))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _city_bar(at: Vector2, frac: float, zoom: float, was := -1.0) -> void:
	var bw := 34.0 / zoom
	var bh := 5.0 / zoom
	var r := Rect2(at + Vector2(-bw * 0.5, -30.0 / zoom), Vector2(bw, bh))
	draw_rect(r.grow(1.2 / zoom), Color(0.05, 0.04, 0.03, 0.9))
	if was > frac:
		draw_rect(Rect2(r.position + Vector2(bw * frac, 0), Vector2(bw * (was - frac), bh)), LOST)
	draw_rect(Rect2(r.position, Vector2(bw * frac, bh)), UiTheme.BAD if frac < 0.5 else Color("e0b14a"))


## A province the picked unit can reach this turn: a lit ring on the ground,
## brighter where it would still have moves left over.
func _reach_mark(at: Vector2, zoom: float, more: bool) -> void:
	var r := 10.0 / zoom
	var g := at + Vector2(0, 4.0 / zoom)
	_ellipse(g, r * 1.6, r * 0.8, Color(UiTheme.GILT, 0.3 if more else 0.16))
	var ring := PackedVector2Array()
	for i in 25:
		var t := TAU * i / 24.0
		ring.append(g + Vector2(cos(t) * r * 1.6, sin(t) * r * 0.8))
	draw_polyline(ring, Color(UiTheme.GILT.lightened(0.2), 0.85 if more else 0.5), 1.6 / zoom, true)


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
	var tex := UnitArt.tex("transport" if sim.realtime and sim.campaign.embarked(u) else String(sim.military.unit_def(u)["id"]))
	if tex != null:
		var k := r * 1.45 / maxf(tex.get_width(), tex.get_height())
		var sz := Vector2(tex.get_width(), tex.get_height()) * k
		draw_texture_rect(tex, Rect2(at - sz * 0.5, sz), false)
	var hp := float((_a_hp.get(int(u["id"]), [u["hp"]]) as Array)[0])
	if hp < 100.0:
		draw_arc(at, r * 1.05, -PI * 0.5, -PI * 0.5 + TAU * hp / 100.0, 24, _hp_color(hp), 1.6 / zoom, true)


func _token(at: Vector2, u: Dictionary, n: NationRegistry.Nation, zoom: float) -> void:
	var sel := selected_ids.has(int(u["id"]))
	var d: Dictionary = sim.military.unit_def(u)
	var uid := String(d["id"])
	if sim.realtime and sim.campaign.embarked(u):
		uid = "transport"     # embarked (Civ style): the army sails as a boat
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
	var id := int(u["id"])
	var ghost := u.has("ghost")
	if tex != null:
		var k := h / float(tex.get_height())
		var sz := Vector2(tex.get_width(), tex.get_height()) * k
		var maxw := base_r * 3.2
		if sz.x > maxw:
			sz *= maxw / sz.x
		var spent := not ghost and not sim.realtime and float(u.get("mv", 0.0)) <= 0.0 and int(u["n"]) == fog_nation
		# mirrored when it faces right (painted facing left)
		var face := float(_face.get(id, 1.0))
		draw_set_transform(foot, 0.0, Vector2(face, 1.0))
		var rect := Rect2(-Vector2(sz.x * 0.5, sz.y * 0.94), sz)
		draw_texture_rect(tex, rect, false, Color(0.6, 0.58, 0.55) if spent else Color.WHITE)
		if uid != String(d["id"]):
			# the soldiers aboard: their own figure, small, on the deck
			var st := UnitArt.tex(String(d["id"]))
			if st != null:
				var ss := Vector2(st.get_width(), st.get_height()) * (sz.y * 0.55 / float(st.get_height()))
				draw_texture_rect(st, Rect2(Vector2(-ss.x * 0.5 + sz.x * 0.12, -sz.y * 0.5 - ss.y * 0.55), ss), false)
		var fl := float(_a_flash.get(id, 0.0))
		if fl > 0.0:
			var white := UnitArt.silhouette(uid)
			if white != null:
				draw_texture_rect(white, rect, false, Color(1.0, lerpf(0.4, 1.0, fl), lerpf(0.32, 1.0, fl), fl))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	# the banner: health bar and rank
	var bw := px * 0.75 / zoom
	var bh := maxf(4.0, px * 0.11) / zoom
	var bp := foot + Vector2(-bw * 0.5, base_r * 0.62)
	draw_rect(Rect2(bp, Vector2(bw, bh)).grow(1.1 / zoom), Color(0.06, 0.045, 0.03, 0.92))
	var shown: Array = _a_hp.get(id, [u["hp"], u["hp"]])
	var hp := float(shown[0])
	var was := float(shown[1])
	if was > hp:
		draw_rect(Rect2(bp + Vector2(bw * clampf(hp / 100.0, 0.0, 1.0), 0), Vector2(bw * clampf((was - hp) / 100.0, 0.0, 1.0), bh)), LOST)
	draw_rect(Rect2(bp, Vector2(bw * clampf(hp / 100.0, 0.0, 1.0), bh)), _hp_color(hp))
	if sim.realtime and not ghost:
		# organization under strength: how much fight is left before it breaks
		var op := bp + Vector2(0, bh + 1.4 / zoom)
		var oh := bh * 0.6
		var of := clampf(float(u.get("org", 0.0)) / maxf(sim.campaign.max_org(u), 1.0), 0.0, 1.0)
		draw_rect(Rect2(op, Vector2(bw, oh)).grow(0.9 / zoom), Color(0.06, 0.045, 0.03, 0.92))
		draw_rect(Rect2(op, Vector2(bw * of, oh)), ORG_COL)
		var path: Array = u["path"]
		if not path.is_empty() and int(u.get("legto", -1)) == int(path[0]) and not sim.campaign.in_fight(u):
			# on the march: how far along this step, like a war map's counter
			var mp := op + Vector2(0, oh + 1.4 / zoom)
			var t := clampf((float(u.get("leg", 0.0)) + sim.day_frac) / maxf(float(u.get("legn", 1.0)), 0.1), 0.0, 1.0)
			draw_rect(Rect2(mp, Vector2(bw, oh)).grow(0.9 / zoom), Color(0.06, 0.045, 0.03, 0.92))
			draw_rect(Rect2(mp, Vector2(bw * t, oh)), UiTheme.GILT)
	if ghost:
		return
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
	if int(u.get("dug", 0)) >= (3 if sim.realtime else 1) and not sim.civ.is_naval(u):
		# fortified: a small palisade mark at the left of the bar
		var fp := bp + Vector2(-4.0 / zoom, bh * 0.5)
		draw_rect(Rect2(fp - Vector2(2.2, 2.2) / zoom, Vector2(4.4, 4.4) / zoom), UiTheme.IVORY_DIM)


func _ellipse(c: Vector2, rx: float, ry: float, col: Color) -> void:
	var pts := PackedVector2Array()
	for i in 24:
		var a := TAU * i / 24.0
		pts.append(c + Vector2(cos(a) * rx, sin(a) * ry))
	draw_colored_polygon(pts, col)


# ------------------------------------------------------------------ real time

const ORG_COL := Color("9fc6d8")     ## organization: a pale steel blue, apart from the health colours
var _rt_seen := {}                   # unit id -> last drawn position, for facing


## The map while the days run: every army stands where its march has got to
## between provinces, battles burn where they are fought, and walls under siege
## show how long they will hold.
func _draw_rt() -> void:
	var zoom := get_viewport().get_canvas_transform().get_scale().x
	var view := _view_rect()
	_q = Prof.t()
	var seen := _visible_provinces()
	Prof.add("ud: seen", _q)
	var now := Time.get_ticks_msec() / 1000.0
	var fx := DisplayPrefs.effects()
	var w := float(map_data.width)
	var shifts := [-w, 0.0, w]
	var frac := sim.day_frac
	_q = Prof.t()
	_draw_fronts(zoom, view, shifts, now, fx)
	_draw_preview(zoom)
	Prof.add("ud: fronts", _q)
	_q = Prof.t()
	# sieges: the walls' bar empties as the town starves
	for pid in sim.campaign.siege_prog:
		if not seen.is_empty() and not seen.has(int(pid)):
			continue
		var need := maxf(float(sim.military.siege_need(int(pid))), 1.0)
		var hold := clampf(1.0 - float(sim.campaign.siege_prog[pid]) / need, 0.0, 1.0)
		var c: Vector2 = map_data.get_province(int(pid))["center"]
		for dx in shifts:
			var at := c + Vector2(dx, 0)
			if view.has_point(at):
				_siege_mark(at, hold, zoom, now, fx)
	# where the picked armies are going
	for u in sim.units:
		if not selected_ids.has(int(u["id"])) or (u["path"] as Array).is_empty():
			continue
		var pts := PackedVector2Array([sim.campaign.visual_pos(u, frac)])
		if sim.civ.is_naval(u) and sim.sea_routes.loaded:
			pts = _ship_ahead(u, pts[0])
		else:
			for q in u["path"]:
				pts.append(map_data.get_province(int(q))["center"])
		for dx in shifts:
			var sh := PackedVector2Array()
			for p in pts:
				sh.append(p + Vector2(dx, 0))
			_dotted(sh, zoom, now)
			if view.has_point(sh[-1]):
				_step_tag(sh[-1], "%d일" % int(ceil(sim.campaign.days_to_end(u))), zoom, true)
	Prof.add("ud: sieges+paths", _q)
	_q = Prof.t()
	var spots := []
	for u in sim.units:
		var pid := int(u["p"])
		if not seen.is_empty() and not seen.has(pid) and not _friendly(int(u["n"])):
			continue
		var n := sim.nation(int(u["n"]))
		if n == null:
			continue
		var uid := int(u["id"])
		var at0 := sim.campaign.visual_pos(u, frac)
		var last: Vector2 = _rt_seen.get(uid, at0)
		if absf(at0.x - last.x) > 0.05 and absf(at0.x - last.x) < w * 0.5:
			_face[uid] = -1.0 if at0.x > last.x else 1.0
		_rt_seen[uid] = at0
		if sim.civ.is_naval(u) and not sim.sea_routes.loaded:
			at0 += Vector2(0, 9.0 / zoom)
		if fx > 0 and not (u["path"] as Array).is_empty() and not sim.campaign.in_fight(u):
			at0.y -= absf(sin(now * 9.0 + float(uid))) * 1.6 / zoom   # marching step
		for dx in shifts:
			var at := at0 + Vector2(dx, 0)
			if view.has_point(at):
				spots.append([u, n, at, at])
	Prof.add("ud: spots", _q)
	_q = Prof.t()
	if zoom < GROUP_ZOOM:
		spots = _group(spots, zoom)
	elif zoom < BYSTANDER_ZOOM and sim.player != 0:
		var near := []
		var far := []
		for e in spots:
			var on := int((e[0] as Dictionary)["n"])
			if on == sim.player or sim.diplomacy.at_war_with(sim.player, on):
				near.append(e)
			else:
				far.append(e)
		spots = _stack(near) + _group(far, zoom, 2.2)
	_spread(spots, zoom)
	spots.sort_custom(func(a, b): return (a[2] as Vector2).y < (b[2] as Vector2).y)
	Prof.add("ud: group+spread", _q)
	_q = Prof.t()
	var cut := _cut_off()
	Prof.add("ud: cut_off", _q)
	_q = Prof.t()
	if DisplayPrefs.counters() and zoom >= CHIP_ZOOM:
		# the war-map look: one plate per stack, flag, division count, two bars
		for e in _stack(spots, 2, true):
			if cut.has(int((e[0] as Dictionary)["id"])):
				_cut_ring(e[2], zoom, now)
			_counter(e[2], e[0], e[1], int(e[4]) if e.size() > 4 else 1, zoom)
			_hit(e, Rect2(-45, -16, 90, 40), zoom)
		spots = []
	for e in spots:
		if cut.has(int((e[0] as Dictionary)["id"])):
			_cut_ring(e[2], zoom, now)
		if zoom < CHIP_ZOOM:
			_chip(e[2], e[0], e[1], zoom)
			_hit(e, Rect2(-14, -14, 28, 28), zoom)
		else:
			_token(e[2], e[0], e[1], zoom)
			var tpx := clampf(24.0 * zoom, 30.0, 60.0)
			_hit(e, Rect2(-tpx * 0.55, -tpx * 1.05, tpx * 1.1, tpx * 1.05 + 14.0), zoom)
		if e.size() > 4 and int(e[4]) > 1:
			_count_badge(e[2], int(e[4]), zoom)
	Prof.add("ud: marks", _q)
	_q = Prof.t()
	# battles on top of everything, so a fight is never lost in a crowd
	for f in sim.campaign.fights:
		var fp := int(f["pid"])
		if not seen.is_empty() and not seen.has(fp) and not _friendly(int(f["an"])) and not _friendly(int(f["dn"])):
			continue
		var c2: Vector2 = map_data.get_province(fp)["center"]
		var fr: Array = f.get("from", [])
		if not fr.is_empty():
			# on the border the attackers strike across, as on a war map
			var c1: Vector2 = map_data.get_province(int(fr[0]))["center"]
			c2 = sim.campaign._wrap_lerp(c2, c1, 0.5) + Vector2(0, 40.0 / zoom)
		for dx in shifts:
			var at2 := c2 + Vector2(dx, 0)
			if view.has_point(at2):
				_battle_mark(at2, f, zoom, now, fx)
	Prof.add("ud: battles", _q)


## A battle on the map: two crossed blades in a ring, the attackers' colour on
## the left and the defenders' on the right, and a bar under it that tips
## toward whoever is winning. Our side's share is green, the enemy's red.
func _battle_mark(at: Vector2, f: Dictionary, zoom: float, now: float, fx: int) -> void:
	var an := sim.nation(int(f["an"]))
	var dn := sim.nation(int(f["dn"]))
	var r := 19.0 / zoom
	var pulse := 1.0 + (0.08 * sin(now * 7.0) if fx > 0 else 0.0)
	var top := at + Vector2(0, -58.0 / zoom)
	if fx > 0:
		draw_circle(top, r * 1.55 * pulse, Color(1.0, 0.45, 0.2, 0.16))
	draw_circle(top + Vector2(1.0, 1.5) / zoom, r * 1.08, Color(0, 0, 0, 0.5))
	draw_circle(top, r * 1.08, Color(0.07, 0.05, 0.03))
	draw_arc(top, r * 0.94, PI * 0.5, PI * 1.5, 20, an.color if an else UiTheme.IVORY, 4.0 / zoom, true)
	draw_arc(top, r * 0.94, -PI * 0.5, PI * 0.5, 20, dn.color if dn else UiTheme.IVORY, 4.0 / zoom, true)
	var k := r * 0.5 * pulse
	var blade := UiTheme.IVORY
	draw_line(top + Vector2(-k, k), top + Vector2(k, -k), blade, 2.6 / zoom, true)
	draw_line(top + Vector2(k, k), top + Vector2(-k, -k), blade, 2.6 / zoom, true)
	draw_line(top + Vector2(-k * 0.75, k * 0.35), top + Vector2(-k * 0.35, k * 0.75), UiTheme.GILT, 2.4 / zoom, true)
	draw_line(top + Vector2(k * 0.75, k * 0.35), top + Vector2(k * 0.35, k * 0.75), UiTheme.GILT, 2.4 / zoom, true)
	if fx > 0:
		# sparks where the blades meet
		for i in 3:
			var t := fmod(now * 2.2 + i * 0.33, 1.0)
			var ang := float(i) * 2.1 + now * 0.7
			var sp := top + Vector2(cos(ang), sin(ang)) * r * (0.3 + t * 0.9)
			draw_circle(sp, (1.6 - t) / zoom, Color(1.0, 0.85, 0.4, 1.0 - t))
	# who is winning: the attackers' share of the bar
	var bw := 46.0 / zoom
	var bh := 6.0 / zoom
	var bp := top + Vector2(-bw * 0.5, r * 1.2)
	var odds := clampf(float(f.get("odds", 0.5)), 0.0, 1.0)
	var mine_a := sim.player != 0 and (int(f["an"]) == sim.player or sim.diplomacy.allied(sim.player, int(f["an"])))
	var mine_d := sim.player != 0 and (int(f["dn"]) == sim.player or sim.diplomacy.allied(sim.player, int(f["dn"])))
	var ca: Color = UiTheme.GOOD if mine_a else (UiTheme.BAD if mine_d else (an.color if an else UiTheme.IVORY))
	var cd: Color = UiTheme.GOOD if mine_d else (UiTheme.BAD if mine_a else (dn.color if dn else UiTheme.IVORY))
	draw_rect(Rect2(bp, Vector2(bw, bh)).grow(1.2 / zoom), Color(0.05, 0.04, 0.03, 0.92))
	draw_rect(Rect2(bp, Vector2(bw * odds, bh)), ca)
	draw_rect(Rect2(bp + Vector2(bw * odds, 0), Vector2(bw * (1.0 - odds), bh)), cd)
	# the day of the battle, on a dark tag above the ring (sizes in map texels at a zoom)
	draw_set_transform(top + Vector2(0, -r * 1.25), 0.0, Vector2.ONE / zoom)
	var txt := "%d일째" % (int(f["days"]) + 1)
	var fs := 13
	var tw := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	draw_rect(Rect2(Vector2(-tw * 0.5 - 5, -fs - 1), Vector2(tw + 10, fs + 6)), Color(0.06, 0.045, 0.03, 0.88))
	draw_string(font, Vector2(-tw * 0.5, -2), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, UiTheme.IVORY)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## Walls under siege: a ring of stones that darkens as the town starves.
func _siege_mark(at: Vector2, hold: float, zoom: float, now: float, fx: int) -> void:
	var r := 13.0 / zoom
	var c := at + Vector2(0, -24.0 / zoom)
	draw_circle(c, r * 1.1, Color(0.06, 0.045, 0.03, 0.85))
	draw_arc(c, r * 0.85, -PI * 0.5, -PI * 0.5 + TAU, 28, Color(0.3, 0.25, 0.2), 3.2 / zoom, true)
	draw_arc(c, r * 0.85, -PI * 0.5, -PI * 0.5 + TAU * hold, 28, Color("e0b14a") if hold > 0.5 else UiTheme.BAD, 3.2 / zoom, true)
	# a small tower in the middle
	var tw := r * 0.55
	draw_rect(Rect2(c + Vector2(-tw * 0.5, -tw * 0.5), Vector2(tw, tw * 1.05)), UiTheme.IVORY_DIM)
	for i in 3:
		draw_rect(Rect2(c + Vector2(-tw * 0.5 + i * tw * 0.4, -tw * 0.75), Vector2(tw * 0.22, tw * 0.28)), UiTheme.IVORY_DIM)
	if fx > 0:
		var t := fmod(now * 0.6, 1.0)
		draw_circle(c + Vector2(r * 0.3, -r * (0.6 + t)), (2.5 + t * 3.0) / zoom, Color(0.4, 0.38, 0.35, 0.5 * (1.0 - t)))


# ------------------------------------------------------------------ fronts and offensives

var show_all_fronts := false     ## screenshots and spectators: every army's front, not only ours
const FRONT_OK := Color("6fcf5a")
const FRONT_THIN := Color("e0b14a")
const FRONT_BAD := Color("e8483c")


func _front_visible(a: Dictionary) -> bool:
	if int(a["vs"]) == 0 and int(a["arrow"]) == 0:
		return false
	if show_all_fronts or sim.player == 0:
		return true
	return int(a["n"]) == sim.player


## Each army's front is a thick line along the border it holds: green where it
## holds more than the enemy across, amber where thin, red where outweighed.
## A planned offensive is a hollow arrow; a launched one is solid and pulses.
func _draw_fronts(zoom: float, view: Rect2, shifts: Array, now: float, fx: int) -> void:
	var fr := sim.fronts
	for a in fr.armies:
		_draw_fallback(a, zoom, view, shifts)
		if not _front_visible(a):
			continue
		var nid := int(a["n"])
		var vs := int(a["vs"])
		var w := maxf(5.0 / zoom, 1.2)
		var held := {}
		for u in fr.units_in(a):
			var p := int(u["p"])
			held[p] = float(held.get(p, 0.0)) + sim.military._power(u, false)
		if vs != 0:
			var info: Dictionary = fr.army_line_info(a)
			var thr := {}
			for p in info["line"]:
				thr[p] = fr.threat_at(nid, vs, int(p))
			# one continuous line along the border: the midpoints of neighbouring
			# (ours, theirs) pairs are joined, so the front reads as a line, not sticks
			var pairs: Array = info["pairs"]
			var ckey := "%d:%d:%d:%d" % [int(a["id"]), vs, sim.day, (a.get("seg", []) as Array).hash()]
			var cached: Array = _front_cache.get(ckey, [])
			if cached.is_empty():
				cached = _front_segments(pairs, thr, held)
				if _front_cache.size() > 32:
					_front_cache.clear()
				_front_cache[ckey] = cached
			for pass_i in 2:
				for sg in cached[0]:
					for dx in shifts:
						var o := Vector2(dx, 0)
						var m1: Vector2 = sg[0] + o
						if not view.grow(120).has_point(m1):
							continue
						if pass_i == 0:
							draw_line(m1, sg[1] + o, Color(0.05, 0.03, 0.02, 0.85), w + 2.6 / zoom, true)
						else:
							draw_line(m1, sg[1] + o, sg[2], w, true)
			for dt in cached[1]:
				for dx in shifts:
					var m: Vector2 = dt[0] + Vector2(dx, 0)
					if view.grow(80).has_point(m):
						draw_circle(m, w * 0.5, dt[1])
		var tgt := int(a["arrow"])
		if tgt > 0:
			_draw_arrow(a, tgt, zoom, view, shifts, now, fx)


var _route_cache := {}


const FALLBACK_COL := Color("7fb2ff")


## The fallback line (1.2.1): drawn for every army of ours that has one, also
## those with no front, as a dashed blue line through its provinces with a ring
## on each, and a thin line from each division still walking to where it goes.
## Faint while the line is only painted, bright once the army falls back.
func _draw_fallback(a: Dictionary, zoom: float, view: Rect2, shifts: Array) -> void:
	if int(a["n"]) != sim.player and not show_all_fronts:
		return
	var on := bool(a["fb"])
	if not on and (a.get("fbl", []) as Array).is_empty():
		return
	var fr := sim.fronts
	var line: Array = fr.army_fallback(a) if on else a["fbl"]
	if line.is_empty():
		return
	var col := FALLBACK_COL if on else Color(FALLBACK_COL, 0.45)
	var pts := []
	for p in line:
		pts.append(map_data.get_province(int(p))["center"])
	for dx in shifts:
		var o := Vector2(dx, 0)
		for i in range(pts.size()):
			var at: Vector2 = pts[i] + o
			if i > 0:
				var prev: Vector2 = sim.campaign._wrap_lerp(pts[i - 1], pts[i], 0.0) + o
				var nxt: Vector2 = sim.campaign._wrap_lerp(pts[i - 1], pts[i], 1.0) + o
				if prev.distance_to(nxt) < 160.0 and (view.grow(120).has_point(prev) or view.grow(120).has_point(nxt)):
					draw_dashed_line(prev, nxt, col, 2.6 / zoom, 9.0 / zoom, true)
			if view.has_point(at):
				draw_circle(at, 12.0 / zoom, Color(col, col.a * 0.28))
				draw_arc(at, 12.0 / zoom, 0.0, TAU, 20, Color(0, 0, 0, 0.55 * col.a), 5.5 / zoom, true)
				draw_arc(at, 12.0 / zoom, 0.0, TAU, 20, col, 3.2 / zoom, true)
	if not on:
		return
	# who is still on the way back
	for u in fr.units_in(a):
		var path: Array = u["path"]
		if path.is_empty():
			continue
		var from := sim.campaign.visual_pos(u, sim.day_frac)
		var to: Vector2 = map_data.get_province(int(path[path.size() - 1]))["center"]
		for dx in shifts:
			var o2 := Vector2(dx, 0)
			if view.grow(160).has_point(from + o2):
				draw_line(from + o2, sim.campaign._wrap_lerp(from, to, 1.0) + o2, Color(FALLBACK_COL, 0.6), 1.4 / zoom, true)


var _front_cache := {}


## One continuous line along the border: the midpoints of neighbouring
## (ours, theirs) pairs are joined, so the front reads as a line, not sticks.
## Returns [segments [from, to, colour], dots [at, colour]]; kept for a day.
func _front_segments(pairs: Array, thr: Dictionary, held: Dictionary) -> Array:
	var mids := []
	var cols := []
	for pr in pairs:
		var p := int(pr[0])
		var c1: Vector2 = map_data.get_province(p)["center"]
		var c2: Vector2 = sim.campaign._wrap_lerp(c1, map_data.get_province(int(pr[1]))["center"], 1.0)
		mids.append(c1 + (c2 - c1) * 0.5)
		var t := float(thr.get(p, 0.0))
		var h := float(held.get(p, 0.0))
		var col := FRONT_OK if h >= t * 0.95 and h > 0.0 else (FRONT_THIN if h >= t * 0.55 and h > 0.0 else FRONT_BAD)
		if t <= 0.01 and h > 0.0:
			col = FRONT_OK
		cols.append(col)
	var linked := {}
	var segs := []
	for i in pairs.size():
		for j in range(i + 1, pairs.size()):
			var a0 := int(pairs[i][0])
			var a1 := int(pairs[i][1])
			var b0 := int(pairs[j][0])
			var b1 := int(pairs[j][1])
			var join := (a0 == b0 and a1 in sim.neighbors_of(b1)) or (a1 == b1 and a0 in sim.neighbors_of(b0))
			if not join:
				continue
			var m1: Vector2 = mids[i]
			var m2: Vector2 = sim.campaign._wrap_lerp(m1, mids[j], 1.0)
			if m1.distance_to(m2) > 160.0:
				continue
			linked[i] = true
			linked[j] = true
			var worse: Color = cols[i] if _front_rank(cols[i]) < _front_rank(cols[j]) else cols[j]
			segs.append([m1, m2, worse])
	var dots := []
	for i in pairs.size():
		if linked.has(i):
			dots.append([mids[i], cols[i]])
			continue
		var c1: Vector2 = map_data.get_province(int(pairs[i][0]))["center"]
		var d: Vector2 = (mids[i] - c1) * 2.0
		var perp := Vector2(-d.y, d.x).normalized() * clampf(d.length() * 0.35, 4.0, 40.0)
		segs.append([mids[i] - perp, mids[i] + perp, cols[i]])
	return [segs, dots]


var _cut_day := -1
var _cut := {}


## Land divisions standing where no supply reaches them (surrounded in enemy
## land): reckoned once a day, as the supply itself is.
func _cut_off() -> Dictionary:
	if _cut_day == sim.day:
		return _cut
	_cut_day = sim.day
	_cut.clear()
	for u in sim.units:
		var nid := int(u["n"])
		if sim.military.is_naval(u) or not sim.diplomacy.is_at_war(nid):
			continue
		var pid := int(u["p"])
		if sim.military.supply_level(nid, pid) == 0:
			_cut[int(u["id"])] = true
	return _cut


## A surrounded division: a broken red ring that turns slowly under it.
func _cut_ring(at: Vector2, zoom: float, now: float) -> void:
	var r := clampf(24.0 * zoom, 30.0, 60.0) * 0.55 / zoom
	var c := Color(0.91, 0.28, 0.24, 0.9)
	for i in 6:
		var a0 := now * 0.6 + float(i) * TAU / 6.0
		draw_arc(at + Vector2(0, 4.0 / zoom), r, a0, a0 + TAU / 12.0, 6, c, 3.0 / zoom, true)


## Red is worse than gold, gold worse than green: a joined stretch shows the worse end.
func _front_rank(c: Color) -> int:
	return 0 if c == FRONT_BAD else (1 if c == FRONT_THIN else 2)


## The arrow follows the land the offensive will cross, smoothed into a sweep.
func _arrow_route(a: Dictionary, start: Vector2, end: Vector2, tgt: int) -> PackedVector2Array:
	var key := "%d:%d:%d:%d" % [int(a["id"]), tgt, sim.day / 7, int(start.x)]
	if _route_cache.has(key):
		return _route_cache[key]
	if _route_cache.size() > 64:
		_route_cache.clear()
	var from := map_data.province_at(start) if map_data.has_method("province_at") else 0
	var raw := PackedVector2Array([start])
	var path: Array = []
	if from > 0:
		path = sim.military.find_path(int(a["n"]), from, tgt, 1500)
	for q in path:
		raw.append(sim.campaign._wrap_lerp(raw[-1], map_data.get_province(int(q))["center"], 1.0))
	if path.is_empty() or raw.size() < 3:
		var d := end - start
		var bend := Vector2(-d.y, d.x) * 0.12
		raw = PackedVector2Array()
		for i in 21:
			var t := float(i) / 20.0
			raw.append(start.lerp(end, t) + bend * 4.0 * t * (1.0 - t))
	# Chaikin smoothing, ends kept
	for it in 3:
		var nx := PackedVector2Array([raw[0]])
		for i in raw.size() - 1:
			nx.append(raw[i].lerp(raw[i + 1], 0.25))
			nx.append(raw[i].lerp(raw[i + 1], 0.75))
		nx.append(raw[-1])
		raw = nx
	_route_cache[key] = raw
	return raw


func _draw_arrow(a: Dictionary, tgt: int, zoom: float, view: Rect2, shifts: Array, now: float, fx: int) -> void:
	var fr := sim.fronts
	var end: Vector2 = map_data.get_province(tgt)["center"]
	var line: Array = fr.army_line(a) if int(a["vs"]) != 0 else []
	var start := Vector2.ZERO
	if line.is_empty():
		var us := fr.units_in(a)
		if us.is_empty():
			return
		start = map_data.get_province(int(us[0]["p"]))["center"]
	else:
		var best := INF
		for p in line:
			var c: Vector2 = sim.campaign._wrap_lerp(end, map_data.get_province(int(p))["center"], 1.0)
			var d := c.distance_to(end)
			if d < best:
				best = d
				start = c
	end = sim.campaign._wrap_lerp(start, end, 1.0)
	var d := end - start
	if d.length() < 2.0:
		return
	var go := bool(a["go"])
	var pts := _arrow_route(a, start, end, tgt)
	var w := maxf(9.0 / zoom, 2.0)
	var col := Color("d8452f") if go else Color(0.86, 0.36, 0.24, 0.55)
	if go and fx > 0:
		col = col.lerp(Color("ff8a5a"), 0.5 + 0.5 * sin(now * 4.0))
	var head := 26.0 / zoom
	var tip := pts[-1]
	var dirv := (pts[-1] - pts[-3]).normalized()
	var base := tip - dirv * head
	var side := Vector2(-dirv.y, dirv.x) * head * 0.62
	# the shaft stops at the head
	var shaft := PackedVector2Array()
	for p in pts:
		if p.distance_to(start) < start.distance_to(base):
			shaft.append(p)
	shaft.append(base)
	for dx in shifts:
		var off := Vector2(dx, 0)
		if not view.grow(200).has_point(tip + off) and not view.grow(200).has_point(start + off):
			continue
		var sh := PackedVector2Array()
		for p in shaft:
			sh.append(p + off)
		draw_polyline(sh, Color(0.05, 0.03, 0.02, 0.85), w + 3.0 / zoom, true)
		draw_polyline(sh, col, w, true)
		var tri := PackedVector2Array([tip + off, base + side + off, base - side + off])
		draw_colored_polygon(tri, Color(0.05, 0.03, 0.02, 0.85))
		var tri2 := PackedVector2Array([tip + off - dirv * 2.0 / zoom, base + side * 0.8 + off + dirv * 1.2 / zoom, base - side * 0.8 + off + dirv * 1.2 / zoom])
		draw_colored_polygon(tri2, col)
		# the plan's readiness, on a tag at the foot of the arrow
		var pct := int(round(float(a["plan"]) / Fronts.PLAN_MAX * 100.0))
		var txt := ("%s 공세 중" % a["name"]) if go else ("%s 계획 %d%%" % [a["name"], pct])
		draw_set_transform(start + off + Vector2(0, -22.0 / zoom), 0.0, Vector2.ONE / zoom)
		var fs := 13
		var tw := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		draw_rect(Rect2(Vector2(-tw * 0.5 - 6, -fs - 2), Vector2(tw + 12, fs + 8)), Color(0.06, 0.045, 0.03, 0.9))
		if not go:
			draw_rect(Rect2(Vector2(-tw * 0.5 - 6, 4), Vector2((tw + 12) * clampf(float(a["plan"]) / Fronts.PLAN_MAX, 0.0, 1.0), 2)), UiTheme.GILT)
		draw_string(font, Vector2(-tw * 0.5, -1), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, UiTheme.IVORY)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


# ================================================================== hovered mark

## The mark under the cursor is lit and outlined, so the player sees what a
## click would pick. The layer redraws only when the mark under it changes.
var _hover_key := -1          ## first unit id of the hovered mark, -1 for none
var _hover_at := Vector2.ZERO


func hover_at(local: Vector2, off: bool) -> void:
	var key := -1
	if not off:
		var ids := hit_ids(local)
		if not ids.is_empty():
			key = int(ids[0])
	_hover_at = local
	if key != _hover_key:
		_hover_key = key
		queue_redraw()


func _draw_hover_mark() -> void:
	if _hover_key < 0:
		return
	for i in range(hits.size() - 1, -1, -1):
		var h: Array = hits[i]
		var ids: Array = h[1]
		if not ids.is_empty() and int(ids[0]) == _hover_key:
			var r: Rect2 = h[0]
			var z := maxf(get_global_transform_with_canvas().get_scale().x, 0.01)
			var g := r.grow(2.0 / z)
			draw_rect(g, Color(1.0, 0.96, 0.75, 0.16), true)
			draw_rect(g, Color(1.0, 0.9, 0.55, 0.95), false, 2.0 / z)
			return
	_hover_key = -1     # the mark is gone (moved off screen, died)
