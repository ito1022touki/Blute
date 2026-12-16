class_name BuildPicker
extends RefCounted
## 건설 (1.2.1): building as in HOI4's construction screen. Pick a building
## first (market, farm, harbor...), then click on the map every province it
## should go to. Each click starts it there at once if the slot is free, or
## puts it in that province's queue; clicking a province where it waits takes
## it out again. "좋은 곳부터 모두" puts it in every province that can take it,
## the best first.
## While a building is picked, every province of ours shows what it yields
## (생산) and what the building would add there, so the choice can be made
## on the map: green ring = starts now, amber = joins the queue, gilt with a
## number = already ordered here (being built or waiting).
## Opened from the command bar ("건설") or with B; Esc or "닫기" ends it.

var ui: GameUI
var sel := ""                 ## the building picked, "" when closed
var open := false
var panel: PanelContainer
var layer: Marks
var _hud_ref: Control


class Marks extends Node2D:
	var picker: BuildPicker
	func _draw() -> void:
		picker._draw_marks(self)


func _init(game_ui: GameUI) -> void:
	ui = game_ui


func _me() -> NationRegistry.Nation:
	return ui.sim.player_nation() if ui.sim != null else null


func active() -> bool:
	return open and sel != ""


# ------------------------------------------------------------------ what a place can do

## "now" (starts at once), "queue" (joins the queue), "here" (already ordered
## here), "has" (already standing), or "" (cannot, see reason()).
func state(pid: int) -> String:
	var sim := ui.sim
	var me := _me()
	if me == null or sel == "" or pid <= 0 or sim.nations.owner_of[pid] != me.id:
		return ""
	var idx: int = sim.rules.building_index.get(sel, -1)
	if idx < 0:
		return ""
	if (sim.buildings[pid] >> idx) & 1 == 1:
		return "has"
	if int(sim.build_item[pid]) == idx or CityWorks.queue_of(sim, pid).has(idx):
		return "here"
	if sim.economy.can_build(me, pid, sel) == "":
		return "now"
	if int(sim.build_item[pid]) != -1 and CityWorks.can_queue(sim, me, pid, sel) == "":
		return "queue"
	return ""


func reason(pid: int) -> String:
	var me := _me()
	if me == null:
		return ""
	var why := ui.sim.economy.can_build(me, pid, sel)
	if why == "다른 공사 중입니다":
		why = CityWorks.can_queue(ui.sim, me, pid, sel)
	return why


## What the building would add in this province, as [value for sorting, words].
func gain(pid: int) -> Array:
	var sim := ui.sim
	var me := _me()
	var b := sim.rules.building(sel)
	if me == null or b.is_empty():
		return [0.0, ""]
	var y := sim.economy.province_yield(pid, me)
	var st: Dictionary = b.get("stats", {})
	var words := []
	var val := 0.0
	if st.has("tax"):
		var g := float(y["tax"]) / maxf(float(y["tax_mult"]), 0.01) * float(st["tax"])
		words.append("금 +%.2f" % g)
		val += g * 1.5
	if st.has("production"):
		var g2 := float(y["production"]) / maxf(float(y["prod_mult"]), 0.01) * float(st["production"])
		words.append("생산 +%.2f" % g2)
		val += g2 * 2.0
	if st.has("manpower"):
		var g3 := float(y["manpower"]) / maxf(float(y["mp_mult"]), 0.01) * float(st["manpower"])
		words.append("인력 +%.2f" % g3)
		val += g3 * 20.0
	if st.has("food"):
		var fm := 1.0 + sim.building_stat(pid, "food") + sim.stat(me, "food")
		var g4 := float(y["food"]) / maxf(fm, 0.01) * float(st["food"]) / 10.0
		words.append("식량 +%.1f" % g4)
		val += g4 * (3.0 if float(y["food"]) < float(y["need"]) else 1.0)
	if words.is_empty():
		# walls, temples, libraries: the bigger the town, the more it matters
		val = sim.pop[pid] * 0.01 + (5.0 if pid == me.capital else 0.0)
	return [val, " · ".join(words)]


# ------------------------------------------------------------------ actions

## A click on the map while a building is picked. Returns true if used.
func click(pid: int) -> bool:
	if not active():
		return false
	var sim := ui.sim
	var me := _me()
	if pid <= 0 or me == null:
		return true
	var nm := _name()
	match state(pid):
		"now":
			sim.economy.build(me, pid, sel)
			ui.toast("%s: %s 짓기 시작" % [sim.place_name(pid), nm])
		"queue":
			CityWorks.enqueue(sim, me, pid, sel)
			ui.toast("%s: %s 대기열에 넣음" % [sim.place_name(pid), nm])
		"here":
			var idx: int = sim.rules.building_index[sel]
			var q := CityWorks.queue_of(sim, pid)
			if q.has(idx):
				CityWorks.dequeue(sim, pid, q.find(idx))
				ui.toast("%s: 기다리던 %s 뺌" % [sim.place_name(pid), nm])
			else:
				ui.toast("%s: %s 짓는 중입니다 (도시 화면에서 구매할 수 있습니다)" % [sim.place_name(pid), nm])
		"has":
			ui.toast("%s: %s 이미 있습니다" % [sim.place_name(pid), nm])
		_:
			if sim.nations.owner_of[pid] != me.id:
				ui.toast("우리 땅을 고르세요")
			else:
				ui.toast("%s: %s" % [sim.place_name(pid), reason(pid)])
	refresh()
	return true


## Every province that can take it, the best first. Returns how many.
func all_best() -> int:
	var sim := ui.sim
	var me := _me()
	if me == null or sel == "":
		return 0
	var cands := []
	for pid in sim.provinces_of(me.id):
		var s := state(pid)
		if s == "now" or s == "queue":
			cands.append([float(gain(pid)[0]), pid])
	cands.sort_custom(func(a, b): return a[0] > b[0])
	var n := 0
	for c in cands:
		var pid := int(c[1])
		if state(pid) == "now":
			sim.economy.build(me, pid, sel)
			n += 1
		elif state(pid) == "queue" and CityWorks.enqueue(sim, me, pid, sel):
			n += 1
	ui.toast("%s: %d곳에 지시했습니다" % [_name(), n] if n > 0 else "더 지을 곳이 없습니다")
	refresh()
	return n


func pick(bid: String) -> void:
	sel = bid
	open = true
	refresh()


func toggle_open() -> void:
	if open:
		close()
	else:
		open = true
		if sel == "":
			sel = _first_buildable()
		refresh()


func close() -> void:
	open = false
	sel = ""
	refresh()


func _first_buildable() -> String:
	var me := _me()
	for b in _list():
		if me != null and (not b.has("requires_tech") or me.techs.has(b["requires_tech"])):
			return String(b["id"])
	return ""


## The buildings of this age that are not wonders.
func _list() -> Array:
	var out := []
	var sim := ui.sim
	for b in sim.rules.buildings:
		if b.get("wonder", false):
			continue
		if b.get("era") != sim.era and not (sim.era == "modern" and b.get("era") == "ancient"):
			continue
		out.append(b)
	return out


func _name(bid := "") -> String:
	var id := bid if bid != "" else sel
	var b := ui.sim.rules.building(id)
	var me := _me()
	return PeopleTraits.building_name(ui.sim, me.id if me != null else 0, id, String(b.get("name", id)))


# ------------------------------------------------------------------ panel

func _sync() -> void:
	if ui._hud != _hud_ref:
		var fresh := _hud_ref != null      # a new game or a load, not the first look
		_hud_ref = ui._hud
		panel = null
		if fresh:
			open = false
			sel = ""


func refresh() -> void:
	_sync()
	if layer == null:
		var host := ui.get_parent() as Node2D
		if host != null:
			layer = Marks.new()
			layer.picker = self
			layer.z_index = 6
			host.add_child(layer)
	if layer != null:
		layer.visible = active()
		layer.queue_redraw()
	var me := _me()
	if not open or me == null or ui._hud == null:
		if panel != null:
			panel.visible = false
		return
	if panel == null:
		panel = UiTheme.placard()
		ui._place(panel, Control.PRESET_TOP_LEFT, GameUI.MENU_W + 6, GameUI.TOP_H + 16, GameUI.MENU_W + 6 + 330, GameUI.TOP_H + 16)
		panel.mouse_filter = Control.MOUSE_FILTER_STOP
		panel.set_meta("ui_name", "건설 창")
		ui._hud.add_child(panel)
	panel.visible = true
	ui._clear(panel)
	var sim := ui.sim
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	panel.add_child(v)
	var head := HBoxContainer.new()
	v.add_child(head)
	var t := UiTheme.label("건설", "Lead")
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(t)
	var x := UiTheme.button("닫기")
	x.focus_mode = Control.FOCUS_NONE
	x.pressed.connect(close)
	head.add_child(x)
	# the realm's production: what pays for all of it
	var inc: Dictionary = me.last if not me.last.is_empty() else sim.economy.income(me)
	var prod := float(inc.get("production", 0.0))
	var works := CityWorks.active(sim, me.id)
	var queued := 0
	for pid in sim.provinces_of(me.id):
		queued += CityWorks.queue_of(sim, pid).size()
	var pl := UiTheme.label("나라 생산 %.1f (%s) · 쌓인 생산 %d · 공사 %d곳, 대기 %d" % [prod, sim.each_word(), int(me.production), works, queued], "Caption", true)
	pl.tooltip_text = "공사는 생산으로 매달 나누어 갚습니다. 공사가 많을수록 하나하나가 늦어집니다."
	v.add_child(pl)
	# the buildings
	var grid := HFlowContainer.new()
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	v.add_child(grid)
	for b in _list():
		var bid := String(b["id"])
		var why := ""
		if b.has("requires_tech") and not me.techs.has(b["requires_tech"]):
			why = "%s 연구가 필요합니다" % sim.rules.tech(b["requires_tech"]).get("name", "")
		var bt := UiTheme.button(("● " if bid == sel else "") + _name(bid))
		bt.focus_mode = Control.FOCUS_NONE
		bt.disabled = why != ""
		bt.tooltip_text = (why + "\n" if why != "" else "") + "일감 %d · %s" % [int(CityWorks.work_of(b)), _stats_text(b)]
		if bid == sel:
			bt.add_theme_color_override("font_color", UiTheme.GILT)
		bt.pressed.connect(func(): pick(bid))
		grid.add_child(bt)
	if sel == "":
		v.add_child(UiTheme.label("지을 건물을 고르세요.", "Caption", true))
		return
	# where it can go
	var now := 0
	var que := 0
	var here := 0
	for pid in sim.provinces_of(me.id):
		match state(pid):
			"now": now += 1
			"queue": que += 1
			"here": here += 1
	var bdef := sim.rules.building(sel)
	v.add_child(UiTheme.label("%s: 바로 %d곳 · 대기열 %d곳 · 지시함 %d곳" % [_name(), now, que, here], "", true))
	var how := UiTheme.label("지도에서 지을 곳을 누르세요. 다시 누르면 기다리던 것을 뺍니다.\n초록 = 바로 시작, 노랑 = 대기열, 금빛 = 지시함" + ("\n바다에 닿은 땅에만 지을 수 있습니다." if bdef.get("coastal", false) else ""), "Caption", true)
	how.add_theme_color_override("font_color", UiTheme.IVORY_DIM)
	v.add_child(how)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	v.add_child(row)
	var per_month := prod * Economy.MONTH * Economy.RT_GOLD if sim.realtime else prod
	var months := ceili(CityWorks.work_of(bdef) * float(now + que) / maxf(per_month, 0.01))
	var allb := UiTheme.button("좋은 곳부터 모두 (%d곳, 생산 %s치)" % [now + que, sim.economy.time_text(months)])
	allb.focus_mode = Control.FOCUS_NONE
	allb.disabled = now + que == 0
	allb.tooltip_text = "지을 수 있는 모든 곳에 짓습니다. 얻는 것이 큰 곳부터 시작하고, 공사 중인 곳은 대기열에 넣습니다.\n공사는 나라 생산을 나누어 쓰므로, 한꺼번에 많이 지으면 하나하나가 늦어집니다."
	allb.pressed.connect(func(): all_best())
	row.add_child(allb)
	# the best few, by name, so the choice is clear without hunting on the map
	var cands := []
	for pid in sim.provinces_of(me.id):
		var s := state(pid)
		if s == "now" or s == "queue":
			var g := gain(pid)
			cands.append([float(g[0]), pid, String(g[1])])
	cands.sort_custom(func(a, b): return a[0] > b[0])
	if not cands.is_empty():
		v.add_child(UiTheme.label("얻는 것이 큰 곳", "Caption"))
		for i in mini(cands.size(), 5):
			var c: Array = cands[i]
			var pid := int(c[1])
			var y := sim.economy.province_yield(pid, me)
			var lb := UiTheme.button("%s · 생산 %.1f%s" % [sim.place_name(pid), float(y["production"]), (" · " + c[2]) if c[2] != "" else ""])
			lb.focus_mode = Control.FOCUS_NONE
			lb.alignment = HORIZONTAL_ALIGNMENT_LEFT
			lb.tooltip_text = "누르면 여기에 짓습니다" + (" (대기열)" if state(pid) == "queue" else "")
			lb.pressed.connect(func(): click(pid))
			v.add_child(lb)


func _stats_text(b: Dictionary) -> String:
	var names := {"tax": "세금", "production": "생산", "manpower": "인력", "food": "식량", "research": "연구",
		"stability": "안정", "defense": "방어", "trade": "교역", "urban": "도시화", "cap": "인구 한도", "growth": "성장"}
	var out := []
	var st: Dictionary = b.get("stats", {})
	for k in st:
		if names.has(k):
			out.append("%s +%d%%" % [names[k], int(round(float(st[k]) * 100.0))])
	return ", ".join(out)


# ------------------------------------------------------------------ map marks

func _draw_marks(canvas: Node2D) -> void:
	var sim := ui.sim
	var me := _me()
	if sim == null or sim.map == null or me == null or not active():
		return
	var zoom := canvas.get_viewport().get_canvas_transform().get_scale().x
	var px := 1.0 / maxf(zoom, 0.0001)
	var view := canvas.get_viewport().get_canvas_transform().affine_inverse() * canvas.get_viewport().get_visible_rect()
	var font: Font = UiTheme.regular if UiTheme.regular != null else ThemeDB.fallback_font
	var fs := 13
	var show_text := zoom > 0.55
	var idx: int = sim.rules.building_index.get(sel, -1)
	var shown := []
	for pid in sim.provinces_of(me.id):
		var c: Vector2 = sim.map.get_province(int(pid))["center"]
		if view.grow(60.0 * px).has_point(c):
			shown.append([pid, c, state(pid)])
	# rings first
	for e in shown:
		var pid := int(e[0])
		var c: Vector2 = e[1]
		var s: String = e[2]
		var col := _col(s)
		if col.a <= 0.0:
			continue
		var r := 13.0 * px
		canvas.draw_arc(c, r, 0.0, TAU, 28, Color(0, 0, 0, 0.6), 6.0 * px, true)
		canvas.draw_arc(c, r, 0.0, TAU, 28, col, 3.2 * px, true)
		if s == "here":
			canvas.draw_circle(c, r, Color(UiTheme.GILT, 0.35))
			var q := CityWorks.queue_of(sim, pid)
			var mark := "공사" if int(sim.build_item[pid]) == idx else "%d" % (q.find(idx) + 1)
			canvas.draw_set_transform(c, 0.0, Vector2(px, px))
			canvas.draw_string(font, Vector2(-16.0, 5.0), mark, HORIZONTAL_ALIGNMENT_CENTER, 32.0, 13, UiTheme.IVORY)
			canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		elif s == "has":
			canvas.draw_circle(c, 4.0 * px, col)
	if not show_text:
		return
	# then labels, the most worth building first; one that would cover another is left out
	var labs := []
	for e in shown:
		var pid := int(e[0])
		var s: String = e[2]
		var y := sim.economy.province_yield(pid, me)
		var line := "생산 %.1f" % float(y["production"])
		var val := -1.0
		if s == "now" or s == "queue":
			var g := gain(pid)
			val = float(g[0])
			if String(g[1]) != "":
				line += " · " + String(g[1])
		labs.append([val, pid, e[1], line, s])
	labs.sort_custom(func(a, b): return a[0] > b[0])
	var taken := []
	for l in labs:
		var c: Vector2 = l[2]
		var line: String = l[3]
		var s: String = l[4]
		var w := font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var at := c + Vector2(0, 18.0) * px
		var box := Rect2(at + Vector2(-w * 0.5 - 4.0, -fs + 1.0) * px, Vector2(w + 8.0, fs + 6.0) * px)
		var clash := false
		for t in taken:
			if (t as Rect2).intersects(box):
				clash = true
				break
		if clash:
			continue
		taken.append(box)
		var col := _col(s)
		canvas.draw_set_transform(at, 0.0, Vector2(px, px))
		canvas.draw_rect(Rect2(Vector2(-w * 0.5 - 4.0, -fs + 1.0), Vector2(w + 8.0, fs + 6.0)), Color(0.06, 0.04, 0.03, 0.78))
		canvas.draw_string(font, Vector2(-w * 0.5, 2.0), line, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col if col.a > 0.0 and s != "has" else UiTheme.IVORY)
		canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _col(s: String) -> Color:
	match s:
		"now": return UiTheme.GOOD
		"queue": return Color("e0b14a")
		"here": return UiTheme.GILT
		"has": return Color(UiTheme.IVORY_DIM, 0.6)
	return Color(0, 0, 0, 0)


## Screenshot only: open on the market and order it in two places.
func shot_demo() -> int:
	var me := _me()
	if me == null:
		return 0
	open = true
	sel = "market" if me.techs.has("currency") else _first_buildable()
	var done := 0
	for pid in ui.sim.provinces_of(me.id):
		if done >= 2:
			break
		if state(pid) == "now":
			click(pid)
			done += 1
	refresh()
	return me.capital
