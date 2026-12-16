class_name SkillTreeScreen
extends Control
## The full-screen research tree and 노선 tree: one painted silk scroll, steps
## as bronze plaques joined by ink to what they need, columns left to right by
## how many steps lie before them. The step under way carries a red seal.
## Drag to move, wheel to zoom, click to pick (or to queue the way to it),
## Esc or 닫기 to go back.

signal closed
signal picked(id: String)

const NODE := Vector2(192, 54)
const GAP := Vector2(60, 10)
const LANE_GAP := 22.0
const LANE_W := 92.0          ## lane titles on the left (research only)
const HEAD_H := 86.0
const SILK := Color("e3d3a6")
const SILK_DEEP := Color("c9b27a")
const INK := Color("2b2116")
const INK_SOFT := Color("5a4630")
const BRONZE := Color("8a6a2e")
const BRONZE_HI := Color("d2ab58")
const SEAL := Color("a8322a")
const PATINA := Color("3f7a62")

var sim: Simulation
var nation: NationRegistry.Nation
var kind := "research"        ## "research" or "route"
var _items: Array = []         ## {id, name, icon, col, req: Array, rect: Rect2, short: String}
var _by_id := {}
var _lanes: Array = []         ## [name, y0, y1, col]
var _world := Vector2.ZERO     ## size of the laid-out tree
var _pan := Vector2.ZERO
var _zoom := 1.0
var _hover := ""
var _drag := false
var _drag_moved := 0.0
var _status := ""
var _built_set := ""           ## the 노선 set the route tree was laid out for
var _close_rect := Rect2()
var _font: Font
var _bold: Font


func open(s: Simulation, n: NationRegistry.Nation, which: String) -> void:
	sim = s
	nation = n
	kind = which
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_ALL
	_font = UiTheme.regular if UiTheme.regular != null else ThemeDB.fallback_font
	_bold = UiTheme.bold if UiTheme.bold != null else _font
	tooltip_text = " "
	rebuild()
	_fit.call_deferred()
	# time runs on under the page in real time: redraw now and then to show it
	var t := Timer.new()
	t.wait_time = 0.5
	t.autostart = true
	t.timeout.connect(func():
		if kind == "route" and (nation.route_set != _built_set or _items.size() != sim.politics.route_nodes(nation.route_set).size()):
			# the nation moved on to another set (e.g. '시대의 과제'): lay it out anew
			var moved := nation.route_set != _built_set
			rebuild()
			if moved:
				_fit()
		_refresh_tip()
		queue_redraw())
	add_child(t)
	grab_focus.call_deferred()


## Lays the tree out again from the simulation (after a pick or a new turn).
func rebuild() -> void:
	_items.clear()
	_by_id.clear()
	_lanes.clear()
	if nation == null:
		return
	if kind == "research":
		_build_research()
	else:
		_build_route()
	queue_redraw()


func _depths(reqs: Dictionary) -> Dictionary:
	var depth := {}
	for _i in reqs.size() + 1:
		for id in reqs:
			var d := 0
			for r in reqs[id]:
				if depth.has(r):
					d = maxi(d, int(depth[r]) + 1)
			depth[id] = d
	return depth


func _build_research() -> void:
	var reqs := {}
	var techs := []
	for t in sim.rules.techs:
		if t.get("era") == sim.era:
			techs.append(t)
			reqs[t["id"]] = t.get("requires", []).filter(func(r): return sim.rules.tech(r).get("era") == sim.era)
	var depth := _depths(reqs)
	var y := 0.0
	for ck in ["military", "economy", "works", "science", "civic"]:
		var c: Dictionary = sim.rules.tech_cats.get(ck, {})
		var per_col := {}
		var any := false
		for t in techs:
			if String(t.get("cat", "")) != ck:
				continue
			any = true
			var d: int = depth[t["id"]]
			var row: int = per_col.get(d, 0)
			per_col[d] = row + 1
			var r := Rect2(Vector2(LANE_W + d * (NODE.x + GAP.x), y + row * (NODE.y + GAP.y)), NODE)
			_add(t["id"], String(t["name"]), String(t.get("icon", "research")), Color(String(c.get("color", "d2ab58"))), reqs[t["id"]], r)
		if not any:
			continue
		var rows := 0
		for d in per_col:
			rows = maxi(rows, per_col[d])
		var h := rows * (NODE.y + GAP.y) - GAP.y
		_lanes.append([String(c.get("name", ck)), y, y + h, Color(String(c.get("color", "d2ab58"))), String(c.get("icon", "research"))])
		y += h + LANE_GAP
	# leftovers with a kind not in the five
	for t in techs:
		if not _by_id.has(t["id"]):
			var d: int = depth[t["id"]]
			_add(t["id"], String(t["name"]), String(t.get("icon", "research")), BRONZE_HI, reqs[t["id"]], Rect2(Vector2(LANE_W + d * (NODE.x + GAP.x), y), NODE))
			y += NODE.y + GAP.y
	_finish_world()


func _build_route() -> void:
	_built_set = nation.route_set
	var nodes: Array = sim.politics.route_nodes(nation.route_set)
	var reqs := {}
	for node in nodes:
		reqs[node["id"]] = node.get("requires_all", []) + node.get("requires_any", [])
	var depth := _depths(reqs)
	var per_col := {}
	for node in nodes:
		var d: int = depth[node["id"]]
		var row: int = per_col.get(d, 0)
		per_col[d] = row + 1
		var ik := RouteGraph.node_icon(node)
		_add(node["id"], String(node.get("name", "")), ik, UiTheme.cat(ik), reqs[node["id"]],
			Rect2(Vector2(d * (NODE.x + GAP.x), row * (NODE.y + GAP.y + 10.0)), NODE))
	# centre each column on the tallest one
	var tallest := 0
	for d in per_col:
		tallest = maxi(tallest, per_col[d])
	for it in _items:
		var d: int = depth[it["id"]]
		var shift: float = (tallest - int(per_col[d])) * (NODE.y + GAP.y + 10.0) * 0.5
		it["rect"] = Rect2((it["rect"] as Rect2).position + Vector2(0, shift), NODE)
	_finish_world()


func _add(id: String, nm: String, icon: String, col: Color, req: Array, r: Rect2) -> void:
	var it := {"id": id, "name": nm, "icon": icon, "col": col, "req": req, "rect": r,
		"short": _ellipsis(nm, NODE.x - 82.0, 16)}
	_items.append(it)
	_by_id[id] = it


func _finish_world() -> void:
	_world = Vector2.ZERO
	for it in _items:
		var r: Rect2 = it["rect"]
		_world = _world.max(r.end)


func _ellipsis(text: String, room: float, fs: int) -> String:
	if _bold.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x <= room:
		return text
	var s := text
	while s.length() > 1 and _bold.get_string_size(s + "…", HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > room:
		s = s.left(s.length() - 1)
	return s + "…"


## Zoom and pan so the whole tree fits under the title band.
func _fit() -> void:
	var view := Vector2(size.x - 80.0, size.y - HEAD_H - 70.0)
	if _world.x <= 0.0 or view.x <= 0.0:
		return
	_zoom = clampf(minf(view.x / _world.x, view.y / maxf(_world.y, 1.0)), 0.78, 1.25)
	_pan = Vector2(maxf(40.0, (size.x - _world.x * _zoom) * 0.5), HEAD_H + 24.0 + maxf(0.0, (view.y - _world.y * _zoom) * 0.5))
	queue_redraw()


# ------------------------------------------------------------------ state

func state(id: String) -> String:
	if kind == "research":
		if nation.techs.has(id):
			return "done"
		if id == nation.research_tech:
			return "active"
		if sim.economy.can_research(nation, id):
			return "open"
		return "locked"
	var node: Dictionary = sim.rules.route_node(nation.route_set, id)
	if id in nation.route_done and not node.get("repeatable", false):
		return "done"
	if id == nation.route_node:
		return "active"
	for x in node.get("excludes", []):
		if x in nation.route_done:
			return "closed"
	if sim.politics.node_available(nation, node):
		return "open"
	return "locked"


func _queue() -> Array:
	return sim.pick_queue["tech" if kind == "research" else "route"]


func _progress(id: String) -> float:
	if kind == "research":
		return nation.research_progress / maxf(sim.economy.tech_cost(nation, id), 1.0)
	if id != nation.route_node:
		return 0.0
	return sim.politics.route_fraction(nation)


func _time_left(id: String) -> String:
	if kind == "research":
		var per := float(nation.last.get("research", 0.0))
		var have := nation.research_progress if id == nation.research_tech else 0.0
		var c := sim.economy.tech_cost(nation, id)
		return months_text(sim, sim.economy.steps_to(c - have, per, "research", c))
	var node: Dictionary = sim.rules.route_node(nation.route_set, id)
	return sim.politics.route_left_text(nation, node)


## Time as the top bar counts it: "5년 2개월" rather than "62개월" (turns stay "턴").
static func months_text(s: Simulation, m: int) -> String:
	if not s.realtime:
		return s.economy.time_text(m)
	if m >= 999:
		return "아주 오래"
	if m < 12:
		return "%d개월" % maxi(m, 1)
	var y := m / 12
	var r := m % 12
	if y >= 10:
		return "약 %d년" % roundi(m / 12.0)    # long waits: whole years, so the plaque's line fits
	return ("%d년" % y) if r == 0 else ("%d년 %d개월" % [y, r])


# ------------------------------------------------------------------ picking

## The steps still missing before id, in an order that can be followed, id last.
func path_to(id: String) -> Array:
	var out := []
	_walk(id, out, {})
	return out


func _walk(id: String, out: Array, seen: Dictionary) -> void:
	if seen.has(id) or state(id) == "done":
		return
	seen[id] = true
	if kind == "research":
		for r in sim.rules.tech(id).get("requires", []):
			if _by_id.has(r):
				_walk(r, out, seen)
	else:
		var node: Dictionary = sim.rules.route_node(nation.route_set, id)
		for r in node.get("requires_all", []):
			_walk(r, out, seen)
		var any: Array = node.get("requires_any", [])
		var met := any.is_empty()
		for r in any:
			if r in nation.route_done:
				met = true
		if not met:
			_walk(any[0], out, seen)
	out.append(id)


## What a click on a step does. Returns the line shown under the title.
func choose(id: String) -> String:
	var st := state(id)
	var q := _queue()
	var nm: String = _by_id[id]["name"] if _by_id.has(id) else id
	match st:
		"done":
			return "%s: 이미 마쳤습니다." % nm
		"active":
			return "%s: 지금 진행 중입니다." % nm
		"closed":
			return "%s: 다른 길을 골라서 갈 수 없습니다." % nm
	var path := path_to(id)
	for p in path:
		if kind == "route" and state(p) == "closed":
			return "%s: 가는 길이 닫혀 있습니다." % nm
	q.clear()
	if kind == "research":
		var first: String = path[0]
		if sim.economy.can_research(nation, first):
			nation.research_tech = first
			path.pop_front()
		q.append_array(path)
		picked.emit(id)
		rebuild()
		if path.is_empty():
			return "%s 연구를 시작합니다." % nm
		return "%s까지 %d단계를 차례로 연구합니다." % [nm, path.size() + (1 if nation.research_tech != "" else 0)]
	# 노선: a step under way can't be dropped, so the rest waits in the queue
	if nation.route_node == "" and sim.politics.start_node(nation, path[0]):
		path.pop_front()
	q.append_array(path)
	picked.emit(id)
	rebuild()
	if path.is_empty():
		return "%s 노선을 시작합니다." % nm
	return "%s까지 %d단계를 예약했습니다." % [nm, path.size()]


# ------------------------------------------------------------------ input

func _to_world(p: Vector2) -> Vector2:
	return (p - _pan) / _zoom


func _node_at(p: Vector2) -> String:
	var w := _to_world(p)
	for it in _items:
		if (it["rect"] as Rect2).has_point(w):
			return it["id"]
	return ""


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			if mb.pressed:
				var before := _to_world(mb.position)
				_zoom = clampf(_zoom * (1.12 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.12), 0.4, 2.0)
				_pan = mb.position - before * _zoom
				queue_redraw()
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_drag = true
				_drag_moved = 0.0
			else:
				_drag = false
				if _drag_moved < 6.0:
					if _close_rect.has_point(mb.position):
						close()
					else:
						var id := _node_at(mb.position)
						if id != "":
							_status = choose(id)
							queue_redraw()
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			close()
			accept_event()
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _drag:
			_pan += mm.relative
			_drag_moved += mm.relative.length()
			queue_redraw()
		var h := _node_at(mm.position)
		if h != _hover:
			_hover = h
			queue_redraw()
	elif event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		close()
		accept_event()


func _unhandled_key_input(event: InputEvent) -> void:
	if visible and event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		close()
		get_viewport().set_input_as_handled()


func close() -> void:
	closed.emit()
	queue_free()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and not _items.is_empty():
		_fit()


## The tooltip shown for a node keeps the same text while the mouse stays on
## that node: Godot drops a tooltip whose text changed under the cursor, and
## with time running the days left change every moment (a blinking tip).
## The shown tip is refreshed in place instead (_refresh_tip, on the timer).
var _tip_id := ""
var _tip_text := ""
var _tip_label: RichTextLabel


func _get_tooltip(at: Vector2) -> String:
	var id := _node_at(at)
	if id == "":
		_tip_id = ""
		return ""
	if id == _tip_id:
		return _tip_text
	_tip_id = id
	_tip_text = _tip_for(id)
	return _tip_text


func _refresh_tip() -> void:
	if _tip_id == "" or _tip_label == null or not is_instance_valid(_tip_label) or not _tip_label.is_visible_in_tree():
		return
	var now := _tip_for(_tip_id)
	if now != _tip_text:
		_tip_label.text = RichTip.colorize(now)    # same text kept for Godot's check, new figures shown


func _tip_for(id: String) -> String:
	var st := state(id)
	var lines := []
	if kind == "research":
		var t := sim.rules.tech(id)
		var c := sim.rules.tech_cat(id)
		lines.append("%s (%s)" % [t.get("name", id), c.get("name", "")])
		lines.append("비용 %d점, %s" % [int(sim.economy.tech_cost(nation, id)), _time_left(id)])
		if String(t.get("desc", "")) != "":
			lines.append(String(t["desc"]))
		var stt := UiText.stats(t.get("stats", {}), sim)
		if stt != "":
			lines.append(stt)
		var req: Array = t.get("requires", [])
		if not req.is_empty():
			lines.append("먼저 배울 것: %s" % ", ".join(req.map(func(r): return sim.rules.tech(r).get("name", r))))
	else:
		var node: Dictionary = sim.rules.route_node(nation.route_set, id)
		lines.append(String(node.get("name", "")))
		lines.append("걸리는 시간 %s%s" % [_time_left(id), ", 갈림길" if node.get("branch", false) else ""])
		if String(node.get("desc", "")) != "":
			lines.append(String(node["desc"]))
		var fx := UiText.effects(node.get("effects", {}), sim)
		if fx != "":
			lines.append(fx)
		var cond := _cond_text(node.get("conditions", {}))
		if cond != "":
			lines.append("조건: " + cond)
	match st:
		"open":
			lines.append("\n누르면 바로 고릅니다." if kind == "research" or nation.route_node == "" else "\n누르면 지금 노선이 끝난 뒤 시작하도록 예약합니다.")
		"locked":
			lines.append("\n앞 단계가 남았습니다. 누르면 가는 길을 차례로 예약합니다.")
		"closed":
			lines.append("\n다른 길을 골라서 닫혔습니다.")
		"done":
			lines.append("\n이미 마쳤습니다.")
	return "\n".join(lines)


## A 노선 step's conditions in words: "땅 24곳 이상, 서기 200년부터".
func _cond_text(cond: Dictionary) -> String:
	var out := []
	for k in cond:
		var v = cond[k]
		match k:
			"min_provinces": out.append("땅 %d곳 이상" % int(v))
			"min_year": out.append(("서기 %d년부터" % int(v)) if float(v) > 0.0 else ("기원전 %d년부터" % int(-float(v))))
			"min_stability": out.append("안정 %d 이상" % int(v))
			"max_stability": out.append("안정 %d 이하" % int(v))
			"at_war": out.append("전쟁 중" if bool(v) else "평화로울 때")
			"has_tech": out.append("기술 %s" % String(sim.rules.tech(String(v)).get("name", v)))
			"neighbor_tag":
				var o := sim.nation_by_tag(String(v))
				out.append("%s와 이웃" % (o.name if o != null else String(v)))
			"ideology": out.append("정체 %s" % ", ".join((v as Array).map(func(i): return sim.rules.ideology_name(String(i)))))
	return ", ".join(out)


func _make_custom_tooltip(for_text: String) -> Object:
	_tip_label = RichTip.make(for_text) as RichTextLabel
	return _tip_label


# ------------------------------------------------------------------ drawing

func _draw() -> void:
	if nation == null:
		return
	var full := Rect2(Vector2.ZERO, size)
	# the silk, darker towards its edges like an old painted scroll
	draw_rect(full, SILK)
	for i in 6:
		var k := float(i) / 6.0
		var inset := minf(size.x, size.y) * 0.035 * i
		draw_rect(Rect2(Vector2(inset, inset), size - Vector2(inset, inset) * 2.0), Color(SILK_DEEP, 0.10 * (1.0 - k)), false, minf(size.x, size.y) * 0.035)
	draw_set_transform(_pan, 0.0, Vector2(_zoom, _zoom))
	_draw_lanes()
	_draw_links()
	var q := _queue()
	for it in _items:
		_draw_node(it, q)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	_draw_head()


func _draw_lanes() -> void:
	for lane in _lanes:
		var y0: float = lane[1]
		var y1: float = lane[2]
		var col: Color = lane[3]
		draw_rect(Rect2(Vector2(-12, y0 - 9), Vector2(_world.x + 24, y1 - y0 + 18)), Color(INK, 0.05))
		draw_rect(Rect2(Vector2(-12, y0 - 9), Vector2(5, y1 - y0 + 18)), col.darkened(0.35))
		var ic := UiIcons.tex(String(lane[4]), 30, col.darkened(0.45))
		var mid := (y0 + y1) * 0.5
		draw_texture_rect(ic, Rect2(Vector2(14, mid - 30), Vector2(30, 30)), false)
		draw_string(_bold, Vector2(4, mid + 18), String(lane[0]), HORIZONTAL_ALIGNMENT_CENTER, 52, 15, INK)


func _draw_links() -> void:
	for it in _items:
		var r: Rect2 = it["rect"]
		for req in it["req"]:
			if not _by_id.has(req):
				continue
			var a: Rect2 = _by_id[req]["rect"]
			var p0 := Vector2(a.end.x, a.position.y + a.size.y * 0.5)
			var p1 := Vector2(r.position.x, r.position.y + r.size.y * 0.5)
			var done := state(req) == "done"
			var col := INK if done else Color(INK_SOFT, 0.32)
			var w := 3.0 if done else 1.4
			var dx := (p1.x - p0.x) * 0.5
			var prev := p0
			for s in range(1, 13):
				var t := float(s) / 12.0
				var u := 1.0 - t
				var p := p0 * u * u * u + (p0 + Vector2(dx, 0)) * 3.0 * u * u * t + (p1 - Vector2(dx, 0)) * 3.0 * u * t * t + p1 * t * t * t
				draw_line(prev, p, col, w, true)
				prev = p
			draw_circle(p1 - Vector2(3, 0), 3.5 if done else 2.5, col)


func _draw_node(it: Dictionary, q: Array) -> void:
	var r: Rect2 = it["rect"]
	var id: String = it["id"]
	var st := state(id)
	var col: Color = it["col"]
	var hover := id == _hover
	var fill := Color("efe3bf")
	var edge := INK_SOFT
	var text := INK
	var edge_w := 1.5
	match st:
		"done":
			fill = BRONZE
			edge = Color("4a3615")
			text = Color("fbf3dc")
		"active":
			fill = Color("f6ecd0")
			edge = SEAL
			edge_w = 3.0
		"open":
			fill = Color("fbf3dc") if not hover else Color("fff8e6")
			edge = BRONZE_HI.darkened(0.15)
			edge_w = 3.5
		"locked", "closed":
			fill = Color("d8c79c")
			edge = Color(INK_SOFT, 0.5)
			text = Color(INK, 0.55)
	if st == "open":
		draw_rect(r.grow(4.0), Color(BRONZE_HI, 0.35 if not hover else 0.6), false, 4.0)
	draw_rect(Rect2(r.position + Vector2(3, 4), r.size), Color(INK, 0.18))
	draw_rect(r, fill)
	if st == "done":
		draw_rect(Rect2(r.position, Vector2(r.size.x, 6)), BRONZE_HI.darkened(0.1))
	draw_rect(r, edge, false, edge_w)
	if hover and st != "open":
		draw_rect(r.grow(2.0), Color(INK, 0.5), false, 1.5)
	# picture in a disc of its colour
	var cc := r.position + Vector2(28, r.size.y * 0.5)
	var disc := col.darkened(0.5) if st != "locked" and st != "closed" else Color(INK_SOFT, 0.35)
	draw_circle(cc, 18.0, disc)
	draw_circle(cc, 18.0, Color(INK, 0.6), false, 1.5, true)
	draw_texture_rect(UiIcons.tex(String(it["icon"]), 26, col.lightened(0.35) if st != "locked" else Color("e9dcb7")), Rect2(cc - Vector2(13, 13), Vector2(26, 26)), false)
	var tx := r.position.x + 54.0
	var room := r.size.x - 82.0   ## leaves the corner free for the lock, tick or seal
	var right_room := room
	if st == "active":
		right_room -= 14.0
	var nm: String = it["short"] if right_room >= room else _ellipsis(String(it["name"]), right_room, 16)
	draw_string(_bold, Vector2(tx, r.position.y + 23), nm, HORIZONTAL_ALIGNMENT_LEFT, right_room, 16, text)
	var sub := ""
	var sub_col := Color(text, 0.75)
	match st:
		"done":
			sub = "마침"
		"active":
			sub = "%s 남음" % _time_left(id)
			sub_col = SEAL
		"open":
			sub = _time_left(id) + (", %d점" % int(sim.economy.tech_cost(nation, id)) if kind == "research" else "")
			sub_col = Color("6a4a20")
		"closed":
			sub = "닫힌 길"
		"locked":
			sub = "앞 단계 필요"
	var qi := q.find(id)
	if qi >= 0:
		sub = "예약 %d번째" % (qi + 1)
		sub_col = PATINA.darkened(0.2)
	draw_string(_font, Vector2(tx, r.position.y + 43), sub, HORIZONTAL_ALIGNMENT_LEFT, right_room, 13, sub_col)
	if st == "locked" or st == "closed":
		_draw_lock(r.end - Vector2(16, r.size.y - 12))
	if st == "done":
		_draw_check(r.end - Vector2(18, r.size.y - 14))
	if qi >= 0:
		draw_circle(r.position + Vector2(r.size.x - 4, 4), 10.0, PATINA)
		draw_string(_bold, r.position + Vector2(r.size.x - 14, 9), str(qi + 1), HORIZONTAL_ALIGNMENT_CENTER, 20, 13, Color("fbf3dc"))
	if st == "active":
		# the red seal: a ring that fills with the progress, the share inside
		var sc := Vector2(r.end.x - 22, r.position.y + r.size.y * 0.5)
		var p := clampf(_progress(id), 0.0, 1.0)
		draw_circle(sc, 16.0, SEAL)
		draw_arc(sc, 19.5, -PI * 0.5, -PI * 0.5 + TAU, 40, Color(SEAL, 0.25), 3.0, true)
		if p > 0.0:
			draw_arc(sc, 19.5, -PI * 0.5, -PI * 0.5 + TAU * p, 40, SEAL, 3.0, true)
		draw_string(_bold, sc + Vector2(-17, 5), "%d%%" % int(p * 100.0), HORIZONTAL_ALIGNMENT_CENTER, 34, 12, Color("fbf3dc"))


func _draw_lock(c: Vector2) -> void:
	var ink := Color(INK, 0.55)
	draw_arc(c + Vector2(0, -2), 4.5, PI, TAU, 10, ink, 2.0, true)
	draw_rect(Rect2(c + Vector2(-6, -2), Vector2(12, 9)), ink)


func _draw_check(c: Vector2) -> void:
	var w := Color("fbf3dc")
	draw_polyline(PackedVector2Array([c + Vector2(-6, 0), c + Vector2(-2, 4), c + Vector2(6, -5)]), w, 2.5, true)


func _draw_head() -> void:
	var band := Rect2(0, 0, size.x, HEAD_H)
	draw_rect(band, INK)
	draw_rect(Rect2(0, HEAD_H - 4, size.x, 4), BRONZE)
	var title := ""
	var line := ""
	if kind == "research":
		title = "연구 나무"
		if nation.research_tech != "":
			line = "연구 중: %s, %s 남음" % [sim.rules.tech(nation.research_tech).get("name", ""), _time_left(nation.research_tech)]
		elif sim.economy.available_techs(nation).is_empty():
			line = "이 시대에 더 배울 기술이 없습니다."
		else:
			line = "빈 연구 슬롯: 밝게 빛나는 기술을 눌러 고르세요. 모아 둔 점수 %d점은 고른 기술에 들어갑니다." % int(nation.research_progress)
	else:
		title = "노선: %s" % sim.rules.routes.get(nation.route_set, {}).get("name", "노선 없음")
		if nation.route_node != "":
			line = "진행 중: %s, %s 남음" % [sim.rules.route_node(nation.route_set, nation.route_node).get("name", ""), _time_left(nation.route_node)]
		elif sim.politics.available_nodes(nation).is_empty():
			line = "이 노선에서 지금 고를 칸이 없습니다."
		else:
			line = "빈 노선 슬롯: 밝게 빛나는 칸을 눌러 다음 노선을 고르세요."
	var disp: Font = UiTheme.display if UiTheme.display != null else _bold
	draw_string(disp, Vector2(36, 44), title, HORIZONTAL_ALIGNMENT_LEFT, size.x * 0.5, 30, Color("f4efe4"))
	var empty := line.begins_with("빈 ")
	draw_string(_font, Vector2(38, 72), line, HORIZONTAL_ALIGNMENT_LEFT, size.x - 260.0, 15, BRONZE_HI if empty else Color("c3bcad"))
	# close
	_close_rect = Rect2(size.x - 150, 20, 122, 44)
	draw_rect(_close_rect, Color("3a2c1c"))
	draw_rect(_close_rect, BRONZE_HI, false, 2.0)
	draw_string(_bold, _close_rect.position + Vector2(0, 29), "닫기 (Esc)", HORIZONTAL_ALIGNMENT_CENTER, _close_rect.size.x, 16, Color("f4efe4"))
	# key and status along the foot
	var foot := Rect2(0, size.y - 40, size.x, 40)
	draw_rect(foot, Color(INK, 0.85))
	var x := 30.0
	for k in [["마침", BRONZE, false], ["진행 중", SEAL, false], ["고를 수 있음", BRONZE_HI, true], ["앞 단계 필요", Color("d8c79c"), false]]:
		draw_rect(Rect2(x, size.y - 27, 16, 14), k[1])
		if k[2]:
			draw_rect(Rect2(x - 2, size.y - 29, 20, 18), Color("fbf3dc"), false, 1.5)
		draw_string(_font, Vector2(x + 22, size.y - 15), k[0], HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color("e9dcb7"))
		x += 40.0 + _font.get_string_size(k[0], HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
	var help := _status if _status != "" else "끌어서 옮기고, 휠로 확대합니다. 앞 단계가 남은 칸을 누르면 가는 길을 차례로 예약합니다."
	draw_string(_font, Vector2(x + 20, size.y - 15), help, HORIZONTAL_ALIGNMENT_LEFT, maxf(size.x - x - 40.0, 10.0), 14, BRONZE_HI if _status != "" else Color("c3bcad"))
