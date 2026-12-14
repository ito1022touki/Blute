class_name GameUI
extends CanvasLayer
## Every screen of the game: main menu, nation choice, and the in-game
## placards (top bar, province card, nation panel, log, dialogs).
## The UI is rebuilt from the simulation after each action, which keeps it simple.

signal start_requested(scenario: String)
signal nation_chosen(nation_id: int)        ## 0 = watch
signal load_requested
signal end_turn_requested
signal save_requested
signal menu_requested
signal mode_requested(mode: int)
signal select_units_requested(pid: int)
signal player_switch_requested(nation_id: int)

const MODES := [
	[MapView.Mode.POLITICAL, "정치", "1"], [MapView.Mode.IDEOLOGY, "이념", "2"],
	[MapView.Mode.DIPLOMACY, "외교", "3"], [MapView.Mode.POPULATION, "인구", "4"],
	[MapView.Mode.TERRAIN, "지형", "5"], [MapView.Mode.PROVINCE, "프로빈스", "6"],
]

var sim: Simulation
var root: Control
var _theme: Theme

# screens
var _menu: Control
var _pick: Control
var _pick_card: VBoxContainer
var _hud: Control

# hud parts
var _top_name: Label
var _top_year: Label
var _top_stats: HBoxContainer
var _seal: UiSeal
var _ledger_open_btn: Button
var _fold_btn: Button
var _auto_btn: Button
var _prov_box: VBoxContainer
var _prov_panel: PanelContainer
var _prov_scroll: ScrollContainer
var _nation_panel: PanelContainer
var _tabs: TabContainer
var _log: RichTextLabel
var _mode_btns := {}
var _dialog_layer: Control
var _toast: Label

var selected_pid := 0
var focus_nation := 0          ## nation shown in the nation panel / diplomacy target
var pick_nation := 0
var autoplay := false
var _tab_index := 0


func _ready() -> void:
	layer = 10
	_theme = UiTheme.build()
	root = Control.new()
	root.theme = _theme
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	_dialog_layer = Control.new()
	_dialog_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_dialog_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_dialog_layer)


func bind(s: Simulation) -> void:
	sim = s
	sim.notified.connect(_on_notified)


# ================================================================== helpers

func _place(c: Control, preset: int, l: float, t: float, r: float, b: float) -> void:
	c.set_anchors_preset(preset)
	c.offset_left = l
	c.offset_top = t
	c.offset_right = r
	c.offset_bottom = b


func _clear(c: Node) -> void:
	for ch in c.get_children():
		c.remove_child(ch)
		ch.queue_free()


func _vbox(sep := 6) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	return v


func _hbox(sep := 8) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", sep)
	return h


func _bar(value: float, text: String, col: Color) -> ProgressBar:
	var p := ProgressBar.new()
	p.max_value = 100.0
	p.value = value
	p.show_percentage = false
	p.custom_minimum_size = Vector2(0, 18)
	var fill := StyleBoxFlat.new()
	fill.bg_color = col
	p.add_theme_stylebox_override("fill", fill)
	var l := UiTheme.label(text, "Caption")
	l.set_anchors_preset(Control.PRESET_FULL_RECT)
	l.offset_left = 6
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.add_theme_color_override("font_color", UiTheme.IVORY)
	p.add_child(l)
	return p


func _btn(text: String, reason: String, cb: Callable, variation := "") -> Button:
	var b := UiTheme.button(text, variation)
	b.focus_mode = Control.FOCUS_ALL
	if reason != "":
		b.disabled = true
		b.tooltip_text = reason
	b.pressed.connect(cb)
	return b


func toast(text: String) -> void:
	if _toast == null:
		return
	_toast.text = text
	_toast.visible = true
	_toast.modulate.a = 1.0
	var tw := create_tween()
	tw.tween_interval(2.2)
	tw.tween_property(_toast, "modulate:a", 0.0, 0.6)


# ================================================================== main menu

func show_menu(has_quicksave: bool) -> void:
	_hide_all()
	_menu = Control.new()
	_menu.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(_menu)
	root.move_child(_menu, 0)
	var shade := ColorRect.new()
	shade.color = Color(UiTheme.WALNUT, 0.55)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_menu.add_child(shade)

	var card := UiTheme.placard()
	card.custom_minimum_size = Vector2(520, 0)
	_place(card, Control.PRESET_CENTER, 0, 0, 0, 0)
	card.grow_horizontal = Control.GROW_DIRECTION_BOTH
	card.grow_vertical = Control.GROW_DIRECTION_BOTH
	_menu.add_child(card)
	var v := _vbox(10)
	card.add_child(v)
	var title := UiTheme.label("Blüte", "Title")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 64)
	v.add_child(title)
	var sub := UiTheme.label("블뤼테. 역사가 갈라지는 자리에서 나라를 이끕니다.", "Lead", true)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(sub)
	v.add_child(HSeparator.new())
	_menu_entry(v, "고대에서 시작", "기원전 200년, 65개 나라. 군대를 직접 움직이고 땅을 개척합니다.",
		func(): start_requested.emit("res://data/scenarios/ancient.json"), "PrimaryButton")
	_menu_entry(v, "현대에서 시작", "오늘날의 국경, 200개 나라. 전쟁은 전선에서 밀고 당깁니다.",
		func(): start_requested.emit("res://data/scenarios/modern.json"))
	var lb := _menu_entry(v, "저장한 게임 이어 하기", "빠른 저장(F5)으로 남긴 게임을 엽니다.", func(): load_requested.emit())
	lb.disabled = not has_quicksave
	if not has_quicksave:
		lb.tooltip_text = "아직 저장한 게임이 없습니다"
	var foot := UiTheme.label("시험판: 고대와 현대 두 시대만 들어 있습니다. 고대는 서기 500년에 현대로 넘어갑니다.", "Caption", true)
	foot.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(foot)


func _menu_entry(parent: Control, text: String, caption: String, cb: Callable, variation := "") -> Button:
	var b := UiTheme.button(text, variation)
	b.custom_minimum_size = Vector2(0, 42)
	b.pressed.connect(cb)
	parent.add_child(b)
	var c := UiTheme.label(caption, "Caption", true)
	c.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	parent.add_child(c)
	return b


func _hide_all() -> void:
	for c in [_menu, _pick, _hud]:
		if c != null and is_instance_valid(c):
			c.queue_free()
	_menu = null
	_pick = null
	_hud = null
	_clear(_dialog_layer)


# ================================================================== nation choice

func show_pick() -> void:
	_hide_all()
	_pick = Control.new()
	_pick.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pick.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_pick)
	root.move_child(_pick, 0)
	var head := UiTheme.placard()
	_place(head, Control.PRESET_CENTER_TOP, -260, 14, 260, 90)
	_pick.add_child(head)
	var hv := _vbox(2)
	head.add_child(hv)
	var t := UiTheme.label("이끌 나라를 고르세요", "Heading")
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hv.add_child(t)
	var c := UiTheme.label("지도에서 나라를 누르면 오른쪽에 그 나라의 형편이 나옵니다. 휠로 확대, 끌어서 이동합니다.", "Caption", true)
	c.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hv.add_child(c)

	var card := UiTheme.placard()
	_place(card, Control.PRESET_TOP_RIGHT, -380, 110, -14, 110)
	card.custom_minimum_size = Vector2(366, 0)
	_pick.add_child(card)
	_pick_card = _vbox(8)
	card.add_child(_pick_card)
	_mode_bar(_pick)
	refresh_pick()


func refresh_pick() -> void:
	if _pick_card == null or not is_instance_valid(_pick_card):
		return
	_clear(_pick_card)
	var n := sim.nation(pick_nation)
	if n == null:
		_pick_card.add_child(UiTheme.label("아직 고른 나라가 없습니다.", "Lead", true))
		_pick_card.add_child(UiTheme.label("큰 나라는 버티기 쉽지만 내전 위험이 크고, 작은 나라는 이웃의 눈치를 보며 자라야 합니다.", "", true))
	else:
		_nation_summary(_pick_card, n)
		var start := _btn("%s 시작" % Simulation.jo(n.name, "로"), "", func(): nation_chosen.emit(n.id), "PrimaryButton")
		start.custom_minimum_size = Vector2(0, 44)
		_pick_card.add_child(start)
	_pick_card.add_child(HSeparator.new())
	_pick_card.add_child(_btn("나라 없이 지켜보기", "", func(): nation_chosen.emit(0)))
	_pick_card.add_child(_btn("처음 화면으로", "", func(): menu_requested.emit()))
	var card := _pick_card.get_parent() as Control
	card.set_deferred("size", Vector2(366, 0))


func _nation_summary(parent: Control, n: NationRegistry.Nation) -> void:
	var h := UiTheme.label(n.name, "Heading", true)
	h.add_theme_color_override("font_color", n.color.lightened(0.35))
	parent.add_child(h)
	if n.name_en != "":
		parent.add_child(UiTheme.label(n.name_en, "Caption"))
	var r: Dictionary = sim.politics.risks(n)
	var lines := [
		"체제: %s" % sim.rules.ideology_name(n.gov),
		"땅: 지역 %d개, 인구 %s" % [n.province_count, UiText.pop(sim.total_pop(n.id))],
		"수도: %s" % sim.map.get_province(n.capital).get("name", "-"),
		"안정: %d" % int(n.stability),
		"이웃 나라: %d" % sim.neighbor_nations(n.id).size(),
	]
	for l in lines:
		parent.add_child(UiTheme.label(l, "", true))
	var worst := 0.0
	for k in r:
		worst = maxf(worst, float(r[k]))
	var hint := "처음부터 위기가 가까운 나라입니다." if worst >= 45.0 else ("땅이 넓어 지키기 어렵습니다." if n.province_count > 80 else "")
	if hint != "":
		var w := UiTheme.label(hint, "", true)
		w.add_theme_color_override("font_color", UiTheme.GILT)
		parent.add_child(w)
	if sim.rules.routes.has(n.tag):
		parent.add_child(UiTheme.label("이 나라만의 노선: %s" % sim.rules.routes[n.tag]["name"], "", true))


# ================================================================== in-game HUD

func show_hud() -> void:
	_hide_all()
	_hud = Control.new()
	_hud.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_hud)
	root.move_child(_hud, 0)

	# Top left: the nation's cartouche, then its accounts in one slim strip.
	var top := _hbox(8)
	_place(top, Control.PRESET_TOP_LEFT, 10, 10, 10, 10)
	_hud.add_child(top)
	var cart := UiTheme.placard("Mount")
	top.add_child(cart)
	var name_box := _vbox(-4)
	name_box.custom_minimum_size = Vector2(190, 0)
	_top_name = UiTheme.label("", "Display")
	_top_year = UiTheme.label("", "Caption")
	name_box.add_child(_top_name)
	name_box.add_child(_top_year)
	var cart_row := _hbox(6)
	cart.add_child(cart_row)
	cart_row.add_child(name_box)
	var strip := UiTheme.placard("Mount")
	top.add_child(strip)
	_top_stats = _hbox(4)
	_top_stats.alignment = BoxContainer.ALIGNMENT_CENTER
	strip.add_child(_top_stats)
	var tools := _vbox(2)
	top.add_child(tools)
	var menu_btn := UiTheme.button("", "GhostButton")
	menu_btn.custom_minimum_size = Vector2(36, 34)
	menu_btn.tooltip_text = "메뉴 (저장, 불러오기, 처음 화면)"
	var mi := UiIcon.make("menu", 20, UiTheme.GILT)
	mi.set_anchors_preset(Control.PRESET_CENTER)
	mi.position = Vector2(8, 7)
	menu_btn.add_child(mi)
	menu_btn.pressed.connect(func(): _show_game_menu())
	menu_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	cart_row.add_child(menu_btn)
	_auto_btn = _btn("자동 진행", "", func():
		autoplay = not autoplay
		_auto_btn.text = "멈추기" if autoplay else "자동 진행", "GhostButton")
	tools.add_child(_auto_btn)

	# Right: the ledger, slim and folding away (Tab key).
	_nation_panel = UiTheme.placard("Mount")
	_place(_nation_panel, Control.PRESET_TOP_RIGHT, -362, 10, -10, 600)
	_hud.add_child(_nation_panel)
	var ledger := _vbox(0)
	_nation_panel.add_child(ledger)
	_tabs = TabContainer.new()
	_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_tabs.tab_changed.connect(func(i):
		_tab_index = i
		_fit_ledger.call_deferred())
	ledger.add_child(_tabs)
	_fold_btn = UiTheme.button("", "GhostButton")
	_fold_btn.tooltip_text = "장부 접기 (Tab)"
	var fi := UiIcon.make("collapse", 16, UiTheme.GILT_DARK.lightened(0.3))
	fi.position = Vector2(6, 7)
	_fold_btn.add_child(fi)
	_fold_btn.pressed.connect(toggle_ledger)
	_place(_fold_btn, Control.PRESET_TOP_RIGHT, -48, 20, -20, 50)
	_hud.add_child.call_deferred(_fold_btn)
	_ledger_open_btn = UiTheme.button("장부", "GhostButton")
	_ledger_open_btn.add_theme_font_override("font", UiTheme.display)
	_ledger_open_btn.add_theme_font_size_override("font_size", UiTheme.SIZE_LEAD)
	_ledger_open_btn.tooltip_text = "나라 장부 펴기 (Tab)"
	_place(_ledger_open_btn, Control.PRESET_TOP_RIGHT, -86, 14, -12, 50)
	_ledger_open_btn.pressed.connect(toggle_ledger)
	_ledger_open_btn.visible = false
	_hud.add_child(_ledger_open_btn)

	# Bottom left: the province card, only while something is selected.
	_prov_panel = UiTheme.placard("Mount")
	_place(_prov_panel, Control.PRESET_BOTTOM_LEFT, 10, -10, 340, -10)
	_prov_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_hud.add_child(_prov_panel)
	var ps := ScrollContainer.new()
	ps.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_prov_scroll = ps
	_prov_panel.add_child(ps)
	_prov_box = _vbox(6)
	_prov_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ps.add_child(_prov_box)

	# Bottom right: the seal that ends the turn, and the chronicle beside it.
	_seal = UiSeal.new()
	_place(_seal, Control.PRESET_BOTTOM_RIGHT, -142, -142, -14, -14)
	_seal.tooltip_text = "명령을 봉인하고 다음 턴으로 (스페이스)"
	_seal.pressed.connect(func(): end_turn_requested.emit())
	_hud.add_child(_seal)
	var feed_bg := ColorRect.new()
	feed_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mat := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = "shader_type canvas_item; void fragment(){ float a = smoothstep(0.0, 0.35, UV.x) * smoothstep(0.0, 0.25, UV.y); COLOR = vec4(0.10, 0.065, 0.045, 0.78 * a); }"
	mat.shader = sh
	feed_bg.material = mat
	_place(feed_bg, Control.PRESET_BOTTOM_RIGHT, -620, -132, -150, -14)
	_hud.add_child(feed_bg)
	_log = RichTextLabel.new()
	_log.bbcode_enabled = true
	_log.scroll_active = false
	_log.fit_content = false
	_log.mouse_filter = Control.MOUSE_FILTER_PASS
	_log.tooltip_text = "연대기. 눌러서 전체 보기"
	_log.add_theme_font_size_override("normal_font_size", UiTheme.SIZE_SMALL)
	_log.gui_input.connect(func(e):
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			_show_chronicle())
	_place(_log, Control.PRESET_BOTTOM_RIGHT, -470, -124, -156, -18)
	_hud.add_child(_log)

	_mode_bar(_hud)
	_toast = UiTheme.label("", "Heading")
	_toast.add_theme_color_override("font_outline_color", Color(0.06, 0.04, 0.02))
	_toast.add_theme_constant_override("outline_size", 8)
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_place(_toast, Control.PRESET_CENTER_TOP, -320, 96, 320, 136)
	_toast.visible = false
	_hud.add_child(_toast)
	_rebuild_log()
	refresh()


func toggle_ledger() -> void:
	if _nation_panel == null or not is_instance_valid(_nation_panel):
		return
	_nation_panel.visible = not _nation_panel.visible
	_ledger_open_btn.visible = not _nation_panel.visible
	_fold_btn.visible = _nation_panel.visible


func _mode_bar(parent: Control) -> void:
	var holder := UiTheme.placard("Mount")
	_place(holder, Control.PRESET_CENTER_BOTTOM, 0, -10, 0, -10)
	holder.grow_horizontal = Control.GROW_DIRECTION_BOTH
	holder.grow_vertical = Control.GROW_DIRECTION_BEGIN
	holder.add_theme_stylebox_override("panel", _slim_mount())
	parent.add_child(holder)
	var bar := _hbox(2)
	holder.add_child(bar)
	_mode_btns.clear()
	for m in MODES:
		var b := UiTheme.button(m[1], "GhostButton")
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_NONE
		b.tooltip_text = "%s 지도 (숫자 %s)" % [m[1], m[2]]
		var mode_id: int = m[0]
		b.pressed.connect(func(): mode_requested.emit(mode_id))
		bar.add_child(b)
		_mode_btns[mode_id] = b


func _slim_mount() -> StyleBox:
	var sb: StyleBox = _theme.get_stylebox("panel", "Mount").duplicate()
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	return sb


func set_mode(mode: int) -> void:
	for k in _mode_btns:
		if is_instance_valid(_mode_btns[k]):
			_mode_btns[k].button_pressed = k == mode


func refresh() -> void:
	if _hud == null or not is_instance_valid(_hud):
		refresh_pick()
		return
	_refresh_top()
	refresh_province()
	_refresh_nation_panel()


func _refresh_top() -> void:
	var me := sim.player_nation()
	_top_year.text = "%s, %s %d턴" % [sim.years_label(), sim.rules.eras[sim.era]["name"], sim.turn + 1]
	_clear(_top_stats)
	_auto_btn.visible = me == null
	_seal.title = "턴 넘기기" if me != null else "한 턴 보기"
	var step := float(sim.rules.eras[sim.era]["years_per_turn"])
	_seal.date_text = "→ %s" % sim.years_label(sim.year + step)
	_seal.queue_redraw()
	if me == null:
		_top_name.text = "지켜보는 중"
		_top_name.remove_theme_color_override("font_color")
		_stat("", str(sim.alive_nations().size()), "나라", "살아 있는 나라 수", UiTheme.IVORY)
		_stat("army", str(sim.wars.size()), "전쟁", "지금 벌어지는 전쟁 수", UiTheme.IVORY)
		return
	_top_name.text = me.name + (" (망명)" if me.exiled else "")
	_top_name.add_theme_color_override("font_color", me.color.lerp(UiTheme.IVORY, 0.45))
	var inc: Dictionary = me.last
	var net := float(inc.get("net", 0.0))
	_stat("gold", UiText.num(me.gold), UiText.signed(net),
		"금. 세금 %.1f, 군 유지비 %.1f" % [float(inc.get("tax", 0)), float(inc.get("upkeep", 0))],
		UiTheme.LAKE.lightened(0.3) if me.gold < 0 or net < 0 else UiTheme.IVORY)
	_stat("production", UiText.num(me.production), "+%.0f" % float(inc.get("production", 0)), "생산. 건물과 부대에 씁니다", UiTheme.IVORY)
	_stat("manpower", UiText.num(me.manpower), "+%.1f" % float(inc.get("manpower", 0)), "인력. 부대를 만들 사람 (천 명 단위)", UiTheme.IVORY)
	_sep()
	var rt := me.research_tech
	var rname: String = sim.rules.tech(rt).get("name", "") if rt != "" else "고르세요"
	var rpct := 0.0
	if rt != "":
		rpct = me.research_progress / maxf(sim.economy.tech_cost(me, rt), 1.0) * 100.0
	_stat("research", ("%d%%" % int(rpct)) if rt != "" else "-", rname,
		"연구 +%.1f/턴. 장부의 기술 탭에서 고릅니다" % float(inc.get("research", 0)), UiTheme.IVORY if rt != "" else UiTheme.GILT)
	_stat("stability", str(int(me.stability)), "목표 %d" % int(sim.politics.stability_target(me)),
		"안정. 낮으면 세금이 줄고 위기가 다가옵니다",
		UiTheme.LAKE.lightened(0.3) if me.stability < 35 else (UiTheme.VERDIGRIS.lightened(0.25) if me.stability > 60 else UiTheme.IVORY))
	_sep()
	if sim.era_rule("war_mode") == "fronts":
		_stat("division", "%.1f" % me.divisions, "사단", "현대 전쟁은 사단 수와 기술로 전선을 밉니다", UiTheme.IVORY)
	else:
		_stat("army", str(sim.military.units_of(me.id).size()), "부대", "지도에서 깃발을 눌러 고르고, 오른쪽 클릭으로 보냅니다", UiTheme.IVORY)
	var wars := sim.diplomacy.wars_of(me.id).size()
	if wars > 0:
		_stat("army", str(wars), "전쟁 중", "우리가 치르는 전쟁", UiTheme.LAKE.lightened(0.35))


func _sep() -> void:
	var r := ColorRect.new()
	r.color = Color(UiTheme.GILT_DARK, 0.6)
	r.custom_minimum_size = Vector2(1, 30)
	r.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_top_stats.add_child(r)


## One account: glyph, figure in the display face, and a small note under it.
func _stat(icon: String, big: String, small: String, tip: String, col: Color) -> void:
	var h := _hbox(5)
	h.tooltip_text = tip
	h.mouse_filter = Control.MOUSE_FILTER_PASS
	var pill := UiTheme.placard("Pill")
	pill.mouse_filter = Control.MOUSE_FILTER_PASS
	pill.tooltip_text = tip
	pill.add_child(h)
	if icon != "":
		var ic := UiIcon.make(icon, 18, UiTheme.GILT)
		ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(ic)
	var v := _vbox(-6)
	var a := UiTheme.label(big, "Figure")
	a.add_theme_color_override("font_color", col)
	var b := UiTheme.label(small, "Caption")
	v.add_child(a)
	v.add_child(b)
	h.add_child(v)
	_top_stats.add_child(pill)


# ------------------------------------------------------------------ province card

func refresh_province() -> void:
	if _prov_box == null or not is_instance_valid(_prov_box):
		return
	_fill_province()
	_fit_province.call_deferred()


## The card hugs its content (up to most of the screen height) instead of
## covering the map with an empty frame.
func _fit_province() -> void:
	if _prov_scroll == null or not is_instance_valid(_prov_scroll):
		return
	var limit := root.size.y - 78.0 - 58.0 - 40.0
	_prov_scroll.custom_minimum_size = Vector2(320, minf(_prov_box.get_combined_minimum_size().y, limit))
	_prov_panel.reset_size()
	_prov_panel.offset_top = _prov_panel.offset_bottom - _prov_panel.get_combined_minimum_size().y


func _fill_province() -> void:
	_clear(_prov_box)
	var pid := selected_pid
	_prov_panel.visible = pid != 0
	if pid == 0:
		return
	var p := sim.map.get_province(pid)
	_prov_box.add_child(UiTheme.label(p.get("name", ""), "Heading", true))
	var terrain: Dictionary = sim.map.terrain_of(pid)
	_prov_box.add_child(UiTheme.label("%s, %s%s" % [p.get("region", ""), terrain.get("name", ""), ", 바닷가" if p.get("coastal", false) else ""], "Caption", true))
	var owner := sim.nation(sim.nations.owner_of[pid])
	var ctrl := sim.nation(sim.controller[pid])
	_prov_box.add_child(UiTheme.label("주인: %s" % (owner.name if owner else "주인 없는 땅"), "", true))
	if ctrl != null and owner != null and ctrl.id != owner.id:
		var occ := UiTheme.label("%s 점령하고 있습니다" % Simulation.jo(ctrl.name, "가"), "", true)
		occ.add_theme_color_override("font_color", UiTheme.LAKE.lightened(0.3))
		_prov_box.add_child(occ)
	_prov_box.add_child(UiTheme.label("인구: %s (한도 %s)" % [UiText.pop(sim.pop[pid]), UiText.pop(sim.economy.pop_cap(pid, owner))], "", true))
	var blist := []
	for i in sim.rules.buildings.size():
		if (sim.buildings[pid] >> i) & 1 == 1:
			blist.append(sim.rules.buildings[i]["name"])
	_prov_box.add_child(UiTheme.label("건물: %s" % (", ".join(blist) if not blist.is_empty() else "없음"), "", true))
	if sim.build_item[pid] >= 0:
		_prov_box.add_child(UiTheme.label("공사 중: %s (%d턴 남음)" % [sim.rules.buildings[sim.build_item[pid]]["name"], sim.build_left[pid]], "Caption", true))
	elif sim.build_item[pid] == -2:
		_prov_box.add_child(UiTheme.label("개척 중 (%d턴 남음)" % sim.build_left[pid], "Caption", true))
	if sim.siege[pid] > 0:
		_prov_box.add_child(UiTheme.label("포위 %d턴째" % sim.siege[pid], "Caption", true))

	var me := sim.player_nation()
	# units here
	if sim.era_rule("war_mode") == "units":
		var here := sim.military.units_at(pid)
		if not here.is_empty():
			_prov_box.add_child(HSeparator.new())
			var mine := 0
			var groups := {}          # nation id -> {type name -> count}, plus hp
			for u in here:
				var nid := int(u["n"])
				if not groups.has(nid):
					groups[nid] = {"types": {}, "hp": 0.0, "n": 0}
				var g: Dictionary = groups[nid]
				var tname: String = sim.military.unit_def(u)["name"]
				g["types"][tname] = int(g["types"].get(tname, 0)) + 1
				g["hp"] = float(g["hp"]) + float(u["hp"])
				g["n"] = int(g["n"]) + 1
				if me and nid == me.id:
					mine += 1
			for nid in groups:
				var g: Dictionary = groups[nid]
				var un := sim.nation(nid)
				var parts := []
				for tn in g["types"]:
					parts.append("%s %d" % [tn, g["types"][tn]])
				_prov_box.add_child(UiTheme.label("%s 군대: %s, 체력 %d" % [un.name if un else "?", ", ".join(parts), int(float(g["hp"]) / int(g["n"]))], "Caption", true))
			if mine > 0:
				_prov_box.add_child(_btn("이 부대들 고르기 (%d)" % mine, "", func(): select_units_requested.emit(pid)))
				_prov_box.add_child(UiTheme.label("고른 뒤 가고 싶은 곳을 오른쪽 클릭하세요.", "Caption", true))
	if me == null or me.exiled:
		return
	# actions on own land
	if owner == me:
		_prov_box.add_child(HSeparator.new())
		_prov_box.add_child(UiTheme.label("짓기", "Lead"))
		var grid := GridContainer.new()
		grid.columns = 2
		_prov_box.add_child(grid)
		for b in sim.rules.buildings:
			var bid: String = b["id"]
			var why := sim.economy.can_build(me, pid, bid)
			if why in ["이미 있습니다", "이 시대의 건물이 아닙니다", "해안에만 지을 수 있습니다"]:
				continue
			if why.ends_with("연구가 필요합니다"):
				continue
			var btn := _btn(b["name"], why, func():
				if sim.economy.build(me, pid, bid):
					toast("%s 공사를 시작했습니다" % b["name"])
					refresh())
			btn.tooltip_text = "%s\n%s\n%d턴%s" % [UiText.cost(b["cost_gold"], b["cost_prod"]), UiText.stats(b.get("stats", {}), sim), int(b.get("turns", 1)), ("\n\n" + why) if why != "" else ""]
			btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			grid.add_child(btn)
		if sim.era_rule("war_mode") == "units":
			_prov_box.add_child(UiTheme.label("모병 (다음 턴에 나옵니다)", "Lead"))
			var ug := GridContainer.new()
			ug.columns = 2
			_prov_box.add_child(ug)
			for t in sim.rules.units.size():
				var d: Dictionary = sim.rules.units[t]
				if d.has("requires_tech") and not me.techs.has(d["requires_tech"]):
					continue
				var why2 := sim.military.can_recruit(me, pid, t)
				var ti: int = t
				var ub := _btn(d["name"], why2, func():
					if sim.military.recruit(me, pid, ti):
						toast("%s 모집했습니다" % Simulation.jo(d["name"], "를"))
						refresh())
				ub.tooltip_text = "공격 %d, 방어 %d, 이동 %d\n%s, 유지비 %.1f%s" % [d["attack"], d["defense"], d["moves"], UiText.cost(d["cost_gold"], d["cost_prod"], d["manpower"]), d["upkeep"], ("\n\n" + why2) if why2 != "" else ""]
				ub.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				ug.add_child(ub)
	elif owner == null and sim.era == "ancient":
		_prov_box.add_child(HSeparator.new())
		var c := sim.economy.settle_cost(pid)
		var why3 := sim.economy.can_settle(me, pid)
		_prov_box.add_child(_btn("개척하기 (%s, 2턴)" % UiText.cost(c["gold"], c["production"]), why3, func():
			if sim.economy.settle(me, pid):
				toast("개척을 시작했습니다")
				refresh()))


# ------------------------------------------------------------------ nation panel

func _refresh_nation_panel() -> void:
	if _tabs == null or not is_instance_valid(_tabs):
		return
	var me := sim.player_nation()
	var shown := me if me != null else sim.nation(focus_nation)
	var keep := _tab_index
	_clear(_tabs)
	if shown == null:
		var v := _vbox()
		v.name = "나라"
		v.add_child(UiTheme.label("지도에서 나라를 누르면 그 나라의 사정이 여기에 나옵니다.", "", true))
		_tabs.add_child(v)
		return
	var own := me != null and shown.id == me.id
	_tabs.add_child(_scroll("나라", func(v): _tab_overview(v, shown, own)))
	_tabs.add_child(_scroll("정치", func(v): _tab_politics(v, shown)))
	_tabs.add_child(_scroll("노선", func(v): _tab_routes(v, shown, own)))
	if me != null:
		_tabs.add_child(_scroll("외교", func(v): _tab_diplomacy(v, me)))
	_tabs.add_child(_scroll("기술", func(v): _tab_tech(v, shown, own)))
	_tabs.current_tab = clampi(keep, 0, _tabs.get_tab_count() - 1)
	_fit_ledger.call_deferred()


## The ledger is as tall as the open page needs, never a tall empty frame.
func _fit_ledger() -> void:
	if _tabs == null or not is_instance_valid(_tabs) or _tabs.get_tab_count() == 0:
		return
	var page := _tabs.get_current_tab_control()
	var content := page.get_combined_minimum_size().y
	if page is ScrollContainer and page.get_child_count() > 0:
		content = (page.get_child(0) as Control).get_combined_minimum_size().y
	var limit := root.size.y - 10.0 - 170.0
	var chrome := _tabs.get_tab_bar().get_combined_minimum_size().y + 58.0
	_nation_panel.offset_bottom = _nation_panel.offset_top + minf(content + chrome, limit)


func _scroll(title: String, fill: Callable) -> ScrollContainer:
	var s := ScrollContainer.new()
	s.name = title
	s.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var v := _vbox(6)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.add_child(v)
	fill.call(v)
	return s


func _tab_overview(v: VBoxContainer, n: NationRegistry.Nation, own: bool) -> void:
	var h := UiTheme.label(n.name, "Heading", true)
	h.add_theme_color_override("font_color", n.color.lerp(UiTheme.IVORY, 0.45))
	v.add_child(h)
	v.add_child(UiTheme.label("%s, 지역 %d개, 인구 %s" % [sim.rules.ideology_name(n.gov), n.province_count, UiText.pop(sim.total_pop(n.id))], "Caption", true))
	if n.exiled:
		v.add_child(UiTheme.label("나라를 잃고 망명 중입니다. 옛 땅의 주인이 흔들릴 때 다시 일어설 수 있습니다. 노선 탭의 망명 정부 노선이 그 가능성을 높입니다.", "", true))
	# Instruments: stability and the three crises as gauges, side by side.
	var r: Dictionary = sim.politics.risks(n)
	var dials := _hbox(0)
	dials.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(dials)
	var sd := UiDial.make(n.stability, "안정", true)
	sd.danger_at = 65.0
	sd.tooltip_text = "안정 %d, 목표 %d. 35 아래로 떨어지면 위험합니다." % [int(n.stability), int(sim.politics.stability_target(n))]
	dials.add_child(sd)
	var names := {Politics.REVOLUTION: "혁명", Politics.COUP: "쿠데타", Politics.CIVIL_WAR: "내전"}
	var tips := {Politics.REVOLUTION: "반대 세력이 커지고 안정이 낮을수록 오릅니다.",
		Politics.COUP: "군 불만, 전쟁 피로, 낮은 안정이 키웁니다.",
		Politics.CIVIL_WAR: "세력이 팽팽하고 땅이 넓을수록 오릅니다."}
	for k in [Politics.REVOLUTION, Politics.COUP, Politics.CIVIL_WAR]:
		var d := UiDial.make(float(r[k]), names[k])
		d.tooltip_text = "%s 위험 %d. 65를 넘으면 언제든 터질 수 있습니다.\n%s" % [names[k], int(r[k]), tips[k]]
		dials.add_child(d)
	var low := _hbox(10)
	v.add_child(low)
	var b1 := _bar(n.discontent, "군 불만 %d" % int(n.discontent), UiTheme.GILT_DARK)
	b1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	low.add_child(b1)
	var b2 := _bar(n.war_exhaustion, "전쟁 피로 %d" % int(n.war_exhaustion), UiTheme.LAKE.darkened(0.2))
	b2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	low.add_child(b2)
	if n.big_event_cooldown > 0:
		v.add_child(UiTheme.label("큰 위기를 겪은 지 얼마 안 되어 %d턴 동안은 잠잠합니다." % n.big_event_cooldown, "Caption", true))
	if own and not n.exiled:
		v.add_child(HSeparator.new())
		v.add_child(UiTheme.label("대응책", "Lead"))
		if n.response_cooldown > 0:
			v.add_child(UiTheme.label("%d턴 뒤에 다시 쓸 수 있습니다." % n.response_cooldown, "Caption", true))
		var grid := GridContainer.new()
		grid.columns = 2
		v.add_child(grid)
		for key in sim.rules.responses:
			if key.begins_with("_"):
				continue
			var resp: Dictionary = sim.rules.responses[key]
			var why := sim.politics.can_respond(n, key)
			var rk: String = key
			var b := _btn("%s (금 %d)" % [resp["name"], int(sim.politics.response_cost(n, key))], why, func():
				if sim.politics.respond(n, rk):
					toast("%s: 시행했습니다" % resp["name"])
					refresh())
			b.tooltip_text = "%s\n\n%s%s" % [resp.get("desc", ""), UiText.effects(resp.get("effects", {}), sim), ("\n\n" + why) if why != "" else ""]
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			grid.add_child(b)
	# modern armies
	if own and sim.era_rule("war_mode") == "fronts" and not n.exiled:
		v.add_child(HSeparator.new())
		v.add_child(UiTheme.label("군대: 사단 %.1f개" % n.divisions, "Lead"))
		var dv: Dictionary = sim.rules.division
		var why2 := sim.military.can_recruit(n, n.capital, -1)
		v.add_child(_btn("사단 편성 (%s, 2턴)" % UiText.cost(dv["cost_gold"], dv["cost_prod"], dv["manpower"]), why2, func():
			if sim.military.recruit(n, n.capital, -1):
				toast("사단 편성을 시작했습니다")
				refresh()))
		var sh := _hbox(4)
		v.add_child(sh)
		for st in [["offensive", "공세"], ["balanced", "균형"], ["defensive", "수비"]]:
			var sb := UiTheme.button(st[1])
			sb.toggle_mode = true
			sb.button_pressed = n.stance == st[0]
			var sk: String = st[0]
			sb.pressed.connect(func():
				n.stance = sk
				refresh())
			sb.tooltip_text = {"offensive": "적 전선을 더 세게 밉니다. 방어가 약해집니다.", "balanced": "공격과 방어를 고르게 합니다.", "defensive": "전선을 지킵니다. 거의 밀지 않습니다."}[sk]
			sh.add_child(sb)
		var enemies := sim.diplomacy.at_war_with_list(n.id)
		if not enemies.is_empty():
			v.add_child(UiTheme.label("주공 방향: %s" % (sim.nation(n.focus_target).name if n.focus_target != 0 and sim.nation(n.focus_target) else "고르게"), "", true))
			var fh := HFlowContainer.new()
			v.add_child(fh)
			for e in enemies:
				var en := sim.nation(e)
				var ei: int = e
				fh.add_child(_btn(en.name, "", func():
					n.focus_target = 0 if n.focus_target == ei else ei
					refresh()))
	# wars
	var wars := sim.diplomacy.wars_of(n.id)
	if not wars.is_empty():
		v.add_child(HSeparator.new())
		v.add_child(UiTheme.label("전쟁", "Lead"))
		for w in wars:
			var foe := sim.nation(sim.diplomacy.enemy_leader(w, n.id))
			var ws := sim.diplomacy.warscore_for(w, n.id)
			var l := UiTheme.label("%s 전쟁: 전쟁 점수 %s" % [Simulation.jo(foe.name, "와"), UiText.signed(ws)], "", true)
			l.add_theme_color_override("font_color", UiTheme.VERDIGRIS.lightened(0.2) if ws > 0 else UiTheme.LAKE.lightened(0.3))
			v.add_child(l)


func _tab_politics(v: VBoxContainer, n: NationRegistry.Nation) -> void:
	v.add_child(UiTheme.label("세력별 지지", "Lead"))
	var keys: Array = n.support.keys()
	keys.sort_custom(func(a, b): return float(n.support[a]) > float(n.support[b]))
	for k in keys:
		var ideo: Dictionary = sim.rules.ideologies.get(k, {})
		var tag := " (집권)" if k == n.gov else ""
		var req: String = ideo.get("requires_tech", "")
		if req != "" and not n.techs.has(req):
			tag += " (%s 필요)" % sim.rules.tech(req).get("name", req)
		var b := _bar(float(n.support[k]), "%s %d%%%s" % [ideo.get("name", k), int(n.support[k]), tag], Color(ideo.get("color", "#777777")))
		b.tooltip_text = UiText.stats(ideo.get("stats", {}), sim)
		v.add_child(b)
	if sim.rules.is_elective(n.gov):
		var iv := int(sim.era_rule("election_interval"))
		var left := (iv - (sim.turn + n.id) % iv) % iv
		v.add_child(UiTheme.label("다음 선거: %s" % ("이번 턴" if left == 0 else "%d턴 뒤" % left), "", true))
		v.add_child(UiTheme.label("다른 세력이 45%를 넘으면 선거로 정권이 바뀝니다.", "Caption", true))
	else:
		v.add_child(UiTheme.label("선거가 없는 체제입니다. 반대 세력이 커지면 혁명으로 바뀝니다.", "Caption", true))
	if not n.modifiers.is_empty():
		v.add_child(HSeparator.new())
		v.add_child(UiTheme.label("지금 받는 효과", "Lead"))
		for m in n.modifiers:
			var t := int(m.get("turns", 0))
			v.add_child(UiTheme.label("%s: %s%s" % [m.get("name", ""), UiText.stats(m.get("stats", {}), sim), "" if t == 0 else " (%d턴)" % t], "Caption", true))
	if not n.history.is_empty():
		v.add_child(HSeparator.new())
		v.add_child(UiTheme.label("지나온 일", "Lead"))
		for i in range(n.history.size() - 1, maxi(-1, n.history.size() - 12), -1):
			var hh: Dictionary = n.history[i]
			v.add_child(UiTheme.label("%s: %s" % [hh.get("year", ""), hh.get("text", "")], "Caption", true))


func _tab_routes(v: VBoxContainer, n: NationRegistry.Nation, own: bool) -> void:
	var rs: Dictionary = sim.rules.routes.get(n.route_set, {})
	v.add_child(UiTheme.label(rs.get("name", "노선 없음"), "Lead"))
	if n.route_node != "":
		var node := sim.rules.route_node(n.route_set, n.route_node)
		v.add_child(UiTheme.label("진행 중: %s (%d/%d턴)" % [node.get("name", ""), n.route_progress, int(node.get("turns", 1))], "", true))
	elif own:
		var avail: Array = sim.politics.available_nodes(n)
		var l := UiTheme.label("빛나는 칸을 눌러 다음 노선을 고르세요." if not avail.is_empty() else "이 노선에서 고를 칸이 없습니다.", "", true)
		l.add_theme_color_override("font_color", UiTheme.GILT)
		v.add_child(l)
	v.add_child(UiTheme.label("체제가 혁명이나 쿠데타로 바뀌면 진행 중인 칸과 최근 업적 절반을 잃습니다 (이탈 %d번)." % n.derail_count, "Caption", true))
	var g := RouteGraph.new()
	g.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	g.tooltip_text = " "
	v.add_child(g)
	g.show_set.call_deferred(sim, n, own and n.route_node == "")
	g.node_chosen.connect(func(id):
		if sim.politics.start_node(n, id):
			toast("노선을 시작했습니다")
			refresh())
	if own and sim.politics.can_switch_route(n):
		v.add_child(HSeparator.new())
		v.add_child(UiTheme.label("갈림길을 지났습니다. 다른 노선으로 갈아탈 수 있습니다.", "", true))
		for k in sim.politics.switchable_sets(n):
			var kk: String = k
			v.add_child(_btn("%s 바꾸기" % Simulation.jo(sim.rules.routes[k]["name"], "로"), "", func():
				if sim.politics.switch_route(n, kk):
					refresh()))


func _tab_diplomacy(v: VBoxContainer, me: NationRegistry.Nation) -> void:
	var t := sim.nation(focus_nation)
	if t == null or t.id == me.id or not t.is_alive():
		v.add_child(UiTheme.label("지도에서 다른 나라의 땅을 누르면 그 나라와의 외교가 여기에 나옵니다.", "", true))
	else:
		_diplo_target(v, me, t)
	v.add_child(HSeparator.new())
	v.add_child(UiTheme.label("이웃 나라", "Lead"))
	var nb := sim.neighbor_nations(me.id).keys()
	nb.sort_custom(func(a, b): return sim.diplomacy.relation(me.id, a) < sim.diplomacy.relation(me.id, b))
	for o in nb:
		var on := sim.nation(o)
		var status := ""
		if sim.diplomacy.at_war_with(me.id, o):
			status = ", 전쟁 중"
		elif sim.diplomacy.allied(me.id, o):
			status = ", 동맹"
		var oi: int = o
		var b := UiTheme.button("%s: 관계 %d%s" % [on.name, int(sim.diplomacy.relation(me.id, o)), status])
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.pressed.connect(func():
			focus_nation = oi
			refresh())
		v.add_child(b)


func _diplo_target(v: VBoxContainer, me: NationRegistry.Nation, t: NationRegistry.Nation) -> void:
	var h := UiTheme.label(t.name, "Heading", true)
	h.add_theme_color_override("font_color", t.color.lightened(0.35))
	v.add_child(h)
	v.add_child(UiTheme.label("%s, 지역 %d개, 관계 %d" % [sim.rules.ideology_name(t.gov), t.province_count, int(sim.diplomacy.relation(me.id, t.id))], "Caption", true))
	var mine := sim.ai.strength_with_allies(me.id)
	var theirs := sim.ai.strength_with_allies(t.id)
	v.add_child(UiTheme.label("군사력 (동맹 포함): 우리 %d, 저쪽 %d" % [int(mine), int(theirs)], "", true))
	if me.claims.has(t.id):
		v.add_child(UiTheme.label("우리가 저 나라 땅에 청구권을 가지고 있습니다. 선전포고해도 안정이 떨어지지 않습니다.", "Caption", true))
	if sim.diplomacy.allied(me.id, t.id):
		v.add_child(UiTheme.label("동맹국입니다.", "", true))
	var w := sim.diplomacy.war_of(me.id, t.id)
	if not w.is_empty():
		var ws := sim.diplomacy.warscore_for(w, me.id)
		v.add_child(UiTheme.label("전쟁 점수 %s, %d턴째" % [UiText.signed(ws), sim.turn - int(w["start"])], "Lead"))
		if sim.diplomacy.leader(w, me.id) == me.id and sim.diplomacy.enemy_leader(w, me.id) == t.id:
			var gain := sim.diplomacy.demand_provinces(w, me.id).size()
			var loss := sim.diplomacy.demand_provinces(w, t.id).size()
			for opt in [["demand", "점령지를 요구하며 강화 (지역 %d개)" % gain], ["white", "백지 평화 제안"], ["concede", "항복하고 강화 (지역 %d개 내줌)" % loss]]:
				var terms: String = opt[0]
				var ok := sim.diplomacy.peace_acceptable(w, me.id, terms)
				v.add_child(_btn(opt[1], "" if ok else "저쪽이 받아들이지 않을 것입니다", func():
					sim.diplomacy.make_peace(w, me.id, terms)
					toast("강화했습니다")
					refresh()))
		else:
			v.add_child(UiTheme.label("강화는 양쪽 맹주끼리만 맺을 수 있습니다.", "Caption", true))
		return
	var why := sim.diplomacy.can_declare(me.id, t.id)
	var decl := _btn("선전포고", why, func(): _confirm_war(me, t), "DangerButton")
	if why == "" and not me.claims.has(t.id):
		decl.tooltip_text = "청구권이 없어 안정이 8 떨어지고 이웃과의 관계가 나빠집니다"
	v.add_child(decl)
	var cost := 15.0 + me.province_count * 0.3
	v.add_child(_btn("선물로 관계 개선 (금 %d, 관계 +15)" % int(cost), "" if me.gold >= cost else "금이 부족합니다", func():
		sim.diplomacy.improve_relations(me.id, t.id)
		refresh()))
	var ar := sim.diplomacy.alliance_refusal(me.id, t.id)
	v.add_child(_btn("동맹 제안", ar, func():
		sim.diplomacy.make_alliance(me.id, t.id)
		refresh()))
	if sim.diplomacy.allied(me.id, t.id):
		v.add_child(_btn("동맹 끊기 (관계 -25)", "", func():
			sim.diplomacy.break_alliance(me.id, t.id)
			refresh()))


func _confirm_war(me: NationRegistry.Nation, t: NationRegistry.Nation) -> void:
	var allies := []
	for a in sim.diplomacy.allies_of(t.id):
		allies.append(sim.nation(a).name)
	var body := "%s 전쟁을 시작합니다." % Simulation.jo(t.name, "와")
	if not allies.is_empty():
		body += "\n%s 저쪽 편으로 참전합니다." % Simulation.jo(", ".join(allies), "가")
	if not me.claims.has(t.id):
		body += "\n청구권이 없어 안정이 8 떨어집니다."
	dialog("선전포고", body, [["선전포고", func():
		sim.diplomacy.declare_war(me.id, t.id)
		refresh()], ["그만두기", func(): pass]], 0.0)


func _tab_tech(v: VBoxContainer, n: NationRegistry.Nation, own: bool) -> void:
	if n.research_tech != "":
		var cost := sim.economy.tech_cost(n, n.research_tech)
		v.add_child(_bar(n.research_progress / maxf(cost, 1.0) * 100.0, "연구 중: %s (%d/%d)" % [sim.rules.tech(n.research_tech)["name"], int(n.research_progress), int(cost)], UiTheme.VERDIGRIS))
	var opts := sim.economy.available_techs(n)
	if not opts.is_empty():
		v.add_child(UiTheme.label("연구할 수 있는 기술" + (" (누르면 바꿉니다)" if own else ""), "Lead"))
		for tid in opts:
			var t := sim.rules.tech(tid)
			var tt: String = tid
			var b := UiTheme.button("%s (%d)" % [t["name"], int(sim.economy.tech_cost(n, tid))])
			b.alignment = HORIZONTAL_ALIGNMENT_LEFT
			b.toggle_mode = true
			b.button_pressed = tid == n.research_tech
			b.disabled = not own
			b.tooltip_text = "%s\n%s" % [t.get("desc", ""), UiText.stats(t.get("stats", {}), sim)]
			b.pressed.connect(func():
				n.research_tech = tt
				refresh())
			v.add_child(b)
		v.add_child(UiTheme.label("이웃이 이미 아는 기술은 25% 싸게 배웁니다.", "Caption", true))
	v.add_child(HSeparator.new())
	var known := []
	for tid in n.techs:
		known.append(sim.rules.tech(tid).get("name", tid))
	v.add_child(UiTheme.label("아는 기술: %s" % ", ".join(known), "Caption", true))


# ================================================================== log

func _on_notified(_text: String, _kind: String) -> void:
	if _log == null or not is_instance_valid(_log):
		return
	_rebuild_log()


## The chronicle shows only the last few entries, older ones fading out.
func _rebuild_log() -> void:
	_log.clear()
	var lines := sim.log_lines.slice(maxi(0, sim.log_lines.size() - 5))
	for i in lines.size():
		var age := lines.size() - 1 - i
		_log.append_text(_log_line(lines[i], 1.0 - age * 0.17))


func _log_line(l: Dictionary, alpha := 1.0) -> String:
	var col := Color("eadfc6")
	match l.get("kind", ""):
		"war", "battle":
			col = Color("d98a78")
		"peace", "diplomacy":
			col = Color("a6cbbd")
		"world", "politics":
			col = Color("d8b465")
		"build", "tech", "route":
			col = Color("c4b694")
	var year_c := Color("9a7a3c")
	return "[color=#%s]%s[/color]  [color=#%s]%s[/color]\n" % [Color(year_c, alpha).to_html(true), l.get("year", ""),
		Color(col, alpha).to_html(true), l.get("text", "").replace("[", "(")]


func _show_chronicle() -> void:
	var lines := []
	for l in sim.log_lines.slice(maxi(0, sim.log_lines.size() - 40)):
		lines.append("%s  %s" % [l.get("year", ""), l.get("text", "")])
	lines.reverse()
	dialog("연대기", "\n".join(lines) if not lines.is_empty() else "아직 기록된 일이 없습니다.", [["닫기", func(): pass]])


# ================================================================== dialogs

## A framed modal with a painted placeholder. options: [[label, callable], ...]
func dialog(title: String, body: String, options: Array, seed := -1.0, tint := UiTheme.GILT) -> void:
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.45)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_STOP
	_dialog_layer.add_child(shade)
	var card := UiTheme.placard()
	_place(card, Control.PRESET_CENTER, 0, 0, 0, 0)
	card.grow_horizontal = Control.GROW_DIRECTION_BOTH
	card.grow_vertical = Control.GROW_DIRECTION_BOTH
	shade.add_child(card)
	var v := _vbox(10)
	card.add_child(v)
	var h := UiTheme.label(title, "Heading", true)
	h.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(h)
	if seed >= 0.0:
		var pic := ColorRect.new()
		pic.custom_minimum_size = Vector2(500, 170)
		var mat := ShaderMaterial.new()
		mat.shader = preload("res://shaders/event_canvas.gdshader")
		mat.set_shader_parameter("seed", seed)
		mat.set_shader_parameter("sky", tint)
		pic.material = mat
		v.add_child(pic)
	var b := UiTheme.label(body, "", true)
	b.custom_minimum_size = Vector2(500, 0)
	v.add_child(b)
	for o in options:
		var cb: Callable = o[1]
		var btn := UiTheme.button(o[0])
		btn.custom_minimum_size = Vector2(0, 36)
		if o.size() > 2:
			btn.tooltip_text = o[2]
		btn.pressed.connect(func():
			shade.queue_free()
			cb.call()
			refresh())
		v.add_child(btn)
		if o.size() > 2 and str(o[2]) != "":
			var eff := UiTheme.label(str(o[2]).replace("\n", ", "), "Caption", true)
			eff.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			v.add_child(eff)


func has_dialog() -> bool:
	for c in _dialog_layer.get_children():
		if not c.is_queued_for_deletion():
			return true
	return false


func show_event(index: int) -> void:
	var pe: Dictionary = sim.pending_events[index]
	var ev := sim.politics.event_by_id(pe["id"])
	var opts := []
	var ev_id: String = pe["id"]
	for i in ev.get("options", []).size():
		var o: Dictionary = ev["options"][i]
		var oi: int = i
		opts.append([o["text"], func():
			for j in sim.pending_events.size():
				if sim.pending_events[j]["id"] == ev_id:
					sim.politics.choose_event_option(j, oi)
					break
			show_next_event(), UiText.effects(o.get("effects", {}), sim)])
	var tint := UiTheme.GILT
	if ev_id in ["famine", "plague", "strike", "market_crash", "war_weariness", "barbarians"]:
		tint = Color("8a6a52")
	elif ev_id in ["bumper", "sage", "merchants", "victory_parade"]:
		tint = Color("c9b26a")
	dialog(ev.get("title", ""), ev.get("desc", ""), opts, float(hash(ev_id) % 97), tint)


func show_next_event() -> void:
	if not sim.pending_events.is_empty() and not has_dialog():
		show_event(0)


func show_peace_offer(offer: Dictionary) -> void:
	var w := {}
	for x in sim.wars:
		if int(x["id"]) == int(offer["war"]):
			w = x
	if w.is_empty():
		return
	var from := sim.nation(int(offer["from"]))
	var body := ""
	match offer["terms"]:
		"white":
			body = "%s 아무것도 주고받지 않고 전쟁을 끝내자고 합니다." % Simulation.jo(from.name, "가")
		"demand":
			body = "%s 점령한 지역 %d개를 넘기면 전쟁을 끝내겠다고 합니다." % [Simulation.jo(from.name, "가"), int(offer["provinces"])]
		"concede":
			body = "%s 항복하며 우리가 점령한 지역 %d개를 내주겠다고 합니다." % [Simulation.jo(from.name, "가"), int(offer["provinces"])]
	var fid := from.id
	var terms: String = offer["terms"]
	dialog("강화 제안", body, [["받아들인다", func():
		sim.pending_peace.erase(offer)
		if w in sim.wars:
			sim.diplomacy.make_peace(w, fid, terms)], ["거절한다", func(): sim.pending_peace.erase(offer)]], 3.0, Color("9cb0a8"))


func show_civil_war(old_id: int, new_id: int) -> void:
	var o := sim.nation(old_id)
	var r := sim.nation(new_id)
	dialog("내전", "%s 나라가 둘로 갈라졌습니다. %s %d개 지역을 차지하고 %s 체제를 내세웁니다.\n어느 편을 이끌지 고르세요." % [
		o.name, Simulation.jo(r.name, "가"), r.province_count, sim.rules.ideology_name(r.gov)],
		[["%s 이끈다 (기존 정부)" % Simulation.jo(o.name, "를"), func(): pass],
		["%s 이끈다 (%s)" % [Simulation.jo(r.name, "를"), sim.rules.ideology_name(r.gov)], func(): player_switch_requested.emit(new_id)]],
		11.0, Color("8a3b2e"))


func show_exiled() -> void:
	dialog("나라를 잃었습니다", "마지막 땅까지 점령당했습니다. 망명 정부로 남아 옛 땅의 주인이 흔들릴 때를 기다릴 수 있습니다.",
		[["망명 정부로 기다린다", func(): pass], ["지켜보기로 바꾼다", func(): player_switch_requested.emit(0)]], 21.0, Color("5a5a66"))


func show_era_change() -> void:
	dialog("새 시대", "%s. 칼과 성벽의 시대가 지나고 공장과 전선의 시대가 왔습니다. 지금부터 한 턴은 석 달이고, 전쟁은 사단으로 전선을 밀어 치릅니다." % sim.years_label(),
		[["계속", func(): pass]], 31.0, Color("7d8a96"))


func _show_game_menu() -> void:
	dialog("메뉴", "스페이스: 턴 넘기기\n1~6: 지도 바꾸기\n왼쪽 클릭: 지역과 내 부대 고르기\n오른쪽 클릭: 고른 부대 보내기\nTab: 장부 접기·펴기\nF5 저장, F9 불러오기", [["계속하기", func(): pass], ["빠른 저장 (F5)", func(): save_requested.emit()],
		["불러오기 (F9)", func(): load_requested.emit()], ["처음 화면으로", func(): menu_requested.emit()]])
