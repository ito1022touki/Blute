class_name SettlePicker
extends RefCounted
## Picking several unclaimed provinces to settle at once (개척 여러 곳).
## "목록에 넣기" on a province card, or Shift+click on the map, marks a province;
## a small panel shows how many, what it costs and how long, and one button
## starts them all (SettleQueue). Marked provinces get gilt rings on the map,
## ones waiting in line get pale numbered rings.

const ON := true          ## the whole feature; false hides the panel, buttons and Shift+click

var ui: GameUI
var marks: Array = []
var panel: PanelContainer
var layer: Marks
var _hud_ref: Control


class Marks extends Node2D:
	var picker: SettlePicker
	func _draw() -> void:
		var sim := picker.ui.sim
		if sim == null or sim.map == null:
			return
		var zoom := get_viewport().get_canvas_transform().get_scale().x
		var px := 1.0 / maxf(zoom, 0.0001)
		for p in picker.marks:
			var c: Vector2 = sim.map.get_province(int(p))["center"]
			draw_arc(c, 15.0 * px, 0.0, TAU, 32, Color(0, 0, 0, 0.6), 6.0 * px, true)
			draw_arc(c, 15.0 * px, 0.0, TAU, 32, UiTheme.GILT, 3.5 * px, true)
			draw_circle(c, 15.0 * px, Color(UiTheme.GILT, 0.22))
			draw_circle(c, 5.0 * px, UiTheme.GILT)
		var me := sim.player_nation()
		if me == null:
			return
		for p in SettleQueue.queued(sim, me.id):
			var c2: Vector2 = sim.map.get_province(int(p))["center"]
			draw_arc(c2, 13.0 * px, 0.0, TAU, 24, Color(0, 0, 0, 0.5), 5.0 * px, true)
			draw_arc(c2, 13.0 * px, 0.0, TAU, 24, UiTheme.IVORY_DIM, 2.5 * px, true)


func _init(game_ui: GameUI) -> void:
	ui = game_ui


func _me() -> NationRegistry.Nation:
	return ui.sim.player_nation() if ui.sim != null else null


## A new game or a loaded one: start clean.
func _sync() -> void:
	if ui._hud != _hud_ref:
		_hud_ref = ui._hud
		panel = null
		marks.clear()


func is_marked(pid: int) -> bool:
	return marks.has(pid)


## Mark or unmark; returns true if the click was used.
func toggle(pid: int) -> bool:
	var me := _me()
	if not ON or me == null or pid <= 0:
		return false
	_sync()
	if marks.has(pid):
		marks.erase(pid)
		refresh()
		return true
	if SettleQueue.queued(ui.sim, me.id).has(pid):
		ui.toast("이미 개척 대기 중인 땅입니다")
		return true
	var why := SettleQueue.hard_reason(ui.sim, me, pid)
	if why == "":
		var pend := {}
		for m in marks:
			pend[int(m)] = true
		if not SettleQueue.reachable(ui.sim, me, pid, pend):
			why = "내 땅이나 고른 땅과 붙어 있어야 합니다"
	if why != "":
		ui.toast("%s: %s" % [ui.sim.place_name(pid), why])
		return true
	marks.append(pid)
	refresh()
	return true


func clear() -> void:
	marks.clear()
	refresh()


## Start them all; what can't start yet waits in line.
func go() -> void:
	var me := _me()
	if me == null or marks.is_empty():
		return
	var r := SettleQueue.start_many(ui.sim, me, marks)
	marks.clear()
	var parts := []
	if not r["started"].is_empty():
		parts.append("%d곳 개척 시작" % r["started"].size())
	if not r["queued"].is_empty():
		parts.append("%d곳은 차례를 기다립니다" % r["queued"].size())
	if not r["skipped"].is_empty():
		var s: Array = r["skipped"][0]
		parts.append("%d곳 뺐습니다 (%s: %s)" % [r["skipped"].size(), ui.sim.place_name(int(s[0])), s[1]])
	ui.toast(", ".join(parts) if not parts.is_empty() else "개척할 땅이 없습니다")
	ui.refresh()


## Rebuild the little panel (and the rings) from the marks and the line.
func refresh() -> void:
	if layer == null and ON:
		var host := ui.get_parent() as Node2D
		if host != null:
			layer = Marks.new()
			layer.picker = self
			layer.z_index = 5
			host.add_child(layer)
	if layer != null:
		layer.queue_redraw()
	_sync()
	var me := _me()
	var waiting := SettleQueue.queued(ui.sim, me.id) if me != null else []
	# drop marks that stopped making sense (taken meanwhile)
	if me != null:
		for p in marks.duplicate():
			if SettleQueue.hard_reason(ui.sim, me, int(p)) != "":
				marks.erase(p)
	var show := ON and me != null and ui._hud != null and (not marks.is_empty() or not waiting.is_empty())
	if not show:
		if panel != null:
			panel.visible = false
		return
	if panel == null:
		panel = UiTheme.placard()
		ui._place(panel, Control.PRESET_CENTER_TOP, -190, GameUI.TOP_H + 96, 190, GameUI.TOP_H + 96)
		panel.mouse_filter = Control.MOUSE_FILTER_STOP
		ui._hud.add_child(panel)
	panel.visible = true
	ui._clear(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	panel.add_child(v)
	v.add_child(UiTheme.label("여러 곳 개척"))
	var months := ui.sim.economy.time_text(6 if ui.sim.realtime else 2)
	if not marks.is_empty():
		var c := SettleQueue.total_cost(ui.sim, marks)
		var enough: bool = me.gold >= c["gold"] and me.production >= c["production"]
		var l := UiTheme.label("고른 땅 %d곳 · 금 %d, 생산 %d · 한 곳에 %s" % [marks.size(), int(c["gold"]), int(c["production"]), months], "", true)
		v.add_child(l)
		if not enough:
			var w := UiTheme.label("지금 돈이 모자라는 곳은 돈이 모이면 차례로 시작합니다", "", true)
			w.add_theme_color_override("font_color", UiTheme.IVORY_DIM)
			v.add_child(w)
	if not waiting.is_empty():
		var names := []
		for i in mini(waiting.size(), 4):
			names.append("%d. %s" % [i + 1, ui.sim.place_name(int(waiting[i]))])
		if waiting.size() > 4:
			names.append("외 %d곳" % (waiting.size() - 4))
		var q := UiTheme.label("차례 기다리는 땅: " + ", ".join(names), "", true)
		q.add_theme_color_override("font_color", UiTheme.IVORY_DIM)
		v.add_child(q)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	v.add_child(h)
	if not marks.is_empty():
		var b := UiTheme.button("개척 (%d곳)" % marks.size())
		b.tooltip_text = "고른 땅을 모두 개척합니다. 돈이 모자라거나 아직 내 땅과 떨어진 곳은 차례를 기다렸다가 시작합니다."
		b.pressed.connect(go)
		h.add_child(b)
		var x := UiTheme.button("비우기")
		x.pressed.connect(clear)
		h.add_child(x)
	if not waiting.is_empty():
		var cq := UiTheme.button("기다리는 것 취소")
		cq.tooltip_text = "아직 시작하지 않은 개척을 모두 취소합니다 (돈은 시작할 때만 냅니다)"
		cq.pressed.connect(func():
			for p in waiting:
				SettleQueue.cancel(ui.sim, me.id, int(p))
			refresh())
		h.add_child(cq)
	var hint := UiTheme.label("Shift+클릭으로 땅을 더 고르거나 뺄 수 있습니다", "", true)
	hint.add_theme_color_override("font_color", UiTheme.IVORY_DIM)
	hint.add_theme_font_size_override("font_size", UiTheme.SIZE_SMALL)
	v.add_child(hint)


## Screenshot only: mark the free land beside us (up to three) and put one more,
## a step further out, in line. Returns a marked province to look at.
func shot_demo() -> int:
	var me := _me()
	if me == null:
		return 0
	var near := []
	for pid in range(1, ui.sim.build_item.size()):
		if near.size() >= 3:
			break
		if SettleQueue.hard_reason(ui.sim, me, pid) == "" and SettleQueue.reachable(ui.sim, me, pid, {}):
			near.append(pid)
	for p in near:
		toggle(int(p))
	if not near.is_empty():
		for q in ui.sim.neighbors_of(int(near[0])):
			if SettleQueue.hard_reason(ui.sim, me, q) == "" and not near.has(q):
				ui.sim.economy.settle_queue.append([me.id, q])
				break
	refresh()
	return int(near[0]) if not near.is_empty() else 0
