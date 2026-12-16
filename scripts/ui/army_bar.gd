class_name ArmyBar
extends VBoxContainer
## The player's armies as cards above the bottom bar, as on a war map.
## A card shows the army, its general, one strength bar and what it is doing.
## Picking a card selects the army's units and shows its orders: hold a front,
## draw an offensive arrow, launch it, fall back, fill it to a ready makeup.

var sim: Simulation
var ui: GameUI
var sel := 0                 ## the picked army
var _cards: HFlowContainer
var _orders: HBoxContainer
var _more := false          ## "⋯": the second row (makeup, upgrade, disband, the general's orders) is open
var _roster: HFlowContainer
var _sig := ""


func setup(s: Simulation, g: GameUI) -> void:
	sim = s
	ui = g
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	alignment = BoxContainer.ALIGNMENT_END
	add_theme_constant_override("separation", 4)
	# the picked army's divisions, one chip each: a click picks that one alone
	_roster = HFlowContainer.new()
	_roster.alignment = FlowContainer.ALIGNMENT_BEGIN
	_roster.add_theme_constant_override("h_separation", 3)
	_roster.add_theme_constant_override("v_separation", 3)
	_roster.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_roster)
	_orders = HBoxContainer.new()
	_orders.alignment = BoxContainer.ALIGNMENT_BEGIN
	_orders.add_theme_constant_override("separation", 4)
	_orders.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_orders)
	# cards wrap onto a second row when there are more armies than fit
	_cards = HFlowContainer.new()
	_cards.alignment = FlowContainer.ALIGNMENT_BEGIN
	_cards.add_theme_constant_override("h_separation", 6)
	_cards.add_theme_constant_override("v_separation", 4)
	_cards.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_cards)


func _status(a: Dictionary) -> Array:
	if bool(a["fb"]):
		return ["후퇴선에서 방어", Color("7fb2ff")]
	if bool(a["go"]) and a.has("wait"):
		var w: Array = a["wait"]
		return ["공세 대기 (우리 %d : 적 %d)" % [maxi(int(w[0]), 1), maxi(int(w[1]), 1)], UiTheme.GILT]
	if bool(a["go"]):
		return ["공세 중", UiTheme.BAD]
	if int(a["arrow"]) > 0:
		return ["공세 준비 %d%%" % int(round(float(a["plan"]) / Fronts.PLAN_MAX * 100.0)), UiTheme.GILT]
	if int(a["vs"]) != 0:
		var en := sim.nation(int(a["vs"]))
		var fl := FrontShift.filled(sim, a)
		var full := int(fl[0]) >= int(fl[1])
		return ["전선: %s · 채움 %d/%d" % [en.name if en else "?", int(fl[0]), int(fl[1])], UiTheme.GOOD if full else UiTheme.GILT]
	return ["대기", UiTheme.IVORY_DIM]


func refresh() -> void:
	if ui != null and ui.fleet_bar != null and is_instance_valid(ui.fleet_bar):
		ui.fleet_bar.refresh()     # the fleet cards follow the same pick
	if sim == null or sim.player == 0:
		visible = false
		return
	if WarStacks.on():
		WarStacks.fill(self)       # stack war: one card per stack, no orders
		return
	var mine := sim.fronts.armies_of(sim.player)
	var picked := ui.selected_unit_ids()
	var ps := picked.duplicate()
	ps.sort()
	var sig := "%d|%d|%d" % [sel, hash(ps), sim.day]
	for a in mine:
		sig += "|%d:%d:%s:%s:%d:%d" % [int(a["id"]), int(a["vs"]), str(a["go"]), str(a["fb"]), int(a["plan"]), sim.fronts.units_in(a).size()]
	if sig == _sig:
		return
	_sig = sig
	if sim.fronts.army(sel).is_empty():
		sel = 0
	visible = true
	for c in _cards.get_children():
		_cards.remove_child(c)
		c.queue_free()
	for c in _orders.get_children():
		_orders.remove_child(c)
		c.queue_free()
	for c in _roster.get_children():
		_roster.remove_child(c)
		c.queue_free()
	var i := 0
	for a in mine:
		i += 1
		_cards.add_child(_card(a, i))
	# a new army from what is picked on the map
	var loose := 0
	for uid in picked:
		var u := sim.military.find_unit(int(uid))
		if not u.is_empty() and not sim.military.is_naval(u) and (int(u.get("ar", 0)) == 0 or int(u["ar"]) != sel):
			loose += 1
	if loose > 0:
		var b := _small("새 군 편성 (%d)" % loose, "고른 부대 %d개로 군을 만듭니다 (Ctrl+%d)" % [loose, mini(mine.size() + 1, 9)])
		b.pressed.connect(func(): ui.army_command.emit("new", 0))
		_cards.add_child(b)
		if sel > 0:
			var b2 := _small("이 군에 넣기", "고른 부대를 %s에 넣습니다" % sim.fronts.army(sel)["name"])
			b2.pressed.connect(func(): ui.army_command.emit("add", sel))
			_cards.add_child(b2)
	elif mine.is_empty() and not (ui.guide != null and is_instance_valid(ui.guide)):    # the guide's card sits there at the start
		var hint := UiTheme.label("지도에서 내 부대를 고른 뒤 Ctrl+1 을 누르면 군이 됩니다", "Caption")
		hint.add_theme_color_override("font_color", UiTheme.IVORY)
		hint.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
		hint.add_theme_constant_override("outline_size", 4)
		var hsb := StyleBoxFlat.new()    # a dark see-through backing so map names under it don't mix in
		hsb.bg_color = Color(0.08, 0.06, 0.04, 0.72)
		hsb.set_corner_radius_all(6)
		hsb.content_margin_left = 10
		hsb.content_margin_right = 10
		hsb.content_margin_top = 3
		hsb.content_margin_bottom = 3
		hint.add_theme_stylebox_override("normal", hsb)
		_cards.add_child(hint)
	if sel > 0:
		_build_orders(sim.fronts.army(sel))
	_build_abilities(sim.fronts.army(sel) if sel > 0 else {})
	_build_roster(picked)


## The divisions of the picked army (or of the pick, with no army): type
## picture, strength and order bars. Click one to command it alone; Shift
## adds or takes it away.
const ROSTER_MAX := 30

func _build_roster(picked: Array) -> void:
	var list := []
	if sel > 0:
		list = sim.fronts.units_in(sim.fronts.army(sel))
	elif picked.size() > 1:
		for uid in picked:
			var u := sim.military.find_unit(int(uid))
			if not u.is_empty():
				list.append(u)
	_roster.visible = list.size() > 1
	if list.size() < 2:
		return
	list = list.duplicate()
	list.sort_custom(func(a, b): return int(a["t"]) < int(b["t"]) if int(a["t"]) != int(b["t"]) else int(a["id"]) < int(b["id"]))
	for k in mini(list.size(), ROSTER_MAX):
		_roster.add_child(_chip(list[k], picked.has(int(list[k]["id"]))))
	if list.size() > ROSTER_MAX:
		var more := UiTheme.label("+%d" % (list.size() - ROSTER_MAX), "Caption")
		more.add_theme_color_override("font_color", UiTheme.IVORY)
		_roster.add_child(more)


func _chip(u: Dictionary, on: bool) -> Control:
	var d: Dictionary = sim.military.unit_def(u)
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(40, 50)
	ui._plate_button(b, 3.0, true)
	if not on:
		b.modulate = Color(0.55, 0.55, 0.55)   # not in the pick: dimmed, so the one picked stands out
	var org := sim.campaign.org_ratio(u)
	b.tooltip_text = "%s\n병력 %d%%, 질서 %d%%\n누르면 이 사단만 고릅니다 (Shift: 더하기/빼기)" % [d.get("name", "사단"), int(float(u["hp"])), int(org * 100.0)]
	var tex := UnitArt.tex(String(d["id"]))
	if tex != null:
		var tr := TextureRect.new()
		tr.texture = tex
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tr.position = Vector2(4, 3)
		tr.size = Vector2(32, 32)
		b.add_child(tr)
	for row in 2:
		var v := float(u["hp"]) / 100.0 if row == 0 else org
		var bg := ColorRect.new()
		bg.color = Color(0.05, 0.04, 0.03, 0.9)
		bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bg.position = Vector2(5, 38 + row * 5)
		bg.size = Vector2(30, 4)
		b.add_child(bg)
		var fg := ColorRect.new()
		fg.color = (UiTheme.GOOD if v >= 0.6 else (UiTheme.GILT if v >= 0.35 else UiTheme.BAD)) if row == 0 else Color("9fc6d8")
		fg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		fg.position = bg.position
		fg.size = Vector2(30.0 * clampf(v, 0.0, 1.0), 4)
		b.add_child(fg)
	var uid := int(u["id"])
	b.pressed.connect(func():
		var add := Input.is_key_pressed(KEY_SHIFT)
		ui.army_command.emit(("pick+:%d" if add else "pick:%d") % uid, sel))
	return b


func _card(a: Dictionary, idx: int) -> Control:
	var b := Button.new()
	b.toggle_mode = true
	b.button_pressed = int(a["id"]) == sel
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(158, 74)
	ui._plate_button(b, 4.0, true)
	var us := sim.fronts.units_in(a)
	var hp := 0.0
	for u in us:
		hp += float(u["hp"]) * (0.5 + 0.5 * sim.campaign.org_ratio(u))
	var strength := hp / maxf(us.size() * 100.0, 1.0)
	var g := sim.fronts.general_of(a)
	b.tooltip_text = "%s (Ctrl+%d)\n사단 %d%s\n힘: 병력과 질서를 합친 것" % [a["name"], idx, us.size(),
		("\n장군 " + sim.officers.title(g)) if not g.is_empty() else "\n장군 없음"]
	var v := VBoxContainer.new()
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_theme_constant_override("separation", 2)
	v.set_anchors_preset(Control.PRESET_FULL_RECT)
	v.offset_left = 8
	v.offset_right = -8
	v.offset_top = 5
	v.offset_bottom = -5
	b.add_child(v)
	var top := HBoxContainer.new()
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(top)
	var nm := UiTheme.label("%d  %s" % [idx, a["name"]], "Heading")
	nm.add_theme_font_size_override("font_size", 15)
	nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(nm)
	var cnt := UiTheme.label("사단 %d" % us.size() if not us.is_empty() else "빈 군", "Caption")
	cnt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if us.is_empty():
		# kept only while worn-out divisions or recruits are on the way; empty ones go by themselves
		cnt.add_theme_color_override("font_color", UiTheme.BAD)
		b.tooltip_text += "\n지금은 사단이 없습니다 (훈련 중인 병사나 지친 사단이 돌아오면 다시 찹니다)"
	top.add_child(cnt)
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0, 7)
	bar.max_value = 1.0
	bar.value = strength
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var fill := StyleBoxFlat.new()
	fill.bg_color = UiTheme.GOOD if strength >= 0.6 else (UiTheme.GILT if strength >= 0.35 else UiTheme.BAD)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.05, 0.04, 0.03, 0.9)
	bar.add_theme_stylebox_override("fill", fill)
	bar.add_theme_stylebox_override("background", bg)
	v.add_child(bar)
	var st := _status(a)
	var wt := sim.fronts.wait_text(a)
	if wt != "":
		b.tooltip_text += "\n" + wt
	var sl := UiTheme.label(String(st[0]), "Caption")
	sl.add_theme_color_override("font_color", st[1])
	sl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# status and general share one row, so the card's text stays inside its plate
	var row2 := HBoxContainer.new()
	row2.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row2.add_theme_constant_override("separation", 4)
	v.add_child(row2)
	sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sl.clip_text = true
	sl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	row2.add_child(sl)
	var gl := UiTheme.label(String(g["name"]) if not g.is_empty() else "장군 없음", "Caption")
	gl.add_theme_font_size_override("font_size", 12)
	gl.add_theme_color_override("font_color", UiTheme.IVORY_DIM)
	gl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row2.add_child(gl)
	var aid := int(a["id"])
	b.pressed.connect(func():
		sel = aid if sel != aid else 0
		_sig = ""
		ui.army_command.emit("select", sel))
	return b


func _small(text: String, tip: String) -> Button:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(0, 34)
	b.size_flags_vertical = Control.SIZE_SHRINK_END
	ui._plate_button(b, 3.0, true)
	b.add_theme_font_size_override("font_size", 14)
	return b


func _build_orders(a: Dictionary) -> void:
	if a.is_empty():
		return
	var aid := int(a["id"])
	var items := [
		["front", "전선 긋기", "누른 뒤 국경을 따라 끌면 그 구간만, 적의 땅을 한 번 누르면 맞닿은 국경 전체가 이 군의 전선이 됩니다. 사단이 고르게 늘어서서 지킵니다."],
		["arrow", "공세 화살표", "공격할 목표 땅을 누릅니다 (지도에서 이 군의 사단을 잡아 끌어도 됩니다). 전선에서 기다리는 동안 작전 계획이 쌓여 공격이 강해집니다 (최대 +%d%%)." % int(Fronts.PLAN_BONUS)],
	]
	if int(a["arrow"]) > 0 and not bool(a["go"]):
		items.append(["go", "공격 개시", "화살표 방향으로 공격합니다. 각 사단은 이길 만한 곳에서만 싸웁니다."])
	if bool(a["go"]):
		items.append(["stop", "공세 멈춤", "공격을 멈추고 지금 선을 지킵니다."])
	items.append(["fallback", "후퇴선 해제" if bool(a["fb"]) else "후퇴선", "누른 뒤 내 땅 위로 끌면 그 선으로, 한 번 누르면 한 칸 뒤 땅으로 물러나 지킵니다. 적이 훨씬 강할 때 군을 살립니다."])
	if int(a["vs"]) > 0 or int(a["arrow"]) > 0 or bool(a["fb"]):
		items.append(["clear", "전선 지우기", "이 군의 전선, 공세 화살표, 후퇴선을 모두 지웁니다. 사단은 그 자리를 지킵니다.\n단축키: Delete. 되돌리기: Ctrl+Z"])
	# the rest wait behind "⋯", as on a war map: the line, the arrow, go, fall back, clear
	items.append(["more", "⋯ 닫기" if _more else "⋯", "편제 채우기, 개량, 군 해체, 장군의 명령" + (" 숨기기" if _more else " 보기")])
	items.append(["template", "편제 채우기", "준비된 편성표대로 모자란 부대를 수도에서 훈련시켜 이 군에 넣습니다."])
	var upg := UnitLines.upgradable(sim, sim.nation(int(a["n"])), sim.fronts.units_in(a))
	if not upg.is_empty():
		items.append(["upgrade", "개량 %d (금 %d)" % [upg.size(), int(UnitLines.total_cost(upg))], "새 병종이 열렸습니다. 이 군의 낡은 부대 %d개를 더 좋은 병종으로 바꿉니다 (값의 차이만 냅니다)." % upg.size()])
	items.append(["disband", "군 해체", "사단은 남고 군만 풀립니다."])
	# the next step for a newcomer glows: front, then arrow, then launch
	var next := ""
	if int(a["vs"]) == 0 and int(a["arrow"]) == 0:
		next = "front"
	elif int(a["arrow"]) == 0:
		next = "arrow"
	elif not bool(a["go"]):
		next = "go"
	if not _more:
		items = items.filter(func(it): return not String(it[0]) in ["template", "upgrade", "disband"])
	for it in items:
		var kind: String = it[0]
		var b := _small(("▶ " if kind == next else "") + String(it[1]), it[2])
		if kind == "go":
			b.add_theme_color_override("font_color", Color("ffd2b8"))
		if kind == next:
			b.add_theme_color_override("font_color", Color("ffe08a"))
			b.tooltip_text = "다음에 할 일\n" + b.tooltip_text
		if kind == "more":
			b.pressed.connect(func():
				_more = not _more
				_sig = ""
				refresh())
		elif kind == "template":
			b.pressed.connect(func(): _template_menu(b, aid))
		elif kind == "upgrade":
			b.add_theme_color_override("font_color", Color("b8f0a0"))
			b.pressed.connect(func(): _upgrade_army(aid))
		else:
			b.pressed.connect(func(): ui.army_command.emit(kind, aid))
		_orders.add_child(b)


func _template_menu(anchor: Control, aid: int) -> void:
	var pm := PopupMenu.new()
	var a := sim.fronts.army(aid)
	var all := sim.fronts.templates()
	for i in all.size():
		var t: Array = all[i]
		if i == Fronts.TEMPLATES.size():
			pm.add_separator("내가 짠 편제")
		var gap := sim.fronts.template_gap(a, i)
		var need := 0
		for g in gap:
			need += int(g[1])
		pm.add_item("%s  (모자람 %d)" % [t[0], need], i)
		pm.set_item_tooltip(pm.get_item_index(i), String(t[1]))
	pm.add_separator()
	pm.add_item("편제 직접 짜기…", 999)
	pm.set_item_tooltip(pm.get_item_index(999), "어떤 부대를 몇 개 넣을지 직접 정해 나만의 편제를 만듭니다.")
	pm.id_pressed.connect(func(id: int):
		if id == 999:
			_designer(aid)
		else:
			ui.army_command.emit("tmpl:%d" % id, aid))
	add_child(pm)
	pm.popup(Rect2i(Vector2i(anchor.get_screen_position()) - Vector2i(0, 190), Vector2i(260, 10)))


## The division designer: how many of each kind of unit, with what the design
## is good at in four plain numbers. Saving adds it to the makeup menu; with an
## army picked it can also fill that army at once.
func _designer(aid: int) -> void:
	var me := sim.player_nation()
	if me == null:
		return
	var dlg := AcceptDialog.new()
	dlg.title = "편제 짜기"
	dlg.theme = ui.root.theme
	dlg.wrap_controls = false
	dlg.size = Vector2i(520, 440)
	dlg.add_theme_stylebox_override("panel", UiFrames.panel(true))
	dlg.ok_button_text = "저장하고 이 군에 채우기" if aid > 0 else "저장"
	dlg.add_cancel_button("닫기")
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	box.custom_minimum_size = Vector2(430, 0)
	var name_row := HBoxContainer.new()
	name_row.add_child(UiTheme.label("이름", "Caption"))
	var name_edit := LineEdit.new()
	name_edit.placeholder_text = "나의 편제 %d" % (sim.fronts.custom.size() + 1)
	name_edit.max_length = 16
	name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_row.add_child(name_edit)
	box.add_child(name_row)
	var want := {}
	var a := sim.fronts.army(aid)
	if not a.is_empty():
		for u in sim.fronts.units_in(a):
			var cls := String(sim.military.unit_def(u).get("class", ""))
			if cls in Fronts.DESIGN_CLASSES:
				want[cls] = int(want.get(cls, 0)) + 1
	if want.is_empty():
		want = {"spear": 4, "missile": 2}
	var stats_l := UiTheme.label("", "Caption", true)
	var total_l := UiTheme.label("", "", true)
	var refresh_stats := func():
		var st := sim.fronts.design_stats(me, want)
		total_l.text = "사단 %d / %d" % [int(st["count"]), Fronts.DESIGN_MAX]
		total_l.add_theme_color_override("font_color", UiTheme.BAD if int(st["count"]) > Fronts.DESIGN_MAX or int(st["count"]) == 0 else UiTheme.IVORY)
		# an empty or overfull design cannot be saved: the save button waits
		var bad: bool = int(st["count"]) > Fronts.DESIGN_MAX or int(st["count"]) == 0
		dlg.get_ok_button().disabled = bad
		dlg.get_ok_button().tooltip_text = ("사단을 1~%d개로 맞추면 저장할 수 있습니다" % Fronts.DESIGN_MAX) if bad else ""
		stats_l.text = "공격 %d   방어 %d   속도 %d   유지비 %.1f" % [int(st["attack"]), int(st["defense"]), int(st["speed"]), float(st["cost"])]
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 8)
	for cls in Fronts.DESIGN_CLASSES:
		var t := sim.fronts.type_for(me, cls)
		if t < 0 or String(sim.rules.units[t].get("class", "")) != cls:
			continue   # this realm cannot raise it yet
		var d: Dictionary = sim.rules.units[t]
		var pic := TextureRect.new()
		pic.texture = UnitArt.tex(String(d["id"]))
		pic.custom_minimum_size = Vector2(34, 34)
		pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		pic.tooltip_text = String(d.get("desc", ""))
		grid.add_child(pic)
		var nm := UiTheme.label("%s  공%d 방%d" % [d["name"], int(d.get("attack", 1)), int(d.get("defense", 1))], "Caption")
		nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(nm)
		var cnt := UiTheme.label(str(int(want.get(cls, 0))), "")
		cnt.custom_minimum_size = Vector2(28, 0)
		cnt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var btns := HBoxContainer.new()
		for step in [-1, 1]:
			var b := Button.new()
			b.text = "−" if step < 0 else "+"
			b.custom_minimum_size = Vector2(30, 26)
			b.pressed.connect(func():
				want[cls] = clampi(int(want.get(cls, 0)) + step, 0, Fronts.DESIGN_MAX)
				cnt.text = str(int(want[cls]))
				refresh_stats.call())
			btns.add_child(b)
			if step < 0:
				btns.add_child(cnt)
		grid.add_child(btns)
		grid.add_child(Control.new())
	box.add_child(grid)
	box.add_child(total_l)
	box.add_child(stats_l)
	box.add_child(UiTheme.label("창병은 버티고, 궁병은 멀리서 깎고, 기병은 빠르게 돌파합니다. 많을수록 강하지만 유지비가 듭니다.", "Caption", true))
	refresh_stats.call()
	dlg.add_child(box)
	dlg.confirmed.connect(func():
		var st := sim.fronts.design_stats(me, want)
		if int(st["count"]) > Fronts.DESIGN_MAX:
			ui.toast("사단은 %d개까지 넣을 수 있습니다" % Fronts.DESIGN_MAX)
			return
		var ti := sim.fronts.save_design(name_edit.text, want)
		if ti < 0:
			ui.toast("부대를 하나 이상 넣으세요")
			return
		ui.toast("편제 '%s'를 저장했습니다" % sim.fronts.templates()[ti][0])
		if aid > 0:
			ui.army_command.emit("tmpl:%d" % ti, aid)
		dlg.queue_free())
	dlg.canceled.connect(func(): dlg.queue_free())
	add_child(dlg)
	dlg.popup_centered(Vector2i(520, 440))
	dlg.size = Vector2i(520, 440)


# ------------------------------------------------------------------ general's orders

var _abil: HBoxContainer

## The picked army's general's orders (with a cooldown ring), and for a few
## days after a win: chase the beaten enemy or rest. See BattleTactics.
func _build_abilities(a: Dictionary) -> void:
	if _abil == null:
		_abil = HBoxContainer.new()
		_abil.alignment = BoxContainer.ALIGNMENT_BEGIN
		_abil.add_theme_constant_override("separation", 4)
		_abil.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_abil)
		move_child(_abil, _orders.get_index())
	for c in _abil.get_children():
		_abil.remove_child(c)
		c.queue_free()
	_abil.visible = false
	if a.is_empty() or not BattleTactics.ENABLED:
		return
	var aid := int(a["id"])
	for id in BattleTactics.abilities_of(sim, a):
		var d: Dictionary = BattleTactics.ABILITIES[id]
		var cd := BattleTactics.cooldown_left(sim, a, id)
		var on := BattleTactics.active(sim, a, id)
		var txt := String(d["name"])
		if on:
			txt += " (진행 중)"
		elif cd > 0:
			txt += " %d일" % cd
		var b := _small("★ " + txt, "장군의 명령: %s\n%s\n한 번 쓰면 %d일 뒤에 다시 쓸 수 있습니다" % [d["name"], d["desc"], int(d["cd"])])
		b.disabled = cd > 0
		b.add_theme_color_override("font_color", UiTheme.GOOD if cd == 0 else UiTheme.IVORY_DIM)
		var frac := float(cd) / maxf(float(d["cd"]), 1.0)
		if frac > 0.0:
			b.draw.connect(func():
				var c := Vector2(b.size.x - 12.0, b.size.y * 0.5)
				b.draw_arc(c, 8.0, 0.0, TAU, 24, Color(0, 0, 0, 0.5), 3.0)
				b.draw_arc(c, 8.0, -PI * 0.5, -PI * 0.5 + TAU * frac, 24, UiTheme.GILT, 3.0))
			b.text += "     "
		b.pressed.connect(func():
			var ar := sim.fronts.army(aid)
			if not ar.is_empty() and BattleTactics.use(sim, ar, id):
				ui.toast("%s: %s" % [d["name"], d["desc"]])
				Sfx.play("war")
			_sig = ""
			refresh())
		_abil.add_child(b)
	if BattleTactics.can_after_win(sim, a):
		for k in [["chase", "추격", "달아나는 적을 쫓아 더 큰 피해를 줍니다 (적 피해 ▲, 우리 질서 ▼%d%%)" % int(BattleTactics.CHASE_ORG * 100)],
				["rest", "정비", "이긴 뒤 숨을 고릅니다 (우리 질서 ▲%d%%)" % int(BattleTactics.REST_ORG * 100)]]:
			var kind: String = k[0]
			var b2 := _small("⚑ 승리 후 " + String(k[1]), String(k[2]) + "\n이긴 뒤 %d일 동안만 고를 수 있습니다" % BattleTactics.WON_DAYS)
			b2.add_theme_color_override("font_color", Color("ffe08a"))
			b2.pressed.connect(func():
				var ar := sim.fronts.army(aid)
				if not ar.is_empty():
					var msg := BattleTactics.after_win(sim, ar, kind)
					if msg != "":
						ui.toast(msg)
				_sig = ""
				refresh())
			_abil.add_child(b2)
	_abil.visible = _more and _abil.get_child_count() > 0


## "개량": re-arm this army's old units as the better kinds now open.
func _upgrade_army(aid: int) -> void:
	var a := sim.fronts.army(aid)
	if a.is_empty():
		return
	var r := UnitLines.upgrade_units(sim, sim.nation(int(a["n"])), sim.fronts.units_in(a))
	if int(r["count"]) > 0:
		ui.toast("부대 %d개를 개량했습니다 (금 %d)" % [int(r["count"]), int(r["gold"])] + ("" if int(r["left"]) == 0 else ", 금이 모자라 %d개는 남았습니다" % int(r["left"])))
	else:
		ui.toast("금이 모자랍니다")
	refresh()
