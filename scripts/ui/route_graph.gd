class_name RouteGraph
extends Control
## Draws a nation's route set as a graph: rows by depth (how many steps of
## requirements lie before a node), lines from each node to what it needs.

signal node_chosen(node_id: String)

const BOX := Vector2(150, 44)
const GAP := Vector2(14, 26)
const MIN_W := 124.0      ## narrower than this and a name no longer fits

var sim: Simulation
var nation: NationRegistry.Nation
var interactive := true
var _rects := {}          ## node id -> Rect2
var _hover := ""


func show_set(s: Simulation, n: NationRegistry.Nation, can_click: bool) -> void:
	sim = s
	nation = n
	interactive = can_click
	_layout()
	queue_redraw()


func _layout() -> void:
	_rects.clear()
	if nation == null:
		return
	var nodes: Array = sim.politics.route_nodes(nation.route_set)
	var depth := {}
	for i in nodes.size() + 1:
		for node in nodes:
			var d := 0
			for r in node.get("requires_all", []) + node.get("requires_any", []):
				if depth.has(r):
					d = maxi(d, int(depth[r]) + 1)
			depth[node["id"]] = d
	var rows := {}
	for node in nodes:
		var d: int = depth[node["id"]]
		if not rows.has(d):
			rows[d] = []
		rows[d].append(node["id"])
	var width := maxf(size.x, 320.0)
	# a row of four in a narrow drawer cut names to three letters ("국경 봉"):
	# such a row is laid out over two lines instead, each box wide enough to read
	var fit := maxi(1, int((width + GAP.x) / (MIN_W + GAP.x)))
	var y := 0.0
	var ds := rows.keys()
	ds.sort()
	for d in ds:
		var ids: Array = rows[d]
		var start := 0
		while start < ids.size():
			var chunk: Array = ids.slice(start, start + fit)
			start += fit
			var per := chunk.size()
			var bw := minf(BOX.x, (width - GAP.x * (per - 1)) / per)
			var total := bw * per + GAP.x * (per - 1)
			var x0 := (width - total) * 0.5
			for i in per:
				_rects[chunk[i]] = Rect2(Vector2(x0 + i * (bw + GAP.x), y), Vector2(bw, BOX.y))
			y += BOX.y + (GAP.y if start >= ids.size() else GAP.y * 0.4)
	custom_minimum_size = Vector2(0, y)


## The picture for a route step, from what it mostly does: its lasting
## effect first, then the one-off ones in rough order of weight.
static func node_icon(node: Dictionary) -> String:
	var fx: Dictionary = node.get("effects", {})
	if fx.has("set_gov"):
		return "crown"
	var st: Dictionary = fx.get("modifier", {}).get("stats", {}) if fx.get("modifier") is Dictionary else {}
	for pair in [["combat", "army"], ["manpower", "manpower"], ["defense", "walls"], ["research", "research"],
			["tax", "gold"], ["production", "production"], ["food", "farm"], ["growth", "farm"],
			["stability", "stability"], ["revive", "laurel"]]:
		if st.has(pair[0]) and float(st[pair[0]]) > 0.0:
			return pair[1]
	for pair in [["units", "army"], ["divisions", "army"], ["claims", "land"], ["tech", "research"],
			["build", "production"], ["gold", "gold"], ["pop_growth", "farm"], ["ally_tag", "alliance"],
			["relations_tag", "diplomacy"], ["relations_neighbors", "diplomacy"], ["support", "politics"],
			["manpower", "manpower"], ["stability", "stability"]]:
		if fx.has(pair[0]):
			return pair[1]
	return "route"


func _state(node: Dictionary) -> String:
	if node["id"] in nation.route_done and not node.get("repeatable", false):
		return "done"
	if node["id"] == nation.route_node:
		return "active"
	for x in node.get("excludes", []):
		if x in nation.route_done:
			return "closed"
	if sim.politics.node_available(nation, node):
		return "open"
	return "locked"


func _draw() -> void:
	if nation == null:
		return
	var font := UiTheme.regular
	var nodes: Array = sim.politics.route_nodes(nation.route_set)
	for node in nodes:
		var r: Rect2 = _rects[node["id"]]
		for req in node.get("requires_all", []) + node.get("requires_any", []):
			if _rects.has(req):
				var a: Rect2 = _rects[req]
				var col := UiTheme.GILT if req in nation.route_done else UiTheme.GILT_DARK.darkened(0.3)
				draw_line(a.position + Vector2(a.size.x * 0.5, a.size.y), r.position + Vector2(r.size.x * 0.5, 0), col, 1.5)
	for node in nodes:
		var r: Rect2 = _rects[node["id"]]
		var st := _state(node)
		var fill := UiTheme.UMBER
		var edge := UiTheme.GILT_DARK
		var text_col := UiTheme.IVORY_DIM
		match st:
			"done":
				fill = UiTheme.VERDIGRIS.darkened(0.35)
				edge = UiTheme.VERDIGRIS
				text_col = UiTheme.IVORY
			"active":
				edge = UiTheme.GILT
				text_col = UiTheme.IVORY
			"open":
				edge = UiTheme.GILT
				text_col = UiTheme.IVORY
				if _hover == node["id"] and interactive:
					fill = UiTheme.UMBER.lightened(0.12)
			"closed":
				fill = UiTheme.WALNUT
				edge = UiTheme.LAKE.darkened(0.3)
				text_col = UiTheme.IVORY_DIM.darkened(0.4)
			"locked":
				fill = UiTheme.WALNUT
				text_col = UiTheme.IVORY_DIM
		draw_rect(r, fill)
		if st == "active":
			var prog := sim.politics.route_fraction(nation) if sim != null else 0.0
			draw_rect(Rect2(r.position, Vector2(r.size.x * prog, r.size.y)), UiTheme.GILT_DARK.darkened(0.2))
		draw_rect(r, edge, false, 2.0 if st in ["open", "active"] else 1.0)
		# a stripe and a picture in the colour of what the step does
		var ik := node_icon(node)
		var ic := UiTheme.cat(ik)
		if st in ["closed", "locked"]:
			ic = ic.darkened(0.45)
		draw_rect(Rect2(r.position + Vector2(1, 1), Vector2(4, r.size.y - 2)), ic)
		var isz := 22 if r.size.x >= 140.0 else 18
		var tx := UiIcons.tex(ik, isz, ic)
		draw_texture_rect(tx, Rect2(r.position + Vector2(8, (r.size.y - isz) * 0.5), Vector2(isz, isz)), false)
		var label: String = node.get("name", "")
		var tx0 := 12.0 + isz
		var room := r.size.x - tx0 - 4.0
		# a long name steps down in size before it is cut
		var fs := UiTheme.SIZE_SMALL + 2
		while fs > 11 and font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > room:
			fs -= 1
		draw_string(font, r.position + Vector2(tx0, 19), label, HORIZONTAL_ALIGNMENT_LEFT, room, fs, text_col)
		var sub := sim.decades_text(int(node.get("turns", 1)))
		if node.get("branch", false):
			sub += ", 갈림길"
		draw_string(font, r.position + Vector2(tx0, 37), sub, HORIZONTAL_ALIGNMENT_LEFT, room, 13, UiTheme.IVORY_DIM.darkened(0.1) if st in ["closed", "locked"] else UiTheme.IVORY_DIM)


func _node_at(p: Vector2) -> String:
	for id in _rects:
		if (_rects[id] as Rect2).has_point(p):
			return id
	return ""


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var h := _node_at(event.position)
		if h != _hover:
			_hover = h
			queue_redraw()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var id := _node_at(event.position)
		if id != "" and interactive:
			node_chosen.emit(id)


func _get_tooltip(at: Vector2) -> String:
	var id := _node_at(at)
	if id == "":
		return ""
	var node: Dictionary = sim.rules.route_node(nation.route_set, id)
	var txt := "%s\n%s\n\n%s" % [node.get("name", ""), node.get("desc", ""), UiText.effects(node.get("effects", {}), sim)]
	match _state(node):
		"locked":
			txt += "\n\n앞선 노선을 먼저 마쳐야 합니다"
		"closed":
			txt += "\n\n다른 길을 골라서 닫혔습니다"
	return txt


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and nation != null:
		_layout()
		queue_redraw()


func _make_custom_tooltip(for_text: String) -> Object:
	return RichTip.make(for_text)
