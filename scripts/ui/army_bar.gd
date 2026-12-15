class_name ArmyBar
extends VBoxContainer
## The player's armies as cards above the bottom bar, as on a war map.
## A card shows the army, its general, one strength bar and what it is doing.
## Picking a card selects the army's units and shows its orders: hold a front,
## draw an offensive arrow, launch it, fall back, fill it to a ready makeup.

var sim: Simulation
var ui: GameUI
var sel := 0                 ## the picked army
var _cards: HBoxContainer
var _orders: HBoxContainer
var _sig := ""


func setup(s: Simulation, g: GameUI) -> void:
	sim = s
	ui = g
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	alignment = BoxContainer.ALIGNMENT_END
	add_theme_constant_override("separation", 4)
	_orders = HBoxContainer.new()
	_orders.alignment = BoxContainer.ALIGNMENT_CENTER
	_orders.add_theme_constant_override("separation", 4)
	_orders.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_orders)
	_cards = HBoxContainer.new()
	_cards.alignment = BoxContainer.ALIGNMENT_CENTER
	_cards.add_theme_constant_override("separation", 6)
	_cards.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_cards)


func _status(a: Dictionary) -> Array:
	if bool(a["fb"]):
		return ["후퇴선에서 방어", Color("7fb2ff")]
	if bool(a["go"]):
		return ["공세 중", UiTheme.BAD]
	if int(a["arrow"]) > 0:
		return ["공세 준비 %d%%" % int(round(float(a["plan"]) / Fronts.PLAN_MAX * 100.0)), UiTheme.GILT]
	if int(a["vs"]) != 0:
		var en := sim.nation(int(a["vs"]))
		return ["전선: %s" % (en.name if en else "?"), UiTheme.GOOD]
	return ["대기", UiTheme.IVORY_DIM]


func refresh() -> void:
	if sim == null or sim.player == 0:
		visible = false
		return
	var mine := sim.fronts.armies_of(sim.player)
	var picked := ui.selected_unit_ids()
	var sig := "%d|%d|%d" % [sel, picked.size(), sim.day]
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
	elif mine.is_empty():
		var hint := UiTheme.label("지도에서 내 부대를 고른 뒤 Ctrl+1 을 누르면 군이 됩니다", "Caption")
		hint.add_theme_color_override("font_color", UiTheme.IVORY)
		hint.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
		hint.add_theme_constant_override("outline_size", 4)
		_cards.add_child(hint)
	if sel > 0:
		_build_orders(sim.fronts.army(sel))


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
	var cnt := UiTheme.label("사단 %d" % us.size(), "Caption")
	cnt.mouse_filter = Control.MOUSE_FILTER_IGNORE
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
	var sl := UiTheme.label(String(st[0]), "Caption")
	sl.add_theme_color_override("font_color", st[1])
	sl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(sl)
	var gl := UiTheme.label(String(g["name"]) if not g.is_empty() else "장군 없음", "Caption")
	gl.add_theme_font_size_override("font_size", 12)
	gl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(gl)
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
		["front", "전선 긋기", "적의 땅을 누르면 그 나라와 맞닿은 국경 전체가 이 군의 전선이 됩니다. 사단이 고르게 늘어서서 지킵니다."],
		["arrow", "공세 화살표", "공격할 목표 땅을 누릅니다. 전선에서 기다리는 동안 작전 계획이 쌓여 공격이 강해집니다 (최대 +%d%%)." % int(Fronts.PLAN_BONUS)],
	]
	if int(a["arrow"]) > 0 and not bool(a["go"]):
		items.append(["go", "공격 개시", "화살표 방향으로 공격합니다. 각 사단은 이길 만한 곳에서만 싸웁니다."])
	if bool(a["go"]):
		items.append(["stop", "공세 멈춤", "공격을 멈추고 지금 선을 지킵니다."])
	items.append(["fallback", "후퇴선 해제" if bool(a["fb"]) else "후퇴선", "한 칸 뒤 땅으로 물러나 지킵니다. 적이 훨씬 강할 때 군을 살립니다."])
	items.append(["template", "편제 채우기", "준비된 편성표대로 모자란 부대를 수도에서 훈련시켜 이 군에 넣습니다."])
	items.append(["disband", "군 해체", "사단은 남고 군만 풀립니다."])
	for it in items:
		var kind: String = it[0]
		var b := _small(it[1], it[2])
		if kind == "go":
			b.add_theme_color_override("font_color", Color("ffd2b8"))
		if kind == "template":
			b.pressed.connect(func(): _template_menu(b, aid))
		else:
			b.pressed.connect(func(): ui.army_command.emit(kind, aid))
		_orders.add_child(b)


func _template_menu(anchor: Control, aid: int) -> void:
	var pm := PopupMenu.new()
	var a := sim.fronts.army(aid)
	for i in Fronts.TEMPLATES.size():
		var t: Array = Fronts.TEMPLATES[i]
		var gap := sim.fronts.template_gap(a, i)
		var need := 0
		for g in gap:
			need += int(g[1])
		pm.add_item("%s  (모자람 %d)" % [t[0], need], i)
		pm.set_item_tooltip(i, String(t[1]))
	pm.id_pressed.connect(func(id: int): ui.army_command.emit("tmpl:%d" % id, aid))
	add_child(pm)
	pm.popup(Rect2i(Vector2i(anchor.get_screen_position()) - Vector2i(0, 190), Vector2i(260, 10)))
