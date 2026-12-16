class_name GameUI
extends CanvasLayer
## Every screen of the game: main menu, nation choice, and the in-game
## placards (top bar, province card, nation panel, log, dialogs).
## The UI is rebuilt from the simulation after each action, which keeps it simple.

signal start_requested(scenario: String)
signal nation_chosen(nation_id: int)        ## 0 = watch
signal look_requested(pid: int)              ## move the camera there without picking anything
signal pick_reset                            ## start page: drop the nation being looked at, back to the people
signal load_requested
signal quickload_requested
signal end_turn_requested
signal moment_done                  ## a big moment has left the screen
signal graphics_changed             ## map effects or label density changed in settings
signal save_requested
signal menu_requested
signal mode_requested(mode: int)
signal select_units_requested(pid: int)
signal player_switch_requested(nation_id: int)
signal people_continue_requested(nation_id: int)   ## the fallen player goes on as another nation of their people
signal next_unit_requested
signal army_command(kind: String, aid: int)    ## the army cards: select, new, front, arrow, go, ...
signal province_requested(pid: int)       ## select and show a province (capital for build/recruit)

const MODES := [
	[MapView.Mode.POLITICAL, "정치", "1"], [MapView.Mode.IDEOLOGY, "이념", "2"],
	[MapView.Mode.DIPLOMACY, "외교", "3"], [MapView.Mode.POPULATION, "인구", "4"],
	[MapView.Mode.TERRAIN, "지형", "5"], [MapView.Mode.MILITARY, "군사", "6"],
	[MapView.Mode.PEOPLE, "민족", "7"],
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
var _top_arms: TextureRect
var _drawer_btns: Array = []
var _ledger_icon: TextureRect
var _ledger_title: Label
var _ledger_rule: ColorRect
var _attention: VBoxContainer
var _notes: VBoxContainer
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
var done_cards: DoneCards              ## finished-work cards (progress_chip / done_cards)

var selected_pid := 0
var settle_picker: SettlePicker    ## several provinces to settle at once (settle_picker.gd)
var build_picker: BuildPicker      ## 건설: pick a building, then the provinces (build_picker.gd)
var army_bar: ArmyBar
var fleet_bar = null            ## the player's fleets (fleet_bar.gd)
## the units picked on the map (unit id -> true), set by the main scene
var picked_units := {}


func selected_unit_ids() -> Array:
	return picked_units.keys()
var focus_nation := 0          ## nation shown in the nation panel / diplomacy target
var pick_nation := 0
var pick_eth := ""        ## the people (민족) chosen on the start page; "" = none yet
var autoplay := false
var auto_fast := false        ## autoplay at the quick pace
var _tab_index := 0


func _ready() -> void:
	# coloured tooltips for whatever was built since the last look
	var tt := Timer.new()
	tt.wait_time = 0.4
	tt.autostart = true
	tt.timeout.connect(func():
		# the whole interface: the HUD, the ledger, dialogs and the pick screen
		if root != null and is_instance_valid(root):
			RichTip.apply_tree(root))
	add_child(tt)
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


var _hover_tip: PanelContainer
var _hover_pid := 0
var _hover_t := 0.0
var _hover_age := 0.0     ## since the place card was last filled


## Resting the mouse on a province for a moment shows its name and owner by the
## cursor, as in other map games, so the map can be learned without clicking.
## pid 0 (sea, or the mouse over a panel) hides it.
func hover_province(pid: int, delta: float, at_screen := Vector2(-1, -1)) -> void:
	if pid != _hover_pid:
		_hover_pid = pid
		_hover_t = 0.0
		if _hover_tip != null and is_instance_valid(_hover_tip):
			_hover_tip.visible = false
		return
	if pid <= 0 or sim == null or has_dialog():
		if _hover_tip != null and is_instance_valid(_hover_tip):
			_hover_tip.visible = false
		return
	_hover_t += delta
	if _hover_t < 0.3:    # a short rest of the mouse, then the card; a new place hides it at once
		return
	if _hover_tip == null or not is_instance_valid(_hover_tip):
		_hover_tip = PanelContainer.new()
		_hover_tip.add_theme_stylebox_override("panel", UiFrames.panel(false, false, 0.94))
		_hover_tip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		root.add_child(_hover_tip)
	var hp_sum := 0
	for hu in sim.military.units_at(pid):
		hp_sum += int(hu["hp"]) + 1000 * int(hu.get("lvl", 0))
	# what the card shows, not the clock: rebuilt only when that changes
	var key := "%d:%d:%d:%d:%d" % [pid, sim.nations.owner_of[pid], sim.controller[pid], sim.military.units_at(pid).size(), hp_sum]
	_hover_age += delta
	var same := _hover_tip.visible and int(_hover_tip.get_meta("pid", 0)) == pid
	# the same place: new figures at most four times a second, and the card
	# only grows (a width jumping back and forth reads as a blink)
	if not same or (String(_hover_tip.get_meta("key", "")) != key and _hover_age >= 0.25):
		_hover_age = 0.0
		_clear(_hover_tip)
		_hover_tip.set_meta("key", key)
		_hover_tip.set_meta("pid", pid)
		_hover_tip.custom_minimum_size = Vector2(_hover_tip.size.x if same else 0.0, 0.0)
		var v := _vbox(0)
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_hover_tip.add_child(v)
		var owner := sim.nation(sim.nations.owner_of[pid])
		var ctrl := sim.nation(sim.controller[pid])
		var head := _hbox(6)
		if owner != null:
			var a := TextureRect.new()
			a.texture = UiIcons.arms(owner.tag, owner.color, 20)
			a.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
			a.custom_minimum_size = Vector2(20, 20)
			head.add_child(a)
		var nm := UiTheme.label(sim.place_name(pid))
		nm.add_theme_font_override("font", UiTheme.bold)
		nm.add_theme_color_override("font_color", UiTheme.IVORY)
		head.add_child(nm)
		v.add_child(head)
		var terrain: Dictionary = sim.map.terrain_of(pid)
		var river_note := (", %s 유역" % Rivers.river_name(pid)) if Rivers.on_river(pid) else ""
		v.add_child(UiTheme.label("%s, %s%s" % [owner.name if owner else "주인 없는 땅", terrain.get("name", ""), river_note], "Caption"))
		var people_txt := sim.ethnicity.place_line(pid)
		if people_txt != "":
			var pl := UiTheme.label("민족: " + people_txt, "Caption")
			pl.set_meta("ui_name", "장소의 민족")
			v.add_child(pl)
		if ctrl != null and owner != null and ctrl.id != owner.id:
			var oc := UiTheme.label("%s 점령 중" % ctrl.name, "Caption")
			oc.add_theme_color_override("font_color", UiTheme.BAD)
			v.add_child(oc)
		# who stands here: in a war the first thing worth knowing about a place
		if sim.civ.on():
			var meh := sim.player_nation()
			if meh == null or sim.military.sees(meh.id, pid):
				for u in sim.military.units_at(pid):
					var card := _civ_unit_card(u, null)
					card.custom_minimum_size = Vector2(250, 0)
					card.mouse_filter = Control.MOUSE_FILTER_IGNORE
					v.add_child(HSeparator.new())
					v.add_child(card)
			_hover_tip.reset_size()
			_hover_tip.visible = true
			_hover_below_windows()
			_place_hover(at_screen)
			return
		var here := {}
		for u in sim.units:
			if int(u["p"]) == pid:
				here[int(u["n"])] = int(here.get(int(u["n"]), 0)) + 1
		for un in here:
			var who := sim.nation(int(un))
			if who == null:
				continue
			var row := _hbox(4)
			var ic := TextureRect.new()
			ic.texture = UiIcons.tex("army", 14, UiTheme.IVORY)
			ic.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
			row.add_child(ic)
			var ul := UiTheme.label("%s 부대 %d" % [who.name, int(here[un])], "Caption")
			if int(un) == sim.player:
				ul.add_theme_color_override("font_color", UiTheme.GOOD)
			elif sim.player > 0 and sim.diplomacy.at_war_with(sim.player, int(un)):
				ul.add_theme_color_override("font_color", UiTheme.BAD)
			row.add_child(ul)
			v.add_child(row)
		_hover_tip.reset_size()
	_hover_tip.visible = true
	_hover_below_windows()
	_place_hover(at_screen)


## The place card is a note on the map: it goes under every panel, card and
## dialog (they are all later children of the root), never over their words.
func _hover_below_windows() -> void:
	if _hover_tip.get_index() != 0:
		root.move_child(_hover_tip, 0)


func _place_hover(at_screen: Vector2) -> void:
	var vp := root.get_viewport_rect().size
	var cur := at_screen if at_screen.x >= 0 else root.get_local_mouse_position()
	var at := cur + Vector2(18, 20)
	var sz := _hover_tip.get_combined_minimum_size()
	# near the right or bottom edge the card goes to the other side of the
	# cursor rather than sliding under it
	if at.x + sz.x > vp.x - 6:
		at.x = maxf(cur.x - sz.x - 12, 6)
	if at.y + sz.y > vp.y - 6:
		at.y = maxf(cur.y - sz.y - 12, 6)
	_hover_tip.position = at


# ================================================================== attack preview

var _cpv: PanelContainer


class HpBar extends Control:
	var now := 100.0
	var after := 100.0
	var full := 100.0

	func _init() -> void:
		custom_minimum_size = Vector2(120, 9)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var w := size.x
		var h := size.y
		draw_rect(Rect2(0, 0, w, h), Color(0.04, 0.03, 0.02))
		var a := clampf(after / full, 0.0, 1.0)
		var n := clampf(now / full, 0.0, 1.0)
		var c := UiTheme.GOOD if a >= 0.66 else (Color("e0b14a") if a >= 0.33 else UiTheme.BAD)
		draw_rect(Rect2(0, 0, w * n, h), Color(UiTheme.BAD, 0.45))
		draw_rect(Rect2(0, 0, w * a, h), c)
		draw_rect(Rect2(0, 0, w, h), UiTheme.GILT_DARK, false, 1.0)


func hide_combat_preview() -> void:
	if _cpv != null and is_instance_valid(_cpv):
		_cpv.visible = false


## What an attack will do, before it is made: both strengths, the expected
## wounds on each side, the outcome in words, and every reason in green or red.
func show_combat_preview(u: Dictionary, p: Dictionary, at_screen := Vector2(-1, -1)) -> void:
	if _cpv == null or not is_instance_valid(_cpv):
		_cpv = PanelContainer.new()
		_cpv.add_theme_stylebox_override("panel", UiFrames.panel(false, false, 0.96))
		_cpv.mouse_filter = Control.MOUSE_FILTER_IGNORE
		root.add_child(_cpv)
	var key := "%d:%d:%s:%d" % [int(u["id"]), int(p["pid"]), str(p["to_def"]), sim.turn]
	if String(_cpv.get_meta("key", "")) != key:
		_cpv.set_meta("key", key)
		_clear(_cpv)
		_cpv.add_child(_combat_card(u, p))
		_cpv.reset_size()
	_cpv.visible = true
	var vp := root.get_viewport_rect().size
	var at := (at_screen if at_screen.x >= 0 else root.get_local_mouse_position()) + Vector2(22, 18)
	var sz := _cpv.get_combined_minimum_size()
	at.x = minf(at.x, vp.x - sz.x - 6)
	at.y = minf(at.y, vp.y - sz.y - 6)
	_cpv.position = at


func _combat_card(u: Dictionary, p: Dictionary) -> VBoxContainer:
	var v := _vbox(6)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var me := sim.nation(int(u["n"]))
	var foe := sim.nation(int(p.get("foe_nation", 0)))
	var uname := String(sim.military.unit_def(u)["name"])
	var kind := String(p["kind"])
	var verb: String = {"ranged": "원거리 공격", "melee": "근접 공격", "city": "성 공격", "capture": "입성"}.get(kind, "공격")
	var head := UiTheme.label("%s: %s → %s" % [verb, uname, p["name"]])
	head.add_theme_font_override("font", UiTheme.bold)
	head.add_theme_font_size_override("font_size", UiTheme.SIZE_LEAD)
	head.add_theme_color_override("font_color", UiTheme.IVORY)
	v.add_child(head)
	if kind == "capture":
		var c := UiTheme.label("성벽이 무너졌습니다. 들어가면 이 도시를 차지합니다.", "Caption", true)
		c.custom_minimum_size.x = 300
		v.add_child(c)
		return v
	# outcome in words
	var oc := String(p["outcome"])
	var words := {"kill": ["적 부대를 쓰러뜨립니다", UiTheme.GOOD], "breach": ["성벽이 무너집니다", UiTheme.GOOD],
		"win": ["유리합니다", UiTheme.GOOD], "even": ["비슷하게 다칩니다", UiTheme.IVORY],
		"lose": ["불리합니다", UiTheme.BAD], "die": ["우리 부대가 쓰러집니다", UiTheme.BAD]}
	var wv: Array = words.get(oc, ["", UiTheme.IVORY])
	var ol := UiTheme.label(("▲ " if wv[1] == UiTheme.GOOD else ("▼ " if wv[1] == UiTheme.BAD else "")) + String(wv[0]))
	ol.add_theme_font_override("font", UiTheme.display)
	ol.add_theme_font_size_override("font_size", UiTheme.SIZE_HEADING)
	ol.add_theme_color_override("font_color", wv[1])
	v.add_child(ol)
	# two sides
	var cols := _hbox(18)
	var a_str := int(p["a_str"])
	var d_str := int(p["d_str"])
	var sides := [
		[me.name if me else "", uname, a_str, d_str, float(p["att_hp"]), float(p["att_hp"]) - float(p["to_att"]), 100.0, p["a_mods"], kind == "ranged"],
		[foe.name if foe else "", ("%s %s" % [foe.name, p["name"]]) if foe and not bool(p.get("city", false)) else String(p["name"]), d_str, a_str, float(p["hp"]), float(p["hp"]) - float(p["to_def"]), float(p["max"]), p["d_mods"], false],
	]
	for i in 2:
		var sd: Array = sides[i]
		var col := _vbox(3)
		col.custom_minimum_size.x = 170
		var who := UiTheme.label("%s %s" % [sd[0], sd[1]] if i == 0 else String(sd[1]), "Caption")
		col.add_child(who)
		var st := UiTheme.label("힘 %d" % int(sd[2]))
		st.add_theme_font_override("font", UiTheme.display)
		st.add_theme_font_size_override("font_size", UiTheme.SIZE_DISPLAY)
		var stronger := int(sd[2]) > int(sd[3])
		var weaker := int(sd[2]) < int(sd[3])
		if i == 1:
			# their strength: more is bad news for us
			var t := stronger
			stronger = weaker
			weaker = t
		st.add_theme_color_override("font_color", UiTheme.GOOD if stronger else (UiTheme.BAD if weaker else UiTheme.IVORY))
		col.add_child(st)
		var bar := HpBar.new()
		bar.now = float(sd[4])
		bar.after = maxf(0.0, float(sd[5]))
		bar.full = float(sd[6])
		col.add_child(bar)
		var lost := float(sd[4]) - maxf(0.0, float(sd[5]))
		var hl := UiTheme.label("체력 %d → %d" % [int(sd[4]), int(maxf(0.0, float(sd[5])))] if not bool(sd[8]) else "반격을 받지 않음", "Caption")
		var bad_for_us := i == 0
		if lost > 0.5:
			hl.add_theme_color_override("font_color", UiTheme.BAD if bad_for_us else UiTheme.GOOD)
		elif bool(sd[8]):
			hl.add_theme_color_override("font_color", UiTheme.GOOD)
		col.add_child(hl)
		var mods: Array = sd[7]
		for mi in mods.size():
			var m: Array = mods[mi]
			var val := int(m[1])
			var first := mi == 0
			var line := UiTheme.label(("%s %d" % [m[0], val]) if first else ("%s %s%d" % [m[0], "+" if val > 0 else "−", absi(val)]), "Caption")
			if not first:
				# for our side more is good; for theirs more is bad for us
				var good := (val > 0) == (i == 0)
				line.add_theme_color_override("font_color", UiTheme.GOOD if good else UiTheme.BAD)
				line.text = ("▲ " if good else "▼ ") + line.text
			else:
				line.add_theme_color_override("font_color", UiTheme.IVORY_DIM)
			col.add_child(line)
		cols.add_child(col)
	v.add_child(cols)
	var hint := UiTheme.label("오른쪽 클릭으로 공격합니다. 숫자는 예상이며 조금씩 달라집니다.", "Caption")
	hint.add_theme_color_override("font_color", UiTheme.IVORY_DIM)
	v.add_child(hint)
	return v


func bind(s: Simulation) -> void:
	sim = s
	sim.notified.connect(_on_notified)
	sim.legacy.game_ended.connect(show_epilogue)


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


## A figure where more is worse (0..100): icon, name, a thin bar and the number,
## all quiet until the figure passes `warn`, then red.
func _worse_meter(icon: String, title: String, value: float, warn: float, tip: String) -> HBoxContainer:
	var h := _hbox(6)
	h.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.tooltip_text = tip
	h.mouse_filter = Control.MOUSE_FILTER_PASS
	var hot := value >= warn
	h.add_child(UiTheme.icon_rect(icon, 20))
	var l := UiTheme.label(title, "Caption")
	l.add_theme_color_override("font_color", UiTheme.IVORY_DIM)
	h.add_child(l)
	var b := _bar(value, "", UiTheme.BAD.darkened(0.25) if hot else UiTheme.GILT_DARK)
	b.custom_minimum_size = Vector2(40, 8)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.tooltip_text = tip
	h.add_child(b)
	var num := UiTheme.label(str(int(value)), "Caption")
	num.add_theme_font_override("font", UiTheme.bold)
	num.add_theme_color_override("font_color", UiTheme.BAD if hot else UiTheme.IVORY)
	h.add_child(num)
	return h


func _bar(value: float, text: String, col: Color) -> ProgressBar:
	var p := ProgressBar.new()
	p.max_value = 100.0
	p.value = value
	p.show_percentage = false
	p.custom_minimum_size = Vector2(0, 18)
	var fill := StyleBoxFlat.new()
	# a deeper shade than the pure good/bad colour, so the ivory words on it read
	fill.bg_color = col.darkened(0.38)
	fill.border_width_bottom = 2
	fill.border_color = col
	p.add_theme_stylebox_override("fill", fill)
	var l := UiTheme.label(text, "Caption")
	l.set_anchors_preset(Control.PRESET_FULL_RECT)
	l.offset_left = 6
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.add_theme_color_override("font_color", UiTheme.IVORY)
	# the text runs over both the fill and the empty track, so it carries a
	# dark rim to read the same on either
	l.add_theme_color_override("font_outline_color", Color(0.06, 0.04, 0.02, 0.95))
	l.add_theme_constant_override("outline_size", 4)
	p.add_child(l)
	return p


## A line of small text whose signed figures read green or red, as in tooltips.
func _rich_line(text: String, size := UiTheme.SIZE_SMALL) -> RichTextLabel:
	var r := RichTextLabel.new()
	r.bbcode_enabled = true
	r.fit_content = true
	r.scroll_active = false
	r.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	r.mouse_filter = Control.MOUSE_FILTER_PASS
	r.add_theme_color_override("default_color", UiTheme.IVORY_DIM)
	if UiTheme.regular != null:
		r.add_theme_font_override("normal_font", UiTheme.regular)
	if UiTheme.bold != null:
		r.add_theme_font_override("bold_font", UiTheme.bold)
	r.add_theme_font_size_override("normal_font_size", size)
	r.add_theme_font_size_override("bold_font_size", size)
	r.text = RichTip.colorize(text, false)
	return r


func _btn(text: String, reason: String, cb: Callable, variation := "") -> Button:
	var b := UiTheme.button(text, variation)
	b.focus_mode = Control.FOCUS_ALL
	if reason != "":
		b.disabled = true
		b.tooltip_text = reason
	b.pressed.connect(cb)
	return b


func _ibtn(icon: String, text: String, reason: String, cb: Callable, variation := "") -> Button:
	var b := _btn(text, reason, cb, variation)
	b.icon = UiIcons.tex(icon, 22, UiTheme.cat(icon))
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	return b


## A city taken or lost: a big line across the upper map that swells in and
## fades, gold for ours, red for theirs. Never blocks a click.
var _triumph_band: Control = null


func triumph(title: String, sub: String, good: bool) -> void:
	if _hud == null:
		return
	# two cities falling in one turn printed one band over the other: the newer
	# headline takes the place of the older one
	if _triumph_band != null and is_instance_valid(_triumph_band):
		_triumph_band.queue_free()
	if has_dialog():
		return              # a scroll is open: the band would sit behind it; the news line keeps it
	var accent := UiTheme.GILT if good else UiTheme.BAD
	var band := PanelContainer.new()
	band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.04, 0.02, 0.78)
	sb.border_color = accent
	sb.border_width_top = 2
	sb.border_width_bottom = 2
	sb.content_margin_left = 40
	sb.content_margin_right = 40
	sb.content_margin_top = 10
	sb.content_margin_bottom = 12
	sb.shadow_color = Color(0, 0, 0, 0.45)
	sb.shadow_size = 14
	band.add_theme_stylebox_override("panel", sb)
	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 0)
	band.add_child(box)
	var t := UiTheme.label(title, "Display")
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.add_theme_font_size_override("font_size", 52)
	t.add_theme_color_override("font_color", accent.lightened(0.2))
	t.add_theme_color_override("font_outline_color", Color(0.03, 0.02, 0.01))
	t.add_theme_constant_override("outline_size", 10)
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(t)
	var u := UiTheme.label(sub, "Lead")
	u.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	u.add_theme_color_override("font_color", UiTheme.IVORY)
	u.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(u)
	var half := 460.0
	if _nation_panel != null and _nation_panel.visible:
		# an open ledger sits under the middle of the screen: the band moves to the
		# free map on its right and wraps its second line, so neither hides the other
		var left := float(MENU_W + 6 + LEDGER_W + 24)
		var right := _hud.size.x - 84.0
		half = maxf(220.0, (right - left) * 0.5)
		u.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		u.custom_minimum_size.x = half * 2.0 - 80.0
		_place(band, Control.PRESET_TOP_LEFT, int(left), TOP_H + 80, int(left + half * 2.0), TOP_H + 200)
	else:
		_place(band, Control.PRESET_CENTER_TOP, -460, TOP_H + 80, 460, TOP_H + 200)
	band.set_meta("ui_name", "띠")
	_hud.add_child(band)
	_triumph_band = band
	band.pivot_offset = Vector2(half, 60)
	band.modulate.a = 0.0
	band.scale = Vector2(0.88, 0.88)
	var tw := band.create_tween()
	tw.set_parallel(true)
	tw.tween_property(band, "modulate:a", 1.0, 0.25)
	tw.tween_property(band, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.set_parallel(false)
	tw.tween_interval(2.1)
	tw.tween_property(band, "modulate:a", 0.0, 0.7)
	tw.tween_callback(band.queue_free)


## While the other realms take their turn (half a second, more late on) the
## screen would freeze with no sign of life: a small plaque says what is going on.
var _thinking: PanelContainer = null


func thinking(on: bool) -> void:
	if _hud == null:
		return
	if not on:
		if _thinking != null:
			_thinking.visible = false
		return
	if _thinking == null:
		_thinking = PanelContainer.new()
		_thinking.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.06, 0.04, 0.02, 0.85)
		sb.border_color = UiTheme.GILT.darkened(0.2)
		sb.set_border_width_all(1)
		sb.set_corner_radius_all(14)
		sb.content_margin_left = 18
		sb.content_margin_right = 18
		sb.content_margin_top = 5
		sb.content_margin_bottom = 6
		_thinking.add_theme_stylebox_override("panel", sb)
		var l := UiTheme.label("다른 나라들이 움직이고 있습니다…", "Lead")
		l.add_theme_color_override("font_color", UiTheme.IVORY)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_thinking.add_child(l)
		_place(_thinking, Control.PRESET_CENTER_TOP, -170, TOP_H + 112, 170, TOP_H + 146)
		_hud.add_child(_thinking)
	_thinking.visible = true


func build_pick() -> BuildPicker:
	if build_picker == null:
		build_picker = BuildPicker.new(self)
	return build_picker


func settle_pick() -> SettlePicker:
	if settle_picker == null:
		settle_picker = SettlePicker.new(self)
	return settle_picker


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

func show_menu(has_quicksave: bool, save_line := "") -> void:
	_hide_all()
	_menu = Control.new()
	_menu.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(_menu)
	root.move_child(_menu, 0)
	# the old world drifts by under a dark vignette, as if seen by lamplight
	var vig := TextureRect.new()
	var g := Gradient.new()
	g.set_color(0, Color("140d07", 0.0))
	g.set_color(1, Color("140d07", 0.9))
	g.set_offset(0, 0.25)
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5)
	gt.fill_to = Vector2(1.05, 1.05)
	gt.width = 256
	gt.height = 256
	vig.texture = gt
	vig.stretch_mode = TextureRect.STRETCH_SCALE
	vig.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	vig.set_anchors_preset(Control.PRESET_FULL_RECT)
	vig.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_menu.add_child(vig)
	var sepia := ColorRect.new()
	sepia.color = Color(0.35, 0.22, 0.08, 0.18)
	sepia.set_anchors_preset(Control.PRESET_FULL_RECT)
	sepia.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_menu.add_child(sepia)

	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", UiFrames.scroll())
	card.custom_minimum_size = Vector2(500, 0)
	_place(card, Control.PRESET_CENTER, 0, 0, 0, 0)
	card.grow_horizontal = Control.GROW_DIRECTION_BOTH
	card.grow_vertical = Control.GROW_DIRECTION_BOTH
	_menu.add_child(card)
	var v := _vbox(8)
	card.add_child(v)
	var seal := TextureRect.new()
	seal.texture = UiFrames.blossom(104)
	seal.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	seal.custom_minimum_size = Vector2(0, 104)
	seal.pivot_offset = Vector2(250, 52)
	v.add_child(seal)
	var title := Wordmark.new()
	title.text_size = 72
	title.ink = UiFrames.INK
	v.add_child(title)
	var sub := Label.new()
	sub.text = "블뤼테. 역사가 갈라지는 자리에서 나라를 이끕니다."
	sub.add_theme_font_size_override("font_size", 17)
	sub.add_theme_color_override("font_color", UiFrames.INK_SOFT)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(sub)
	var ed := Label.new()
	ed.text = Edition.NAME
	ed.add_theme_font_size_override("font_size", 15)
	ed.add_theme_color_override("font_color", UiTheme.GILT_DARK)
	ed.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ed.set_meta("ui_name", "판 이름")
	v.add_child(ed)
	var rule := ColorRect.new()
	rule.color = Color(UiFrames.INK, 0.35)
	rule.custom_minimum_size = Vector2(0, 1)
	v.add_child(rule)
	# with a game in progress, carrying on is the first thing offered
	if has_quicksave:
		_menu_entry(v, "이어 하기", save_line if save_line != "" else "가장 최근 저장을 엽니다.", func(): load_requested.emit(), "PrimaryButton")
	_menu_entry(v, "새 게임: 고대에서 시작", "기원전 200년, 65개 나라. 군대를 직접 움직이고 땅을 개척합니다.",
		func(): start_requested.emit("res://data/scenarios/ancient.json"), "" if has_quicksave else "PrimaryButton")
	_menu_entry(v, "튜토리얼", "처음이라면 여기부터. 작은 나라로 15분 동안 하나씩 해 봅니다.",
		func(): start_requested.emit(Tutorial.SCENARIO))
	# the modern start stays in the code but is off the menu: this build is about antiquity
	var row := _hbox(10)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	for it in [["설정", func(): dialog("설정", "", [["닫기", func(): pass]], -1.0, UiTheme.GILT, _sound_panel())],
			["만든 이", func(): show_credits()], ["끝내기", func(): get_tree().quit()]]:
		var sb := UiTheme.button(String(it[0]))
		sb.custom_minimum_size = Vector2(130, 34)
		_plate_button(sb, 3.0)
		sb.pressed.connect(it[1])
		row.add_child(sb)
	v.add_child(row)
	# the build number, small in the corner, for anyone reporting a problem
	var ver := UiTheme.label(Edition.build_line(), "Caption")
	ver.add_theme_color_override("font_color", Color(UiTheme.IVORY_DIM, 0.55))
	_place(ver, Control.PRESET_BOTTOM_RIGHT, -220, -30, -14, -8)
	ver.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_menu.add_child(ver)
	# the one moment of motion: the seal turns once into place as the page opens
	seal.rotation = -0.6
	seal.modulate.a = 0.0
	var tw := seal.create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(seal, "rotation", 0.0, 0.9)
	tw.tween_property(seal, "modulate:a", 1.0, 0.6)


func _menu_entry(parent: Control, text: String, caption: String, cb: Callable, variation := "") -> Button:
	var b := UiTheme.button(text, variation)
	b.custom_minimum_size = Vector2(0, 42)
	if variation == "":
		_plate_button(b, 3.0)
	b.pressed.connect(cb)
	parent.add_child(b)
	var c := UiTheme.label(caption, "Caption", true)
	c.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	c.add_theme_color_override("font_color", UiFrames.INK_SOFT)
	parent.add_child(c)
	return b


func _hide_all() -> void:
	for c in [_menu, _pick, _hud]:
		if c != null and is_instance_valid(c):
			c.queue_free()
	_menu = null
	_pick = null
	_hud = null
	# a moment belongs to the game it happened in
	_moment_pick = {}
	if _moment_view != null and is_instance_valid(_moment_view):
		_moment_view.queue_free()
	_moment_view = null
	_moment_turn = -1
	_world_moment_turn = -99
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
	var t := UiTheme.label("민족을 고르고, 그 민족의 나라를 고르세요", "Heading")
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.set_meta("ui_name", "고르기 제목")
	hv.add_child(t)
	var c := UiTheme.label("오른쪽에서 민족을 고르면 그 민족의 나라들이 지도에 나옵니다.", "Caption", true)
	c.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hv.add_child(c)

	var card := UiTheme.placard()
	_place(card, Control.PRESET_TOP_RIGHT, -380, 110, -14, 110)
	card.custom_minimum_size = Vector2(366, 0)
	_pick.add_child(card)
	_pick_card = _vbox(8)
	card.add_child(_pick_card)
	_mode_bar(_pick)
	_pick_pins = Control.new()
	_pick_pins.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pick_pins.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pick.add_child(_pick_pins)
	_pick.move_child(_pick_pins, 0)
	_pick_pins.draw.connect(func():
		for st in _pick_pins.get_meta("stems", []):
			_pick_pins.draw_line(st[0], st[1], Color(UiTheme.GILT, 0.85), 2.0, true)
			_pick_pins.draw_circle(st[1], 4.0, UiTheme.GILT))
	_pick_make_pins()
	refresh_pick()


## Plates for the suggested starts, or, once a people is chosen, for its nations.
func _pick_make_pins() -> void:
	if _pick_pins == null or not is_instance_valid(_pick_pins):
		return
	for ch in _pick_pins.get_children():
		_pick_pins.remove_child(ch)
		ch.queue_free()
	var starts: Array = PICK_STARTS
	if pick_eth != "" and sim.ethnicity.has_data():
		starts = []
		for nid in sim.ethnicity.playable(pick_eth):
			var en := sim.nation(int(nid))
			var rel := _eth_rel_of(pick_eth, en)
			starts.append([en.tag, sim.ethnicity.rel_name(rel)])
	for st in starts:
		var sn := sim.nation_by_tag(String(st[0]))
		if sn == null or not sn.is_alive() or sn.capital <= 0:
			continue
		var pin := Button.new()
		pin.text = sn.name
		pin.icon = UiIcons.arms(sn.tag, sn.color, 18)
		pin.focus_mode = Control.FOCUS_NONE
		pin.add_theme_font_override("font", UiTheme.bold)
		pin.add_theme_font_size_override("font_size", 14)
		pin.add_theme_color_override("font_color", UiTheme.IVORY)
		pin.add_theme_color_override("font_hover_color", UiTheme.GILT)
		for st_name in ["normal", "hover", "pressed"]:
			var sb := UiFrames.panel(false, false, 0.9 if st_name == "normal" else 1.0)
			pin.add_theme_stylebox_override(st_name, sb)
		pin.tooltip_text = String(st[1])
		pin.set_meta("pid", sn.capital)
		var cap := sn.capital
		pin.pressed.connect(func(): province_requested.emit(cap))
		_pick_pins.add_child(pin)


## Plates over the capitals of the suggested starts while choosing, so Egypt and
## Macedon can be found by name even where the map has no room to write it.
var _pick_pins: Control


func _process(_delta: float) -> void:
	_tick_fps(_delta)
	_live_t += _delta
	if _live_t >= 0.15:
		_live_t = 0.0
		recheck_costs()
	var _pt := Prof.t()
	_process_body(_delta)
	Prof.add("ui process", _pt)


func _process_body(_delta: float) -> void:
	if _pick_pins == null or not is_instance_valid(_pick_pins) or _map_data == null:
		return
	_pick_pins.visible = not has_dialog()
	var xf := root.get_viewport().get_canvas_transform()
	var vp := root.get_viewport_rect().size
	var pins := _pick_pins.get_children()
	var at := {}
	for pin in pins:
		at[pin] = xf * Vector2(_map_data.get_province(int(pin.get_meta("pid")))["center"])
	# lowest capital first, each plate above its city; a plate that would sit on
	# another climbs over it, and a thin stem keeps it tied to its capital
	pins.sort_custom(func(a, b): return at[a].y > at[b].y)
	var taken: Array = []
	var stems: Array = []
	for pin in pins:
		var c: Vector2 = at[pin]
		var sz: Vector2 = (pin as Control).get_combined_minimum_size()
		var r := Rect2(c - Vector2(sz.x * 0.5, sz.y + 30.0), sz)
		for _i in 6:
			var hit := false
			for t in taken:
				if r.grow(3).intersects(t):
					r.position.y = (t as Rect2).position.y - sz.y - 6.0
					hit = true
			if not hit:
				break
		taken.append(r)
		(pin as Control).size = sz
		(pin as Control).position = r.position
		var on := Rect2(Vector2.ZERO, vp).grow(-20).has_point(c)
		(pin as Control).visible = on
		if on:
			stems.append([Vector2(r.get_center().x, r.end.y), c])
	_pick_pins.set_meta("stems", stems)
	_pick_pins.queue_redraw()


## Starts offered to someone who has never played: tag, what the game is like there.
const PICK_STARTS := [["ROM", "공화정의 정치 싸움, 지중해 정복"],
	["MAC", "로마 곁에서 그리스를 다시 하나로"],
	["PTO", "나일의 부와 왕조 다툼"], ["GJS", "한과 흉노 사이에서 버티기"],
	["AET", "땅 한 곳에서 연맹 만들기"]]


func refresh_pick() -> void:
	if _pick_card == null or not is_instance_valid(_pick_card):
		return
	_clear(_pick_card)
	var n := sim.nation(pick_nation)
	if n == null and sim.ethnicity.has_data():
		if pick_eth == "":
			_people_list(_pick_card)
		else:
			_people_card(_pick_card, pick_eth)
	elif n == null:
		_pick_card.add_child(UiTheme.label("처음이라면 이 나라들로", "Lead", true))
		for st in PICK_STARTS:
			var sn := sim.nation_by_tag(String(st[0]))
			if sn == null or not sn.is_alive():
				continue
			var dif := _difficulty(sn)
			var b := _btn("%s\n%s" % [sn.name, String(st[1])], "", func(): province_requested.emit(sn.capital))
			b.custom_minimum_size = Vector2(0, 50)
			b.add_theme_font_size_override("font_size", 14)
			b.alignment = HORIZONTAL_ALIGNMENT_LEFT
			b.icon = UiIcons.arms(sn.tag, sn.color, 26)
			b.expand_icon = false
			b.tooltip_text = "나라 난이도: %s. %s" % [dif[0], dif[2]]
			var tag_lbl := Label.new()
			tag_lbl.text = String(dif[0])
			tag_lbl.add_theme_color_override("font_color", dif[1])
			tag_lbl.add_theme_font_size_override("font_size", 13)
			tag_lbl.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
			tag_lbl.offset_left = -110   # "아주 어려움" is six syllables
			tag_lbl.offset_right = -10
			tag_lbl.offset_top = 5
			tag_lbl.offset_bottom = 24
			tag_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			tag_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			b.add_child(tag_lbl)
			_pick_card.add_child(b)
		_pick_card.add_child(UiTheme.label("아니면 지도에서 아무 나라나 누르세요. 큰 나라는 버티기 쉽지만 내전 위험이 크고, 작은 나라는 이웃의 눈치를 보며 자랍니다.", "Caption", true))
	else:
		_nation_summary(_pick_card, n)
		_pick_people_line(_pick_card, n)
		_difficulty_row(_pick_card)
		var start := _btn("%s 시작" % Simulation.jo(n.name, "로"), "", func(): nation_chosen.emit(n.id), "PrimaryButton")
		start.custom_minimum_size = Vector2(0, 44)
		_pick_card.add_child(start)
		# the other suggested starts stay one press away (Gojoseon is off screen
		# while the camera sits on the Mediterranean)
		var others := _hbox(6)
		var cap_l := UiTheme.label("같은 민족" if pick_eth != "" else "다른 추천", "Caption")
		cap_l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		others.add_child(cap_l)
		var other_starts: Array = PICK_STARTS
		if pick_eth != "":
			other_starts = []
			for oid in sim.ethnicity.playable(pick_eth):
				var on := sim.nation(int(oid))
				other_starts.append([on.tag, sim.ethnicity.rel_name(_eth_rel_of(pick_eth, on))])
		for st in other_starts:
			var sn := sim.nation_by_tag(String(st[0]))
			if sn == null or not sn.is_alive() or sn.id == n.id:
				continue
			var ob := UiTheme.button("")
			ob.icon = UiIcons.arms(sn.tag, sn.color, 24)
			ob.custom_minimum_size = Vector2(40, 34)
			ob.focus_mode = Control.FOCUS_NONE
			ob.tooltip_text = "%s: %s" % [sn.name, String(st[1])]
			var cp := sn.capital
			ob.pressed.connect(func(): province_requested.emit(cp))
			others.add_child(ob)
		_pick_card.add_child(others)
	_pick_card.add_child(HSeparator.new())
	if n != null and sim.ethnicity.has_data():
		var back := _btn("%s 소개로" % sim.ethnicity.eth_name(pick_eth) if pick_eth != "" else "민족 고르기로", "", func():
			pick_reset.emit())
		back.set_meta("ui_name", "민족으로 돌아가기")
		_pick_card.add_child(back)
	elif pick_eth != "":
		_pick_card.add_child(_btn("다른 민족 고르기", "", func():
			pick_eth = ""
			_pick_make_pins()
			refresh_pick()))
	_pick_card.add_child(_btn("나라 없이 지켜보기", "", func(): nation_chosen.emit(0)))
	_pick_card.add_child(_btn("처음 화면으로", "", func(): menu_requested.emit()))
	var card := _pick_card.get_parent() as Control
	card.set_deferred("size", Vector2(366, 0))


# ------------------------------------------------------------------ peoples (민족) on the start page

const PEOPLE_REGIONS := [["east_asia", "동아시아"], ["steppe", "초원"], ["middle_east", "서아시아와 아라비아"],
	["mediterranean", "지중해"], ["european_tribal", "유럽"], ["african", "아프리카"],
	["south_asia", "남아시아"], ["american", "아메리카"]]
const PEOPLE_DIFF := [["", Color.WHITE], ["쉬움", UiTheme.GOOD], ["보통", UiTheme.GILT], ["어려움", UiTheme.BAD]]


## How a nation is tied to a people ("core", "dynasty", "kin", "regime"; "split" for one born in play).
func _eth_rel_of(eth_id: String, n: NationRegistry.Nation) -> String:
	if n == null:
		return ""
	for r in sim.ethnicity.peoples_of_tag(n.tag):
		if String(r["id"]) == eth_id:
			return String(r["rel"])
	return "split" if sim.ethnicity.of_nation(n.id) == eth_id else ""


## The people the player starts as when they take this nation: the one they chose
## if the nation belongs to it, else the nation's own.
func chosen_people(nid: int) -> String:
	if nid <= 0:
		return ""
	var n := sim.nation(nid)
	if pick_eth != "" and _eth_rel_of(pick_eth, n) != "":
		return pick_eth
	return sim.ethnicity.of_nation(nid)


func _people_list(parent: VBoxContainer) -> void:
	parent.add_child(UiTheme.label("먼저 민족을 고르세요", "Lead", true))
	var cap := UiTheme.label("한 민족의 긴 역사를 이끕니다. 나라가 무너져도 같은 민족의 다른 나라로 이어 갈 수 있습니다.", "Caption", true)
	parent.add_child(cap)
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var vh := get_viewport().get_visible_rect().size.y if get_viewport() != null else 900.0
	sc.custom_minimum_size = Vector2(0, clampf(vh - 480.0, 200.0, 560.0))
	sc.set_meta("ui_name", "민족 목록")
	parent.add_child(sc)
	var box := _vbox(4)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(box)
	var shown := {}
	for reg in PEOPLE_REGIONS:
		var items: Array = []
		for x in sim.ethnicity.list:
			var cul: Array = x.get("culture", [])
			if not cul.is_empty() and String(cul[0]) == String(reg[0]) and not shown.has(x["id"]):
				items.append(x)
		if items.is_empty():
			continue
		var h := UiTheme.label(String(reg[1]), "Caption")
		h.add_theme_color_override("font_color", UiTheme.GILT)
		box.add_child(h)
		for x in items:
			shown[x["id"]] = true
			box.add_child(_people_button(x))


func _people_button(x: Dictionary) -> Button:
	var id := String(x["id"])
	var alive := sim.ethnicity.playable(id).size()
	var b := _btn("%s\n%s" % [String(x["name"]), String(x["homeland"])], "" if alive > 0 else "이 민족의 나라가 지금 지도에 없습니다", func():
		pick_eth = id
		_pick_make_pins()
		refresh_pick()
		var first := sim.ethnicity.playable(id)
		if not first.is_empty():
			look_requested.emit(sim.nation(int(first[0])).capital))
	b.custom_minimum_size = Vector2(0, 48)
	b.add_theme_font_size_override("font_size", 14)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.clip_text = true
	b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	b.tooltip_text = String(x.get("background", ""))
	b.set_meta("people", id)
	var first_n := sim.ethnicity.playable(id)
	if not first_n.is_empty():
		var fn := sim.nation(int(first_n[0]))
		b.icon = UiIcons.arms(fn.tag, fn.color, 26)
		b.expand_icon = false
	var d := clampi(int(x.get("difficulty", 2)), 1, 3)
	var tag_lbl := Label.new()
	tag_lbl.text = String(PEOPLE_DIFF[d][0])
	tag_lbl.add_theme_color_override("font_color", PEOPLE_DIFF[d][1])
	tag_lbl.add_theme_font_size_override("font_size", 13)
	tag_lbl.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	tag_lbl.offset_left = -70
	tag_lbl.offset_right = -10
	tag_lbl.offset_top = 5
	tag_lbl.offset_bottom = 24
	tag_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	tag_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(tag_lbl)
	return b


func _people_card(parent: VBoxContainer, id: String) -> void:
	var x := sim.ethnicity.get_eth(id)
	var title := UiTheme.label(String(x.get("name", "")), "Heading")
	title.set_meta("ui_name", "민족 이름")
	parent.add_child(title)
	var d := clampi(int(x.get("difficulty", 2)), 1, 3)
	var sub := UiTheme.label("%s  난이도 %s" % [String(x.get("name_en", "")), String(PEOPLE_DIFF[d][0])], "Caption")
	parent.add_child(sub)
	# the rest scrolls, so a people with ten nations still fits a 720-high window
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var vh := get_viewport().get_visible_rect().size.y if get_viewport() != null else 900.0
	sc.custom_minimum_size = Vector2(0, clampf(vh - 470.0, 200.0, 620.0))
	sc.set_meta("ui_name", "민족 소개")
	parent.add_child(sc)
	parent = _vbox(6)
	parent.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(parent)
	parent.add_child(UiTheme.label(String(x.get("background", "")), "", true))
	var home := UiTheme.label("사는 곳: %s" % String(x.get("homeland", "")), "Caption", true)
	parent.add_child(home)
	var tr: Array = []
	for t in x.get("traits", []):
		tr.append("• " + String(t))
	if not tr.is_empty():
		parent.add_child(UiTheme.label("\n".join(tr), "Caption", true))
	parent.add_child(HSeparator.new())
	parent.add_child(UiTheme.label("이 민족의 나라", "Lead"))
	var list := sim.ethnicity.playable(id)
	if list.is_empty():
		parent.add_child(UiTheme.label("지금 지도에 이 민족의 나라가 없습니다.", "Caption", true))
	for nid in list:
		var n := sim.nation(int(nid))
		var rel := _eth_rel_of(id, n)
		var note := ""
		for r in x.get("nations", []):
			if String(r["tag"]) == n.tag:
				note = String(r.get("note", ""))
		var rel_txt := "갈라져 나온 나라" if rel == "split" else sim.ethnicity.rel_name(rel)
		var cap := n.capital
		var nb := _btn("%s\n%s%s" % [n.name, rel_txt, (": " + note) if note != "" else ""], "", func(): province_requested.emit(cap))
		nb.custom_minimum_size = Vector2(0, 48)
		nb.add_theme_font_size_override("font_size", 14)
		nb.alignment = HORIZONTAL_ALIGNMENT_LEFT
		nb.clip_text = true
		nb.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		nb.tooltip_text = note
		nb.icon = UiIcons.arms(n.tag, n.color, 26)
		nb.expand_icon = false
		nb.set_meta("nation", n.id)
		parent.add_child(nb)
	var later: Array = x.get("later", [])
	if not later.is_empty():
		var lt: Array = []
		for l in later:
			var y := int(l.get("year", 0))
			lt.append("%s (%s %d년 무렵): %s" % [String(l["name"]), "기원전" if y < 0 else "", absi(y), String(l.get("note", ""))])
		var ll := UiTheme.label("뒤에 나올 나라\n" + "\n".join(lt).replace("( ", "("), "Caption", true)
		parent.add_child(ll)


## On a nation's card while choosing: which people it belongs to, and what starting here means.
func _pick_people_line(parent: VBoxContainer, n: NationRegistry.Nation) -> void:
	if not sim.ethnicity.has_data():
		return
	var own := sim.ethnicity.of_nation(n.id)
	var txt := ""
	if pick_eth != "" and _eth_rel_of(pick_eth, n) != "":
		var rel := _eth_rel_of(pick_eth, n)
		txt = "민족: %s (%s)" % [sim.ethnicity.eth_name(pick_eth), "갈라져 나온 나라" if rel == "split" else sim.ethnicity.rel_name(rel)]
	elif pick_eth != "":
		txt = "이 나라는 %s 민족과 이어져 있지 않습니다. 시작하면 %s 민족으로 이끕니다." % [sim.ethnicity.eth_name(pick_eth), sim.ethnicity.eth_name(own)]
	else:
		txt = "민족: %s" % sim.ethnicity.eth_name(own)
	var l := UiTheme.label(txt, "Caption", true)
	l.set_meta("ui_name", "나라의 민족")
	parent.add_child(l)



## "예맥 80%, 화하 20%": shares biggest first, at most `most`, tiny ones left out.
func _share_text(ranked: Array, name_of: Callable, most: int) -> String:
	var parts: Array = []
	for x in ranked.slice(0, most):
		if float(x[1]) < 0.02:
			continue
		parts.append("%s %d%%" % [name_of.call(String(x[0])), roundi(float(x[1]) * 100.0)])
	return ", ".join(parts)

## The game's difficulty, remembered between games.
var game_difficulty := -1

func difficulty_level() -> int:
	if game_difficulty < 0:
		var c := ConfigFile.new()
		c.load("user://settings.cfg")
		game_difficulty = clampi(int(c.get_value("game", "difficulty", 0)), 0, 2)
	return game_difficulty


func _difficulty_row(parent: Control) -> void:
	parent.add_child(UiTheme.label("게임 난이도", "Lead"))
	var row := _hbox(6)
	var tips := ["우리 나라의 세금, 생산, 장정 +25%, 전투 +10%. 처음 해 보는 분께.",
		"모든 나라가 같은 규칙으로 겨룹니다.",
		"다른 모든 나라의 세금, 장정 +15%, 전투 +10%."]
	for i in 3:
		var b := UiTheme.button(Simulation.DIFFICULTY_NAMES[i])
		b.toggle_mode = true
		b.button_pressed = difficulty_level() == i
		b.custom_minimum_size = Vector2(104, 32)
		b.tooltip_text = tips[i]
		b.focus_mode = Control.FOCUS_NONE
		if difficulty_level() == i:
			b.add_theme_color_override("font_color", UiTheme.GILT.lightened(0.3))
		var lv := i
		b.pressed.connect(func():
			game_difficulty = lv
			var c := ConfigFile.new()
			c.load("user://settings.cfg")
			c.set_value("game", "difficulty", lv)
			c.save("user://settings.cfg")
			refresh_pick())
		row.add_child(b)
	parent.add_child(row)
	var cap := UiTheme.label(tips[difficulty_level()], "Caption", true)
	parent.add_child(cap)


func _nation_summary(parent: Control, n: NationRegistry.Nation) -> void:
	# the ruler and the arms first: choosing a nation is choosing who to be
	var head := _hbox(10)
	var face := TextureRect.new()
	face.texture = _ruler_face(n, 72)
	face.custom_minimum_size = Vector2(72, 86)
	face.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	face.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	face.tooltip_text = "%s %s" % [sim.rulers.title_of(n), sim.rulers.display_name(n)]
	head.add_child(face)
	var hv := _vbox(2)
	hv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var nrow := _hbox(6)
	var arms := TextureRect.new()
	arms.texture = UiIcons.arms(n.tag, n.color, 28)
	arms.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	nrow.add_child(arms)
	var h := UiTheme.label(n.name, "Heading", true)
	h.add_theme_color_override("font_color", n.color.lightened(0.35))
	h.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nrow.add_child(h)
	hv.add_child(nrow)
	hv.add_child(UiTheme.label("%s %s" % [sim.rulers.title_of(n), sim.rulers.display_name(n)], "", true))
	for st in PICK_STARTS:
		if String(st[0]) == n.tag:
			var blurb := UiTheme.label(String(st[1]), "Caption", true)
			blurb.add_theme_color_override("font_color", UiTheme.GILT)
			hv.add_child(blurb)
	head.add_child(hv)
	parent.add_child(head)
	# the facts as a grid of icons, two to a row
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 4)
	var stab := int(n.stability)
	var stab_c := UiTheme.GOOD if stab >= 60 else (UiTheme.BAD if stab < 40 else UiTheme.IVORY)
	var facts := [
		["politics", sim.rules.ideology_name(n.gov), UiTheme.IVORY, "체제"],
		["city", sim.place_name(n.capital), UiTheme.IVORY, "수도"],
		["land", "땅 %d곳" % n.province_count, UiTheme.IVORY, "다스리는 땅"],
		["population", UiText.pop(sim.total_pop(n.id)), UiTheme.IVORY, "인구"],
		["stability", "안정 %d" % stab, stab_c, "안정: 60 이상이면 든든하고 40 아래면 반란이 일어나기 쉽습니다"],
		["diplomacy", "이웃 %d나라" % sim.neighbor_nations(n.id).size(), UiTheme.IVORY, "땅이 맞닿은 나라"],
	]
	for f in facts:
		var row := _hbox(5)
		var ic := TextureRect.new()
		ic.texture = UiIcons.tex(String(f[0]), 16, UiTheme.CAT.get(String(f[0]), UiTheme.GILT))
		ic.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
		row.add_child(ic)
		var fl := UiTheme.label(String(f[1]))
		fl.add_theme_color_override("font_color", f[2])
		row.add_child(fl)
		row.tooltip_text = String(f[3])
		row.mouse_filter = Control.MOUSE_FILTER_PASS
		grid.add_child(row)
	parent.add_child(grid)
	if sim.rules.routes.has(n.tag):
		parent.add_child(UiTheme.label("이 나라만의 노선: %s" % sim.rules.routes[n.tag]["name"], "", true))
	var dif := _difficulty(n)
	var dl := UiTheme.label("나라 난이도: %s. %s" % [dif[0], dif[2]], "Lead", true)
	dl.add_theme_color_override("font_color", dif[1])
	parent.add_child(dl)
	if sim.diplomacy.is_small(n):
		parent.add_child(UiTheme.label("작은 나라는 무게로 이기지 못합니다. 항구라면 중계 무역으로 벌고, 강한 이웃에게 보호를 청하고, 전쟁 중인 나라에 용병을 팝니다 (외교 서랍).", "Caption", true))


## [label, colour, the main reason] for the nation picker.
func _difficulty(n: NationRegistry.Nation) -> Array:
	var score := 0
	var why := ""
	if n.province_count <= Diplomacy.SMALL_MAX:
		score += 3
		why = "땅이 %d곳뿐이라 한 번 지면 끝납니다" % n.province_count
	elif n.province_count <= 8:
		score += 2
		why = "작은 나라라 이웃의 눈치를 봐야 합니다"
	elif n.province_count <= 20:
		score += 1
	elif n.province_count > 80:
		score += 1
		why = "땅이 넓어 지키기 어렵습니다"
	var mine := maxf(sim.military.strength(n), 1.0)
	var top := 0.0
	var top_name := ""
	var around = sim.neighbor_nations(n.id)
	for o in around:
		var on := sim.nation(o)
		var s := sim.military.strength(on)
		if s > top:
			top = s
			top_name = on.name
	# hemmed in: many borders and a stronger power among them, so wars come in turns
	if around.size() >= 4 and top > mine:
		score += 1
		if why == "":
			why = "이웃이 %d곳이고 그중 %s 더 강해 전쟁이 번갈아 옵니다" % [around.size(), Simulation.jo(top_name, "가")]
	if top > mine * 4.0:
		score += 2
		if why == "":
			why = "%s 우리보다 훨씬 강합니다" % Simulation.jo(top_name, "가")
	elif top > mine * 2.0:
		score += 1
	var worst := 0.0
	var r: Dictionary = sim.politics.risks(n)
	for k in r:
		worst = maxf(worst, float(r[k]))
	if worst >= 45.0:
		score += 1
		if why == "":
			why = "처음부터 위기가 가깝습니다"
	if n.stability < 40.0:
		score += 1
	if why == "":
		why = "큰 걱정 없이 시작합니다" if score <= 1 else "이웃과 내부를 함께 살펴야 합니다"
	if score <= 1:
		return ["쉬움", UiTheme.GOOD, why]
	if score == 2:
		return ["보통", UiTheme.IVORY, why]
	if score == 3:
		return ["어려움", UiTheme.GILT, why]
	return ["아주 어려움", UiTheme.BAD, why]


# ================================================================== in-game HUD

## Drawers in the left column: [icon, title]. They open the ledger to that page.
## Left menu: [icon, label, ledger page]. "군사" opens the capital's card (recruiting).
const DRAWERS := [["nation", "나라와 궁정", "나라"], ["laurel", "목표와 명성", "목표"], ["diplomacy", "외교", "외교"], ["politics", "정치와 법령", "정치"],
	["army", "군사와 징병", "군사"], ["tech", "기술과 문화", "기술"], ["route", "노선과 개혁", "노선"]]
const TOP_H := 62.0
const MENU_W := 246.0
const ARMY_BAR_W := 660.0     ## the army bar's widest (cards wrap onto more rows)
const LEDGER_W := 392.0
const BOTTOM_H := 172.0
const PROV_W := 392.0

var _map_data: MapData
var _camera: Camera2D
var _minimap: UiMinimap
var _banner: TextureRect
var _portrait: TextureRect
var _ruler_box: VBoxContainer
var _ruler_pic: TextureRect
var _console: VBoxContainer
var _console_frame: Control
var _console_tab: Control
var _b_mm: Control          ## the bottom bar's panels, laid side by side by _fit_bottom
var _b_rc: Control
var _b_ac: Control
var _b_nw: Control
var _b_lm: Control
var _b_tl: Control
var _b_tc: Control
var _b_tr: Control
var _action_caps: Array = []
var _b_pic: Control         ## the ruler's portrait, folded away on a narrow window
var _b_modes: Control       ## the map-mode buttons beside the minimap
var _b_ftabs: Control       ## the news filter tabs
var _b_arow: BoxContainer
var _alert_row: HBoxContainer          ## standing alerts under the top bar
var _war_strip: VBoxContainer          ## our wars as tug-of-war bars under the date
var _notice_col: VBoxContainer         ## one-off notices, a column of tokens on the right edge
var _notices: Array = []               ## [{line, count, turn, sev}]
var _muted := {}                       ## alert or notice keys the player switched off
var _last_alert_keys := {}
var _big_queue: Array = []             ## happenings that pause the game and open the scroll
var _speed_btns := {}
var _action_btns := {}     ## action bar buttons by label, for the guide
var guide: Guide
var hints: Hints
var _news_filter := ""


## The map and camera, so the minimap can draw the world and move the view.
func attach_map(data: MapData, cam: Camera2D) -> void:
	_map_data = data
	_camera = cam


## The playing screen, laid out after the reference the player chose:
## date and speed top left under the realm's banner, the treasury in a framed
## bar top centre, the ruler's portrait top right; a column of big menu buttons
## on the left; along the bottom the minimap, the ruler's card, the main
## actions, the command console and the news. The ledger opens beside the menu,
## a province's card on the right, events as a scroll.
func show_hud() -> void:
	_hide_all()
	_hud = Control.new()
	_hud.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_hud)
	root.move_child(_hud, 0)

	# --- top left: banner, date, speed
	var tl := _framed(false)
	_place(tl, Control.PRESET_TOP_LEFT, 0, 0, 336, TOP_H)
	tl.set_meta("ui_name", "왼쪽 위 날짜")
	_b_tl = tl
	_hud.add_child(tl)
	var trow := _hbox(10)
	tl.add_child(trow)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(52, 0)
	trow.add_child(gap)
	var dbox := _vbox(-4)
	dbox.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	dbox.custom_minimum_size = Vector2(112, 0)
	_top_year = UiTheme.label("", "Figure")
	_top_year.add_theme_font_size_override("font_size", 19)
	_top_name = UiTheme.label("", "Caption")
	_top_name.add_theme_font_size_override("font_size", 13)
	dbox.add_child(_top_year)
	dbox.add_child(_top_name)
	trow.add_child(dbox)
	_speed_btns.clear()
	if sim.realtime:
		_build_clock(trow)
	else:
		for sp in [["pause", "멈추기 (자동 진행 끄기)"], ["play", "자동 진행: 턴을 천천히 저절로 넘깁니다. 큰 사건이 생기면 멈춥니다."],
				["fast", "빠른 자동 진행: 큰 사건이 생기면 멈춥니다."], ["next", "다음 턴 (스페이스)"]]:
			var b := Button.new()
			b.custom_minimum_size = Vector2(36, 36)
			b.focus_mode = Control.FOCUS_NONE
			b.icon = UiFrames.glyph(sp[0], 18, Color("8fe07a") if sp[0] != "pause" else UiTheme.IVORY)
			b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
			b.tooltip_text = sp[1]
			_plate_button(b, 3.0)
			b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			var kind: String = sp[0]
			b.pressed.connect(func():
				match kind:
					"pause": autoplay = false
					"play":
						autoplay = true
						auto_fast = false
					"fast":
						autoplay = true
						auto_fast = true
					"next": end_turn_requested.emit()
				_sync_speed())
			trow.add_child(b)
			_speed_btns[kind] = b
	_banner = TextureRect.new()
	_place(_banner, Control.PRESET_TOP_LEFT, 6, -4, 62, 92)
	_banner.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_banner.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner.set_meta("ui_name", "깃발")
	_banner.set_meta("ui_overlay_ok", true)
	_hud.add_child(_banner)
	_top_arms = TextureRect.new()
	_place(_top_arms, Control.PRESET_TOP_LEFT, 17, 14, 51, 48)
	_top_arms.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_top_arms.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_top_arms.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_top_arms.set_meta("ui_name", "문장")
	_top_arms.set_meta("ui_overlay_ok", true)
	_hud.add_child(_top_arms)

	# --- top centre: the treasury
	var tc := _framed(false)
	_place(tc, Control.PRESET_CENTER_TOP, -290, 0, 290, TOP_H - 8)
	tc.grow_horizontal = Control.GROW_DIRECTION_BOTH
	tc.set_meta("ui_name", "위 자원 막대")
	_b_tc = tc
	_hud.add_child(tc)
	_top_stats = _hbox(4)
	_top_stats.alignment = BoxContainer.ALIGNMENT_CENTER
	tc.add_child(_top_stats)
	# standing alerts hang under the treasury, as small medallions
	_alert_row = _hbox(6)
	_alert_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_place(_alert_row, Control.PRESET_CENTER_TOP, -300, TOP_H - 2, 300, TOP_H + 42)
	_alert_row.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_alert_row.set_meta("ui_name", "알림 줄")
	_alert_row.set_meta("ui_overlay_ok", true)   # the medallions hang over the bar's lower rim
	_hud.add_child(_alert_row)
	# our wars hang under the date, each a tug of war that moves as land and battles change hands
	_war_strip = _vbox(4)
	_place(_war_strip, Control.PRESET_TOP_LEFT, 8, TOP_H + 14, 248, TOP_H + 136)
	_war_strip.set_meta("ui_name", "전쟁 띠")
	_hud.add_child(_war_strip)
	# one-off notices: a column of tokens on the right edge, newest at the bottom
	_notice_col = _vbox(6)
	_notice_col.alignment = BoxContainer.ALIGNMENT_END
	_place(_notice_col, Control.PRESET_BOTTOM_RIGHT, -54, -BOTTOM_H - 430, -6, -BOTTOM_H - 6)
	_notice_col.set_meta("ui_name", "알림 기둥")
	_hud.add_child(_notice_col)
	# "완성: 신전" cards beside the notices (scripts/ui/done_cards.gd)
	done_cards = DoneCards.new()
	_place(done_cards, Control.PRESET_TOP_LEFT, 8, TOP_H + 14, 8 + DoneCards.W, 202)
	done_cards.set_meta("ui_name", "완성 카드")
	done_cards.set_meta("ui_overlay_ok", true)
	_hud.add_child(done_cards)
	done_cards.bind(sim, func(pid): province_requested.emit(pid))

	# --- top right: round buttons and the ruler's portrait
	var tr := _framed(false)
	_place(tr, Control.PRESET_TOP_RIGHT, -300, 0, -78, TOP_H)
	tr.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	tr.set_meta("ui_name", "오른쪽 위")
	_b_tr = tr
	_hud.add_child(tr)
	var rrow := _hbox(6)
	rrow.alignment = BoxContainer.ALIGNMENT_CENTER
	tr.add_child(rrow)
	for rb in [["chronicle", "연대기 (지금까지 일어난 일)", _show_chronicle],
			["diplomacy", "외교 (사절과 조약)", func(): open_drawer("외교")],
			["menu", "메뉴 (저장, 불러오기, 처음 화면)", func(): _show_game_menu()]]:
		var b := Button.new()
		b.flat = true
		b.focus_mode = Control.FOCUS_NONE
		b.icon = UiFrames.medal(rb[0], 40)
		b.tooltip_text = rb[1]
		b.pressed.connect(rb[2])
		rrow.add_child(b)
	var pf := _framed(false, false)
	_place(pf, Control.PRESET_TOP_RIGHT, -76, 0, 0, 96)
	pf.set_meta("ui_name", "초상")
	_hud.add_child(pf)
	_portrait = TextureRect.new()
	_portrait.custom_minimum_size = Vector2(52, 66)
	_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_portrait.mouse_filter = Control.MOUSE_FILTER_STOP
	_portrait.tooltip_text = "통치자"
	pf.add_child(_portrait)

	# --- left: the big menu
	var lm := _framed(true)
	_place(lm, Control.PRESET_TOP_LEFT, 0, 206, MENU_W, 206)
	lm.set_meta("ui_name", "왼쪽 메뉴")
	_b_lm = lm
	_hud.add_child(lm)
	var col := _vbox(6)
	lm.add_child(col)
	_drawer_btns.clear()
	for d in DRAWERS:
		var b := Button.new()
		b.text = d[1]
		b.icon = UiFrames.medal(d[0], 38)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size = Vector2(MENU_W - 30, 46)
		b.toggle_mode = d[2] != ""
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_font_override("font", UiTheme.regular)
		b.add_theme_font_size_override("font_size", 17)
		b.add_theme_constant_override("h_separation", 10)
		_plate_button(b, 4.0, true)
		b.add_theme_color_override("font_color", Color("f6e3b4"))
		b.add_theme_color_override("font_outline_color", Color(0.05, 0.03, 0.01, 0.8))
		b.add_theme_constant_override("outline_size", 3)
		var page: String = d[2]
		if page != "":
			b.tooltip_text = "%s (Tab: 접기/펴기)" % d[1]
			b.pressed.connect(func():
				open_drawer(page)
				if page == "군사":
					# recruiting lives on the capital's card, next to the military page
					var me := sim.player_nation()
					if me != null and me.capital > 0 and (_nation_panel.visible or not _has_tab("군사")):
						province_requested.emit(me.capital))
		else:
			b.tooltip_text = "수도의 카드를 열어 부대를 모읍니다"
			b.pressed.connect(func():
				var me := sim.player_nation()
				if me != null and me.capital > 0:
					province_requested.emit(me.capital))
		col.add_child(b)
		_drawer_btns.append(b)

	# --- the ledger, opened by the menu
	_nation_panel = PanelContainer.new()
	_nation_panel.add_theme_stylebox_override("panel", UiFrames.panel(false, true, 0.97))
	_place(_nation_panel, Control.PRESET_TOP_LEFT, MENU_W + 6, TOP_H + 16, MENU_W + 6 + LEDGER_W, 600)
	_nation_panel.set_meta("ui_name", "나라 창")
	_hud.add_child(_nation_panel)
	var ledger := _vbox(4)
	_nation_panel.add_child(ledger)
	var head := _hbox(8)
	ledger.add_child(head)
	_ledger_icon = TextureRect.new()
	_ledger_icon.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	_ledger_icon.custom_minimum_size = Vector2(34, 34)
	head.add_child(_ledger_icon)
	_ledger_title = UiTheme.label("", "Heading")
	_ledger_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_ledger_title)
	var close := UiTheme.icon_button("expand", "", 16, "GhostButton")
	close.tooltip_text = "접기 (Tab)"
	close.pressed.connect(toggle_ledger)
	head.add_child(close)
	var rule := ColorRect.new()
	rule.custom_minimum_size = Vector2(0, 2)
	_ledger_rule = rule
	ledger.add_child(rule)
	_tabs = TabContainer.new()
	_tabs.tabs_visible = false
	_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	ledger.add_child(_tabs)
	_tabs.tab_changed.connect(func(_i): _fill_open_tab())
	_nation_panel.visible = false

	# --- right: the province card, only while something is selected
	_prov_panel = PanelContainer.new()
	_prov_panel.add_theme_stylebox_override("panel", UiFrames.panel(false, true, 0.97))
	_place(_prov_panel, Control.PRESET_TOP_RIGHT, -PROV_W - 60, TOP_H + 40, -60, TOP_H + 40)
	_prov_panel.set_meta("ui_name", "땅 창")
	_hud.add_child(_prov_panel)
	var ps := ScrollContainer.new()
	ps.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_prov_scroll = ps
	_prov_panel.add_child(ps)
	_prov_box = _vbox(8)
	_prov_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ps.add_child(_prov_box)

	# --- bottom left: minimap and map modes
	var mm := _framed(false)
	_place(mm, Control.PRESET_BOTTOM_LEFT, 0, -BOTTOM_H, 268, 0)
	mm.set_meta("ui_name", "미니맵")
	_b_mm = mm
	_hud.add_child(mm)
	var mrow := _hbox(6)
	mm.add_child(mrow)
	_minimap = UiMinimap.new()
	_minimap.custom_minimum_size = Vector2(140, 0)
	_minimap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_minimap.setup(sim, _map_data, _camera)
	mrow.add_child(_minimap)
	var mg := GridContainer.new()
	mg.columns = 2
	mg.add_theme_constant_override("h_separation", 3)
	mg.add_theme_constant_override("v_separation", 3)
	mg.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mrow.add_child(mg)
	_b_modes = mg
	_mode_btns.clear()
	var icons := {MapView.Mode.POLITICAL: "nation", MapView.Mode.IDEOLOGY: "politics", MapView.Mode.DIPLOMACY: "diplomacy",
		MapView.Mode.POPULATION: "population", MapView.Mode.TERRAIN: "farm", MapView.Mode.PROVINCE: "city", MapView.Mode.MILITARY: "war",
		MapView.Mode.PEOPLE: "amphora"}
	for m in MODES:
		var b := Button.new()
		b.icon = UiIcons.tex(icons.get(m[0], "nation"), 22, Color("9fd36a"))
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.custom_minimum_size = Vector2(38, 38) if MODES.size() <= 6 else Vector2(36, 34)   # four rows fit the bottom bar
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_NONE
		b.tooltip_text = "%s 지도 (숫자 %s)" % [m[1], m[2]]
		_plate_button(b, 3.0)
		var mode_id: int = m[0]
		b.pressed.connect(func(): mode_requested.emit(mode_id))
		mg.add_child(b)
		_mode_btns[mode_id] = b

	# --- bottom: the ruler's card
	var rc := _framed(false)
	_place(rc, Control.PRESET_BOTTOM_LEFT, 274, -BOTTOM_H + 24, 694, 0)
	rc.set_meta("ui_name", "군주 카드")
	_b_rc = rc
	_hud.add_child(rc)
	var rrow2 := _hbox(10)
	rc.add_child(rrow2)
	var pic_frame := PanelContainer.new()
	pic_frame.add_theme_stylebox_override("panel", UiFrames.panel(false, false, 1.0))
	pic_frame.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	rrow2.add_child(pic_frame)
	_b_pic = pic_frame
	_ruler_pic = TextureRect.new()
	_ruler_pic.custom_minimum_size = Vector2(80, 96)
	_ruler_pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_ruler_pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	pic_frame.add_child(_ruler_pic)
	_ruler_box = _vbox(4)
	_ruler_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rrow2.add_child(_ruler_box)

	# --- bottom: the main actions
	var ac := _framed(false)
	_place(ac, Control.PRESET_BOTTOM_LEFT, 700, -BOTTOM_H + 44, 1046, 0)
	ac.set_meta("ui_name", "행동 버튼")
	_b_ac = ac
	_action_caps.clear()
	_hud.add_child(ac)
	var arow := _hbox(10)
	arow.alignment = BoxContainer.ALIGNMENT_CENTER
	arow.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_b_arow = arow
	ac.add_child(arow)
	for a in [["production", "건설", "건설 (B): 건물을 고르고 지도에서 지을 곳을 모두 누릅니다", "건설"],
			["helmet", "징병", "수도의 카드를 열어 부대를 모읍니다", "build"],
			["politics", "대응책", "나라를 다스리는 대응책 (정치)", "정치"],
			["diplomacy", "사절 파견", "다른 나라와 조약을 맺거나 선물합니다", "외교"],
			["research", "연구", "연구할 기술을 고릅니다", "기술"]]:
		var cell := _vbox(2)
		var b := Button.new()
		b.icon = UiIcons.tex(a[0], 34, UiTheme.cat(a[0]).lerp(UiTheme.IVORY, 0.25))
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.custom_minimum_size = Vector2(56, 52)
		b.focus_mode = Control.FOCUS_NONE
		b.tooltip_text = a[2]
		_plate_button(b, 3.0)
		var target: String = a[3]
		var which: String = a[1]
		_action_btns[a[1]] = b
		b.pressed.connect(func():
			if target == "건설":
				build_pick().toggle_open()
			elif target == "build":
				_prov_open = "모병" if which == "징병" else "짓기"
				var me := sim.player_nation()
				if me != null and me.capital > 0:
					province_requested.emit(me.capital)
			else:
				open_drawer(target))
		cell.add_child(b)
		var cap := UiTheme.label(a[1], "Caption")
		cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cap.add_theme_color_override("font_color", UiTheme.IVORY)
		cap.add_theme_font_size_override("font_size", 15)
		cell.add_child(cap)
		_action_caps.append(cap)
		arow.add_child(cell)

	# --- bottom: the command console (what needs doing, what is under way)
	var cc := _framed(false)
	# the first line starts under the 명령 tab, which hangs over the frame's top
	var ccs := (cc.get_theme_stylebox("panel") as StyleBox).duplicate() as StyleBox
	ccs.set_content_margin(SIDE_TOP, ccs.get_content_margin(SIDE_TOP) + 8.0)
	cc.add_theme_stylebox_override("panel", ccs)
	_place(cc, Control.PRESET_BOTTOM_LEFT, 1052, -BOTTOM_H + 24, 1316, 0)
	cc.set_meta("ui_name", "명령 창")
	_hud.add_child(cc)
	_console = _vbox(4)
	cc.add_child(_console)
	var tab := Label.new()
	tab.text = "명령"
	tab.theme_type_variation = "Heading"
	tab.add_theme_font_size_override("font_size", 16)
	tab.add_theme_color_override("font_color", Color("e8d6a6"))
	tab.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tab.add_theme_stylebox_override("normal", UiFrames.panel(true, false, 1.0))
	_place(tab, Control.PRESET_BOTTOM_LEFT, 1120, -BOTTOM_H + 2, 1248, -BOTTOM_H + 34)
	tab.set_meta("ui_name", "명령 탭")
	tab.set_meta("ui_overlay_ok", true)
	_hud.add_child(tab)
	_attention = _console
	_console_frame = cc
	_console_tab = tab
	# a long list grows the frame upward: the tab rides on its top edge, off the first line
	cc.item_rect_changed.connect(func():
		if is_instance_valid(tab) and is_instance_valid(cc):
			var ty := cc.position.y - 22.0
			if absf(tab.position.y - ty) > 0.5:
				tab.position.y = ty)
	if not get_viewport().size_changed.is_connected(_fit_bottom):
		get_viewport().size_changed.connect(_fit_bottom)
	_fit_bottom.call_deferred()

	# --- bottom right: news
	var nw := _framed(false)
	_place(nw, Control.PRESET_BOTTOM_RIGHT, -278, -BOTTOM_H, 0, 0)
	nw.set_meta("ui_name", "소식 창")
	_b_nw = nw
	_hud.add_child(nw)
	var nv := _vbox(5)
	nw.add_child(nv)
	var ftabs := _hbox(2)
	nv.add_child(ftabs)
	_b_ftabs = ftabs
	for f in [["", "chronicle", "모든 소식"], ["war", "war", "전쟁"], ["diplomacy", "diplomacy", "외교"],
			["politics", "politics", "정치"], ["build", "production", "건설"], ["tech", "research", "기술"], ["city", "city", "도시"]]:
		var b := Button.new()
		b.icon = UiIcons.tex(f[1], 16, UiTheme.cat(f[1]))
		b.custom_minimum_size = Vector2(30, 26)
		b.add_theme_constant_override("icon_max_width", 16)
		b.toggle_mode = true
		b.button_pressed = f[0] == _news_filter
		b.focus_mode = Control.FOCUS_NONE
		b.tooltip_text = f[2]
		_plate_button(b, 2.0)
		var key: String = f[0]
		b.pressed.connect(func():
			_news_filter = key
			for k in ftabs.get_children():
				(k as Button).set_pressed_no_signal(k == b)
			_rebuild_log())
		ftabs.add_child(b)
	_notes = _vbox(4)
	nv.add_child(_notes)
	_log = null
	_seal = null
	_auto_btn = null

	_toast = UiTheme.label("", "Heading")
	_toast.add_theme_color_override("font_outline_color", Color(0.02, 0.02, 0.03))
	_toast.add_theme_constant_override("outline_size", 8)
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_place(_toast, Control.PRESET_CENTER_TOP, -320, TOP_H + 40, 320, TOP_H + 80)
	_toast.visible = false
	_toast.set_meta("ui_name", "토스트")
	_toast.set_meta("ui_overlay_ok", true)
	_hud.add_child(_toast)
	_rebuild_log()
	# the player's armies, above the bottom bar
	army_bar = ArmyBar.new()
	army_bar.setup(sim, self)
	# docked at the left, just above the bottom bar and right of the big menu:
	# out of the middle of the map, where the player's own armies stand
	_place(army_bar, Control.PRESET_BOTTOM_LEFT, MENU_W + 18.0, -BOTTOM_H - 150, MENU_W + 18.0 + ARMY_BAR_W, -BOTTOM_H - 2)
	army_bar.grow_horizontal = Control.GROW_DIRECTION_END
	army_bar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	army_bar.set_meta("ui_name", "군 막대")
	_hud.add_child(army_bar)
	# the player's fleets, bottom right above the news (fleet_bar.gd)
	fleet_bar = preload("res://scripts/ui/fleet_bar.gd").new()
	fleet_bar.setup(sim, self)
	_place(fleet_bar, Control.PRESET_BOTTOM_RIGHT, -330, -BOTTOM_H - 330, -72, -BOTTOM_H - 52)
	fleet_bar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	fleet_bar.set_meta("ui_name", "함대 막대")
	_hud.add_child(fleet_bar)
	refresh()


func _framed(warm: bool, ornate := true) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UiFrames.panel(warm, ornate))
	return p


func _plate_button(b: Button, radius: float, wood := false) -> void:
	b.add_theme_stylebox_override("normal", UiFrames.plate("normal", radius, wood))
	b.add_theme_stylebox_override("hover", UiFrames.plate("hover", radius, wood))
	b.add_theme_stylebox_override("pressed", UiFrames.plate("pressed", radius, wood))
	b.add_theme_stylebox_override("hover_pressed", UiFrames.plate("pressed", radius, wood))
	b.add_theme_stylebox_override("disabled", UiFrames.plate("disabled", radius, wood))
	b.add_theme_color_override("font_color", Color("efe3c8"))
	b.add_theme_color_override("font_hover_color", Color("fff4d8"))
	b.add_theme_color_override("font_pressed_color", Color("ffe7a6"))
	b.add_theme_color_override("font_hover_pressed_color", Color("ffe7a6"))


func _sync_speed() -> void:
	if sim != null and sim.realtime:
		_sync_clock()
		return
	if _speed_btns.is_empty() or not _speed_btns.has("pause") or not is_instance_valid(_speed_btns["pause"]):
		return
	var me := sim.player_nation() if sim != null else null
	var on := {"pause": not autoplay, "play": autoplay and not auto_fast, "fast": autoplay and auto_fast, "next": false}
	for k in ["pause", "play", "fast"]:
		var b: Button = _speed_btns[k]
		b.modulate = Color(1.15, 1.15, 1.0, 1) if on[k] else Color(1, 1, 1, 0.7)
		b.toggle_mode = true
		b.set_pressed_no_signal(on[k])
	(_speed_btns["next"] as Button).tooltip_text = "다음 턴 (스페이스)" if me != null else "한 턴 보기 (스페이스)"


# ------------------------------------------------------------------ the clock (real time)

var rt_speed := 3                         ## 1 to 5
const SPEED_NAMES := ["", "아주 느리게", "느리게", "보통", "빠르게", "아주 빠르게"]
const SPEED_DAYS := [0.0, 2.0, 7.0, 20.0, 60.0, 150.0]   ## days of game time a second, at each speed
var rt_actual := 0.0                      ## days a second really reached (main measures it)
var _speed_pips: Label


## Real time: one button runs or holds the days, two set the pace, and five
## marks show it, like the clock of a grand strategy game.
func _build_clock(row: HBoxContainer) -> void:
	for sp in [["toggle", "시간 흐르게 하기, 멈추기 (스페이스)"], ["minus", "느리게 (-)"], ["plus", "빠르게 (+)"]]:
		var b := Button.new()
		b.custom_minimum_size = Vector2(34, 34)
		b.focus_mode = Control.FOCUS_NONE
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.tooltip_text = sp[1]
		_plate_button(b, 3.0)
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var kind: String = sp[0]
		b.pressed.connect(_clock_button.bind(kind))
		row.add_child(b)
		_speed_btns[kind] = b
	_speed_pips = UiTheme.label("", "Caption")
	_speed_pips.add_theme_font_size_override("font_size", 13)
	_speed_pips.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_speed_pips.mouse_filter = Control.MOUSE_FILTER_PASS
	row.add_child(_speed_pips)
	_sync_clock()


func _clock_button(kind: String) -> void:
	match kind:
		"toggle": toggle_clock()
		"minus": change_speed(-1)
		"plus": change_speed(1)


func toggle_clock() -> void:
	autoplay = not autoplay
	Sfx.play("click")
	_sync_clock()
	refresh_clock()


func change_speed(d: int) -> void:
	rt_speed = clampi(rt_speed + d, 1, 5)
	_sync_clock()
	refresh_clock()


func _sync_clock() -> void:
	if not _speed_btns.has("toggle") or not is_instance_valid(_speed_btns["toggle"]):
		return
	var t: Button = _speed_btns["toggle"]
	t.icon = UiFrames.glyph("pause" if autoplay else "play", 18, UiTheme.IVORY if autoplay else Color("8fe07a"))
	t.tooltip_text = "멈추기 (스페이스)" if autoplay else "시간 흐르게 하기 (스페이스)"
	(_speed_btns["minus"] as Button).icon = UiFrames.glyph("minus", 14, UiTheme.IVORY if rt_speed > 1 else UiTheme.IVORY_DIM)
	(_speed_btns["plus"] as Button).icon = UiFrames.glyph("plus", 14, UiTheme.IVORY if rt_speed < 5 else UiTheme.IVORY_DIM)
	if _speed_pips != null and is_instance_valid(_speed_pips):
		_speed_pips.text = "▮".repeat(rt_speed) + "▯".repeat(5 - rt_speed)
		var want: float = SPEED_DAYS[rt_speed]
		var behind := autoplay and rt_actual > 0.0 and rt_actual < want * 0.8
		_speed_pips.tooltip_text = "속도: %s (1초에 %d일)" % [SPEED_NAMES[rt_speed], int(want)]
		if behind:
			_speed_pips.tooltip_text += "\n이 컴퓨터에서는 지금 1초에 %d일만 흐릅니다. 그래픽 품질을 낮추면 빨라집니다." % int(rt_actual)
		_speed_pips.add_theme_color_override("font_color", (Color("e0a040") if behind else Color("e7c66a")) if autoplay else UiTheme.IVORY_DIM)


## The date and whether time is running: cheap, so the main scene calls it as the days pass.
func refresh_clock() -> void:
	if _top_year == null or not is_instance_valid(_top_year):
		return
	var d := sim.day % Simulation.DAYS_PER_YEAR
	_top_year.text = sim.years_label()
	_top_name.text = ("%d월 %d일" % [d / Simulation.DAYS_PER_MONTH + 1, d % Simulation.DAYS_PER_MONTH + 1]) + ("" if autoplay else ", 멈춤")
	_top_name.add_theme_color_override("font_color", UiTheme.IVORY_DIM if autoplay else Color("e7c66a"))


## Opens the ledger at a page; the same button again closes it.
func _has_tab(title: String) -> bool:
	if _tabs == null or not is_instance_valid(_tabs):
		return false
	for i in _tabs.get_tab_count():
		if _tabs.get_tab_title(i) == title:
			return true
	return false


## The full-screen research tree ("research") or 노선 tree ("route") for the player.
var _tree: Control
func open_tree(which: String) -> void:
	var me := sim.player_nation() if sim != null else null
	if me == null or me.exiled:
		return
	if _tree != null and is_instance_valid(_tree):
		_tree.queue_free()
	_tree = preload("res://scripts/ui/skill_tree_screen.gd").new()
	root.add_child(_tree)
	_tree.open(sim, me, which)
	_tree.picked.connect(func(_id): refresh())
	_tree.closed.connect(func(): refresh())


func open_drawer(title: String) -> void:
	if (title == "기술" or title == "노선") and sim != null and sim.player_nation() != null and not sim.player_nation().exiled:
		open_tree("research" if title == "기술" else "route")
		return
	if title == "목표" and guide != null and is_instance_valid(guide):
		guide.note_goals_opened()
	if _tabs == null or not is_instance_valid(_tabs):
		return
	var idx := -1
	for i in _tabs.get_tab_count():
		if _tabs.get_tab_title(i) == title:
			idx = i
	if idx < 0:
		return
	if _nation_panel.visible and _tabs.current_tab == idx:
		_nation_panel.visible = false
	else:
		_tab_index = idx
		_tabs.current_tab = idx
		if not _nation_panel.visible:
			_nation_panel.visible = true
			_drawer_in(_nation_panel)
	_fill_open_tab()
	_sync_drawers()
	_fit_ledger.call_deferred()
	_fit_province.call_deferred()


## The ledger opens like a drawer pulled out from the left column: a short
## slide and fade, so the eye sees where it came from.
func _drawer_in(p: Control) -> void:
	p.pivot_offset = Vector2(0, 0)
	p.modulate.a = 0.0
	p.scale = Vector2(0.96, 1.0)
	var tw := p.create_tween().set_parallel(true).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	tw.tween_property(p, "modulate:a", 1.0, 0.16)
	tw.tween_property(p, "scale", Vector2.ONE, 0.2)


func toggle_ledger() -> void:
	if _nation_panel == null or not is_instance_valid(_nation_panel):
		return
	_nation_panel.visible = not _nation_panel.visible
	if _nation_panel.visible:
		_drawer_in(_nation_panel)
	_fill_open_tab()
	_sync_drawers()
	_fit_ledger.call_deferred()
	_fit_province.call_deferred()


func _sync_drawers() -> void:
	var title := _tabs.get_tab_title(_tabs.current_tab) if _tabs.get_tab_count() > 0 else ""
	for i in _drawer_btns.size():
		var b: Button = _drawer_btns[i]
		var d: Array = DRAWERS[i]
		if d[2] == "":
			continue
		b.set_pressed_no_signal(_nation_panel.visible and d[2] == title)
		var present := false
		for k in _tabs.get_tab_count():
			if _tabs.get_tab_title(k) == d[2]:
				present = true
		b.disabled = not present
		if d[2] == title:
			_ledger_icon.texture = UiFrames.medal(d[0], 34)
			_ledger_title.text = d[1]
			_ledger_title.add_theme_color_override("font_color", Color("e8d6a6"))
			_ledger_rule.color = Color(UiFrames.BRASS, 0.6)


func set_mode(mode: int) -> void:
	for k in _mode_btns:
		if is_instance_valid(_mode_btns[k]):
			_mode_btns[k].button_pressed = k == mode


func refresh() -> void:
	if _hud == null or not is_instance_valid(_hud):
		refresh_pick()
		return
	var _pt := Prof.t()
	_refresh_top()
	Prof.add("  ui: top bar", _pt)
	if not _fit_queued:
		_fit_queued = true
		_fit_later.call_deferred()
	_pt = Prof.t()
	refresh_province()
	Prof.add("  ui: province card", _pt)
	_pt = Prof.t()
	_refresh_nation_panel()
	Prof.add("  ui: nation panel", _pt)
	_pt = Prof.t()
	_refresh_attention()
	_refresh_alerts()
	Prof.add("  ui: alerts", _pt)
	if settle_picker != null:
		settle_picker.refresh()
	if build_picker != null and build_picker.open:
		build_picker.refresh()
	_pt = Prof.t()
	_refresh_wars()
	_refresh_notices()
	if army_bar != null and is_instance_valid(army_bar):
		army_bar.refresh()
	if fleet_bar != null and is_instance_valid(fleet_bar):
		fleet_bar.refresh()
	Prof.add("  ui: wars, notices", _pt)
	_pt = Prof.t()
	RichTip.apply_tree(_hud)
	Prof.add("  ui: tooltips", _pt)
	_show_big_next()


## Parts of refresh_part() skipped because the mouse was on them.
var _held_parts := {}


## True when the control under the mouse is c or lies inside it.
func mouse_on(c: Node) -> bool:
	if c == null or not is_instance_valid(c) or not c.is_inside_tree():
		return false
	var h := c.get_viewport().gui_get_hovered_control()
	return h != null and (h == c or c.is_ancestor_of(h))


## Parts held back while hovered, ready to run now that the mouse has left them.
func held_parts() -> Array:
	var out := []
	for k in _held_parts.keys():
		out.append(k)
	_held_parts.clear()
	return out


## One part of refresh(), for real time: the main scene spreads them over frames.
func refresh_part(part: String) -> void:
	if _hud == null or not is_instance_valid(_hud):
		return
	# a panel the mouse rests on is not rebuilt: rebuilding frees the control
	# under the cursor and its tooltip blinks out. It is caught up once the
	# mouse moves off (see held_parts).
	match part:
		"top":
			if mouse_on(_top_stats):
				_held_parts["top"] = true
				refresh_clock()
			else:
				_refresh_top()
		"province":
			if mouse_on(_prov_box):
				_held_parts["province"] = true
			else:
				refresh_province()
		"nation":
			if mouse_on(_tabs):
				_held_parts["nation"] = true
			else:
				_refresh_nation_panel()
		"alerts":
			var _pa := Prof.t()
			if mouse_on(_console):
				_held_parts["alerts"] = true
			else:
				_refresh_attention()
			Prof.add("ui: attention", _pa)
			_pa = Prof.t()
			if mouse_on(_alert_row):
				_held_parts["alerts"] = true
			else:
				_refresh_alerts()
			Prof.add("ui: alert row", _pa)
		"wars":
			if mouse_on(_war_strip) or mouse_on(_notice_col):
				_held_parts["wars"] = true
			else:
				_refresh_wars()
				_refresh_notices()
			if army_bar != null and is_instance_valid(army_bar):
				if mouse_on(army_bar) or (fleet_bar != null and is_instance_valid(fleet_bar) and mouse_on(fleet_bar)):
					_held_parts["wars"] = true
				else:
					army_bar.refresh()
					# the fleet cards follow time too (they were only rebuilt on a click)
					if fleet_bar != null and is_instance_valid(fleet_bar):
						fleet_bar.refresh()
		"tips":
			RichTip.apply_tree(_hud)
			_show_big_next()


## "금 12.4" lines that add up to a figure, for tooltips.
## Units training in this province, each with the weeks left and a button
## that pays gold to finish it next week.
func _training_rows(me: NationRegistry.Nation, pid: int) -> void:
	var rows := []
	for r in sim.recruit_queue:
		if int(r["n"]) == me.id and int(r["p"]) == pid:
			rows.append(r)
	if rows.is_empty():
		return
	_section(_prov_box, "army", "훈련 중 %d" % rows.size())
	for r in rows:
		var t := int(r["t"])
		var d: Dictionary = sim.rules.units[t] if t >= 0 else {"name": "사단"}
		var weeks := sim.campaign.weeks_until(r)
		var h := _hbox(6)
		var tst := ProgressChip.train_state(sim, r)
		var lab := ProgressChip.make("army", String(d["name"]) + (" (대기)" if tst.get("waiting", false) else ""), tst["frac"], tst["text"],
				"%s, %d주 남음" % [d["name"], weeks], ProgressChip.AMBER if not tst.get("waiting", false) else UiTheme.IVORY_DIM)
		lab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(lab)
		var cost := sim.campaign.rush_cost(r)
		if int(r["left"]) > 1:
			var rr: Dictionary = r
			var why := "" if me.gold >= cost else "금 %d가 필요합니다" % int(cost)
			var b := _ibtn("gold", "서두르기 금 %d" % int(cost), why, func():
				if sim.campaign.rush(rr):
					Sfx.play("build")
					refresh())
			b.tooltip_text = "금을 더 써서 다음 주에 훈련을 마칩니다. 남은 주가 많을수록 비쌉니다." + (("\n\n" + why) if why != "" else "")
			_live(b, why, func() -> String:
				var c2 := sim.campaign.rush_cost(rr)
				return "" if me.gold >= c2 else "금 %d가 필요합니다" % int(c2), false)
			h.add_child(b)
		_prov_box.add_child(h)


## How long a war has run: years in real time, turns otherwise.
func _war_age(w: Dictionary) -> String:
	if sim.realtime and w.has("start_day"):
		var y := (sim.day - int(w["start_day"])) / 360
		return "%d년째" % y if y > 0 else "%d개월째" % ((sim.day - int(w["start_day"])) / 30 + 1)
	return "%d턴째" % (sim.turn - int(w["start"]))


func _parts_tip(title: String, parts: Array, fmt := "%+.1f", k := 1.0) -> String:
	var lines := [title]
	for pt in parts:
		if absf(float(pt[1])) < 0.005 and not String(pt[0]).contains("("):
			continue
		lines.append("  %s  %s" % [fmt % (float(pt[1]) * k), pt[0]])
	return "\n".join(lines)


const RULER_TITLE := {"monarchy": "왕", "republic": "집정관", "theocracy": "대신관", "tribal": "족장",
	"democracy": "수상", "communism": "서기장", "fascism": "총통", "authoritarian": "국가원수"}
const RULER_HAT := {"monarchy": "crown", "republic": "laurel", "theocracy": "mitre", "tribal": "plume",
	"democracy": "none", "communism": "none", "fascism": "none", "authoritarian": "none"}


func _refresh_top() -> void:
	var me := sim.player_nation()
	if sim.realtime:
		refresh_clock()
	else:
		_top_year.text = sim.years_label()
		_top_name.text = "%s %d턴" % [sim.rules.eras[sim.era]["name"], sim.turn + 1]
	_clear(_top_stats)
	_sync_speed()
	var _pt := Prof.t()
	if _minimap != null and is_instance_valid(_minimap):
		_minimap.refresh_owners()
	Prof.add("    top: minimap", _pt)
	if me == null:
		_banner.texture = UiFrames.banner(Color("6b5a3a"), 96)
		_top_arms.texture = UiIcons.tex("nation", 34, UiTheme.GILT)
		_portrait.texture = UiFrames.portrait(Color("4a4a4a"), "none", 1, 104)
		_stat("nation", str(sim.alive_nations().size()), [], "살아 있는 나라 수")
		_stat("war", str(sim.wars.size()), [], "지금 벌어지는 전쟁 수")
		_refresh_ruler(null)
		return
	_pt = Prof.t()
	_banner.texture = UiFrames.banner(me.color.darkened(0.1), 96)
	_top_arms.texture = UiIcons.arms(me.tag, me.color, 34)
	_portrait.texture = _ruler_face(me, 104)
	Prof.add("    top: banner, face", _pt)
	_portrait.tooltip_text = "%s의 %s %s" % [me.name, sim.rulers.title_of(me), sim.rulers.display_name(me)]
	if me.exiled:
		# no land: food, production and stability mean nothing, and a red 0%
		# would only alarm; say plainly where things stand
		_stat("nation", "망명 중, 땅 없음", [], "마지막 땅을 잃어 망명 중입니다.\n옛 땅을 되찾으면 나라가 다시 일어섭니다.", UiTheme.BAD)
		_stat("gold", UiText.num(me.gold), [], "금: 망명 중에도 남은 금고")
		if sim.era == "ancient":
			_stat("laurel", UiText.num(sim.legacy.score(me.id)), ["%d위" % sim.legacy.rank_of(me.id), UiTheme.IVORY_DIM],
				"명성: 나라를 잃어도 지금까지 쌓은 명성은 남습니다.")
		_refresh_ruler(me)
		return
	_pt = Prof.t()
	var inc := sim.economy.income(me, true)
	Prof.add("    top: income", _pt)
	var parts: Dictionary = inc["parts"]
	var kg := sim.economy.per_year("gold")
	var net := float(inc["net"]) * kg
	var ti := float(inc["trade_index"])
	_stat("gold", UiText.num(me.gold), UiTheme.delta(net, UiText.signed(net)),
		_parts_tip("금: %s %s" % [sim.each_word(), UiText.signed(net)], parts["tax"] + [["군대 유지비", -float(inc["upkeep"])]], "%+.1f", kg)
			+ "\n\n" + _parts_tip("교역 배율 ×%.2f: 도시 세금에 곱해지고 도시를 키웁니다" % ti, parts["trade"], "%+.2f"),
		UiTheme.BAD if me.gold < 0.0 or net < 0.0 else UiTheme.IVORY)
	var simple := DisplayPrefs.simple()
	var fr := float(inc["food_ratio"])
	if not simple or fr < 1.0:
		_stat("food", "%d%%" % int(round(fr * 100.0)), UiTheme.delta(fr - 1.0, "남음" if fr >= 1.0 else "모자람"),
			"식량: 먹을 것 대비 거두는 양\n100%%보다 낮으면 굶주려 인구가 줄고 안정이 떨어집니다.\n남을수록 인구와 도시가 빨리 큽니다.\n\n농촌 인구가 농사를 짓고, 도시는 먹기만 합니다.", UiTheme.BAD if fr < 1.0 else UiTheme.IVORY)
	var km := sim.economy.per_year("manpower")
	var mp := float(inc["manpower"]) * km
	if not simple or me.manpower < 5.0:
		_stat("manpower", UiText.num(me.manpower), UiTheme.delta(mp, "+%.1f" % mp),
			_parts_tip("인력: 부대를 만들 사람 (천 명 단위), %s +%.1f" % [sim.each_word(), mp], parts["manpower"], "%+.1f", km))
	var pr := float(inc["production"]) * kg
	if not simple:
		_stat("production", UiText.num(me.production), UiTheme.delta(pr, "+%.0f" % pr),
			_parts_tip("생산: 건물과 부대에 씁니다, %s +%.0f" % [sim.each_word(), pr], parts["production"], "%+.1f", kg))
	var rt := me.research_tech
	var rname: String = sim.rules.tech(rt).get("name", "") if rt != "" else "빈 연구 슬롯"
	var rpct := 0.0
	if rt != "":
		rpct = me.research_progress / maxf(sim.economy.tech_cost(me, rt), 1.0) * 100.0
	var kr := sim.economy.per_year("research")
	var rs := float(inc["research"]) * kr
	if not simple or rt == "":
		_stat("research", ("%d%%" % int(rpct)) if rt != "" else "!", UiTheme.delta(rs, "+%.1f" % rs) if rt != "" else ["빈 연구 슬롯", UiTheme.BAD],
			_parts_tip("연구: %s +%.1f (%s)" % [sim.each_word(), rs, rname], parts["research"], "%+.1f", kr))
	var sb := sim.politics.stability_breakdown(me)
	var tgt := float(sb[0])
	_stat("stability", "%d%%" % int(me.stability), UiTheme.delta(tgt - me.stability, "%+d" % int(round(tgt - me.stability))),
		_parts_tip("안정: 목표 %d를 향해 조금씩 움직입니다.\n낮으면 세금이 줄고 위기가 다가옵니다." % int(tgt), sb[1], "%+.0f"),
		UiTheme.BAD if me.stability < 35 else UiTheme.IVORY)
	if sim.era == "ancient":
		_pt = Prof.t()
		var rank := sim.legacy.rank_of(me.id)
		Prof.add("    top: fame rank", _pt)
		var total := sim.alive_nations().size()
		_stat("laurel", UiText.num(sim.legacy.score(me.id)), ["%d위" % rank, UiTheme.GOOD if rank <= 5 else UiTheme.IVORY_DIM],
			_parts_tip("명성: 세계 %d위 (%d나라 중). 서기 500년까지 %s.\n야망을 이루고, 땅과 큰 도시를 늘리고, 전쟁에서 이기면 오릅니다." % [rank, total, sim.decades_text(sim.legacy.turns_left())],
				_legacy_parts(me.id), "%.0f"))
	var wars := sim.diplomacy.wars_of(me.id).size()
	if wars > 0:
		_stat("war", str(wars), ["전쟁 중", UiTheme.BAD], "우리가 치르는 전쟁", UiTheme.BAD)
	_pt = Prof.t()
	_refresh_ruler(me)
	Prof.add("    top: ruler card", _pt)
	# the figures were just rebuilt at full width: fold them again so a big
	# realm's bar never runs under the round buttons (changes go to the tooltip)
	_fit_top(get_viewport().get_visible_rect().size.x)


## One account in the top bar: icon, the figure, and the change under it in brackets.
func _stat(icon: String, big: String, small: Array, tip: String, col := UiTheme.IVORY) -> void:
	var h := _hbox(5)
	h.tooltip_text = tip
	h.mouse_filter = Control.MOUSE_FILTER_STOP
	var wrap := MarginContainer.new()
	wrap.add_theme_constant_override("margin_left", 7)
	wrap.add_theme_constant_override("margin_right", 7)
	wrap.mouse_filter = Control.MOUSE_FILTER_PASS
	wrap.tooltip_text = tip
	wrap.add_child(h)
	h.add_child(UiTheme.icon_rect(icon, 28))
	var v := _vbox(-3)
	v.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var a := UiTheme.label(big, "Figure")
	a.add_theme_font_size_override("font_size", 19)
	if col == UiTheme.IVORY and small.size() == 2 and small[1] == UiTheme.BAD:
		col = UiTheme.BAD
	a.add_theme_color_override("font_color", col)
	v.add_child(a)
	# the change under a figure only when it needs the eye: money and order
	# always, anything else only when it is going wrong (the rest is in the tooltip)
	if small.size() == 2 and small[1] != UiTheme.BAD and not icon in ["gold", "stability", "laurel", "war"]:
		small = []
	if small.size() == 2:
		var txt: String = small[0]
		var b := UiTheme.label("(%s)" % txt.replace("▲ ", "").replace("▼ ", ""), "Caption")
		b.add_theme_color_override("font_color", small[1])
		b.add_theme_font_size_override("font_size", 14)
		b.add_theme_color_override("font_outline_color", Color(0.02, 0.02, 0.02, 0.9))
		b.add_theme_constant_override("outline_size", 3)
		if UiTheme.bold != null and (small[1] == UiTheme.GOOD or small[1] == UiTheme.BAD):
			b.add_theme_font_override("font", UiTheme.bold)
		v.add_child(b)
		wrap.set_meta("small", b)
	h.add_child(v)
	wrap.set_meta("stat", icon)
	_top_stats.add_child(wrap)


## The ruler's card: portrait, a crimson name plate, and the realm at a glance.
var _ruler_key := ""

func _refresh_ruler(me: NationRegistry.Nation) -> void:
	if _ruler_box == null or not is_instance_valid(_ruler_box):
		return
	# the card is a dozen widgets; rebuild it only when something on it changed
	var key := "none"
	if me != null:
		key = "%d|%s|%s|%d|%s|%d|%d|%d|%d|%d|%d" % [me.id, str(me.ruler), me.gov, me.capital, str(me.exiled),
			int(me.stability), int(me.discontent), int(me.war_exhaustion), me.province_count,
			sim.military.units_of(me.id).size(), int(sim.total_pop(me.id) / 10.0)]
	if key == _ruler_key and _ruler_box.get_child_count() > 0:
		return
	_ruler_key = key
	_clear(_ruler_box)
	if me == null:
		_ruler_pic.texture = UiFrames.portrait(Color("4a4a4a"), "none", 1, 160)
		_ruler_box.add_child(UiTheme.label("지켜보는 중", "Heading"))
		_ruler_box.add_child(UiTheme.label("지도에서 나라를 누르면 그 나라의 사정이 나옵니다.", "Caption", true))
		return
	_ruler_pic.texture = _ruler_face(me, 160)
	var plate := Label.new()
	if me.ruler.is_empty():
		plate.text = "%s %s / %s" % [me.name, RULER_TITLE.get(me.gov, "통치자"), sim.rules.ideology_name(me.gov)]
	else:
		plate.text = "%s %s / %s" % [sim.rulers.title_of(me), sim.rulers.display_name(me), sim.rules.ideology_name(me.gov)]
	plate.add_theme_stylebox_override("normal", UiFrames.ribbon())
	plate.add_theme_font_override("font", UiTheme.display)
	# a consul with three names ran off the ribbon: long titles step down a size,
	# and anything still too long ends in … with the whole name on hover
	plate.add_theme_font_size_override("font_size", 16 if plate.text.length() <= 18 else 14)
	plate.add_theme_color_override("font_color", Color("fbeccb"))
	plate.clip_text = true
	plate.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	plate.tooltip_text = plate.text
	plate.mouse_filter = Control.MOUSE_FILTER_PASS
	_ruler_box.add_child(plate)
	if not me.ruler.is_empty():
		# age and the two traits, each with its effect in the tooltip
		var tr := _hbox(12)
		var ag := _hbox(4)
		ag.add_child(UiTheme.icon_rect("population", 16))
		ag.add_child(UiTheme.label("%d세" % int(me.ruler["age"]), "Caption"))
		ag.tooltip_text = ("나이 %d세. 앞으로 10년 안에 세상을 떠날 확률 %d%%" if sim.realtime else "나이 %d세. 한 턴은 10년입니다. 이번 턴을 넘기지 못할 확률 %d%%") % [int(me.ruler["age"]), int(sim.rulers.death_chance(me) * 100.0)]
		ag.mouse_filter = Control.MOUSE_FILTER_STOP
		tr.add_child(ag)
		for t in me.ruler.get("traits", []):
			var td: Dictionary = Rulers.TRAITS[t]
			var th := _hbox(4)
			th.add_child(UiTheme.icon_rect(String(td["icon"]), 16))
			var good: bool = t in Rulers.GOOD_TRAITS
			var tl := UiTheme.label(String(td["name"]), "Caption")
			tl.add_theme_color_override("font_color", UiTheme.GOOD if good else (UiTheme.BAD if t in ["sickly", "timid"] else UiTheme.IVORY))
			th.add_child(tl)
			th.tooltip_text = "%s: %s" % [td["name"], UiText.stats(td["stats"], sim)]
			th.mouse_filter = Control.MOUSE_FILTER_STOP
			tr.add_child(th)
		_ruler_box.add_child(tr)
	var g := GridContainer.new()
	g.columns = 2
	g.add_theme_constant_override("h_separation", 14)
	g.add_theme_constant_override("v_separation", 2)
	_ruler_box.add_child(g)
	var cap: String = sim.place_name(me.capital) if me.capital > 0 and not me.exiled else "망명 중"
	# four facts, large enough to read at a glance; the rest is in the ledger
	var rows := [
		["city", "%s" % cap, UiTheme.IVORY, "수도 %s\n인구 %s, 지역 %d개" % [cap, UiText.pop(sim.total_pop(me.id)), me.province_count]],
		["stability", "안정 %d" % int(me.stability), UiTheme.BAD if me.stability < 35 else UiTheme.GOOD, "안정: 낮으면 세금이 줄고 위기가 다가옵니다"],
		["discontent", "군 불만 %d%%" % int(me.discontent), UiTheme.BAD if me.discontent >= 50 else UiTheme.IVORY, "군 불만: 높으면 쿠데타 위험이 커집니다\n전쟁 피로 %d%%" % int(me.war_exhaustion)],
		["army", "부대 %d" % sim.military.units_of(me.id).size(), UiTheme.IVORY, "지도에서 깃발을 눌러 고르고, 오른쪽 클릭으로 보냅니다"],
	]
	g.add_theme_constant_override("v_separation", 3)
	g.add_theme_constant_override("h_separation", 22)
	for r in rows:
		var h := _hbox(6)
		h.tooltip_text = r[3]
		h.mouse_filter = Control.MOUSE_FILTER_STOP
		h.add_child(UiTheme.icon_rect(r[0], 20))
		var l := UiTheme.label(r[1])
		l.add_theme_font_size_override("font_size", 16)
		l.add_theme_color_override("font_color", r[2])
		h.add_child(l)
		g.add_child(h)


func _ruler_face(n: NationRegistry.Nation, px: int) -> Texture2D:
	var r: Dictionary = n.ruler
	return UiFrames.ruler_portrait({"robe": n.color.darkened(0.15), "culture": n.culture, "gov": n.gov,
		"age": int(r.get("age", 40)), "seed": int(r.get("seed", absi(n.tag.hash())))}, px)


## The command console: what still needs the player before the turn ends,
## or, when nothing does, what is under way.
func _refresh_attention() -> void:
	if _console == null or not is_instance_valid(_console):
		return
	_clear(_console)
	var me := sim.player_nation()
	if me != null and me.exiled:
		var ch := sim.politics.revival_chance(me)
		var l := UiTheme.label("다시 일어설 가능성: 턴마다 %d%%" % int(round(ch * 100.0)), "", true)
		l.tooltip_text = "옛 땅의 주인이 흔들리거나 전쟁 중일 때 봉기가 일어납니다.\n망명 정부 노선과 지지자에게 보낸 금이 가능성을 높입니다."
		_console.add_child(l)
		var why := sim.politics.can_fund_exile(me)
		var lv := sim.politics.exile_fund_level(me)
		var fb := _btn("지지자에게 금 보내기 (금 %d)" % int(sim.politics.exile_fund_cost(me)) if lv < Politics.EXILE_FUND_MAX else "지지자 준비 끝 (%d/%d)" % [lv, Politics.EXILE_FUND_MAX], "", func():
			if sim.politics.fund_exile(me):
				toast("옛 땅의 지지자들에게 금을 보냈습니다")
				refresh())
		fb.disabled = why != ""
		_live(fb, why, func() -> String: return sim.politics.can_fund_exile(me), false)
		fb.tooltip_text = "보낼 때마다 가능성 +6%%p, %d번까지. 나라를 되찾으면 지지자는 다시 흩어집니다.%s" % [Politics.EXILE_FUND_MAX, ("\n" + why) if why != "" else ""]
		_console.add_child(fb)
		return
	if me == null:
		_console.add_child(UiTheme.label("다음 턴을 눌러 역사가 흘러가는 것을 지켜보세요.", "Caption", true))
		return
	var items := []
	if me.research_tech == "":
		items.append(["research", "빈 연구 슬롯: 기술을 고르세요", "기술"])
	if me.route_node == "" and not me.exiled and not sim.politics.available_nodes(me).is_empty():
		items.append(["route", "빈 노선 슬롯: 노선을 고르세요", "노선"])
	var fr := float(me.last.get("food_ratio", 1.0))
	if fr < 1.0:
		items.append(["food", "식량이 모자랍니다 (%d%%)" % int(fr * 100.0), "나라"])
	if me.gold < 0.0:
		items.append(["gold", "금이 바닥났습니다", "나라"])
	if me.stability < 35.0:
		items.append(["stability", "안정이 위험합니다 (%d)" % int(me.stability), "정치"])
	var r: Dictionary = sim.politics.risks(me)
	for k in [[Politics.REVOLUTION, "revolution", "혁명"], [Politics.COUP, "coup", "쿠데타"], [Politics.CIVIL_WAR, "civil_war", "내전"]]:
		if float(r[k[0]]) >= 50.0:
			items.append([k[1], "%s 위험 %d" % [k[2], int(r[k[0]])], "정치"])
	for w in sim.diplomacy.wars_of(me.id):
		var ws := sim.diplomacy.warscore_for(w, me.id)
		if ws <= -40.0:
			var foe := sim.nation(sim.diplomacy.enemy_leader(w, me.id))
			items.append(["war", "%s 전쟁에서 밀립니다" % Simulation.jo(foe.name, "와"), "외교"])
	# the headline: the first thing to do, or the research under way
	var title := ""
	var progress := -1.0
	if not items.is_empty():
		title = items[0][1]
	elif me.research_tech != "":
		var tname: String = sim.rules.tech(me.research_tech).get("name", "")
		title = "%s 연구" % tname
		progress = me.research_progress / maxf(sim.economy.tech_cost(me, me.research_tech), 1.0)
	else:
		title = "할 일이 없습니다. 다음 턴으로"
	var tl := UiTheme.label(title, "", true)
	tl.add_theme_font_override("font", UiTheme.bold)
	tl.add_theme_font_size_override("font_size", 15)
	tl.add_theme_color_override("font_color", UiTheme.BAD if not items.is_empty() else UiTheme.IVORY)
	_console.add_child(tl)
	if progress >= 0.0:
		var pb := ProgressBar.new()
		pb.show_percentage = false
		pb.custom_minimum_size = Vector2(0, 12)
		pb.value = progress * 100.0
		pb.add_theme_stylebox_override("fill", UiFrames.bar_fill())
		pb.add_theme_stylebox_override("background", UiFrames.bar_track())
		_console.add_child(pb)
	for it in items.slice(1, 3) if not items.is_empty() else []:
		var b := UiTheme.icon_button(it[0], it[1], 18, "GhostButton")
		b.add_theme_color_override("font_color", UiTheme.BAD)
		b.add_theme_font_size_override("font_size", 13)
		var page: String = it[2]
		b.pressed.connect(func(): open_drawer(page))
		_console.add_child(b)
	if not items.is_empty():
		var first_page: String = items[0][2]
		var go := UiTheme.icon_button(items[0][0], "살펴보기", 18, "GhostButton")
		go.pressed.connect(func(): open_drawer(first_page))
		_console.add_child(go)
	var sep := HSeparator.new()
	_console.add_child(sep)
	var h := _hbox(8)
	h.add_child(UiTheme.icon_rect("army", 22))
	var units := sim.military.units_of(me.id).size()
	var dl := UiTheme.label("부대 %d" % units)
	dl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(dl)
	var wars := sim.diplomacy.wars_of(me.id).size()
	h.add_child(UiTheme.icon_rect("war", 18))
	var wl := UiTheme.label("전쟁 %d" % wars)
	wl.add_theme_color_override("font_color", UiTheme.BAD if wars > 0 else UiTheme.IVORY_DIM)
	h.add_child(wl)
	_console.add_child(h)


# ------------------------------------------------------------------ province card

func refresh_province() -> void:
	if _prov_box == null or not is_instance_valid(_prov_box):
		return
	_fill_province()
	_fit_province.call_deferred()


## The card hugs its content, between the top bar and the news.
func _fit_province() -> void:
	if _prov_scroll == null or not is_instance_valid(_prov_scroll):
		return
	_prov_scroll.custom_minimum_size = Vector2(PROV_W - 40.0, 0.0)
	var chrome := _prov_panel.get_combined_minimum_size().y
	var limit := root.size.y - _prov_panel.offset_top - BOTTOM_H - 12.0 - chrome
	_prov_scroll.custom_minimum_size = Vector2(PROV_W - 40.0, clampf(_prov_box.get_combined_minimum_size().y, 60.0, maxf(limit, 60.0)))
	_prov_panel.reset_size()
	_prov_panel.offset_bottom = _prov_panel.offset_top + _prov_panel.get_combined_minimum_size().y
	_card_clear_of_ledger()


## With the ledger open on a narrow (or large-scaled) screen the land card
## would lie over the ledger's right side: slide the card to the screen's
## right edge, and if that is not enough, narrow the ledger to what is left.
func _card_clear_of_ledger() -> void:
	if _prov_panel == null or not is_instance_valid(_prov_panel):
		return
	var w := float(_prov_panel.get_combined_minimum_size().x)
	w = maxf(w, PROV_W)
	var right := -60.0
	var led_open := _nation_panel != null and is_instance_valid(_nation_panel) and _nation_panel.visible
	if led_open and _prov_panel.visible:
		var vw := root.size.x
		var led_r := _nation_panel.offset_left + maxf(_nation_panel.get_combined_minimum_size().x, _nation_panel.offset_right - _nation_panel.offset_left)
		led_r = maxf(led_r, _nation_panel.get_global_rect().end.x)
		var over := led_r + 6.0 - (vw + right - w)
		if over > 0.0:
			right = minf(-2.0, right + over)
	if not is_equal_approx(_prov_panel.offset_right, right):
		_prov_panel.offset_left = right - w
		_prov_panel.offset_right = right


const UNIT_ICON := {"spearman": "spear", "archer": "bow", "chariot": "chariot", "swordsman": "army",
	"cavalry": "horse", "siege": "siege", "levy": "levy", "slinger": "sling", "light_cav": "horse",
	"horse_archer": "horse_archer", "elephant": "elephant", "trireme": "ship"}


## "+4.4" for a gain, "-1.2" for a loss; _chip colours them green and red.
func _plus(v: float, fmt: String) -> String:
	return ("+" if v >= 0.0 else "") + (fmt % v)


## A small "icon figure" chip with a tooltip, for the province card.
## A figure that starts with + or - is coloured green or red by itself.
func _chip(kind: String, text: String, tip: String, col := UiTheme.IVORY) -> Control:
	if col == UiTheme.IVORY and text.length() > 1:
		if text.begins_with("+") and text != "+0.0" and text != "+0.00":
			col = UiTheme.GOOD
		elif text.begins_with("-"):
			col = UiTheme.BAD
	var h := _hbox(3)
	h.mouse_filter = Control.MOUSE_FILTER_STOP
	h.tooltip_text = tip
	h.add_child(UiTheme.icon_rect(kind, 20))
	var l := UiTheme.label(text)
	l.add_theme_color_override("font_color", col)
	if UiTheme.bold != null and (col == UiTheme.GOOD or col == UiTheme.BAD):
		l.add_theme_font_override("font", UiTheme.bold)
	h.add_child(l)
	return h


## A tile you cannot pay for is red; one that is ready is green-edged.
func _cost_tint(b: Button, why: String) -> void:
	var short := why.contains("금") or why.contains("생산") or why.contains("인력") or why.contains("모자")
	if why == "":
		b.add_theme_color_override("font_color", UiTheme.GOOD.lerp(UiTheme.IVORY, 0.35))
		b.add_theme_color_override("icon_normal_color", Color.WHITE)
	elif short:
		b.add_theme_color_override("font_disabled_color", UiTheme.BAD)
		b.tooltip_text = b.tooltip_text


## Buttons that cost gold, production or men. The panels are rebuilt only
## now and then (once a month in real time, and never while the mouse rests
## on them), so a button stayed grey for weeks after the money came in.
## These are checked again whenever the player's purse changes.
var _live_btns: Array = []     # [Button, why at creation, Callable -> why now]
var _live_sig := ""
var _live_t := 0.0


## Keeps b's grey/lit state and its reason line in step with the purse.
## why is the reason it was built with; check gives the reason now.
func _live(b: Button, why: String, check: Callable, tint := true) -> void:
	b.set_meta("live_why", why)
	b.set_meta("live_tint", tint)
	if _live_btns.size() > 300:
		_live_btns = _live_btns.filter(func(e): return is_instance_valid(e[0]) and not (e[0] as Node).is_queued_for_deletion())
	_live_btns.append([b, why, check])


## Re-asks every live button whether it can be pressed now. Cheap: runs only
## when the player's gold, production or manpower moved (or when forced).
func recheck_costs(force := false) -> void:
	var me := sim.player_nation() if sim != null else null
	if me == null or _live_btns.is_empty():
		return
	var sig := "%d|%d|%d" % [floori(me.gold), floori(me.production), floori(me.manpower)]
	if sig == _live_sig and not force:
		return
	_live_sig = sig
	var keep := []
	for e in _live_btns:
		if not is_instance_valid(e[0]) or (e[0] as Node).is_queued_for_deletion():
			continue
		var b: Button = e[0]
		keep.append(e)
		if not b.is_inside_tree():
			continue
		if not b.has_meta("live_base"):
			# what the tooltip says without its reason line, worked out once
			var w0: String = e[1]
			var tt := String(b.tooltip_text)
			var sep := "\n\n"
			if w0 != "" and tt.ends_with(w0):
				tt = tt.substr(0, tt.length() - w0.length())
				sep = ""
				while tt.ends_with("\n"):
					tt = tt.substr(0, tt.length() - 1)
					sep += "\n"
			b.set_meta("live_base", tt)
			b.set_meta("live_sep", sep if sep != "" else "\n\n")
		var why: String = (e[2] as Callable).call()
		if why == String(b.get_meta("live_why", "")):
			continue
		b.set_meta("live_why", why)
		b.disabled = why != ""
		var base := String(b.get_meta("live_base"))
		b.tooltip_text = (base + (String(b.get_meta("live_sep")) + why if base != "" else why)) if why != "" else base
		if bool(b.get_meta("live_tint", true)):
			if why != "":
				b.remove_theme_color_override("font_color")
				b.remove_theme_color_override("icon_normal_color")
			_cost_tint(b, why)
	_live_btns = keep


## Which fold of the province card is open: "짓기" or "모병". One at a time keeps the card short.
var _prov_open := "짓기"


## A header that opens and shuts its block; returns whether the block is open.
func _fold(parent: Control, kind: String, title: String, count: int) -> bool:
	var open := _prov_open == title
	var b := Button.new()
	b.flat = true
	b.focus_mode = Control.FOCUS_NONE
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.icon = UiIcons.tex(kind, 18, UiTheme.cat(kind).lerp(UiTheme.IVORY, 0.35))
	b.text = "%s  %s" % [title, ("▾" if open else "▸  %d가지" % count)]
	b.add_theme_color_override("font_color", UiTheme.cat(kind).lerp(UiTheme.IVORY, 0.35))
	b.add_theme_color_override("font_hover_color", UiTheme.IVORY)
	b.add_theme_font_size_override("font_size", 17)
	b.tooltip_text = "눌러서 접거나 펼칩니다"
	b.pressed.connect(func():
		_prov_open = "" if open else title
		_fill_province())
	parent.add_child(b)
	return open


func _section(parent: Control, kind: String, title: String) -> void:
	var h := _hbox(6)
	h.add_child(UiTheme.icon_rect(kind, 18))
	var l := UiTheme.label(title, "Lead")
	l.add_theme_color_override("font_color", UiTheme.cat(kind).lerp(UiTheme.IVORY, 0.35))
	h.add_child(l)
	parent.add_child(h)


func _fill_province() -> void:
	_clear(_prov_box)
	var pid := selected_pid
	_prov_panel.visible = pid != 0
	if pid == 0:
		return
	var p := sim.map.get_province(pid)
	var owner := sim.nation(sim.nations.owner_of[pid])
	var ctrl := sim.nation(sim.controller[pid])
	var terrain: Dictionary = sim.map.terrain_of(pid)

	# header: owner's arms, the province, its land
	var head := _hbox(10)
	_prov_box.add_child(head)
	var arms := TextureRect.new()
	arms.texture = UiIcons.arms(owner.tag, owner.color, 48) if owner else UiIcons.tex("settle", 40, UiTheme.IVORY_DIM)
	arms.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	arms.custom_minimum_size = Vector2(48, 48)
	arms.tooltip_text = owner.name if owner else "주인 없는 땅"
	head.add_child(arms)
	var hv := _vbox(-2)
	hv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(hv)
	# the era's town name heads the card; today's name, when different, is a hint at where it is
	var place := sim.place_name(pid)
	var today := sim.plain_province_name(pid)
	hv.add_child(UiTheme.label(place, "Heading", true))
	hv.add_child(UiTheme.label("%s, %s%s%s" % [owner.name if owner else "주인 없는 땅", terrain.get("name", ""), ", 바닷가" if p.get("coastal", false) else "",
		(", 오늘날 " + today) if today != place and today != "" else ""], "Caption", true))
	var pr := Ethnicity.ranked(sim.ethnicity.people_at(pid))
	if not pr.is_empty():
		var cr := Ethnicity.ranked(sim.ethnicity.culture_at(pid))
		var pl := UiTheme.label("사는 사람: %s\n문화: %s" % [_share_text(pr, func(k): return sim.ethnicity.eth_name(k), 3),
			_share_text(cr, func(k): return sim.ethnicity.culture_name(k), 2)], "Caption", true)
		pl.set_meta("ui_name", "지역 민족 분포")
		pl.tooltip_text = "민족은 사람들의 뿌리, 문화는 살아가는 방식입니다. 다스리는 나라의 문화는 수십 년, 민족은 수백 년에 걸쳐 스며듭니다."
		hv.add_child(pl)
	if ctrl != null and owner != null and ctrl.id != owner.id:
		var occ := _chip("war", "%s 점령 중" % ctrl.name, "적이 이 땅을 차지하고 있습니다. 세금과 생산이 끊기고 식량이 줄어듭니다.", UiTheme.BAD)
		_prov_box.add_child(occ)

	# the town: Civ-style banner line
	var c := sim.cities.main_city(pid)
	var u: float = sim.urban[pid] if sim.urban.size() > pid else 0.0
	var town := _hbox(8)
	_prov_box.add_child(town)
	var sc := sim.cities.size_class(pid)
	town.add_child(UiTheme.icon_rect("city", 22 + sc * 4))
	var tv := _vbox(0)
	town.add_child(tv)
	var tname := UiTheme.label(sim.cities.town_name(pid) + ("  (위대한 도시)" if not c.is_empty() and c.get("great", false) else ""), "Lead")
	tname.add_theme_color_override("font_color", UiTheme.cat("city").lightened(0.15))
	tv.add_child(tname)
	var share := u / maxf(sim.pop[pid], 0.001)
	tv.add_child(UiTheme.label("%s, 도시 인구 %s (%d%%)" % [sim.cities.size_name(pid), UiText.pop(u), int(share * 100.0)], "Caption"))
	if owner != null:
		var ts := sim.cities.target_share(pid, owner)
		var tip := _parts_tip("도시가 향하는 비율 %d%% (지금 %d%%)\n조금씩 다가갑니다." % [int(float(ts[0]) * 100.0), int(share * 100.0)], ts[1], "%+.2f")
		town.tooltip_text = tip
		town.mouse_filter = Control.MOUSE_FILTER_STOP
	if owner != null:
		var csb := UiTheme.icon_button("build", "도시 화면", 18, "GhostButton")
		csb.tooltip_text = "이 도시의 식량·생산·금, 성장, 공사와 대기열, 지을 것을 한 화면에서 봅니다."
		csb.pressed.connect(func(): CityScreen.open(self, pid))
		_prov_box.add_child(csb)
	var others := sim.cities.cities_in(pid)
	if others.size() > 1:
		var names := []
		for k in range(1, others.size()):
			names.append(others[k]["name"])
		_prov_box.add_child(UiTheme.label("그 밖의 도시: " + ", ".join(names), "Caption", true))

	# figures as chips
	var chips := HFlowContainer.new()
	chips.add_theme_constant_override("h_separation", 14)
	_prov_box.add_child(chips)
	var cap := sim.economy.pop_cap(pid, owner)
	chips.add_child(_chip("population", UiText.pop(sim.pop[pid]), "인구 %s, 한도 %s\n농촌이 농사짓고, 도시는 세금과 연구를 냅니다." % [UiText.pop(sim.pop[pid]), UiText.pop(cap)]))
	if owner != null:
		var y := sim.economy.province_yield(pid, owner)
		var fsur := float(y["food"]) - float(y["need"])
		var food_tip := "식량 (만 명분): 거두는 %s, 먹는 %s" % [UiText.num(float(y["food"]) / 10.0), UiText.num(float(y["need"]) / 10.0)]
		if float(y.get("river_food", 0.0)) > 0.0:
			food_tip += "\n%s 강가의 기름진 땅: ▲ +%s (+%d%%)" % [Rivers.river_name(pid), UiText.num(float(y["river_food"]) / 10.0), int(Rivers.FOOD_BONUS * 100.0)]
		chips.add_child(_chip("food", ("+" if fsur >= 0 else "") + UiText.num(fsur / 10.0), food_tip, UiTheme.GOOD if fsur >= 0 else UiTheme.BAD))
		chips.add_child(_chip("gold", _plus(float(y["tax"]), "%.1f"), _parts_tip("세금 (%s)" % sim.each_word(), [["기본", y["tax_base"]], ["농촌", y["tax_rural"]], ["도시", y["tax_town"]], ["건물, 기술 ×%.2f" % y["tax_mult"], (y["tax_base"] + y["tax_rural"] + y["tax_town"]) * (y["tax_mult"] - 1.0)]])))
		chips.add_child(_chip("production", _plus(float(y["production"]), "%.1f"), _parts_tip("생산 (%s)" % sim.each_word(), [["기본 (지형)", y["prod_base"]], ["농촌", y["prod_rural"]], ["도시 공방", y["prod_town"]], ["건물, 기술 ×%.2f" % y["prod_mult"], (y["prod_base"] + y["prod_rural"] + y["prod_town"]) * (y["prod_mult"] - 1.0)]])))
		chips.add_child(_chip("manpower", _plus(float(y["manpower"]), "%.2f"), "인력 (%s, 천 명)" % sim.each_word()))
	if sim.realtime and sim.campaign.siege_prog.has(pid):
		var sg := ProgressChip.siege_state(sim, pid)
		chips.add_child(ProgressChip.make("siege", "포위", sg["frac"], sg["text"], "성이 포위되어 굶고 있습니다. 링이 다 차면 성이 함락됩니다.", UiTheme.BAD, 22.0))
	elif sim.siege[pid] > 0:
		chips.add_child(_chip("siege", "포위 %d턴" % sim.siege[pid], "포위가 길어지면 성이 함락됩니다.", UiTheme.BAD))
	if owner != null and sim.military.harbor_blockaded(pid):
		chips.add_child(_chip("siege", "해상 봉쇄 ▼", "적 함대가 항구를 막고 있습니다.\n바닷길 교역이 끊겨 세금과 생산이 ▼%d%% 줄어듭니다.\n바다로 오던 식량도 끊겨 이곳에서 먹일 수 있는 부대가 ▼%d 줄어듭니다.\n포위된 성이면 더 빨리 함락됩니다.\n우리 배로 적 함대를 쫓아내세요." % [roundi((1.0 - sim.economy.BLOCKADE_KEEP) * 100.0), int(sim.military.BLOCKADE_SUPPLY)], UiTheme.BAD))

	# a new city: our province with no town on record (CityFounding); named by the land, not by us
	var fme := sim.player_nation()
	if fme != null and owner == fme and sim.cities.cities_in(pid).is_empty():
		var fwhy := CityFounding.can_found(sim, fme, pid)
		var fname := CityFounding.name_for(sim, fme.id, pid)
		var fb := UiTheme.icon_button("build", "새 도시 세우기: %s" % fname, 18, "GhostButton")
		fb.disabled = fwhy != ""
		fb.tooltip_text = "이 땅에 도시를 세웁니다. 이름은 땅과 우리 민족에 따라 정해집니다.\n금 %d, 생산 %d\n사람들이 도시로 모여들어, 4만 명이 넘으면 큰 도시가 됩니다.%s" % [int(CityFounding.GOLD), int(CityFounding.PROD), ("\n\n" + fwhy) if fwhy != "" else ""]
		_cost_tint(fb, fwhy)
		_live(fb, fwhy, func() -> String: return CityFounding.can_found(sim, sim.player_nation(), pid))
		fb.pressed.connect(func():
			var made := CityFounding.found(sim, sim.player_nation(), pid)
			if not made.is_empty():
				Sfx.play("build")
				toast("새 도시 %s 세웠습니다" % Simulation.jo(String(made["name"]), "를"))
			refresh())
		_prov_box.add_child(fb)

	# buildings: what stands, what is being built
	var built := HFlowContainer.new()
	built.add_theme_constant_override("h_separation", 4)
	for bi in sim.rules.buildings.size():
		if (sim.buildings[pid] >> bi) & 1 == 1:
			var bd: Dictionary = sim.rules.buildings[bi]
			var r := UiTheme.icon_rect(bd["id"], 30)
			r.mouse_filter = Control.MOUSE_FILTER_STOP
			r.tooltip_text = "%s (지어져 있음)\n%s" % [bd["name"], UiText.stats(bd.get("stats", {}), sim)]
			built.add_child(r)
	if built.get_child_count() > 0:
		_prov_box.add_child(built)
	if sim.build_item[pid] >= 0:
		var bd2: Dictionary = sim.rules.buildings[sim.build_item[pid]]
		var bst := ProgressChip.build_state(sim, pid)
		var owed := float(sim.build_owed[pid])
		var wait := CityWorks.stalled(sim, pid)
		_prov_box.add_child(ProgressChip.make(bd2["id"], ("%s: 생산 기다리는 중" if wait else "%s 짓는 중") % bd2["name"], bst["frac"], bst["text"],
				"%s 공사 중, %s 남음\n남은 공사량 %d (나라의 생산에서 달마다 나누어 냅니다)%s" % [bd2["name"], sim.economy.time_text(sim.build_left[pid]), int(owed),
				"\n생산이 모자라 이번 달은 멈췄습니다. 먼저 시작한 공사부터 생산을 받습니다." if wait else ""]))
		var me2 := sim.player_nation()
		if me2 != null and int(sim.build_by[pid]) == me2.id:
			var bc := CityWorks.buy_cost(sim, pid)
			var why_b := CityWorks.can_buy(sim, me2, pid)
			var bb := UiTheme.button("금 %d로 지금 완공 (구매)" % bc)
			bb.disabled = why_b != ""
			_live(bb, why_b, func() -> String: return CityWorks.can_buy(sim, me2, pid))
			bb.tooltip_text = "남은 공사를 금으로 사서 바로 끝냅니다." + (("\n\n" + why_b) if why_b != "" else "")
			bb.pressed.connect(func():
				if CityWorks.buy(sim, me2, pid):
					Sfx.play("coin")
					toast("%s 완공" % bd2["name"])
					refresh())
			_prov_box.add_child(bb)
		var qd := CityWorks.queue_of(sim, pid)
		if not qd.is_empty():
			var qrow := HFlowContainer.new()
			qrow.add_theme_constant_override("h_separation", 4)
			qrow.add_child(UiTheme.label("대기열", "Caption"))
			for qi in qd.size():
				var qb: Dictionary = sim.rules.buildings[int(qd[qi])]
				var qbtn := UiTheme.button("%d. %s ✕" % [qi + 1, qb["name"]])
				qbtn.tooltip_text = "%s: 앞의 공사가 끝나면 저절로 시작합니다. 누르면 대기열에서 뺍니다." % qb["name"]
				var k := qi
				qbtn.pressed.connect(func():
					CityWorks.dequeue(sim, pid, k)
					refresh())
				qrow.add_child(qbtn)
			_prov_box.add_child(qrow)
	elif sim.build_item[pid] == -2:
		var sst := ProgressChip.build_state(sim, pid)
		_prov_box.add_child(ProgressChip.make("settle", "개척 중", sst["frac"], sst["text"],
				"개척 중, %s 남음" % sim.economy.time_text(sim.build_left[pid])))

	var me := sim.player_nation()
	# armies here: who, under whom, fed or starving, and what they are doing
	if sim.era_rule("war_mode") == "units":
		_army_block(pid, me)
	if me == null or me.exiled:
		return
	# actions on own land: picture tiles
	if owner == me:
		var tiles := HFlowContainer.new()
		tiles.add_theme_constant_override("h_separation", 6)
		tiles.add_theme_constant_override("v_separation", 6)
		var wtiles := HFlowContainer.new()
		wtiles.add_theme_constant_override("h_separation", 6)
		wtiles.add_theme_constant_override("v_separation", 6)
		for b in sim.rules.buildings:
			var bid: String = b["id"]
			if not sim.economy.fits_land(pid, b):
				continue          # no harbor offered inland
			var why := sim.economy.can_build(me, pid, bid)
			if b.get("wonder", false):
				if why == "수도나 위대한 도시에만 세울 수 있습니다" or why.ends_with("연구가 필요합니다") or why == "이 시대의 건물이 아닙니다":
					continue
				var wt := UiTheme.tile(bid, "%s\n공사량 %d" % [b["name"], int(CityWorks.work_of(b))])
				wt.disabled = why != ""
				_cost_tint(wt, why)
				_live(wt, why, func() -> String: return sim.economy.can_build(me, pid, bid))
				wt.tooltip_text = "%s (불가사의), %s\n%s\n\n%s\n나라 전체: %s\n명성 +%d\n\n세상에 하나뿐입니다. 다른 나라가 먼저 세우면 들인 생산의 절반만 돌려받습니다.%s" % [
					b["name"], sim.economy.time_text(sim.economy.build_time(b)), b.get("desc", ""), "공사량 %d (나라의 생산에서 달마다 냅니다)" % int(CityWorks.work_of(b)),
					UiText.stats(b.get("national", {}), sim), int(b.get("fame", 0)), ("\n\n" + why) if why != "" else ""]
				wt.pressed.connect(func():
					if sim.economy.build(me, pid, bid):
						Sfx.play("fame")
						toast("%s 공사를 시작했습니다. 온 세상이 지켜봅니다" % b["name"])
						refresh())
				wtiles.add_child(wt)
				continue
			if why in ["이미 있습니다", "이 시대의 건물이 아닙니다", "해안에만 지을 수 있습니다"]:
				continue
			if why.ends_with("연구가 필요합니다"):
				continue
			var work := int(CityWorks.work_of(b))
			var busy := why == "다른 공사 중입니다"
			if busy:
				why = CityWorks.can_queue(sim, me, pid, bid)
			var own_name := PeopleTraits.building_name(sim, me.id, bid, String(b["name"]))
			var t := UiTheme.tile(bid, "%s\n%s %d" % [own_name, "대기열" if busy else "공사량", work])
			t.disabled = why != ""
			_cost_tint(t, why)
			if busy:
				_live(t, why, func() -> String: return CityWorks.can_queue(sim, me, pid, bid))
			else:
				_live(t, why, func() -> String: return sim.economy.can_build(me, pid, bid))
			t.tooltip_text = "%s %s, %s\n공사량 %d: 돈을 먼저 내지 않고, 나라의 생산에서 달마다 나누어 냅니다. 금으로 남은 공사를 사서 바로 끝낼 수도 있습니다.\n%s%s" % [b["name"], "대기열에 넣기" if busy else "짓기",
				sim.economy.time_text(sim.economy.build_time(b)), work, UiText.stats(b.get("stats", {}), sim), ("\n\n" + why) if why != "" else ""]
			if own_name != String(b["name"]):
				var pb: Dictionary = PeopleTraits.of_nation(sim, me.id).get("building", {})
				t.tooltip_text = "%s: 우리 민족의 %s. %s\n더해지는 효과: %s\n\n" % [own_name, b["name"], pb.get("desc", ""), PeopleTraits.stats_text(pb.get("stats", {}))] + t.tooltip_text
			t.pressed.connect(func():
				if busy:
					if CityWorks.enqueue(sim, me, pid, bid):
						Sfx.play("build")
						toast("%s: 대기열에 넣었습니다" % b["name"])
						refresh()
				elif sim.economy.build(me, pid, bid):
					Sfx.play("build")
					toast("%s 공사를 시작했습니다" % b["name"])
					refresh())
			tiles.add_child(t)
		if wtiles.get_child_count() > 0:
			if _fold(_prov_box, "laurel", "불가사의", wtiles.get_child_count()):
				_prov_box.add_child(wtiles)
			else:
				wtiles.queue_free()
		else:
			wtiles.queue_free()
		if tiles.get_child_count() > 0:
			if _fold(_prov_box, "production", "짓기", tiles.get_child_count()):
				_prov_box.add_child(tiles)
			else:
				tiles.queue_free()
		if sim.era_rule("war_mode") == "units":
			var ug := HFlowContainer.new()
			ug.add_theme_constant_override("h_separation", 6)
			ug.add_theme_constant_override("v_separation", 6)
			for ti in sim.rules.units.size():
				var d: Dictionary = sim.rules.units[ti]
				if d.has("requires_tech") and not me.techs.has(d["requires_tech"]):
					continue
				if (d.has("cultures") or d.has("tags") or d.has("replaces") or d.has("upgrades_from") or UnitLines.superseded_by(sim, me, ti) >= 0) and sim.military.unit_available(me, ti) != "":
					continue   # another people's unit, or one a better kind replaced
				var why2 := sim.military.can_recruit(me, pid, ti)
				var tix: int = ti
				var ub := UiTheme.tile(UNIT_ICON.get(String(d.get("id", "")), "army"), "%s\n금%d 인%d" % [d["name"], int(d["cost_gold"]), int(d["manpower"])])
				ub.icon = UiIcons.tex(UNIT_ICON.get(String(d.get("id", "")), "army"), 32, UiTheme.cat("army"))
				ub.disabled = why2 != ""
				_cost_tint(ub, why2)
				_live(ub, why2, func() -> String: return sim.military.can_recruit(me, pid, tix))
				ub.tooltip_text = ("%s 모집 (" + ("훈련 %d주" % sim.campaign.train_weeks(ti) if sim.realtime else "다음 턴에 나옵니다") + ")\n공격 %d, 방어 %d, 이동 %d\n%s, 유지비 %.1f%s") % [d["name"], d["attack"], d["defense"], d["moves"], UiText.cost(d["cost_gold"], d["cost_prod"], d["manpower"]), d["upkeep"], ("\n\n" + why2) if why2 != "" else ""]
				if d.get("naval", false):
					ub.tooltip_text += "\n배는 항구(건물)가 있는 해안 도시에서만 만듭니다. 같은 항구의 배는 함대로 묶을 수 있습니다"
				var res := sim.military.resource_of(ti) if sim.realtime else ""
				if res != "":
					ub.tooltip_text += "\n%s: %d / %d 부대분 (땅에서 나옵니다)" % [Military.RESOURCE_NAME[res],
						sim.military.resource_used(me, res), sim.military.resource_supply(me, res)]
				ub.pressed.connect(func():
					if sim.military.recruit(me, pid, tix):
						Sfx.play("recruit")
						toast("%s 모집했습니다" % Simulation.jo(d["name"], "를"))
						refresh())
				ug.add_child(ub)
			if ug.get_child_count() > 0:
				if _fold(_prov_box, "army", "모병", ug.get_child_count()):
					_prov_box.add_child(ug)
				else:
					ug.queue_free()
			if sim.realtime:
				_training_rows(me, pid)
	elif owner == null and sim.era == "ancient":
		var cc := sim.economy.settle_cost(pid)
		var why3 := sim.economy.can_settle(me, pid)
		var st := UiTheme.tile("settle", "개척하기\n금%d 생%d" % [int(cc["gold"]), int(cc["production"])])
		st.disabled = why3 != ""
		_cost_tint(st, why3)
		_live(st, why3, func() -> String: return sim.economy.can_settle(me, pid))
		st.tooltip_text = ("%s 뒤 우리 땅이 됩니다.\n" % sim.economy.time_text(6 if sim.realtime else 2) + "%s%s") % [UiText.cost(cc["gold"], cc["production"]), ("\n\n" + why3) if why3 != "" else ""]
		st.pressed.connect(func():
			if sim.economy.settle(me, pid):
				toast("개척을 시작했습니다")
				refresh())
		var sf := HFlowContainer.new()
		sf.add_child(st)
		if SettlePicker.ON and me != null:
			var spk := settle_pick()
			var mk := UiTheme.tile("settle", "고른 것\n빼기" if spk.is_marked(pid) else "여러 곳\n고르기")
			mk.tooltip_text = "개척할 땅을 여러 곳 골라 한 번에 시작합니다. 지도에서 Shift+클릭으로도 고릅니다."
			mk.pressed.connect(func():
				spk.toggle(pid)
				refresh())
			sf.add_child(mk)
		_prov_box.add_child(sf)


# ------------------------------------------------------------------ armies on the province card

const STANCE := [["", "hold", "대기", "명령을 내릴 때까지 그 자리를 지킵니다. 머물수록 참호를 파서 방어가 좋아집니다."],
	["attack", "war", "공격", "가까운 적 땅과 적군을 찾아 스스로 진격합니다. 컴퓨터와 같은 판단으로 꾸준히 움직입니다."],
	["defend", "walls", "방어", "우리 땅에 들어온 적을 쫓아내고, 수도가 위험하면 돌아옵니다."]]


func _army_block(pid: int, me: NationRegistry.Nation) -> void:
	var here := sim.military.units_at(pid)
	if me != null and not sim.military.sees(me.id, pid):
		_prov_box.add_child(_chip("fog", "안개 속: 이곳 군대는 보이지 않습니다", "우리 땅이나 우리 군대 옆이어야 적군이 보입니다.", UiTheme.IVORY_DIM))
		return
	if sim.civ.on():
		_civ_units_block(pid, me, here)
		return
	if sim.realtime:
		var lf := sim.campaign.fight_at(pid)
		if not lf.is_empty():
			_live_battle(lf, me)
	var groups := {}
	for un_ in here:
		var nid := int(un_["n"])
		if not groups.has(nid):
			groups[nid] = []
		(groups[nid] as Array).append(un_)
	if not groups.is_empty():
		_section(_prov_box, "army", "군대")
	var mine: Array = groups.get(me.id, []) if me != null else []
	for nid in groups:
		var list: Array = groups[nid]
		var un := sim.nation(nid)
		var types := {}
		var hp := 0.0
		for u in list:
			var tn: String = ("용병 " if u.get("merc", false) else "") + String(sim.military.unit_def(u)["name"])
			types[tn] = int(types.get(tn, 0)) + 1
			hp += float(u["hp"])
		var parts := []
		for tn in types:
			parts.append("%s %d" % [tn, types[tn]])
		var gh := _hbox(6)
		var ar := TextureRect.new()
		ar.texture = UiIcons.arms(un.tag, un.color, 24) if un else null
		ar.custom_minimum_size = Vector2(24, 24)
		gh.add_child(ar)
		var gl := UiTheme.label("%s: %s" % [un.name if un else "?", ", ".join(parts)], "Caption", true)
		gl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		gh.add_child(gl)
		var hpv := hp / list.size()
		var hl := UiTheme.label("체력 %d" % int(hpv), "Caption")
		hl.add_theme_color_override("font_color", UiTheme.GOOD if hpv >= 70.0 else (UiTheme.IVORY if hpv >= 40.0 else UiTheme.BAD))
		gh.add_child(hl)
		_prov_box.add_child(gh)
		var g := sim.officers.commander(nid, pid)
		if not g.is_empty():
			var tips := []
			for t in g["traits"]:
				tips.append("%s: %s" % [Generals.TRAITS.get(t, {}).get("name", t), Generals.TRAITS.get(t, {}).get("desc", "")])
			var tip := "장군 %s\n지휘 %d: 전투 +%d%%\n%s\n충성 %d, 명성 %d%s" % [g["name"], int(g["skill"]), 6 * int(g["skill"]),
				"\n".join(tips), int(g["loyalty"]), int(g["fame"]),
				"\n!명성이 충성보다 높아 쿠데타를 꿈꿀 수 있습니다" if float(g["fame"]) > float(g["loyalty"]) else ""]
			_prov_box.add_child(_chip("general", "%s  %s  %s" % [g["name"], "★".repeat(int(g["skill"])), sim.officers.trait_names(g)], tip, UiTheme.GILT))
		elif me != null and nid == me.id:
			_prov_box.add_child(_chip("general", "장군 없음: 사기 -10%", "이끄는 장군이 없으면 전투에서 사기가 10% 낮습니다.\n아래 '장군 고용'으로 장군을 붙이세요.", UiTheme.BAD))
	if not mine.is_empty():
		_my_army_controls(pid, me, mine)
	# a siege of an enemy town we are sitting outside
	if me != null and sim.controller[pid] != me.id and sim.diplomacy.at_war_with(me.id, sim.controller[pid]) \
			and (sim.has_building(pid, "walls") or sim.has_building(pid, "fort")) and not sim.military.besiegers(me.id, pid).is_empty():
		var need := sim.military.siege_need(pid)
		if sim.realtime:
			var prog := float(sim.campaign.siege_prog.get(pid, 0.0))
			var weeks_left := ceili(maxf(float(need) - prog, 0.0) * Campaign.SIEGE_WEEKS_PER_LEVEL)
			_prov_box.add_child(_bar(prog / maxf(need, 1) * 100.0, "포위 중: 성 안이 굶주립니다. 함락까지 약 %d주" % weeks_left, UiTheme.cat("army")))
		else:
			_prov_box.add_child(_bar(float(sim.siege[pid]) / maxf(need, 1) * 100.0, "포위 %d/%d턴: 성 안이 굶주립니다" % [sim.siege[pid], need], UiTheme.cat("army")))
		var why := sim.military.can_assault(me.id, pid)
		var odds := sim.military.assault_odds(me.id, pid)
		var ab := UiTheme.icon_button("assault", "성벽 강습 (승산 %d%%)" % int(clampf(_assault_chance(odds), 0.0, 1.0) * 100.0), 20, "DangerButton")
		ab.disabled = why != ""
		ab.tooltip_text = "기다리지 않고 지금 성벽을 오릅니다. 지면 큰 피해를 입습니다.\n공성병기 +200%%, 공성 전문가 장군 +25%%\n성벽과 수비대가 굶을수록 약해집니다.%s" % (("\n\n" + why) if why != "" else "")
		ab.pressed.connect(func():
			sim.military.assault(me.id, pid)
			var rep := sim.military.last_battle_at(pid)
			refresh()
			if not rep.is_empty():
				show_battle(rep))
		_prov_box.add_child(ab)
	var last := sim.military.last_battle_at(pid)
	if not last.is_empty() and sim.turn - int(last["turn"]) <= 3:
		var won_by: String = last["a"]["name"] if last["winner"] == "a" else last["d"]["name"]
		var lb := UiTheme.icon_button("army", "전투 기록: %s 승리 (%s)" % [won_by, last["year"]], 18, "GhostButton")
		lb.pressed.connect(func(): show_battle(last))
		_prov_box.add_child(lb)


## A battle being fought here, day by day: both sides' strength and order,
## which way it is going, and the reasons, green where they help our side and
## red where they help the enemy (▲ ▼ for those who cannot tell the colours).
func _live_battle(f: Dictionary, me: NationRegistry.Nation) -> void:
	var an := sim.nation(int(f["an"]))
	var dn := sim.nation(int(f["dn"]))
	var ours_a := me != null and (int(f["an"]) == me.id or sim.diplomacy.allied(me.id, int(f["an"])))
	var ours_d := me != null and (int(f["dn"]) == me.id or sim.diplomacy.allied(me.id, int(f["dn"])))
	_section(_prov_box, "war", "전투 %d일째, %s" % [int(f["days"]) + 1, "화살을 주고받는 중" if String(f.get("phase", "")) == "skirmish" else "전열이 맞붙음"])
	var odds := float(f.get("odds", 0.5))
	var lead := ""
	if absf(odds - 0.5) < 0.06:
		lead = "팽팽합니다"
	else:
		var winner := an if odds > 0.5 else dn
		lead = "%s 우세" % (winner.name if winner else "?")
	var mine_ahead := (odds > 0.5 and ours_a) or (odds < 0.5 and ours_d)
	if DisplayPrefs.simple():
		_live_battle_simple(f, an, dn, ours_a, ours_d, odds, me)
		return
	var lead_l := UiTheme.label("%s (공격 측 %d%%)" % [lead, int(round(odds * 100.0))], "", true)
	if ours_a or ours_d:
		lead_l.add_theme_color_override("font_color", UiTheme.GOOD if mine_ahead else (UiTheme.BAD if absf(odds - 0.5) >= 0.06 else UiTheme.IVORY))
	_prov_box.add_child(lead_l)
	for side in [["a", an, ours_a, "공격"], ["d", dn, ours_d, "방어"]]:
		var k: String = side[0]
		var sn: NationRegistry.Nation = side[1]
		var col: Color = UiTheme.GOOD if side[2] else (UiTheme.BAD if (ours_a or ours_d) else (sn.color if sn else UiTheme.IVORY))
		var gen: String = String(f.get(k + "_gen", ""))
		_prov_box.add_child(UiTheme.label("%s %s: %d개 부대%s" % [side[3], sn.name if sn else "?", int(f.get(k + "_n", 0)), (", 장군 " + gen) if gen != "" else ""], "Caption", true))
		var row := _hbox(6)
		var b1 := _bar(float(f.get(k + "_str", 1.0)) * 100.0, "병력 %d%%" % int(float(f.get(k + "_str", 1.0)) * 100.0), col)
		b1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b1.tooltip_text = "남은 병사의 비율입니다. 줄면 싸우는 힘도 줄어듭니다."
		var b2 := _bar(float(f.get(k + "_org", 1.0)) * 100.0, "조직력 %d%%" % int(float(f.get(k + "_org", 1.0)) * 100.0), Color("9fc6d8"))
		b2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b2.tooltip_text = "대열과 사기가 얼마나 남았는지입니다. 사단의 조직력이 바닥나면 그 사단은 혼자 전투에서 빠지고, 뒤에서 기다리던 사단이 들어옵니다."
		row.add_child(b1)
		row.add_child(b2)
		_prov_box.add_child(row)
		var hoi: Dictionary = f.get("hoi", {})
		if not hoi.is_empty():
			var par_k := "a_brk" if k == "a" else "d_def"
			var hl := UiTheme.label("공격 %d · %s %d · 전열 %d / 대기 %d · 하루 명중 %.1f" % [
				int(hoi[k + "_att"]), "돌파" if k == "a" else "방어", int(hoi[par_k]),
				int(hoi[k + "_line"]), int(hoi[k + "_res"]), float(hoi[k + "_hits"])], "Caption", true)
			hl.tooltip_text = "공격: 하루에 날리는 공격 수\n방어(지키는 쪽)·돌파(공격하는 쪽): 막아낼 수 있는 공격 수\n막은 공격은 10번에 1번, 못 막은 공격은 10번에 4번 맞습니다.\n그래서 상대 방어보다 공격이 많으면 크게 이깁니다."
			hl.add_theme_color_override("font_color", UiTheme.IVORY_DIM)
			_prov_box.add_child(hl)
	# the reasons, strongest first; each side's are good for that side
	var lines := []
	for side in [["mods_a", ours_a, ours_d], ["mods_d", ours_d, ours_a]]:
		for md in f.get(side[0], []):
			var v := float(md[1])
			if absf(v) < 1.0:
				continue
			var helps_us: bool = (v > 0.0 and side[1]) or (v < 0.0 and side[2])
			var hurts_us: bool = (v > 0.0 and side[2]) or (v < 0.0 and side[1])
			lines.append([absf(v), String(md[0]), v, helps_us, hurts_us, side[0] == "mods_a"])
	lines.sort_custom(func(x, y): return float(x[0]) > float(y[0]))
	var shown := 0
	for ln in lines:
		if shown >= 6:
			break
		shown += 1
		var who := an.name if bool(ln[5]) and an else (dn.name if dn else "?")
		var mark := "▲" if bool(ln[3]) else ("▼" if bool(ln[4]) else "·")
		var c: Color = UiTheme.GOOD if bool(ln[3]) else (UiTheme.BAD if bool(ln[4]) else UiTheme.IVORY_DIM)
		var l := UiTheme.label("%s %s: %s %+d%%" % [mark, who, ln[1], int(ln[2])], "Caption", true)
		l.add_theme_color_override("font_color", c)
		_prov_box.add_child(l)
	if ours_a:
		var hb := UiTheme.icon_button("hold", "공격 멈추고 물러나기", 18, "GhostButton")
		hb.tooltip_text = "이 전투에서 우리 부대를 빼서 왔던 곳에 세웁니다. 조직력을 잃지 않고 빠집니다."
		hb.pressed.connect(func():
			for u in sim.campaign.attackers_of(f):
				if int(u["n"]) == me.id:
					sim.campaign.halt(u)
			refresh())
		_prov_box.add_child(hb)


## The battle for a newcomer: one tug-of-war bar (who is pushing whom), one
## word for how it will likely end, the three biggest reasons, and one thing
## the player can do about it. The full numbers stay in the detailed view.
func _live_battle_simple(f: Dictionary, an: NationRegistry.Nation, dn: NationRegistry.Nation,
		ours_a: bool, ours_d: bool, odds: float, me: NationRegistry.Nation) -> void:
	var involved := ours_a or ours_d
	# combine strength and order into one "fighting power" per side
	var pa := float(f.get("a_str", 1.0)) * (0.35 + 0.65 * float(f.get("a_org", 1.0)))
	var pd := float(f.get("d_str", 1.0)) * (0.35 + 0.65 * float(f.get("d_org", 1.0)))
	var share := clampf(0.5 * odds + 0.5 * (pa / maxf(pa + pd, 0.001)), 0.04, 0.96)
	var ca: Color = UiTheme.GOOD if ours_a else (UiTheme.BAD if involved else (an.color if an else UiTheme.IVORY))
	var cd: Color = UiTheme.GOOD if ours_d else (UiTheme.BAD if involved else (dn.color if dn else UiTheme.IVORY))
	var names := _hbox(6)
	var la := UiTheme.label("공격: %s" % (an.name if an else "?"), "Caption", true)
	la.add_theme_color_override("font_color", ca)
	la.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var ld := UiTheme.label("방어: %s" % (dn.name if dn else "?"), "Caption", true)
	ld.add_theme_color_override("font_color", cd)
	ld.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ld.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	names.add_child(la)
	names.add_child(ld)
	_prov_box.add_child(names)
	var tug := HBoxContainer.new()
	tug.add_theme_constant_override("separation", 2)
	tug.custom_minimum_size = Vector2(0, 16)
	tug.tooltip_text = "왼쪽이 공격 측, 오른쪽이 방어 측입니다.\n자기 색이 더 넓은 쪽이 밀어붙이는 중입니다."
	for part in [[share, ca], [1.0 - share, cd]]:
		var r := ColorRect.new()
		r.color = (part[1] as Color).darkened(0.15)
		r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		r.size_flags_stretch_ratio = float(part[0])
		r.mouse_filter = Control.MOUSE_FILTER_PASS
		tug.add_child(r)
	_prov_box.add_child(tug)
	var word := ""
	var col := UiTheme.IVORY
	if absf(share - 0.5) < 0.07:
		word = "팽팽합니다. 누가 먼저 지치느냐의 싸움입니다"
	else:
		var att_wins := share > 0.5
		var winner := an if att_wins else dn
		var sure := absf(share - 0.5) > 0.2
		if involved:
			var we_win := (att_wins and ours_a) or (not att_wins and ours_d)
			word = ("▲ 이기고 있습니다" if not sure else "▲ 곧 이깁니다") if we_win else ("▼ 밀리고 있습니다" if not sure else "▼ 질 것 같습니다")
			col = UiTheme.GOOD if we_win else UiTheme.BAD
		else:
			word = "%s 쪽이 %s" % [winner.name if winner else "?", "크게 이기는 중" if sure else "조금 앞섭니다"]
	var wl := UiTheme.label(word, "", true)
	wl.add_theme_color_override("font_color", col)
	_prov_box.add_child(wl)
	# the three biggest reasons, in plain words
	var lines := []
	for side in [["mods_a", ours_a, ours_d, an], ["mods_d", ours_d, ours_a, dn]]:
		for md in f.get(side[0], []):
			var v := float(md[1])
			if absf(v) < 5.0:
				continue
			lines.append([absf(v), String(md[0]), v > 0.0, side[1], side[2], side[3]])
	lines.sort_custom(func(x, y): return float(x[0]) > float(y[0]))
	for i in mini(3, lines.size()):
		var ln: Array = lines[i]
		var helps_side: bool = ln[2]
		var helps_us: bool = (helps_side and ln[3]) or (not helps_side and ln[4])
		var hurts_us: bool = (helps_side and ln[4]) or (not helps_side and ln[3])
		var sn: NationRegistry.Nation = ln[5]
		var mark := "▲" if helps_us else ("▼" if hurts_us else "·")
		var l := UiTheme.label("%s %s %s %s" % [mark, sn.name if sn else "?", ln[1], "도움" if helps_side else "불리"], "Caption", true)
		l.add_theme_color_override("font_color", UiTheme.GOOD if helps_us else (UiTheme.BAD if hurts_us else UiTheme.IVORY_DIM))
		_prov_box.add_child(l)
	if involved:
		var we_lose := (share < 0.43 and ours_a) or (share > 0.57 and ours_d)
		var tip := ""
		if we_lose and ours_a:
			tip = "물러나면 병력을 지킬 수 있습니다. 옆 땅에서도 함께 치면 유리해집니다."
		elif we_lose:
			tip = "옆 땅의 부대를 이곳으로 보내 버티세요. 무너지면 한 칸 물러납니다."
		elif ours_a:
			tip = "이대로 두면 됩니다. 적이 무너지면 이 땅으로 들어갑니다."
		else:
			tip = "이대로 버티면 됩니다."
		_prov_box.add_child(UiTheme.label(tip, "Caption", true))
	if ours_a:
		var hb := UiTheme.icon_button("hold", "물러나기", 18, "GhostButton")
		hb.tooltip_text = "이 전투에서 우리 부대를 빼서 왔던 곳에 세웁니다."
		hb.pressed.connect(func():
			for u in sim.campaign.attackers_of(f):
				if int(u["n"]) == me.id:
					sim.campaign.halt(u)
			refresh())
		_prov_box.add_child(hb)


## Unit-per-province war: one card per unit here (a land unit and maybe a ship),
## with what it can still do this turn, plus the city's walls.
func _civ_units_block(pid: int, me: NationRegistry.Nation, here: Array) -> void:
	var civ := sim.civ
	if civ.is_city(pid):
		var hp := civ.city_hp_of(pid)
		var full := civ.city_max_hp(pid)
		var cs: Array = civ.city_strength(pid)
		var tip := ["도시 방어 힘 %d" % int(cs[0])]
		for m in cs[1]:
			tip.append("%s %+d" % [m[0], int(m[1])])
		tip.append("체력이 0이 되면 근접 부대가 들어가 점령합니다.\n공격받지 않은 턴에는 20씩 회복하고, 턴마다 옆의 적 하나를 쏩니다.")
		_prov_box.add_child(_bar(hp / full * 100.0, "성벽 %d/%d, 방어 힘 %d" % [int(hp), int(full), int(cs[0])],
			UiTheme.GOOD if hp >= full * 0.66 else (Color("e0b14a") if hp >= full * 0.33 else UiTheme.BAD)))
		(_prov_box.get_child(_prov_box.get_child_count() - 1) as Control).tooltip_text = "\n".join(tip)
	if here.is_empty():
		return
	_section(_prov_box, "army", "부대")
	for u in here:
		_prov_box.add_child(_civ_unit_card(u, me))
	var g := sim.officers.commander(int((here[0] as Dictionary)["n"]), pid)
	if not g.is_empty():
		_prov_box.add_child(_chip("general", "%s  %s  %s" % [g["name"], "★".repeat(int(g["skill"])), sim.officers.trait_names(g)],
			"장군 %s\n이 땅과 바로 옆에서 싸우는 우리 부대 힘 +%d" % [g["name"], 3 + int(g["skill"])], UiTheme.GILT))


func _civ_unit_card(u: Dictionary, me: NationRegistry.Nation) -> Control:
	var civ := sim.civ
	var d := sim.military.unit_def(u)
	var un := sim.nation(int(u["n"]))
	var mine := me != null and int(u["n"]) == me.id
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 3)
	var top := _hbox(8)
	var pic := TextureRect.new()
	pic.texture = UnitArt.tex(String(d["id"]))
	pic.custom_minimum_size = Vector2(52, 52)
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	pic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(pic)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 2)
	var nm := _hbox(6)
	var ar := TextureRect.new()
	ar.texture = UiIcons.arms(un.tag, un.color, 18) if un else null
	ar.custom_minimum_size = Vector2(18, 18)
	ar.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ar.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	ar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	nm.add_child(ar)
	var lvl := civ.level(u)
	var title: String = ("용병 " if u.get("merc", false) else "") + String(d["name"])
	var tl := UiTheme.label("%s %s%s" % [un.name if un else "?", title, ("  " + "★".repeat(lvl)) if lvl > 0 else ""], "Caption")
	tl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tl.clip_text = true
	tl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	tl.custom_minimum_size.x = 120
	nm.add_child(tl)
	col.add_child(nm)
	var hb := HpBar.new()
	hb.now = float(u["hp"])
	hb.after = float(u["hp"])
	hb.custom_minimum_size = Vector2(150, 8)
	col.add_child(hb)
	var parts := ["체력 %d" % int(u["hp"])]
	if civ.is_ranged(u):
		parts.append("원거리 %d" % civ.ranged_str(u, false))
		parts.append("방어 %d" % civ.defense_str(u))
	else:
		parts.append("힘 %d" % civ.melee_str(u))
	parts.append("이동 %d/%d" % [int(ceilf(float(u.get("mv", 0.0)))), int(civ.max_mp(u))])
	var stats := UiTheme.label(", ".join(parts), "Caption")
	stats.add_theme_color_override("font_color", UiTheme.IVORY_DIM)
	col.add_child(stats)
	top.add_child(col)
	box.add_child(top)
	var nx := civ.xp_next(u)
	var xp_txt := "경험 %d/%d, 다음 승급에 체력 30 회복과 힘 +5" % [int(u.get("xp", 0)), nx] if nx > 0 else "최고 등급"
	var tips := [xp_txt]
	if int(u.get("dug", 0)) > 0:
		tips.append("참호 %d단계: 방어 +%d" % [int(u["dug"]), 3 * int(u["dug"])])
	if bool(u.get("skip", false)):
		tips.append("주둔 중: 명령을 내릴 때까지 다음 부대 순서에서 빠집니다")
	box.tooltip_text = "\n".join(tips)
	box.mouse_filter = Control.MOUSE_FILTER_PASS
	var perks: Array = u.get("perks", [])
	if not perks.is_empty():
		var names := []
		var descs := []
		for id in perks:
			names.append(String(CivCombat.PERKS[id]["name"]))
			descs.append("%s: %s" % [CivCombat.PERKS[id]["name"], CivCombat.PERKS[id]["desc"]])
		var pl := UiTheme.label("익힌 기술: " + ", ".join(names), "Caption")
		pl.add_theme_color_override("font_color", UiTheme.GILT)
		pl.tooltip_text = "\n".join(descs)
		pl.mouse_filter = Control.MOUSE_FILTER_PASS
		box.add_child(pl)
	if mine and civ.promo_left(u) > 0:
		var head := UiTheme.label("승급: 새 기술 하나를 고르세요", "Caption", true)
		head.add_theme_color_override("font_color", UiTheme.GOOD)
		box.add_child(head)
		var pf := HFlowContainer.new()
		pf.add_theme_constant_override("h_separation", 4)
		pf.add_theme_constant_override("v_separation", 4)
		for id in (civ.perk_options(u) as Array).slice(0, 4):
			var pk: Dictionary = CivCombat.PERKS[id]
			var pb := UiTheme.icon_button(String(pk["icon"]), String(pk["name"]), 18)
			pb.focus_mode = Control.FOCUS_NONE
			pb.tooltip_text = String(pk["desc"])
			var pid_s := String(id)
			pb.pressed.connect(func():
				if civ.take_perk(u, pid_s):
					Sfx.play("fame")
					toast("%s: %s" % [pk["name"], pk["desc"]])
					sim.units_changed.emit()
				refresh())
			pf.add_child(pb)
		box.add_child(pf)
	if mine:
		var row := _hbox(4)
		var fb := UiTheme.icon_button("walls", "주둔 (F)", 18, "GhostButton")
		fb.toggle_mode = true
		fb.button_pressed = bool(u.get("skip", false))
		fb.focus_mode = Control.FOCUS_NONE
		fb.tooltip_text = "이 자리를 지킵니다. 머무는 동안 참호를 파서 방어가 오릅니다.\n움직이거나 공격하면 풀립니다."
		fb.toggled.connect(func(on: bool):
			if on:
				u["skip"] = true
				u["path"] = []
			else:
				u.erase("skip")
			refresh())
		row.add_child(fb)
		if civ.upgrade_type(u) >= 0:
			var to_d: Dictionary = sim.rules.units[civ.upgrade_type(u)]
			var why_u := civ.can_upgrade(u)
			var ub := UiTheme.icon_button("barracks", "%s 개량 (금 %d)" % [Simulation.jo(String(to_d["name"]), "로"), int(civ.upgrade_cost(u))], 18)
			ub.disabled = why_u != ""
			_cost_tint(ub, why_u)
			_live(ub, why_u, func() -> String: return civ.can_upgrade(u))
			ub.focus_mode = Control.FOCUS_NONE
			ub.tooltip_text = "무장을 바꿉니다. 등급, 경험, 익힌 기술은 그대로이고 이번 턴은 움직이지 못합니다.%s" % (("\n\n" + why_u) if why_u != "" else "")
			ub.pressed.connect(func():
				if civ.upgrade(u):
					Sfx.play("recruit")
					toast("%s 무장을 바꿨습니다" % Simulation.jo(String(to_d["name"]), "로"))
				refresh())
			box.add_child(ub)
		var nb := UiTheme.icon_button("army", "다음 부대 (N)", 18, "GhostButton")
		nb.focus_mode = Control.FOCUS_NONE
		nb.tooltip_text = "아직 움직일 수 있는 다음 부대로 넘어갑니다."
		nb.pressed.connect(func(): next_unit_requested.emit())
		row.add_child(nb)
		box.add_child(row)
		if float(u.get("mv", 0.0)) > 0.0:
			var hint := UiTheme.label("오른쪽 클릭: 이동, 적 위에서는 공격", "Caption")
			hint.add_theme_color_override("font_color", UiTheme.IVORY_DIM)
			box.add_child(hint)
	return box


## Chance the assault succeeds for the odds the simulation reports (roll 0.88..1.12).
func _assault_chance(odds: float) -> float:
	if odds <= 0.0:
		return 0.0
	return clampf((1.12 - 1.0 / odds) / 0.24, 0.0, 1.0)


func _my_army_controls(pid: int, me: NationRegistry.Nation, mine: Array) -> void:
	var land := []
	for u in mine:
		if not sim.military.is_naval(u):
			land.append(u)
	if not land.is_empty():
		var lvl := sim.military.supply_level(me.id, pid)
		var lim := sim.military.supply_limit(me.id, pid)
		var a: Array = sim.military.attrition(land[0])
		var names := ["끊김", "끝자락", "넉넉함"]
		var col: Color = [UiTheme.BAD, Color("f0b341"), UiTheme.GOOD][lvl]
		var lines := ["보급: %s" % names[lvl], "이 땅이 먹일 수 있는 부대 %d, 지금 %d" % [lim, land.size()]]
		for part in a[1]:
			lines.append("%s %+.1f 체력" % [part[0], -float(part[1])])
		if float(a[0]) <= 0.0:
			lines.append("+소모 없음, 우리 땅에서는 체력을 회복합니다")
		var txt := "보급 %s, %d/%d" % [names[lvl], land.size(), lim]
		if float(a[0]) > 0.0:
			txt += (", 주마다 체력 -%.1f" if sim.realtime else ", 턴마다 체력 -%.1f") % float(a[0])
			col = UiTheme.BAD
		_prov_box.add_child(_chip("supply", txt, "\n".join(lines), col))
		# standing orders for every unit of ours here
		var cur := String(land[0].get("st", ""))
		var row := _hbox(4)
		for st in STANCE:
			var key: String = st[0]
			var b := UiTheme.icon_button(st[1], st[2], 18, "GhostButton")
			b.toggle_mode = true
			b.button_pressed = cur == key
			b.focus_mode = Control.FOCUS_NONE
			b.tooltip_text = st[3]
			b.pressed.connect(func():
				for u in land:
					u["st"] = key
					if key != "":
						u["path"] = []
				toast("%s 명령을 내렸습니다" % st[2])
				refresh())
			row.add_child(b)
		_prov_box.add_child(row)
	var sel := UiTheme.icon_button("army", "이 부대들 고르기 (%d)" % mine.size(), 20)
	sel.tooltip_text = "고른 뒤 가고 싶은 곳을 오른쪽 클릭하세요."
	sel.pressed.connect(func(): select_units_requested.emit(pid))
	_prov_box.add_child(sel)
	if not land.is_empty() and sim.officers.commander(me.id, pid).is_empty():
		var why := sim.officers.can_hire(me)
		var hb := UiTheme.icon_button("general", "장군 고용 (금 %d)" % int(sim.officers.hire_cost(me)), 20)
		hb.disabled = why != ""
		_cost_tint(hb, why)
		_live(hb, why, func() -> String: return sim.officers.can_hire(me))
		hb.tooltip_text = "새 장군이 이 군대를 이끕니다. 실력과 특성은 사람마다 다릅니다.%s" % (("\n\n" + why) if why != "" else "")
		var uid := int(land[0]["id"])
		hb.pressed.connect(func():
			var g := sim.officers.hire(me, uid)
			if not g.is_empty():
				toast("%s 장군이 군대를 맡았습니다 (%s)" % [g["name"], sim.officers.trait_names(g)])
			refresh())
		_prov_box.add_child(hb)


# ------------------------------------------------------------------ military page

## Every unit we have, the ones waiting on us first: one click goes to it.
func _civ_roster(v: VBoxContainer, land: Array) -> void:
	var civ := sim.civ
	var rows := []
	for u in land:
		var rank := 3
		var st := "이동 끝"
		var col := UiTheme.IVORY_DIM
		if civ.promo_left(u) > 0:
			rank = 0
			st = "승급!"
			col = UiTheme.GILT
		elif bool(u.get("skip", false)):
			rank = 2
			st = "주둔"
		elif not (u["path"] as Array).is_empty():
			rank = 2
			st = "가는 중"
		elif float(u.get("mv", 0.0)) > 0.0:
			rank = 1
			st = "명령 대기"
			col = UiTheme.GOOD
		rows.append([rank, float(u["hp"]), u, st, col])
	rows.sort_custom(func(a, b): return a[0] < b[0] if a[0] != b[0] else float(a[1]) < float(b[1]))
	v.add_child(UiTheme.label("우리 부대 (누르면 그 부대로)", "Lead"))
	for i in mini(rows.size(), 40):
		var u: Dictionary = rows[i][2]
		var d := sim.military.unit_def(u)
		var b := Button.new()
		b.custom_minimum_size = Vector2(0, 34)
		b.focus_mode = Control.FOCUS_NONE
		b.theme_type_variation = "GhostButton"
		var hb := _hbox(8)
		hb.set_anchors_preset(Control.PRESET_FULL_RECT)
		hb.offset_left = 4
		hb.offset_right = -6
		hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var pic := TextureRect.new()
		pic.texture = UnitArt.tex(String(d["id"]))
		pic.custom_minimum_size = Vector2(28, 28)
		pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hb.add_child(pic)
		var nm := UiTheme.label("%s%s" % [String(d.get("name", "")), " ★%d" % int(u.get("lvl", 0)) if int(u.get("lvl", 0)) > 0 else ""])
		nm.custom_minimum_size = Vector2(86, 0)
		nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hb.add_child(nm)
		var pl := UiTheme.label(sim.place_name(int(u["p"])), "Caption")
		pl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pl.clip_text = true
		pl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		pl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hb.add_child(pl)
		var hp := float(u["hp"])
		var bar := ProgressBar.new()
		bar.show_percentage = false
		bar.max_value = 100.0
		bar.value = hp
		bar.custom_minimum_size = Vector2(46, 7)
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var fill := StyleBoxFlat.new()
		fill.bg_color = UiTheme.GOOD if hp >= 66.0 else (Color("e0b14a") if hp >= 33.0 else UiTheme.BAD)
		bar.add_theme_stylebox_override("fill", fill)
		hb.add_child(bar)
		var stl := UiTheme.label(String(rows[i][3]), "Caption")
		stl.add_theme_color_override("font_color", rows[i][4])
		stl.custom_minimum_size = Vector2(58, 0)
		stl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		stl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hb.add_child(stl)
		b.add_child(hb)
		b.tooltip_text = "%s, 체력 %d, 이동 %d/%d" % [String(d.get("name", "")), int(hp), int(u.get("mv", 0.0)), civ.max_mp(u)]
		var pid := int(u["p"])
		b.pressed.connect(func(): province_requested.emit(pid))
		v.add_child(b)
	if rows.size() > 40:
		v.add_child(UiTheme.label("그 밖에 %d개" % (rows.size() - 40), "Caption"))


func _tab_military(v: VBoxContainer, n: NationRegistry.Nation, own: bool) -> void:
	var land := sim.military.land_units_of(n.id)
	var ships := sim.military.units_of(n.id).size() - land.size()
	var food := sim.military.food_upkeep(n)
	v.add_child(UiTheme.label("군대", "Lead"))
	v.add_child(_chip("army", "육군 %d, 배 %d" % [land.size(), ships], "", UiTheme.IVORY))
	v.add_child(_chip("food", "군량 %.1f (%s 곡식)" % [food, sim.each_word()], "병사와 말이 먹는 곡식입니다. 곡식이 모자라면 모든 군대가 굶어 약해집니다.", Color("e6c15a")))
	if own and n.id == sim.player and not sim.civ.on() and not sim.realtime:
		var tg := CheckButton.new()
		tg.text = "전투를 직접 지휘할지 묻기"
		tg.button_pressed = battle_mode == "ask"
		tg.tooltip_text = "켜 두면 우리 군대가 싸울 때마다 턴이 끝난 뒤 직접 지휘할지 묻습니다."
		tg.focus_mode = Control.FOCUS_NONE
		tg.toggled.connect(func(on: bool): battle_mode = "ask" if on else "auto")
		v.add_child(tg)
	if own and n.id == sim.player:
		var gb := UiTheme.button("병종 도감: 병종의 힘과 상성 보기")
		gb.focus_mode = Control.FOCUS_NONE
		gb.tooltip_text = "어떤 부대가 무엇에 강하고 약한지, 무엇을 연구해야 기를 수 있는지 (단축키 U)"
		gb.pressed.connect(show_unit_guide)
		v.add_child(gb)
	if own and n.id == sim.player and sim.civ.on() and not land.is_empty():
		_civ_roster(v, land)
	var starving := 0
	for u in land:
		if float(u.get("att", 0.0)) > 0.0:
			starving += 1
	if starving > 0:
		v.add_child(_chip("supply", "소모를 겪는 부대 %d" % starving, "보급이 끊기거나 너무 많이 모인 곳의 부대는 시간이 갈수록 체력을 잃습니다.", UiTheme.BAD))
	# the neighbours measured against us: who could come over the border
	var mine_s := maxf(sim.military.strength(n), 0.1)
	var rows := []
	for o in sim.neighbor_nations(n.id):
		var on := sim.nation(o)
		if on != null and on.is_alive():
			rows.append([on, sim.military.strength(on)])
	rows.sort_custom(func(a, b): return float(a[1]) > float(b[1]))
	if not rows.is_empty():
		v.add_child(UiTheme.label("이웃과 견준 군사력", "Lead"))
		for i in mini(rows.size(), 5):
			var on: NationRegistry.Nation = rows[i][0]
			var their := float(rows[i][1])
			var foe := sim.diplomacy.at_war_with(n.id, on.id)
			var friend := sim.diplomacy.allied(n.id, on.id)
			var rel := sim.diplomacy.relation(n.id, on.id)
			var hostile := foe or rel < -10.0
			# within a tenth either way is an even match: neither green nor red
			var even := absf(mine_s - their) <= 0.1 * maxf(maxf(mine_s, their), 1.0)
			var col := Color("8a7a60") if even else (UiTheme.GOOD if mine_s > their else (UiTheme.BAD if hostile else Color("8a7a60")))
			var note := "전쟁 중" if foe else ("동맹" if friend else "관계 %+d" % int(rel))
			var arrow := "=" if even else ("▲" if mine_s > their else "▼")
			var row := _hbox(6)
			var ic := TextureRect.new()
			ic.texture = UiIcons.arms(on.tag, on.color, 20)
			ic.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
			ic.custom_minimum_size = Vector2(22, 18)
			row.add_child(ic)
			# name, then a bare bar, then the figures in the bar's colour: no text over the fill
			var nm := UiTheme.label(on.name, "Caption")
			nm.add_theme_color_override("font_color", UiTheme.IVORY)
			nm.custom_minimum_size = Vector2(118, 0)
			nm.clip_text = true
			nm.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			row.add_child(nm)
			var bar := _bar(100.0 * mine_s / (mine_s + their), "", col.darkened(0.2))
			bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			bar.custom_minimum_size.y = 10
			var tip := "우리 군사력 %d, %s %d. %s.\n막대가 길수록 우리가 강합니다. 빨간색은 우리보다 강하고 우리를 적대하는 이웃입니다." % [
				int(round(mine_s)), on.name, int(round(their)), note]
			bar.tooltip_text = tip
			row.add_child(bar)
			var fig := UiTheme.label("%s %d 대 %d" % [arrow, int(round(mine_s)), int(round(their))], "Caption")
			fig.add_theme_color_override("font_color", UiTheme.IVORY_DIM if even else (UiTheme.GOOD if mine_s > their else (UiTheme.BAD if hostile else UiTheme.IVORY_DIM)))
			fig.custom_minimum_size = Vector2(86, 0)
			fig.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			row.add_child(fig)
			row.tooltip_text = tip
			nm.tooltip_text = tip
			nm.mouse_filter = Control.MOUSE_FILTER_PASS
			v.add_child(row)
	# wars
	var wars := sim.diplomacy.wars_of(n.id)
	if not wars.is_empty():
		v.add_child(UiTheme.label("전쟁", "Lead"))
		for w in wars:
			var foes := []
			var other: Array = w["defenders"] if sim.diplomacy.side_of(w, n.id) == "a" else w["attackers"]
			for o in other:
				var on := sim.nation(int(o))
				if on:
					foes.append(on.name)
			var ws := sim.diplomacy.warscore_for(w, n.id)
			var gd: Dictionary = sim.diplomacy.GOALS.get(sim.diplomacy.goal_of(w), {})
			var who: String = sim.nation(int(w["attackers"][0])).name if sim.nation(int(w["attackers"][0])) else "?"
			var side := sim.diplomacy.side_of(w, n.id)
			var ours: Array = w["attackers"] if side == "a" else w["defenders"]
			var occ := sim.diplomacy._occupied_pct(ours, other) - sim.diplomacy._occupied_pct(other, ours)
			var bat := float(w["battle"][side]) - float(w["battle"]["d" if side == "a" else "a"])
			v.add_child(_chip("war", "%s: 전쟁 점수 %+d" % [", ".join(foes), int(ws)], "%s의 목표: %s\n%s\n\n점령한 땅 %+d\n이긴 전투 %+d" % [who, gd.get("name", ""), gd.get("desc", ""), int(round(occ)), int(round(bat))], UiTheme.GOOD if ws > 5.0 else (UiTheme.BAD if ws < -5.0 else UiTheme.IVORY)))
	# generals
	v.add_child(UiTheme.label("장군", "Lead"))
	var gens := sim.officers.of(n.id)
	if gens.is_empty():
		v.add_child(UiTheme.label("장군이 없습니다.", "Caption"))
	for g in gens:
		var u := sim.officers.unit_of(g)
		var where := "대기 중"
		if not u.is_empty():
			where = String(sim.place_name(int(u["p"])))
		var risk := float(g["fame"]) > float(g["loyalty"])
		var b := UiTheme.icon_button("general", "%s %s, %s (%s)" % [g["name"], "★".repeat(int(g["skill"])), sim.officers.trait_names(g), where], 18, "GhostButton")
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.tooltip_text = "충성 %d, 명성 %d%s" % [int(g["loyalty"]), int(g["fame"]), "\n!명성이 충성보다 높습니다. 쿠데타를 일으킬 수 있습니다." if risk else ""]
		if risk:
			b.add_theme_color_override("font_color", UiTheme.BAD)
		if not u.is_empty():
			var at := int(u["p"])
			b.pressed.connect(func(): province_requested.emit(at))
		v.add_child(b)
	if own:
		var why := sim.officers.can_hire(n)
		var hb := UiTheme.icon_button("general", "장군 고용 (금 %d)" % int(sim.officers.hire_cost(n)), 18)
		hb.disabled = why != ""
		_cost_tint(hb, why)
		_live(hb, why, func() -> String: return sim.officers.can_hire(n))
		hb.tooltip_text = "새 장군은 장군이 없는 가장 큰 군대를 맡습니다.%s" % (("\n\n" + why) if why != "" else "")
		hb.pressed.connect(func():
			var g := sim.officers.hire(n)
			if not g.is_empty():
				toast("%s 장군을 들였습니다 (%s)" % [g["name"], sim.officers.trait_names(g)])
			refresh())
		v.add_child(hb)
		var mt := sim.military.merc_type(n)
		if mt >= 0:
			var mname: String = sim.rules.units[mt]["name"]
			var mwhy := sim.military.can_hire_merc(n)
			var mb := UiTheme.icon_button("gold", "용병 고용: %s (금 %d)" % [mname, int(sim.military.merc_cost(n))], 18)
			mb.disabled = mwhy != ""
			_cost_tint(mb, mwhy)
			_live(mb, mwhy, func() -> String: return sim.military.can_hire_merc(n))
			mb.tooltip_text = "용병 고용\n인력 없이 금으로 사는 병사입니다. 수도에서 바로 나옵니다.\n지금 %d / %d부대\n!유지비 두 배, 금이 바닥나면 가장 먼저 떠납니다%s" % [sim.military.mercs_of(n.id), sim.military.merc_cap(n), ("\n\n" + mwhy) if mwhy != "" else ""]
			mb.pressed.connect(func():
				if not sim.military.hire_merc(n).is_empty():
					Sfx.play("recruit")
					toast("용병 %s 부대가 수도에 도착했습니다" % mname)
				refresh())
			v.add_child(mb)
	# battles
	var mine := []
	for i in range(sim.battles.size() - 1, -1, -1):
		var r: Dictionary = sim.battles[i]
		if int(r["a"]["nid"]) == n.id or int(r["d"]["nid"]) == n.id:
			mine.append(r)
		if mine.size() >= 8:
			break
	if not mine.is_empty():
		v.add_child(UiTheme.label("최근 전투", "Lead"))
		for r in mine:
			var ours := "a" if int(r["a"]["nid"]) == n.id else "d"
			var won: bool = r["winner"] == ours
			var foe: String = r["d" if ours == "a" else "a"]["name"]
			var b2 := UiTheme.icon_button("assault" if bool(r.get("assault", false)) else "army", "%s %s, %s (%s)" % ["승리" if won else "패배", r["place"], foe, r["year"]], 18, "GhostButton")
			b2.alignment = HORIZONTAL_ALIGNMENT_LEFT
			b2.add_theme_color_override("font_color", UiTheme.GOOD if won else UiTheme.BAD)
			var rep: Dictionary = r
			b2.pressed.connect(func(): show_battle(rep))
			v.add_child(b2)


# ------------------------------------------------------------------ battle scroll

const INK_GOOD := "#1d6b2c"
const INK_BAD := "#a3231a"


## The account of one battle on a scroll: who fought, the phases with the
## losses on each side, and what tipped it, in green and red from our side.
## Battles the player is in wait until the turn is over. Ask how to fight each one.
var battle_mode := "ask"          ## "ask" or "auto"
signal world_changed


func offer_next_battle() -> void:
	var mil := sim.military
	if mil.pending.is_empty():
		return
	if battle_mode == "auto":
		_auto_all_battles()
		return
	var pb: Dictionary = mil.pending[0]
	var sides := mil.pending_sides(pb)
	if (sides[0] as Array).is_empty() or (sides[1] as Array).is_empty():
		mil.resolve_pending_auto(pb)
		world_changed.emit()
		offer_next_battle()
		return
	var mine_att := mil.pending_player_attacks(pb)
	var ours: Array = sides[0] if mine_att else sides[1]
	var theirs: Array = sides[1] if mine_att else sides[0]
	var foe := sim.nation(int(theirs[0]["n"]))
	var place: String = sim.place_name(int(pb["pid"]))
	var sum := func(list: Array) -> int:
		var t := 0.0
		for u in list:
			t += float(u["hp"])
		return int(t)
	var head := ("%s 군이 %s에서 우리를 막아섭니다." % [foe.name if foe else "?", place]) if mine_att else ("%s 군이 %s 공격해 옵니다." % [foe.name if foe else "?", Simulation.jo(place, "를")])
	var body := "%s\n우리: 부대 %d개, 병력 %d\n적: 부대 %d개, 병력 %d\n땅: %s" % [head, ours.size(), sum.call(ours),
		theirs.size(), sum.call(theirs), Military.TERRAIN_NAME.get(mil.terrain_key(int(pb["pid"])), "")]
	var left := mil.pending.size() - 1
	if left > 0:
		body += "\n이번 턴에 남은 전투 %d개" % left
	var opts := [
		["직접 지휘", func(): _command_battle(pb), "전장을 보며 대형과 명령을 고릅니다. 3~5분쯤 걸립니다."],
		["자동으로 결정", func(): _auto_battle(pb), "장군과 병력, 땅에 따라 바로 결판이 납니다."],
	]
	if left > 0:
		opts.append(["이번 턴 전투는 모두 자동", func(): _auto_all_battles(), ""])
	opts.append(["앞으로 늘 자동", _always_auto_battles, "군사 탭에서 다시 켤 수 있습니다."])
	dialog("%s 전투" % place, body, opts, -1.0, UiTheme.LAKE)


func _always_auto_battles() -> void:
	battle_mode = "auto"
	_auto_all_battles()


func _auto_battle(pb: Dictionary) -> void:
	var rep := sim.military.resolve_pending_auto(pb)
	world_changed.emit()
	if rep.is_empty():
		offer_next_battle()
	else:
		show_battle(rep, offer_next_battle)


func _auto_all_battles() -> void:
	sim.military.resolve_all_pending()
	world_changed.emit()
	refresh()


func _command_battle(pb: Dictionary) -> void:
	var tb := sim.military.start_tactical(pb)
	if tb == null:
		world_changed.emit()
		offer_next_battle()
		return
	var view := TacticalView.new()
	view.theme = root.theme
	var c = _map_data.get_province(int(pb["pid"])).get("center", null)
	if c is Vector2:
		view.map_center = c
	elif c is Array and c.size() == 2:
		view.map_center = Vector2(float(c[0]), float(c[1]))
	_dialog_layer.add_child(view)
	view.open(tb, sim)
	view.finished.connect(func(done: TacticalBattle):
		view.queue_free()
		var rep := sim.military.finish_tactical(pb, done)
		world_changed.emit()
		refresh()
		if rep.is_empty():
			offer_next_battle()
		else:
			show_battle(rep, offer_next_battle))


func show_battle(rep: Dictionary, then: Callable = Callable()) -> void:
	var me := sim.player_nation()
	var my_side := ""
	if me != null:
		if int(rep["a"]["nid"]) == me.id or sim.diplomacy.allied(me.id, int(rep["a"]["nid"])):
			my_side = "a"
		elif int(rep["d"]["nid"]) == me.id or sim.diplomacy.allied(me.id, int(rep["d"]["nid"])):
			my_side = "d"
	var won: String = rep["winner"]
	var winner: Dictionary = rep[won]
	var head := "%s 승리" % winner["name"]
	if my_side != "":
		head = "우리가 이겼습니다" if won == my_side else "우리가 졌습니다"
	var col_for := func(side: String, bad: bool) -> String:
		if my_side == "":
			return "#2b1d10"
		return INK_BAD if (side == my_side) == bad else INK_GOOD
	var t := "[center][font_size=22][b][color=%s]%s[/color][/b][/font_size]\n" % [INK_GOOD if my_side == won else (INK_BAD if my_side != "" else "#2b1d10"), head]
	if bool(rep.get("assault", false)):
		t += "%s, %s, 성벽 강습[/center]\n" % [rep["place"], rep["year"]]
	elif bool(rep.get("realtime", false)):
		t += "%s, %s, %s, %d일 동안, 전선 폭 %d[/center]\n" % [rep["place"], rep["year"], rep["terrain"], int(rep.get("days", 1)), int(rep["width"])]
		if String(rep.get("why", "")) != "":
			t += "[center][color=%s]%s[/color][/center]\n" % [INK_GOOD if my_side == won else (INK_BAD if my_side != "" else "#2b1d10"),
				("이긴 까닭: " if my_side == "" or my_side == won else "진 까닭: ") + String(rep["why"])]
	else:
		t += "%s, %s, %s, 전선 폭 %d[/center]\n" % [rep["place"], rep["year"], rep["terrain"], int(rep["width"])]
	t += "[table=3][cell][/cell][cell][b] 공격: %s [/b][/cell][cell][b] 방어: %s [/b][/cell]" % [rep["a"]["name"], rep["d"]["name"]]
	var row := func(label: String, av: String, dv: String) -> String:
		return "[cell]%s[/cell][cell] %s [/cell][cell] %s [/cell]" % [label, av, dv]
	var gen_a: String = rep["a"]["gen"] if String(rep["a"]["gen"]) != "" else "없음"
	var gen_d: String = rep["d"]["gen"] if String(rep["d"]["gen"]) != "" else "없음"
	t += row.call("장군", gen_a, gen_d)
	t += row.call("병력", _types_text(rep["a"]["types"]), _types_text(rep["d"]["types"]))
	t += row.call("피해", "[color=%s]-%d[/color]" % [col_for.call("a", true), int(rep["a"]["loss"])], "[color=%s]-%d[/color]" % [col_for.call("d", true), int(rep["d"]["loss"])])
	if not bool(rep.get("assault", false)):
		t += row.call("남은 사기", "%d" % int(rep["a"]["morale"]), "%d" % int(rep["d"]["morale"]))
	t += "[/table]\n\n[b]싸움의 흐름[/b]\n[table=4]"
	for ph in rep["phases"]:
		t += "[cell]%s[/cell][cell] [color=%s]-%d[/color] [/cell][cell] [color=%s]-%d[/color] [/cell][cell]%s[/cell]" % [ph["name"],
			col_for.call("a", true), int(ph["a"]), col_for.call("d", true), int(ph["d"]), ph.get("note", "")]
	t += "[/table]\n\n[b]승패를 가른 것[/b]\n[table=2]"
	var la := ""
	var ld := ""
	for m in rep["a"]["mods"]:
		la += _mod_line(m, my_side == "" or my_side == "a") + "\n"
	for m in rep["d"]["mods"]:
		ld += _mod_line(m, my_side == "" or my_side == "d") + "\n"
	t += "[cell]%s[/cell][cell]%s[/cell][/table]" % [la.strip_edges(), ld.strip_edges()]
	for n in rep.get("notes", []):
		t += "\n" + str(n)
	var rt := RichTextLabel.new()
	rt.bbcode_enabled = true
	rt.fit_content = true
	rt.scroll_active = false
	rt.custom_minimum_size = Vector2(600, 0)
	rt.add_theme_color_override("default_color", Color("2b1d10"))
	if UiTheme.regular != null:
		rt.add_theme_font_override("normal_font", UiTheme.regular)
	if UiTheme.bold != null:
		rt.add_theme_font_override("bold_font", UiTheme.bold)
	rt.add_theme_font_size_override("normal_font_size", 15)
	rt.add_theme_font_size_override("bold_font_size", 15)
	rt.add_theme_constant_override("table_h_separation", 10)
	rt.add_theme_constant_override("table_v_separation", 3)
	rt.text = t
	var close := func() -> void:
		if then.is_valid():
			then.call()
	var look := func() -> void:
		province_requested.emit(int(rep["pid"]))
		if then.is_valid():
			then.call()
	var opts := [["닫기", close]]
	if int(rep["pid"]) > 0:
		opts.insert(0, ["그곳을 본다", look])
	dialog("전투 기록", "", opts, -1.0, UiTheme.GILT, rt)


func _types_text(types: Dictionary) -> String:
	var parts := []
	for k in types:
		parts.append("%s %d" % [k, int(types[k])])
	return ", ".join(parts)


## One modifier: positive for the side it belongs to. Green when it helped us.
func _mod_line(m: Array, ours: bool) -> String:
	var v := int(m[1])
	if v == 0:
		return "[color=#5b4a36]%s[/color]" % m[0]
	var good := (v > 0) == ours
	return "[color=%s]%s %+d%%[/color]" % [INK_GOOD if good else INK_BAD, m[0], v]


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
	if own and sim.era == "ancient":
		_tabs.add_child(_scroll("목표", func(v): _tab_goals(v, shown)))
	_tabs.add_child(_scroll("정치", func(v): _tab_politics(v, shown)))
	_tabs.add_child(_scroll("노선", func(v): _tab_routes(v, shown, own)))
	if me != null:
		_tabs.add_child(_scroll("외교", func(v): _tab_diplomacy(v, me)))
	_tabs.add_child(_scroll("기술", func(v): _tab_tech(v, shown, own)))
	if sim.era_rule("war_mode") == "units":
		_tabs.add_child(_scroll("군사", func(v): _tab_military(v, shown, own)))
	_tabs.current_tab = clampi(keep, 0, _tabs.get_tab_count() - 1)
	_fill_open_tab()
	_sync_drawers()
	_fit_ledger.call_deferred()


## The ledger is as tall as the open page needs, never a tall empty frame.
func _fit_ledger() -> void:
	if _tabs == null or not is_instance_valid(_tabs) or _tabs.get_tab_count() == 0:
		return
	var page := _tabs.get_current_tab_control()
	var content := page.get_combined_minimum_size().y
	if page is ScrollContainer and page.get_child_count() > 0:
		content = (page.get_child(0) as Control).get_combined_minimum_size().y
	var limit := root.size.y - _nation_panel.offset_top - BOTTOM_H - 8.0
	if army_bar != null and is_instance_valid(army_bar) and army_bar.visible:
		limit -= army_bar.get_combined_minimum_size().y + 6.0    # keep clear of the army cards
	var chrome := 32.0 + 34.0 + 2.0 + 8.0 + 12.0 + 8.0
	_nation_panel.offset_bottom = _nation_panel.offset_top + minf(content + chrome, limit)


## A page of the ledger. Its contents are written only when the page is looked
## at: building all seven pages after every turn cost a fifth of a second.
func _scroll(title: String, fill: Callable) -> ScrollContainer:
	var s := ScrollContainer.new()
	s.name = title
	s.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var v := _vbox(6)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.add_child(v)
	s.set_meta("fill", fill)
	return s


func _fill_tab(i: int) -> void:
	if _tabs == null or not is_instance_valid(_tabs) or i < 0 or i >= _tabs.get_tab_count():
		return
	var page := _tabs.get_tab_control(i)
	if page == null or not page.has_meta("fill") or page.get_child_count() == 0:
		return
	var fill: Callable = page.get_meta("fill")
	page.remove_meta("fill")
	fill.call(page.get_child(0))
	RichTip.apply_tree(page)


func _fill_open_tab() -> void:
	if _nation_panel != null and is_instance_valid(_nation_panel) and _nation_panel.visible:
		_fill_tab(_tabs.current_tab)


func _legacy_parts(nid: int) -> Array:
	var bd := sim.legacy.breakdown(nid)
	var out := []
	for p in Legacy.PARTS:
		out.append([p[1], float(bd[p[0]])])
	return out


## Goals: the legacy score, where we stand, and the ambitions we are chasing.
func _tab_goals(v: VBoxContainer, n: NationRegistry.Nation) -> void:
	var lg := sim.legacy
	var rank := lg.rank_of(n.id)
	var head := _hbox(10)
	v.add_child(head)
	head.add_child(UiTheme.icon_rect("laurel", 44))
	var hv := _vbox(0)
	hv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(hv)
	var big := UiTheme.label("명성 %s" % UiText.num(lg.score(n.id)), "Heading")
	big.add_theme_color_override("font_color", UiTheme.cat("laurel"))
	hv.add_child(big)
	var left := lg.turns_left()
	var when := "서기 500년까지 %s 남았습니다" % sim.decades_text(left) if left > 0 else "고대가 끝났습니다. 이제부터는 점수 없이 이어집니다"
	hv.add_child(UiTheme.label("세계 %d위, %s" % [rank, when], "Caption", true))
	# what the score is made of, as bars against the biggest part
	var bd := lg.breakdown(n.id)
	var top := 1.0
	for p in Legacy.PARTS:
		top = maxf(top, float(bd[p[0]]))
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 5)
	v.add_child(grid)
	for p in Legacy.PARTS:
		grid.add_child(UiTheme.icon_rect(String(p[2]), 20))
		var val := float(bd[p[0]])
		var pl := UiTheme.label(String(p[1]), "Caption")
		pl.add_theme_color_override("font_color", UiTheme.IVORY_DIM)
		pl.custom_minimum_size = Vector2(64, 0)
		grid.add_child(pl)
		var bar := _bar(val / top * 100.0, "", UiTheme.cat(String(p[2])).darkened(0.25))
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		bar.custom_minimum_size = Vector2(180, 10)
		grid.add_child(bar)
		var pv := UiTheme.label(str(int(round(val))), "Caption")
		pv.add_theme_font_override("font", UiTheme.bold)
		pv.add_theme_color_override("font_color", UiTheme.IVORY if val > 0.5 else UiTheme.IVORY_DIM)
		pv.custom_minimum_size = Vector2(34, 0)
		pv.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		grid.add_child(pv)
		var tip := {"land": "지역 수(늘어날수록 덜 오름)와 처음보다 넓힌 땅", "people": "백성 수(늘어날수록 덜 오름)",
			"cities": "큰 도시 하나에 10", "works": "지은 건물 하나에 1, 불가사의는 60에서 90", "order": "안정의 4분의 1",
			"glory": "전투 승리 3, 전쟁 승리 20", "learning": "아는 기술 하나에 3", "ambition": "이룬 야망의 보상"}
		bar.tooltip_text = tip[p[0]]
		pl.tooltip_text = tip[p[0]]
		pl.mouse_filter = Control.MOUSE_FILTER_PASS
	if n.id == sim.player:
		_people_aims(v)
	v.add_child(HSeparator.new())
	v.add_child(UiTheme.label("야망", "Lead"))
	var e: Dictionary = lg.data.get(n.id, {})
	if not n.is_alive():
		v.add_child(UiTheme.label("나라를 잃고 망명 중입니다. 옛 땅을 되찾으면 새 야망이 정해집니다.", "Caption", true))
	for a in (e.get("active", []) if n.is_alive() else []):
		var info: Dictionary = Legacy.AMBITIONS[a["id"]]
		var row := _hbox(10)
		v.add_child(row)
		row.add_child(UiTheme.icon_rect(String(info["icon"]), 32))
		var col := _vbox(2)
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(col)
		var t := _hbox(6)
		col.add_child(t)
		var nm := UiTheme.label(String(info["name"]), "Lead")
		nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		t.add_child(nm)
		var rw := UiTheme.label("명성 +%d" % int(info["reward"]), "Caption")
		rw.add_theme_color_override("font_color", UiTheme.GOOD)
		t.add_child(rw)
		col.add_child(UiTheme.label(lg.describe(a), "Caption", true))
		var pr: Array = lg.progress(n, a)
		var frac := clampf(float(pr[0]) / maxf(float(pr[1]), 1.0), 0.0, 1.0)
		var turns := int(a["until"]) - sim.turn
		var pb := _bar(frac * 100.0, "%s / %s, %s 남음" % [UiText.num(float(pr[0])), UiText.num(float(pr[1])), sim.decades_text(turns)],
			(UiTheme.BAD if turns <= 3 else UiTheme.GOOD).darkened(0.45))
		pb.tooltip_text = "기한이 지나면 이 야망은 사라지고 새 야망이 생깁니다."
		col.add_child(pb)
	var done: Array = e.get("done", [])
	if not done.is_empty():
		v.add_child(HSeparator.new())
		v.add_child(UiTheme.label("이룬 야망 %d개" % done.size(), "Lead"))
		for i in range(done.size() - 1, maxi(-1, done.size() - 6), -1):
			var d: Dictionary = done[i]
			var l := UiTheme.label("%s  %s: %s" % [String(d["year"]), Legacy.AMBITIONS[d["id"]]["name"], String(d["text"])], "Caption", true)
			l.add_theme_color_override("font_color", UiTheme.IVORY_DIM)
			v.add_child(l)
	v.add_child(HSeparator.new())
	v.add_child(UiTheme.label("세계의 명성", "Lead"))
	var r := lg.ranking()
	var shown_me := false
	for i in r.size():
		var nid := int(r[i][0])
		if i >= 5 and nid != n.id:
			continue
		if i >= 5 and not shown_me:
			v.add_child(UiTheme.label("…", "Caption"))
		var o := sim.nation(nid)
		var line := _hbox(8)
		v.add_child(line)
		var sw := ColorRect.new()
		sw.color = o.color
		sw.custom_minimum_size = Vector2(12, 12)
		sw.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		line.add_child(sw)
		var nl := UiTheme.label("%d. %s" % [i + 1, o.name], "")
		nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if nid == n.id:
			nl.add_theme_color_override("font_color", UiTheme.cat("laurel"))
			shown_me = true
		line.add_child(nl)
		line.add_child(UiTheme.label(UiText.num(float(r[i][1])), "Caption"))
	_wonder_board(v, n)


## Eight wonders, one of each in the world: who holds it, who is racing for it, what it needs.
## The people's six aims (민족의 염원) in the goals tab: a bar each, the two the
## people holds dearest marked, the total and its grade on top.
func _people_aims(v: VBoxContainer) -> void:
	var eth := sim.ethnicity
	var list := eth.aims()
	if list.is_empty():
		return
	var pname := eth.eth_name(eth.player_people())
	var tot := eth.aims_total(list)
	v.add_child(HSeparator.new())
	var head := _hbox(8)
	head.set_meta("ui_name", "민족의 염원")
	v.add_child(head)
	var hl := UiTheme.label("%s의 염원" % pname, "Lead")
	hl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(hl)
	var tl := UiTheme.label("%d / %d, %s" % [int(tot[0]), int(tot[1]), String(tot[2])], "Caption")
	tl.add_theme_color_override("font_color", UiTheme.cat("laurel"))
	head.add_child(tl)
	var cap := UiTheme.label("나라가 바뀌어도 이어지는 민족의 바람입니다. 별표는 %s 특히 바라는 것으로, 1.5배로 칩니다. 끝 화면에서 명성과 함께 평가합니다." % Simulation.jo(pname, "가"), "Caption", true)
	cap.add_theme_color_override("font_color", UiTheme.IVORY_DIM)
	v.add_child(cap)
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 5)
	v.add_child(grid)
	for a in list:
		grid.add_child(UiTheme.icon_rect(String(a["icon"]), 20))
		var nl := UiTheme.label(("★ " if a["focus"] else "") + String(a["name"]), "Caption")
		nl.custom_minimum_size = Vector2(150, 0)
		nl.tooltip_text = "%s\n지금: %s" % [String(a["desc"]), String(a["detail"])]
		nl.mouse_filter = Control.MOUSE_FILTER_PASS
		grid.add_child(nl)
		var frac := float(a["value"])
		# against where it stood at the start: same is plain, up green, down red
		var st := float(a.get("start", -1.0))
		if st < 0.0:
			st = frac        # a save from before the start was kept: no arrow
		var even: bool = absf(frac - st) < 0.02
		var tone: Color = UiTheme.IVORY_DIM if even else (UiTheme.GOOD if frac > st else UiTheme.BAD)
		var bar := _bar(frac * 100.0, "", tone.darkened(0.35))
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		bar.custom_minimum_size = Vector2(120, 10)
		bar.tooltip_text = nl.tooltip_text
		grid.add_child(bar)
		var pv := UiTheme.label("%s%d" % ["" if even else ("▲" if frac > st else "▼"), int(a["points"])], "Caption")
		pv.add_theme_color_override("font_color", tone)
		pv.custom_minimum_size = Vector2(40, 0)
		pv.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		grid.add_child(pv)


func _wonder_board(v: VBoxContainer, n: NationRegistry.Nation) -> void:
	v.add_child(HSeparator.new())
	v.add_child(UiTheme.label("세상의 불가사의", "Lead"))
	var building := {}
	for q in range(1, sim.build_item.size()):
		var it := sim.build_item[q]
		if it >= 0 and sim.rules.buildings[it].get("wonder", false):
			var bid: String = sim.rules.buildings[it]["id"]
			if not building.has(bid):
				building[bid] = []
			(building[bid] as Array).append([sim.build_by[q], sim.build_left[q]])
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 4)
	v.add_child(grid)
	for b in sim.rules.buildings:
		if not b.get("wonder", false):
			continue
		var bid: String = b["id"]
		var row := _hbox(6)
		row.custom_minimum_size = Vector2(170, 0)   # two to a line inside the ledger's width
		row.mouse_filter = Control.MOUSE_FILTER_STOP
		var col := UiTheme.IVORY_DIM
		var state := ""
		if sim.wonder_at.has(bid):
			var o := sim.nation(sim.nations.owner_of[int(sim.wonder_at[bid])])
			state = (o.name if o != null else "주인 없음")
			col = UiTheme.GOOD if o == n else UiTheme.IVORY_DIM
		elif building.has(bid):
			var who := []
			for w in building[bid]:
				var o2 := sim.nation(int(w[0]))
				if o2 != null:
					who.append("%s %s" % [o2.name, sim.decades_text(int(w[1]))])
			state = "짓는 중: " + ", ".join(who)
			col = UiTheme.cat("laurel")
		else:
			var t := sim.rules.tech(String(b.get("requires_tech", "")))
			state = "아무도 없음" + (("  (%s 필요)" % t.get("name", "")) if not t.is_empty() and not n.techs.has(b["requires_tech"]) else "")
		row.add_child(UiTheme.icon_rect(bid, 26))
		var tv := _vbox(0)
		tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var nm := UiTheme.label(String(b["name"]), "")
		nm.add_theme_font_size_override("font_size", 15)
		nm.clip_text = true
		nm.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		tv.add_child(nm)
		var st := UiTheme.label(state, "Caption")
		st.add_theme_color_override("font_color", col)
		st.clip_text = true
		st.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		tv.add_child(st)
		row.add_child(tv)
		row.tooltip_text = "%s (%s)\n%s\n나라 전체: %s\n명성 +%d" % [b["name"], state, b.get("desc", ""), UiText.stats(b.get("national", {}), sim), int(b.get("fame", 0))]
		grid.add_child(row)


## The end of the age (or of our nation): a scroll with how the reign went.
func show_epilogue(reason: String) -> void:
	var me := sim.player_nation()
	# a fallen nation is not yet the end of its people: offer to go on first
	if reason == "fallen" and me != null and not sim.ethnicity.candidates_for_player(me.id).is_empty():
		show_people_continue(me.id, true)
		return
	if reason == "fallen_final":
		reason = "fallen"
	var r := sim.legacy.ranking()
	var lines := []
	var title := "고대의 끝"
	Sfx.play("fame")
	if me != null:
		if reason == "fallen":
			title = "%s의 끝" % me.name
		lines.append("%s, %s" % [me.name, sim.legacy.title_for(me.id)])
		lines.append("")
		lines.append_array(sim.legacy.epilogue(me.id, reason))
		lines.append("")
		lines.append("명성 %s, 세계 %d위" % [UiText.num(sim.legacy.score(me.id)), sim.legacy.rank_of(me.id)])
		var al := sim.ethnicity.aims()
		if not al.is_empty():
			var at := sim.ethnicity.aims_total(al)
			lines.append("")
			lines.append("%s의 염원: %d / %d, %s" % [sim.ethnicity.eth_name(sim.ethnicity.player_people()), int(at[0]), int(at[1]), String(at[2])])
			var parts := []
			for a in al:
				parts.append("%s%s %d" % ["★" if a["focus"] else "", String(a["name"]), int(a["points"])])
			lines.append(", ".join(parts))
			var fame := sim.legacy.score(me.id)
			lines.append("최종 평가: 명성 %s + 염원 %d = %s" % [UiText.num(fame), int(at[0]), UiText.num(fame + float(at[0]))])
		var hist := sim.ethnicity.history_summary(7)
		if not hist.is_empty():
			lines.append("")
			lines.append("%s의 역사" % sim.ethnicity.eth_name(sim.ethnicity.player_people()))
			lines.append_array(hist)
	var top := []
	for i in mini(5, r.size()):
		var o := sim.nation(int(r[i][0]))
		top.append("%d위 %s %s" % [i + 1, o.name, UiText.num(float(r[i][1]))])
	lines.append("명성이 가장 높은 나라")
	lines.append("    ".join(top.slice(0, 3)))
	if top.size() > 3:
		lines.append("    ".join(top.slice(3)))
	var opts := []
	if reason == "time":
		opts.append(["계속 다스리기", func(): sim.legacy.continued = true, "점수는 여기서 멈추고 세계는 이어집니다"])
	else:
		opts.append(["세계를 지켜보기", func(): pass])
	opts.append(["처음 화면으로", func(): menu_requested.emit()])
	_next_art = "triumph"
	dialog(title, "\n".join(lines), opts, 0.77, UiTheme.GILT)


func _tab_overview(v: VBoxContainer, n: NationRegistry.Nation, own: bool) -> void:
	var h := UiTheme.label(n.name, "Heading", true)
	h.add_theme_color_override("font_color", n.color.lerp(UiTheme.IVORY, 0.45))
	v.add_child(h)
	v.add_child(UiTheme.label("%s, 지역 %d개, 인구 %s" % [sim.rules.ideology_name(n.gov), n.province_count, UiText.pop(sim.total_pop(n.id))], "Caption", true))
	var comp := sim.ethnicity.composition(n.id)
	if not comp.is_empty():
		var ct := UiTheme.label("민족: %s.  사는 사람: %s" % [sim.ethnicity.eth_name(sim.ethnicity.of_nation(n.id)),
			_share_text(comp, func(k): return sim.ethnicity.eth_name(k), 3)], "Caption", true)
		ct.set_meta("ui_name", "나라 구성")
		ct.tooltip_text = "나라 안에 사는 사람들이 어느 민족인지, 인구로 따진 비율입니다. 오래 다스리면 조금씩 나라의 민족을 닮아 갑니다."
		v.add_child(ct)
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
	# two figures where more is worse: name, a bare bar, the number; red only once it bites
	var low := _hbox(10)
	v.add_child(low)
	low.add_child(_worse_meter("discontent", "군 불만", n.discontent, 50.0,
		"군 불만: 높으면 쿠데타 위험이 커집니다. 군 처우 개선으로 낮춥니다."))
	low.add_child(_worse_meter("exhaustion", "전쟁 피로", n.war_exhaustion, 30.0,
		"전쟁 피로: 전쟁이 길어지고 큰 도시를 잃을수록 쌓입니다. 안정을 깎습니다."))
	if n.big_event_cooldown > 0:
		v.add_child(UiTheme.label("큰 위기를 겪은 지 얼마 안 되어 %s 동안은 잠잠합니다." % sim.decades_text(n.big_event_cooldown), "Caption", true))
	if own and not n.exiled:
		# national project: where the production the stock cannot hold goes (NationProjects)
		v.add_child(HSeparator.new())
		v.add_child(UiTheme.label("나라 사업", "Lead"))
		v.add_child(UiTheme.label("생산이 가득 차서 쌓아 둘 수 없는 만큼, 그리고 매달 먼저 떼는 몫이 이 사업에 들어갑니다.", "Caption", true))
		var cur := NationProjects.of(sim, n.id)
		var prow := HFlowContainer.new()
		prow.add_theme_constant_override("h_separation", 6)
		prow.add_theme_constant_override("v_separation", 6)
		v.add_child(prow)
		for pidk in NationProjects.LIST:
			var pk: String = pidk
			var plabel := String(NationProjects.NAMES[pk])
			if pk == "grow":
				var gc := NationProjects.grow_city(sim, n.id)
				if gc > 0:
					plabel += ": " + sim.cities.town_name(gc)
			var pb := UiTheme.button(("● " if pk == cur else "") + plabel)
			pb.tooltip_text = String(NationProjects.DESCS[pk])
			pb.focus_mode = Control.FOCUS_NONE
			if pk == cur:
				pb.add_theme_color_override("font_color", UiTheme.GILT)
			pb.pressed.connect(func():
				NationProjects.choose(sim, n.id, pk)
				toast("나라 사업: %s" % NationProjects.NAMES[pk])
				refresh())
			prow.add_child(pb)
		# 사업 몫: a realm that uses all its production can still give some first
		var srow := HBoxContainer.new()
		srow.add_theme_constant_override("separation", 6)
		srow.add_child(UiTheme.label("매달 먼저 떼는 몫", "Caption"))
		var cur_s := NationProjects.share(sim, n.id)
		for sv in NationProjects.SHARES:
			var sh: float = sv
			var sb := UiTheme.button(("● " if is_equal_approx(sh, cur_s) else "") + ("없음" if sh <= 0.0 else "%d%%" % int(round(sh * 100.0))))
			sb.focus_mode = Control.FOCUS_NONE
			sb.tooltip_text = "생산이 넘치지 않아도 매달 생산의 이만큼을 먼저 나라 사업에 씁니다. 그만큼 생산 대기열은 느려집니다."
			if is_equal_approx(sh, cur_s):
				sb.add_theme_color_override("font_color", UiTheme.GILT)
			sb.pressed.connect(func():
				NationProjects.set_share(sim, n.id, sh)
				refresh())
			srow.add_child(sb)
		v.add_child(srow)
		if n.last.has("project"):
			var did := String(n.last.get("project_did", ""))
			v.add_child(UiTheme.label("지난번: 사업에 쓴 생산 %.1f → %s%s" % [float(n.last.get("project_spill", 0.0)), NationProjects.NAMES.get(String(n.last["project"]), ""), (" (%s)" % did) if did != "" else ""], "Caption", true))
		else:
			v.add_child(UiTheme.label("아직 남는 생산이 없습니다. 생산이 가득 차면 사업이 시작됩니다.", "Caption", true))
		v.add_child(HSeparator.new())
		v.add_child(UiTheme.label("대응책", "Lead"))
		if n.response_cooldown > 0:
			v.add_child(UiTheme.label("%s 뒤에 다시 쓸 수 있습니다." % sim.decades_text(n.response_cooldown), "Caption", true))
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
			_live(b, why, func() -> String: return sim.politics.can_respond(n, rk), false)
			b.icon = UiIcons.tex(rk, 24, UiTheme.cat(rk))
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			grid.add_child(b)
	# modern armies
	if own and sim.era_rule("war_mode") == "fronts" and not n.exiled:
		v.add_child(HSeparator.new())
		v.add_child(UiTheme.label("군대: 사단 %.1f개" % n.divisions, "Lead"))
		var dv: Dictionary = sim.rules.division
		var why2 := sim.military.can_recruit(n, n.capital, -1)
		v.add_child(_ibtn("division", "사단 편성 (%s, 2턴)" % UiText.cost(dv["cost_gold"], dv["cost_prod"], dv["manpower"]), why2, func():
			if sim.military.recruit(n, n.capital, -1):
				Sfx.play("recruit")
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


const IDEO_ICON := {"monarchy": "crown", "republic": "scales", "theocracy": "temple", "tribal": "spear",
	"democracy": "alliance", "communism": "factory", "fascism": "helmet", "authoritarian": "seal"}


## The picture for a bundle of stats: the one that moves most.
func _stats_icon(st: Dictionary) -> String:
	var best := "stability"
	var big := -1.0
	for k in st:
		var key := String(k)
		var ik: String = key if UiIcons.SVG.has(key) else {"combat": "army", "tax": "gold", "growth": "farm", "defense": "walls",
			"upkeep": "gold", "revive": "laurel"}.get(key, "")
		if ik == "":
			continue
		if absf(float(st[k])) > big:
			big = absf(float(st[k]))
			best = ik
	return best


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
		var icol := Color(ideo.get("color", "#777777"))
		var row := _hbox(6)
		row.add_child(UiTheme.icon_rect(String(IDEO_ICON.get(k, "politics")), 22, icol.lerp(UiTheme.IVORY, 0.25)))
		var b := _bar(float(n.support[k]), "%s %d%%%s" % [ideo.get("name", k), int(n.support[k]), tag], icol)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.tooltip_text = UiText.stats(ideo.get("stats", {}), sim)
		row.mouse_filter = Control.MOUSE_FILTER_STOP
		b.mouse_filter = Control.MOUSE_FILTER_PASS
		row.add_child(b)
		v.add_child(row)
	if sim.rules.is_elective(n.gov):
		var iv := int(sim.era_rule("election_interval"))
		var left := (iv - (sim.turn + n.id) % iv) % iv
		v.add_child(UiTheme.label("다음 선거: %s" % (("10년 안" if sim.realtime else "이번 턴") if left == 0 else "%s 뒤" % sim.decades_text(left)), "", true))
		v.add_child(UiTheme.label("다른 세력이 45%를 넘으면 선거로 정권이 바뀝니다.", "Caption", true))
	else:
		v.add_child(UiTheme.label("선거가 없는 체제입니다. 반대 세력이 커지면 혁명으로 바뀝니다.", "Caption", true))
	if not n.modifiers.is_empty():
		v.add_child(HSeparator.new())
		v.add_child(UiTheme.label("지금 받는 효과", "Lead"))
		for m in n.modifiers:
			var t := int(m.get("turns", 0))
			var mk := _stats_icon(m.get("stats", {}))
			var mr := _hbox(6)
			mr.add_child(UiTheme.icon_rect(mk, 18))
			var ml := _rich_line("%s: %s%s" % [m.get("name", ""), UiText.stats(m.get("stats", {}), sim), "" if t == 0 else " (%s)" % sim.decades_text(t)])
			ml.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			mr.add_child(ml)
			v.add_child(mr)
	if not n.history.is_empty():
		v.add_child(HSeparator.new())
		v.add_child(UiTheme.label("지나온 일", "Lead"))
		for i in range(n.history.size() - 1, maxi(-1, n.history.size() - 12), -1):
			var hh: Dictionary = n.history[i]
			v.add_child(UiTheme.label("%s: %s" % [hh.get("year", ""), hh.get("text", "")], "Caption", true))


func _tab_routes(v: VBoxContainer, n: NationRegistry.Nation, own: bool) -> void:
	if own:
		v.add_child(_btn("노선 나무 크게 보기", "", func(): open_tree("route")))
	var rs: Dictionary = sim.rules.routes.get(n.route_set, {})
	v.add_child(UiTheme.label(rs.get("name", "노선 없음"), "Lead"))
	if n.route_node != "":
		var node := sim.rules.route_node(n.route_set, n.route_node)
		v.add_child(UiTheme.label("진행 중: %s (%s 남음)" % [node.get("name", ""), sim.politics.route_left_text(n, node)], "", true))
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
		var rel := sim.diplomacy.relation(me.id, o)
		# arms, name, then the relation as a coloured figure on the right;
		# war or alliance shows as a small picture beside the figure
		var b := UiTheme.button("")
		b.custom_minimum_size = Vector2(0, 34)
		b.tooltip_text = "%s: 관계 %+d%s" % [on.name, int(rel), status]
		var bh := _hbox(8)
		bh.set_anchors_preset(Control.PRESET_FULL_RECT)
		bh.offset_left = 6
		bh.offset_right = -8
		bh.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var at := TextureRect.new()
		at.texture = UiIcons.arms(on.tag, on.color, 24)
		at.custom_minimum_size = Vector2(24, 24)
		at.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
		at.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		at.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bh.add_child(at)
		var nl := UiTheme.label(on.name)
		nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bh.add_child(nl)
		if status != "":
			bh.add_child(UiTheme.icon_rect("war" if sim.diplomacy.at_war_with(me.id, o) else "alliance", 18))
		var rl := UiTheme.label("%+d" % int(rel))
		rl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		rl.add_theme_color_override("font_color", UiTheme.GOOD if rel >= 5.0 else (UiTheme.BAD if rel <= -5.0 else UiTheme.IVORY_DIM))
		bh.add_child(rl)
		b.add_child(bh)
		b.pressed.connect(func():
			focus_nation = oi
			refresh())
		v.add_child(b)


func _diplo_target(v: VBoxContainer, me: NationRegistry.Nation, t: NationRegistry.Nation) -> void:
	var hh := _hbox(10)
	var ta := TextureRect.new()
	ta.texture = UiIcons.arms(t.tag, t.color, 44)
	ta.custom_minimum_size = Vector2(44, 44)
	hh.add_child(ta)
	var h := UiTheme.label(t.name, "Heading", true)
	h.add_theme_color_override("font_color", t.color.lerp(UiTheme.IVORY, 0.5))
	h.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hh.add_child(h)
	v.add_child(hh)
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
		v.add_child(UiTheme.label("전쟁 점수 %s, %s" % [UiText.signed(ws), _war_age(w)], "Lead"))
		if sim.diplomacy.leader(w, me.id) == me.id and sim.diplomacy.enemy_leader(w, me.id) == t.id:
			var gain := sim.diplomacy.demand_provinces(w, me.id).size()
			var loss := sim.diplomacy.demand_provinces(w, t.id).size()
			for opt in [["demand", "점령지를 요구하며 강화 (지역 %d개)" % gain], ["white", "백지 평화 제안"], ["concede", "항복하고 강화 (지역 %d개 내줌)" % loss]]:
				var terms: String = opt[0]
				var ok := sim.diplomacy.peace_acceptable(w, me.id, terms)
				v.add_child(_ibtn("peace" if terms != "concede" else "break", opt[1], "" if ok else "저쪽이 받아들이지 않을 것입니다", func():
					sim.diplomacy.make_peace(w, me.id, terms)
					toast("강화했습니다")
					refresh()))
		else:
			v.add_child(UiTheme.label("강화는 양쪽 맹주끼리만 맺을 수 있습니다.", "Caption", true))
		return
	var why := sim.diplomacy.can_declare(me.id, t.id)
	var decl := _ibtn("war", "선전포고", why, func(): _confirm_war(me, t), "DangerButton")
	if why == "" and not me.claims.has(t.id):
		decl.tooltip_text = "청구권이 없어 안정이 8 떨어지고 이웃과의 관계가 나빠집니다"
	v.add_child(decl)
	var cost := 15.0 + me.province_count * 0.3
	var gb := _ibtn("gift", "선물로 관계 개선 (금 %d, 관계 +15)" % int(cost), "" if me.gold >= cost else "금이 부족합니다", func():
		sim.diplomacy.improve_relations(me.id, t.id)
		refresh())
	_live(gb, "" if me.gold >= cost else "금이 부족합니다", func() -> String: return "" if me.gold >= cost else "금이 부족합니다", false)
	v.add_child(gb)
	var ar := sim.diplomacy.alliance_refusal(me.id, t.id)
	v.add_child(_ibtn("alliance", "동맹 제안", ar, func():
		sim.diplomacy.make_alliance(me.id, t.id)
		refresh()))
	if sim.diplomacy.allied(me.id, t.id):
		v.add_child(_ibtn("break", "동맹 끊기 (관계 -25)", "", func():
			sim.diplomacy.break_alliance(me.id, t.id)
			refresh()))
	if sim.diplomacy.is_small(t) and t.id in sim.neighbor_nations(me.id):
		var ur := sim.diplomacy.union_refusal(me.id, t.id)
		var odds: Array = sim.diplomacy.union_odds(me.id, t.id)
		var ub := _ibtn("alliance", "연합해 한 나라 되기 (금 %d, 성사 %d%%)" % [int(sim.diplomacy.union_cost(me, t)), int(float(odds[0]) * 100.0)], ur, func():
			if sim.diplomacy.propose_union(me.id, t.id):
				Sfx.play("fame")
				toast("%s 하나가 되었습니다" % Simulation.jo(t.name, "와"))
			else:
				toast("%s 거절했습니다. 관계 -10" % Simulation.jo(t.name, "가"))
			refresh())
		if ur == "":
			ub.tooltip_text = "전쟁 없이 땅을 넓히는 길입니다. 저쪽 땅, 장정, 금이 모두 우리 것이 됩니다.\n성사 이유: %s\n거절당하면 관계 -10, 30년 뒤 다시 청할 수 있습니다." % ", ".join(odds[1])
		v.add_child(ub)
	if sim.diplomacy.is_small(me):
		var pr := sim.diplomacy.protection_refusal(me.id, t.id)
		var pb := _ibtn("walls", "보호 요청 (100년 동안 세금 15% 바침)", pr, func():
			sim.diplomacy.ask_protection(me.id, t.id)
			toast("%s의 보호를 받습니다" % t.name)
			refresh())
		if pr == "":
			pb.tooltip_text = "동맹이 되어 우리가 공격받으면 함께 싸웁니다. 저쪽 전쟁에 끌려갈 수도 있습니다."
		v.add_child(pb)
		var mr := sim.diplomacy.merc_refusal(me.id, t.id)
		var mb := _ibtn("army", "용병 보내기 (금 +%d, 장정 절반)" % int(sim.diplomacy.merc_pay(me)), mr, func():
			var got := sim.diplomacy.send_mercenaries(me.id, t.id)
			toast("용병을 보내고 금 %d를 받았습니다" % int(got))
			refresh())
		if mr == "":
			mb.tooltip_text = "관계 +15. 저쪽의 적들과는 관계가 8씩 나빠집니다. 40년 뒤 다시 보낼 수 있습니다."
		v.add_child(mb)


func _confirm_war(me: NationRegistry.Nation, t: NationRegistry.Nation) -> void:
	var allies := []
	for a in sim.diplomacy.allies_of(t.id):
		allies.append(sim.nation(a).name)
	var body := "%s 전쟁을 시작합니다." % Simulation.jo(t.name, "와")
	if not allies.is_empty():
		body += "\n%s 저쪽 편으로 참전합니다." % Simulation.jo(", ".join(allies), "가")
	if not me.claims.has(t.id):
		body += "\n청구권이 없어 안정이 8 떨어집니다."
	body += "\n무엇을 얻으려는 전쟁입니까? 목표에 따라 강화 조건이 달라집니다."
	var opts := []
	for gk in ["conquest", "tribute", "client"]:
		var gd: Dictionary = sim.diplomacy.GOALS[gk]
		var goal: String = gk
		opts.append([gd["name"], func():
			sim.diplomacy.declare_war(me.id, t.id, goal)
			refresh(), gd["desc"]])
	opts.append(["그만두기", func(): pass])
	_next_art = "army"
	dialog("선전포고", body, opts, 0.0)


func _tab_tech(v: VBoxContainer, n: NationRegistry.Nation, own: bool) -> void:
	if own:
		v.add_child(_btn("연구 나무 크게 보기", "", func(): open_tree("research")))
	var per_turn := maxf(float(n.last.get("research", 1.0)), 0.1)
	if n.research_tech != "":
		# what is being learnt: its picture, name and how long is left
		var rt := sim.rules.tech(n.research_tech)
		var rc := sim.rules.tech_cat(n.research_tech)
		var col := Color(String(rc["color"]))
		var cost := sim.economy.tech_cost(n, n.research_tech)
		var h := _hbox(10)
		h.add_child(_tech_badge(String(rt.get("icon", "research")), col, 48))
		var hv := _vbox(2)
		hv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var left := sim.economy.steps_to(cost - n.research_progress, per_turn, "research", cost)
		hv.add_child(UiTheme.label("연구 중, %s. %s 남음" % [rc["name"], sim.economy.time_text(left)], "Caption"))
		var nm := UiTheme.label(String(rt["name"]), "Lead")
		nm.add_theme_color_override("font_color", col.lerp(UiTheme.IVORY, 0.35))
		hv.add_child(nm)
		hv.add_child(_bar(n.research_progress / maxf(cost, 1.0) * 100.0, "%d / %d" % [int(n.research_progress), int(cost)], col.darkened(0.25)))
		h.add_child(hv)
		h.tooltip_text = _tech_tip(n, n.research_tech)
		h.mouse_filter = Control.MOUSE_FILTER_STOP
		v.add_child(h)
	# the five kinds, as a key
	var key := _hbox(8)
	for ck in ["military", "economy", "works", "science", "civic"]:
		var c: Dictionary = sim.rules.tech_cats.get(ck, {})
		if c.is_empty():
			continue
		var kc := Color(String(c["color"]))
		var kh := _hbox(3)
		kh.add_child(UiTheme.icon_rect(String(c["icon"]), 16, kc))
		var kl := UiTheme.label(String(c["name"]), "Caption")
		kl.add_theme_color_override("font_color", kc)
		kh.add_child(kl)
		key.add_child(kh)
	v.add_child(key)
	var opts := sim.economy.available_techs(n)
	if not opts.is_empty():
		v.add_child(UiTheme.label("다음에 배울 기술" + (" (눌러서 고르기)" if own else ""), "Lead"))
		var g := GridContainer.new()
		g.columns = 2
		g.add_theme_constant_override("h_separation", 6)
		g.add_theme_constant_override("v_separation", 6)
		for tid in opts:
			g.add_child(_tech_tile(n, tid, own, per_turn))
		v.add_child(g)
		v.add_child(UiTheme.label("이웃이 이미 아는 기술은 25% 싸게 배웁니다.", "Caption", true))
	v.add_child(HSeparator.new())
	# what is known, by kind: a row of small pictures each
	v.add_child(UiTheme.label("아는 기술 %d개" % n.techs.size(), "Lead"))
	for ck in ["military", "economy", "works", "science", "civic"]:
		var row := _hbox(4)
		var c: Dictionary = sim.rules.tech_cats.get(ck, {})
		if c.is_empty():
			continue
		var kc := Color(String(c["color"]))
		var count := 0
		var lab := UiTheme.label(String(c["name"]), "Caption")
		lab.custom_minimum_size = Vector2(34, 0)
		lab.add_theme_color_override("font_color", kc)
		row.add_child(lab)
		for tid in n.techs:
			var t := sim.rules.tech(tid)
			if String(t.get("cat", "")) != ck:
				continue
			var ic := _tech_badge(String(t.get("icon", "research")), kc, 26)
			ic.tooltip_text = _tech_tip(n, tid)
			ic.mouse_filter = Control.MOUSE_FILTER_STOP
			row.add_child(ic)
			count += 1
		if count == 0:
			var none := UiTheme.label("아직 없음", "Caption")
			none.add_theme_color_override("font_color", UiTheme.IVORY_DIM)
			row.add_child(none)
		v.add_child(row)


## A technology's picture on a dark roundel ringed in its kind's colour.
func _tech_badge(icon: String, col: Color, px: int) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("161a20")
	sb.border_color = col.darkened(0.15)
	sb.set_border_width_all(2 if px >= 40 else 1)
	sb.set_corner_radius_all(px)
	sb.set_content_margin_all(px * 0.14)
	p.add_theme_stylebox_override("panel", sb)
	p.custom_minimum_size = Vector2(px, px)
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var r := UiTheme.icon_rect(icon, int(px * 0.68), col)
	p.add_child(r)
	return p


func _tech_tip(n: NationRegistry.Nation, tid: String) -> String:
	var t := sim.rules.tech(tid)
	var c := sim.rules.tech_cat(tid)
	var lines := ["%s (%s)" % [t.get("name", tid), c["name"]]]
	if String(t.get("desc", "")) != "":
		lines.append(String(t["desc"]))
	var st := UiText.stats(t.get("stats", {}), sim)
	if st != "":
		lines.append(st)
	var req: Array = t.get("requires", [])
	if not req.is_empty():
		var names := []
		for r in req:
			names.append(sim.rules.tech(r).get("name", r))
		lines.append("먼저 배울 것: %s" % ", ".join(names))
	return "\n".join(lines)


## One choice of research: the picture, the name and the cost in turns.
func _tech_tile(n: NationRegistry.Nation, tid: String, own: bool, per_turn: float) -> Button:
	var t := sim.rules.tech(tid)
	var c := sim.rules.tech_cat(tid)
	var col := Color(String(c["color"]))
	var cost := sim.economy.tech_cost(n, tid)
	var b := Button.new()
	b.toggle_mode = true
	b.button_pressed = tid == n.research_tech
	b.disabled = not own
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(170, 54)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.tooltip_text = _tech_tip(n, tid)
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color("1f252d") if state != "hover" else Color("283039")
		if state in ["pressed", "hover_pressed"]:
			sb.bg_color = col.darkened(0.72)
		sb.border_color = col.darkened(0.35) if not state in ["pressed", "hover_pressed"] else col
		sb.border_width_left = 5
		sb.border_width_top = 1
		sb.border_width_right = 1
		sb.border_width_bottom = 1
		if state in ["pressed", "hover_pressed"]:
			sb.set_border_width_all(2)
			sb.border_width_left = 5
		sb.set_corner_radius_all(3)
		b.add_theme_stylebox_override(state, sb)
	var h := _hbox(6)
	h.set_anchors_preset(Control.PRESET_FULL_RECT)
	h.offset_left = 9
	h.offset_right = -4
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ic := UiTheme.icon_rect(String(t.get("icon", "research")), 30, col)
	h.add_child(ic)
	var tv := _vbox(0)
	tv.alignment = BoxContainer.ALIGNMENT_CENTER
	tv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var nm := UiTheme.label(String(t["name"]))
	nm.add_theme_font_size_override("font_size", 15)
	nm.clip_text = true
	nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tv.add_child(nm)
	var turns := sim.economy.steps_to(cost - (n.research_progress if tid == n.research_tech else 0.0), per_turn, "research", cost)
	var cl := UiTheme.label("%s (%d점)" % [sim.economy.time_text(turns), int(cost)], "Caption")
	cl.add_theme_color_override("font_color", col.lerp(UiTheme.IVORY_DIM, 0.4))
	cl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tv.add_child(cl)
	h.add_child(tv)
	b.add_child(h)
	b.pressed.connect(func():
		n.research_tech = tid
		if guide != null and is_instance_valid(guide):
			guide.note_research()
		refresh())
	return b


# ================================================================== log

func _on_notified(_text: String, _kind: String) -> void:
	if _notes == null or not is_instance_valid(_notes):
		return
	if not sim.log_lines.is_empty():
		var l: Dictionary = sim.log_lines[-1]
		if AlertRules.is_notice(l):
			_add_notice(l)
		if not _take_moment(l):
			_note_sound(l)
			if AlertRules.big_pause(l, sim.player) and not _muted.has("big:" + String(l.get("tag", ""))):
				_big_queue.append(l)
	# a busy day brings many lines: the three-line log is rebuilt once, at the end of the frame
	if not _log_queued:
		_log_queued = true
		_flush_log.call_deferred()


var _log_queued := false


func _flush_log() -> void:
	_log_queued = false
	_rebuild_log()


# ================================================================== big moments

var _moment_pick: Dictionary = {}        ## the moment this turn will show, if any
var _moment_view: MomentView = null
var _moment_turn := -1                   ## the turn whose moment was shown
var _world_moment_turn := -99            ## last time other powers' news took the screen
const WORLD_MOMENT_GAP := 6              ## turns between moments about other powers


## Whether a line of news becomes this turn's moment. One moment a turn at most:
## the gravest wins, the rest stay plain notices (and the scroll, if they pause).
var no_moments := false                  ## screenshots of the plain map


func _take_moment(l: Dictionary) -> bool:
	if no_moments or not DisplayPrefs.moments() or _hud == null or not is_instance_valid(_hud) or (autoplay and not sim.realtime) \
			or DisplayServer.get_name() == "headless":
		return false
	var mo := MomentView.classify(l, sim)
	if mo.is_empty():
		return false
	if bool(mo.get("major", false)) and _moment_clock() - _world_moment_turn < WORLD_MOMENT_GAP:
		return false
	if _moment_turn == _moment_clock() and int(mo["pri"]) < 90:
		return false             # one a turn, unless it is the gravest kind
	if not _moment_pick.is_empty() and int(_moment_pick["pri"]) >= int(mo["pri"]):
		return false
	if not _moment_pick.is_empty():
		# the one it pushes aside goes back to being ordinary news
		var old: Dictionary = _moment_pick["line"]
		_note_sound(old)
		if AlertRules.big_pause(old, sim.player) and not _muted.has("big:" + String(old.get("tag", ""))):
			_big_queue.append(old)
	mo["line"] = l
	var first := _moment_pick.is_empty()
	_moment_pick = mo
	if first:
		_wait_and_play.call_deferred()
	return true


## A turn in the old game; in real time a season, so the screen is taken at
## most once every three months (the gravest news always gets through).
func _moment_clock() -> int:
	return sim.month_index() / 3 if sim.realtime else sim.turn


## The main scene tells how long the map still needs to play out the strokes.
var moment_wait := Callable()


func _wait_and_play() -> void:
	await get_tree().process_frame
	var w := 0.0
	if moment_wait.is_valid():
		w = clampf(float(moment_wait.call()), 0.0, 4.0)
	if w > 0.0:
		await get_tree().create_timer(w + 0.15).timeout
	_play_moment()


## Whether a moment waits or plays; with `prefix`, only one whose kind starts so
## (a fallen capital already has its moment, so it needs no headline band).
func moment_pending(prefix := "") -> bool:
	if not _moment_pick.is_empty():
		return String(_moment_pick["kind"]).begins_with(prefix)
	if _moment_view != null and is_instance_valid(_moment_view):
		return String(_moment_view.m.get("kind", "")).begins_with(prefix)
	return false


func moment_showing() -> bool:
	return _moment_view != null and is_instance_valid(_moment_view)


func _play_moment() -> void:
	if _moment_pick.is_empty() or (_moment_view != null and is_instance_valid(_moment_view)):
		return
	var mo := _moment_pick
	_moment_pick = {}
	show_moment(mo)


## Puts a moment on the screen now (also for screenshots). `freeze` >= 0 holds it
## at that second.
func show_moment(mo: Dictionary, freeze := -1.0) -> void:
	if bool(mo.get("major", false)):
		_world_moment_turn = _moment_clock()
	_moment_turn = _moment_clock()
	var v := MomentView.new()
	v.theme = _theme
	root.add_child(v)
	_moment_view = v
	var pid := int(mo.get("pid", -1))
	var at = null
	if pid > 0 and _map_data != null:
		at = _map_data.get_province(pid)["center"]
	v.play(mo, _camera, at)
	v.grab_focus()
	if freeze >= 0.0:
		v.freeze_at(freeze)
	v.finished.connect(func():
		_moment_view = null
		_show_big_next()
		moment_done.emit())


## One sound for a piece of news that touches the player.
func _note_sound(l: Dictionary) -> void:
	if sim.player == 0:
		return
	var tag := String(l.get("tag", ""))
	var kind := String(l.get("kind", ""))
	if tag == "ambition":
		Sfx.play("fame")
	elif kind == "war" and sim.player in l.get("about", []):
		Sfx.play("war")
	elif kind == "peace" and sim.player in l.get("about", []):
		Sfx.play("peace")
	elif AlertRules.is_notice(l):
		Sfx.play("alert")


## The bottom bar is laid out for a screen 1600 wide. When the player draws
## the interface larger, the command console would slide under the news, so
## it steps aside; what it says also shows in the alerts under the treasury.
## Lays the bottom bar's panels side by side to fit the window: minimap,
## ruler, actions, command console, news. Each gets at least what its contents
## need; when the window (or a large interface scale) leaves too little room,
## the ruler's card narrows, then the action captions go (their tooltips
## stay), then the console folds away, and the news takes what is left.
var _fit_queued := false


func _fit_later() -> void:
	_fit_queued = false
	_fit_bottom()


func _fit_bottom() -> void:
	if _b_mm == null or not is_instance_valid(_b_mm) or _b_ac == null or not is_instance_valid(_b_ac):
		return
	var w := get_viewport().get_visible_rect().size.x
	const GAP := 6.0
	var NEWS_MIN := maxf(230.0, _b_nw.get_combined_minimum_size().x) if _b_nw != null and is_instance_valid(_b_nw) else 250.0
	const CC_W := 250.0  # 250: leaves ~14 px slack at 1600 wide so a longer ruler or treasury line does not push the console out
	for cap in _action_caps:
		if is_instance_valid(cap):
			(cap as Control).visible = true
	for part in [_b_pic, _b_modes, _b_ftabs, _b_rc]:
		if part != null and is_instance_valid(part):
			(part as Control).visible = true
	if _b_arow != null and is_instance_valid(_b_arow):
		_b_arow.add_theme_constant_override("separation", 10)
	var mmw := maxf(268.0, _b_mm.get_combined_minimum_size().x)
	var rcmin := _b_rc.get_combined_minimum_size().x
	var rcw := maxf(420.0, rcmin)
	var acw := _b_ac.get_combined_minimum_size().x
	var show_cc := _console_frame != null and is_instance_valid(_console_frame)
	var need := mmw + rcw + acw + NEWS_MIN + GAP * 3 + ((CC_W + GAP) if show_cc else 0.0)
	if need > w:
		var cut := minf(need - w, rcw - rcmin)
		rcw -= cut
		need -= cut
	if need > w and show_cc:
		show_cc = false
		need -= CC_W + GAP
	if need > w:
		for cap in _action_caps:
			if is_instance_valid(cap):
				(cap as Control).visible = false
		var nacw := _b_ac.get_combined_minimum_size().x
		need -= acw - nacw
		acw = nacw
	# still too narrow (a big interface scale): fold more, least needed first
	var folds := [[_b_ftabs, _b_nw], [_b_pic, _b_rc], [_b_modes, _b_mm]]
	for f in folds:
		if need <= w:
			break
		var part: Control = f[0]
		var holder: Control = f[1]
		if part == null or not is_instance_valid(part) or holder == null or not is_instance_valid(holder):
			continue
		var before := holder.get_combined_minimum_size().x
		part.visible = false
		var saved := before - holder.get_combined_minimum_size().x
		need -= saved
		if holder == _b_nw:
			NEWS_MIN = maxf(200.0, NEWS_MIN - saved)
		elif holder == _b_rc:
			rcmin = _b_rc.get_combined_minimum_size().x
			rcw = rcmin
		elif holder == _b_mm:
			mmw = maxf(160.0, mmw - saved)
	if need > w and _b_arow != null and is_instance_valid(_b_arow):
		_b_arow.add_theme_constant_override("separation", 3)
		var nacw2 := _b_ac.get_combined_minimum_size().x
		need -= acw - nacw2
		acw = nacw2
	# last: the ruler's card goes (the portrait at the top right still opens the court).
	# Measured again here, from what the folded panels now really need.
	var nw_need := _b_nw.get_combined_minimum_size().x if _b_nw != null and is_instance_valid(_b_nw) else NEWS_MIN
	var need2 := mmw + rcw + acw + nw_need + GAP * 3 + ((CC_W + GAP) if show_cc else 0.0)
	var show_rc := need2 <= w
	_b_rc.visible = show_rc
	if "--uicheck=1" in OS.get_cmdline_user_args():
		print("UIFIT w=%d mm=%d rc=%d(min %d) ac=%d cc=%s nw=%d need2=%d" % [w, mmw, rcw, rcmin, acw, show_cc, nw_need, need2])
	var x := 0.0
	for p in [[_b_mm, mmw], [_b_rc, rcw], [_b_ac, acw]]:
		var c: Control = p[0]
		if not c.visible:
			continue
		c.offset_left = x
		c.offset_right = x + float(p[1])
		c.grow_vertical = Control.GROW_DIRECTION_BEGIN
		x += float(p[1]) + GAP
	if _console_frame != null and is_instance_valid(_console_frame):
		_console_frame.visible = show_cc
		if show_cc:
			_console_frame.offset_left = x
			_console_frame.offset_right = x + CC_W
			_console_frame.grow_vertical = Control.GROW_DIRECTION_BEGIN
			x += CC_W + GAP
		if _console_tab != null and is_instance_valid(_console_tab):
			_console_tab.visible = show_cc
			_console_tab.offset_left = _console_frame.offset_left + (CC_W - 128.0) * 0.5
			_console_tab.offset_right = _console_tab.offset_left + 128.0
	if _b_nw != null and is_instance_valid(_b_nw):
		_b_nw.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
		_b_nw.offset_left = x
		_b_nw.offset_right = maxf(w, x + NEWS_MIN)
		_b_nw.offset_top = -BOTTOM_H
		_b_nw.offset_bottom = 0
		_b_nw.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_fit_top(w)
	_fit_side(w)


## The treasury between the date (left) and the round buttons (right): centred
## when there is room, pushed aside or drawn tighter when there is not.
func _fit_top(w: float) -> void:
	if _b_tc == null or not is_instance_valid(_b_tc) or _top_stats == null:
		return
	var gl := _b_tl.offset_left + maxf(_b_tl.offset_right - _b_tl.offset_left, _b_tl.get_combined_minimum_size().x) + 6.0
	var trw := maxf(_b_tr.offset_right - _b_tr.offset_left, _b_tr.get_combined_minimum_size().x)
	var gr := w - 78.0 - trw - 6.0
	var tw := _b_tc.get_combined_minimum_size().x
	if tw > gr - gl:
		for c in _top_stats.get_children():
			if c is MarginContainer:
				c.add_theme_constant_override("margin_left", 2)
				c.add_theme_constant_override("margin_right", 2)
		tw = _b_tc.get_combined_minimum_size().x
	if tw > gr - gl:
		# the changes in brackets go first (their tooltips keep them)
		for c in _top_stats.get_children():
			if c.has_meta("small") and is_instance_valid(c.get_meta("small")):
				(c.get_meta("small") as Control).visible = false
		tw = _b_tc.get_combined_minimum_size().x
	for drop in ["laurel", "production", "research", "manpower", "food"]:
		if tw <= gr - gl:
			break
		for c in _top_stats.get_children():
			if String(c.get_meta("stat", "")) == drop:
				(c as Control).visible = false
		tw = _b_tc.get_combined_minimum_size().x
	tw = maxf(tw, minf(580.0, gr - gl))
	var left := w * 0.5 - tw * 0.5
	left = clampf(left, gl, maxf(gl, gr - tw))
	_b_tc.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_b_tc.offset_left = left
	_b_tc.offset_right = left + tw
	_b_tc.grow_horizontal = Control.GROW_DIRECTION_END
	if _alert_row != null and is_instance_valid(_alert_row):
		_alert_row.set_anchors_preset(Control.PRESET_TOP_LEFT)
		_alert_row.offset_left = left + tw * 0.5 - 300.0
		_alert_row.offset_right = left + tw * 0.5 + 300.0


## The big menu on the left and the armies above the bottom bar: on a short
## window the menu's buttons get thinner so the menu ends above the minimap,
## and the army cards keep clear of the menu.
func _fit_side(w: float) -> void:
	var h := get_viewport().get_visible_rect().size.y
	if _b_lm != null and is_instance_valid(_b_lm):
		# on a short window the menu rises to just under the wars
		var top := 206.0
		if _war_strip != null and is_instance_valid(_war_strip):
			var ws := _war_strip.get_combined_minimum_size().y
			_war_strip.offset_bottom = _war_strip.offset_top + ws
			if h < 820.0:
				top = clampf(_war_strip.offset_top + ws + 8.0, TOP_H + 10.0, 206.0)
		_b_lm.offset_top = top
		var room := h - BOTTOM_H - 10.0 - _b_lm.offset_top
		for bh in [46.0, 40.0, 34.0]:
			for b in _drawer_btns:
				if is_instance_valid(b):
					(b as Button).custom_minimum_size.y = bh
					(b as Button).add_theme_constant_override("icon_max_width", int(bh - 8.0))
			if _b_lm.get_combined_minimum_size().y <= room:
				break
		_b_lm.offset_bottom = _b_lm.offset_top
		_b_lm.size.y = 0
	if _notice_col != null and is_instance_valid(_notice_col):
		# no higher than just under the portrait: the oldest tokens give way
		var nroom := h - BOTTOM_H - 6.0 - 104.0
		_notice_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_notice_col.offset_top = -BOTTOM_H - 6.0 - minf(430.0, nroom)
		var kids := _notice_col.get_children()
		var k := 0
		while _notice_col.get_combined_minimum_size().y > nroom and k < kids.size() - 1:
			(kids[k] as Control).visible = false
			k += 1
	if army_bar != null and is_instance_valid(army_bar):
		# right of the big menu, no wider than the room left of the news column
		var left := MENU_W + 18.0
		var right := w - 6.0
		if _notice_col != null and is_instance_valid(_notice_col) and _notice_col.visible:
			right = minf(right, _notice_col.get_global_rect().position.x - 8.0)
		army_bar.offset_left = left
		army_bar.offset_right = left + clampf(right - left, 340.0, ARMY_BAR_W)


# ================================================================== alerts and notices

const SEV_COL := [Color("b8a77e"), Color("e0a93a"), Color("ff5b50")]


## A round token: an icon on a dark disc ringed in the severity colour.
func _token(icon: String, sev: int, px: int, tip: String) -> Button:
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(px, px)
	b.icon = UiIcons.tex(icon, int(px * 0.56), SEV_COL[sev].lightened(0.15))
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.expand_icon = false
	for st in ["normal", "hover", "pressed", "hover_pressed"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color("1c1a17") if st == "normal" else Color("2c2620")
		sb.border_color = SEV_COL[sev] if st == "normal" else SEV_COL[sev].lightened(0.3)
		sb.set_border_width_all(3 if sev == 2 else 2)
		sb.set_corner_radius_all(px)
		sb.shadow_color = Color(0, 0, 0, 0.5)
		sb.shadow_size = 3
		if sev == 2:
			sb.shadow_color = Color(SEV_COL[2], 0.45)
			sb.shadow_size = 5
		b.add_theme_stylebox_override(st, sb)
	b.tooltip_text = tip
	return b


func _refresh_wars() -> void:
	if _war_strip == null or not is_instance_valid(_war_strip):
		return
	_clear(_war_strip)
	var me := sim.player_nation()
	if me == null or not me.is_alive():
		return
	var ws: Array = sim.diplomacy.wars_of(me.id)
	for i in mini(ws.size(), 2):
		var w: Dictionary = ws[i]
		var foe := sim.nation(sim.diplomacy.enemy_leader(w, me.id))
		if foe == null:
			continue
		var score := sim.diplomacy.warscore_for(w, me.id)
		var goal: Dictionary = Diplomacy.GOALS.get(String(w.get("goal", "")), {})
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(0, 46)
		_plate_button(b, 3.0)
		var row := _hbox(8)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		row.offset_left = 8
		row.offset_right = -8
		b.add_child(row)
		var flag := TextureRect.new()
		flag.texture = UiIcons.arms(foe.tag, foe.color, 26)
		flag.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
		flag.custom_minimum_size = Vector2(28, 0)
		flag.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(flag)
		var col := _vbox(3)
		col.alignment = BoxContainer.ALIGNMENT_CENTER
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(col)
		var name := UiTheme.label("%s의 전쟁" % Simulation.jo(foe.name, "와"), "Caption")
		name.add_theme_color_override("font_color", UiTheme.IVORY)
		name.add_theme_font_size_override("font_size", 14)
		name.clip_text = true
		name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		name.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_child(name)
		# surrender progress (HOI): theirs green on top, ours red below, 80% marked
		var sp_them := sim.diplomacy.surrender_progress(foe.id)
		var sp_us := sim.diplomacy.surrender_progress(me.id)
		var bar := SurrenderBar.new()
		bar.set_values(sp_them, sp_us)
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_child(bar)
		var nums := _vbox(0)
		nums.alignment = BoxContainer.ALIGNMENT_CENTER
		nums.mouse_filter = Control.MOUSE_FILTER_IGNORE
		nums.custom_minimum_size = Vector2(54, 0)
		for pair in [["적 %d%%" % int(sp_them), UiTheme.GOOD], ["우리 %d%%" % int(sp_us), UiTheme.BAD]]:
			var num := UiTheme.label(String(pair[0]), "Caption")
			num.add_theme_color_override("font_color", pair[1])
			num.add_theme_font_override("font", UiTheme.bold)
			num.add_theme_font_size_override("font_size", 12)
			num.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			num.mouse_filter = Control.MOUSE_FILTER_IGNORE
			nums.add_child(num)
		row.add_child(nums)
		var lead := "우리가 앞섭니다" if score > 0.5 else ("저쪽이 앞섭니다" if score < -0.5 else "팽팽합니다")
		b.tooltip_text = "항복 점수: %s %d%% (초록) / 우리 %d%% (빨강)\n80%%에 닿으면 그 나라는 무조건 항복합니다.\n점령당한 땅의 가치로 오릅니다: 도시가 클수록, 본토일수록 크고 수도는 아주 큽니다.\n싸움에서 진 만큼도 조금 오릅니다 (최대 15%%).\n항복하면 군대는 해산되고 적이 점령한 땅을 내줍니다.\n\n전쟁 점수 %+d: %s\n목표: %s, %s\n전쟁 피로 %d\n\n눌러서 외교에서 강화를 청합니다." % [
			foe.name, int(sp_them), int(sp_us), int(round(score)), lead, String(goal.get("name", "?")), String(goal.get("desc", "")), int(me.war_exhaustion)]
		b.pressed.connect(func(): open_drawer("외교"))
		_war_strip.add_child(b)


var _alert_sig := ""


func _refresh_alerts() -> void:
	if _alert_row == null or not is_instance_valid(_alert_row):
		return
	var _pc := Prof.t()
	var all := AlertRules.collect(sim)
	Prof.add("ui: alert collect", _pc)
	# the same alerts as last time: nothing to build again
	var sig := str(_muted.keys())
	for a in all:
		sig += "|%s|%s|%d" % [a["key"], a["tip"], int(a["sev"])]
	if sig == _alert_sig and _alert_row.get_child_count() > 0:
		return
	_alert_sig = sig
	_pc = Prof.t()
	_clear(_alert_row)
	Prof.add("ui: alert clear", _pc)
	_pc = Prof.t()
	var keys := {}
	var muted_n := 0
	for a in all:
		keys[a["key"]] = true
		if _muted.has(a["key"]):
			muted_n += 1
			continue
		var tip: String = a["tip"] + "\n\n왼쪽 클릭: 살펴보기\n오른쪽 클릭: 이 알림 끄기"
		var b := _token(a["icon"], int(a["sev"]), 40, tip)
		var page: String = a["page"]
		var pid: int = a["pid"]
		var key: String = a["key"]
		b.gui_input.connect(func(e):
			if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_RIGHT:
				_muted[key] = true
				_refresh_alerts())
		b.pressed.connect(func():
			if pid > 0:
				province_requested.emit(pid)
			elif page != "":
				open_drawer(page))
		_alert_row.add_child(b)
	if muted_n > 0 or (not _muted.is_empty() and all.is_empty()):
		var u := Button.new()
		u.text = "꺼 둔 알림 %d" % muted_n
		u.focus_mode = Control.FOCUS_NONE
		u.add_theme_font_size_override("font_size", UiTheme.SIZE_SMALL)
		u.tooltip_text = "눌러서 꺼 둔 알림을 모두 다시 켭니다."
		_plate_button(u, 3.0)
		u.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		u.pressed.connect(func():
			_muted.clear()
			_refresh_alerts()
			_refresh_notices())
		_alert_row.add_child(u)
	Prof.add("ui: alert build (%d)" % all.size(), _pc)
	# the capital newly in danger stops the game once
	if keys.has("capital") and not _last_alert_keys.has("capital") and not _muted.has("capital"):
		var me := sim.player_nation()
		if me != null:
			_big_queue.append({"tag": "capital", "pid": me.capital,
				"text": "적군이 수도 %s 가까이 왔습니다. 군대를 불러들이거나 강화를 서두르세요." % sim.place_name(me.capital)})
	_last_alert_keys = keys


func _add_notice(l: Dictionary) -> void:
	var key := "%s|%s" % [l.get("tag", ""), l.get("kind", "")]
	if _muted.has("notice:" + key):
		return
	for n in _notices:
		if n["key"] == key and int(n["turn"]) == sim.turn:
			n["count"] = int(n["count"]) + 1
			n["line"] = l
			return
	_notices.append({"key": key, "line": l, "count": 1, "turn": sim.turn, "sev": AlertRules.notice_sev(l)})
	_refresh_notices()


## Minor notices fade after a turn, middling ones after three, grave ones after six.
func _refresh_notices(force := false) -> void:
	if _notice_col == null or not is_instance_valid(_notice_col):
		return
	# a new notice must not rebuild (or push up) the token under the mouse:
	# its tooltip would vanish and come back. Caught up when the mouse leaves.
	if not force and mouse_on(_notice_col):
		_held_parts["wars"] = true
		return
	var life := [1, 3, 6]
	_notices = _notices.filter(func(n): return sim.turn - int(n["turn"]) <= life[int(n["sev"])])
	while _notices.size() > 8:
		_notices.pop_front()
	_clear(_notice_col)
	# as many as fit between the portrait and the bottom bar, newest kept
	var fit := maxi(2, int((get_viewport().get_visible_rect().size.y - BOTTOM_H - 110.0) / 52.0))
	for n in _notices.slice(maxi(0, _notices.size() - fit)):
		var l: Dictionary = n["line"]
		var cnt := int(n["count"])
		var tip := "%s\n%s" % [l.get("year", ""), l.get("text", "")]
		if cnt > 1:
			tip += "\n같은 일이 %d번 있었습니다." % cnt
		tip += "\n\n왼쪽 클릭: 그곳으로\n오른쪽 클릭: 닫기 (Shift: 이런 알림 끄기)"
		var b := _token(AlertRules.notice_icon(l), int(n["sev"]), 46, tip)
		if cnt > 1:
			var badge := Label.new()
			badge.text = str(cnt)
			badge.add_theme_font_size_override("font_size", UiTheme.SIZE_SMALL)
			badge.add_theme_color_override("font_color", Color.WHITE)
			var bs := StyleBoxFlat.new()
			bs.bg_color = Color("9c1f1f")
			bs.set_corner_radius_all(9)
			bs.set_content_margin_all(2)
			bs.content_margin_left = 5
			bs.content_margin_right = 5
			badge.add_theme_stylebox_override("normal", bs)
			badge.position = Vector2(30, -4)
			b.add_child(badge)
		var pid := int(l.get("pid", -1))
		var entry: Dictionary = n
		b.gui_input.connect(func(e):
			if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_RIGHT:
				if e.shift_pressed:
					_muted["notice:" + String(entry["key"])] = true
				_notices.erase(entry)
				_refresh_notices(true))
		var ntag := String(l.get("tag", ""))
		b.pressed.connect(func():
			_notices.erase(entry)
			if pid > 0:
				province_requested.emit(pid)
				if ntag == "battle":
					var rep := sim.military.last_battle_at(pid)
					if not rep.is_empty():
						show_battle(rep)
			else:
				_show_chronicle()
			_refresh_notices(true))
		_notice_col.add_child(b)


const BIG_TITLE := {"coup": "쿠데타", "revolution": "혁명", "civil_war": "내전", "collapse": "나라가 무너지다",
	"war_declared": "선전포고", "capital": "수도가 위험합니다"}
const BIG_ART := {"coup": "night", "revolution": "crowd", "civil_war": "camp", "collapse": "ruins", "war_declared": "army", "capital": "riders"}


## Grave happenings stop the clock and open the scroll, one at a time.
func _show_big_next() -> void:
	if _big_queue.is_empty() or has_dialog() or _hud == null or not is_instance_valid(_hud):
		return
	var l: Dictionary = _big_queue.pop_front()
	var tag: String = l.get("tag", "")
	Sfx.play("event")
	var pid := int(l.get("pid", -1))
	var opts := [["확인", func(): _show_big_next()]]
	if pid > 0:
		opts.insert(0, ["그곳을 본다", func():
			province_requested.emit(pid)
			_show_big_next()])
	opts.append(["이런 일로 멈추지 않기", func():
		_muted["big:" + tag] = true
		_show_big_next()])
	_next_art = BIG_ART.get(tag, "army")
	dialog(BIG_TITLE.get(tag, "큰일"), String(l.get("text", "")), opts, float(hash(tag) % 97), Color("b85a40"))


const NOTE_ICON := {"war": "war", "battle": "army", "peace": "peace", "diplomacy": "diplomacy", "world": "nation",
	"politics": "politics", "build": "production", "tech": "research", "route": "route", "city": "city", "info": "politics"}


## News, bottom right: the latest entries of the chosen kind, newest on top.
func _rebuild_log() -> void:
	if _notes == null or not is_instance_valid(_notes):
		return
	_clear(_notes)
	var picked := []
	for i in range(sim.log_lines.size() - 1, -1, -1):
		var l: Dictionary = sim.log_lines[i]
		var lk := String(l.get("kind", ""))
		# routine news (a re-election, a quiet succession) stays in the chronicle
		# and under politics, not on the three lines everybody reads
		var hit := lk != "info" if _news_filter == "" else (lk == _news_filter or (_news_filter == "politics" and lk == "info"))
		if hit:
			picked.append(l)
		if picked.size() >= 3:
			break
	if picked.is_empty():
		_notes.add_child(UiTheme.label("아직 소식이 없습니다.", "Caption"))
	for l in picked:
		var kind: String = l.get("kind", "")
		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", UiFrames.row())
		card.mouse_filter = Control.MOUSE_FILTER_STOP
		card.tooltip_text = "%s\n%s\n\n눌러서 연대기 보기" % [l.get("year", ""), l.get("text", "")]
		card.gui_input.connect(func(e):
			if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
				_show_chronicle())
		var h := _hbox(7)
		card.add_child(h)
		var ic: String = NOTE_ICON.get(kind, "chronicle")
		h.add_child(UiTheme.icon_rect(ic, 18))
		var tl := UiTheme.label(String(l.get("text", "")))
		tl.add_theme_font_size_override("font_size", 15)
		# a long line (a war with its aim) takes a second line instead of being cut
		tl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		tl.max_lines_visible = 2
		tl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		tl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tl.custom_minimum_size = Vector2(150, 0)
		h.add_child(tl)
		_notes.add_child(card)


## Every kind of unit side by side, the way a strategy game's encyclopedia does:
## its figure, what it hits with, what it stands against, what beats it and
## what the player must research to raise it. Numbers come from the rules, so
## the page cannot drift from the game.
const GUIDE_ORDER := ["levy", "spearman", "swordsman", "slinger", "archer", "siege",
	"chariot", "cavalry", "light_cav", "horse_archer", "elephant", "trireme"]
const GUIDE_LINES := {
	"levy": [["▲", "값이 가장 싸서 급할 때 빈 땅을 메웁니다"], ["▼", "힘이 약해 오래 버티지 못합니다"]],
	"spearman": [["▲", "기병과 전차를 치거나 막을 때 힘 +10"], ["▲", "방어가 높아 성과 길목을 지킵니다"]],
	"swordsman": [["▲", "근접 공격이 가장 센 보병, 성을 빼앗는 주력"], ["▼", "철기 연구가 필요하고 비쌉니다"]],
	"slinger": [["▲", "멀리서 쏘아 반격을 받지 않습니다"], ["▼", "붙어 싸우면 약하고 도시를 차지할 수 없습니다"]],
	"archer": [["▲", "멀리서 쏘아 반격을 받지 않습니다"], ["▼", "도시를 차지할 수 없습니다"]],
	"siege": [["▲", "도시 성벽에 힘 40으로 쏩니다"], ["▼", "부대에는 힘 15, 한 턴에 한 칸만 움직입니다"]],
	"chariot": [["▲", "평야에서 빠르고 세게 돌격합니다"], ["▼", "언덕, 산, 늪에서 힘 -8, 창병에 약합니다"]],
	"cavalry": [["▲", "강한 돌격과 빠른 이동"], ["▼", "늪과 산에서 힘 -5, 창병에 약합니다"]],
	"light_cav": [["▲", "가장 빠릅니다: 정찰과 빈 땅 차지"], ["▼", "늪과 산에서 힘 -5, 창병에 약합니다"]],
	"horse_archer": [["▲", "빠르게 다가가 쏘고 빠집니다"], ["▼", "늪과 산에서 힘 -5, 창병에 약합니다"]],
	"elephant": [["▲", "가장 센 근접 부대, 기병 상대 힘 +5"], ["▼", "몇몇 나라만 기르고 아주 비쌉니다"]],
	"trireme": [["▲", "바닷길을 막고 적 배를 칩니다"], ["▼", "해안에서만 만들고 땅에 오르지 못합니다"]],
}


func show_unit_guide() -> void:
	var ink := Color("2b1d10")
	var me := sim.player_nation()
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(760, 440)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 10)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(grid)
	var by_id := {}
	for i in sim.rules.units.size():
		by_id[String(sim.rules.units[i]["id"])] = i
	for uid in GUIDE_ORDER + UnitLines.guide_extra(sim, me):
		if not by_id.has(uid):
			continue
		var t: int = by_id[uid]
		var d: Dictionary = sim.rules.units[t]
		var card := PanelContainer.new()
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.36, 0.25, 0.12, 0.10)
		sb.border_color = Color(0.36, 0.25, 0.12, 0.45)
		sb.set_border_width_all(1)
		sb.set_corner_radius_all(6)
		sb.set_content_margin_all(8)
		card.add_theme_stylebox_override("panel", sb)
		var row := _hbox(10)
		card.add_child(row)
		var pic := TextureRect.new()
		pic.texture = UnitArt.tex(uid)
		pic.custom_minimum_size = Vector2(64, 72)
		pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		pic.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		row.add_child(pic)
		var col := _vbox(1)
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(col)
		var nm := UiTheme.label(String(d["name"]), "Lead")
		nm.add_theme_color_override("font_color", ink)
		col.add_child(nm)
		var mp := maxi(1, int(ceil(float(d["moves"]) / 2.0)))
		var hit := ""
		if d.has("siege"):
			hit = "원거리 40 (도시) / 15"
		elif int(d.get("ranged", 0)) > 0:
			hit = "원거리 %d" % (5 * int(d["ranged"]) + 5)
		else:
			hit = "근접 %d" % (5 * int(d["attack"]) + 5)
		var dfn := 5 * int(d["defense"]) + (0 if int(d.get("ranged", 0)) > 0 or d.has("siege") else 5)
		var stats := UiTheme.label("%s, 방어 %d, 이동 %d" % [hit, dfn, mp], "Caption")
		stats.add_theme_color_override("font_color", ink)
		col.add_child(stats)
		for ln in GUIDE_LINES.get(uid, []):
			var good: bool = ln[0] == "▲"
			var l := UiTheme.label("%s %s" % [ln[0], ln[1]], "Caption", true)
			l.add_theme_color_override("font_color", Color("2f6b2a") if good else Color("8a2318"))
			col.add_child(l)
		if not GUIDE_LINES.has(uid):   # newer units: their own words
			var dl := UiTheme.label(String(d.get("desc", "")), "Caption", true)
			dl.add_theme_color_override("font_color", Color("3a2a18"))
			col.add_child(dl)
		var foot := "금 %d, 생산 %d" % [int(d["cost_gold"]), int(d["cost_prod"])]
		if CivCombat.UPGRADE.has(uid) and by_id.has(String(CivCombat.UPGRADE[uid])):
			foot += ", %s 개량" % Simulation.jo(String(sim.rules.units[by_id[String(CivCombat.UPGRADE[uid])]]["name"]), "로")
		var fl := UiTheme.label(foot, "Caption")
		fl.add_theme_color_override("font_color", Color("5a4630"))
		col.add_child(fl)
		if me != null:
			var why := sim.military.unit_available(me, t)
			var al := UiTheme.label("우리 나라: 기를 수 있음" if why == "" else "우리 나라: %s" % why, "Caption", true)
			al.add_theme_color_override("font_color", Color("2f6b2a") if why == "" else Color("7a5a2a"))
			col.add_child(al)
		grid.add_child(card)
	dialog("병종 도감", "힘이 높은 쪽이 더 많은 피해를 줍니다. 창병은 말을, 원거리는 성을 흔들고, 성은 근접 부대만 차지합니다.", [["닫기", func(): pass]], -1.0, UiTheme.GILT, sc)


func _show_chronicle() -> void:
	var recent: Array = sim.log_lines.slice(maxi(0, sim.log_lines.size() - 60))
	recent.reverse()
	if recent.is_empty():
		dialog("연대기", "아직 기록된 일이 없습니다.", [["닫기", func(): pass]])
		return
	# one line per entry with its kind's picture; a year is written once,
	# above the entries that share it, like a chronicle's margin
	var ink := Color("2b1d10")
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(560, 380)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var col := _vbox(3)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(col)
	var last_year := ""
	for l in recent:
		var yr := String(l.get("year", ""))
		if yr != last_year:
			last_year = yr
			var yl := UiTheme.label(yr, "Lead")
			yl.add_theme_color_override("font_color", Color("7a2418"))
			col.add_child(yl)
		var kind := String(l.get("kind", ""))
		var row := _hbox(8)
		var ik: String = NOTE_ICON.get(kind, "chronicle")
		var plate := PanelContainer.new()
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color("2b1d10")
		sb.set_corner_radius_all(12)
		sb.set_content_margin_all(2)
		plate.add_theme_stylebox_override("panel", sb)
		plate.add_child(UiTheme.icon_rect(ik, 18))
		plate.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		row.add_child(plate)
		var tl := UiTheme.label(String(l.get("text", "")), "", true)
		tl.add_theme_color_override("font_color", ink)
		tl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(tl)
		col.add_child(row)
	var opts := [["닫기", func(): pass]]
	if not sim.ethnicity.chronicle.is_empty():
		opts.push_front(["%s의 연대기" % sim.ethnicity.eth_name(sim.ethnicity.player_people()), func(): show_people_chronicle(),
			"나라가 바뀌고 무너져도 민족의 이야기를 처음부터 모아 둔 기록"])
	dialog("연대기", "", opts, -1.0, UiTheme.GILT, sc)


## The people's own chronicle: every nation of the people, the fallen ones too,
## newest first, a year written once above its entries, the kind of each entry
## on a small dark plate.
func show_people_chronicle() -> void:
	var eth := sim.ethnicity
	var pname := eth.eth_name(eth.player_people())
	var items: Array = eth.chronicle.duplicate()
	items.reverse()
	if items.is_empty():
		dialog("%s의 연대기" % pname, "아직 기록된 일이 없습니다.", [["닫기", func(): pass]])
		return
	var ink := Color("2b1d10")
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(560, clampf((get_viewport().get_visible_rect().size.y if get_viewport() != null else 900.0) - 330.0, 220.0, 420.0))
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.set_meta("ui_name", "민족의 연대기")
	var col := _vbox(3)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(col)
	var last_year := 999999
	for c in items.slice(0, 400):
		var y := int(c["y"])
		if y != last_year:
			last_year = y
			var yl := UiTheme.label(Ethnicity.year_label(y), "Lead")
			yl.add_theme_color_override("font_color", Color("7a2418"))
			col.add_child(yl)
		var row := _hbox(8)
		var plate := PanelContainer.new()
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color("2b1d10")
		sb.set_corner_radius_all(4)
		sb.content_margin_left = 6
		sb.content_margin_right = 6
		plate.add_theme_stylebox_override("panel", sb)
		var kl := UiTheme.label(eth.kind_name(String(c["k"])), "Caption")
		kl.add_theme_color_override("font_color", Color("f1e6cc"))
		kl.custom_minimum_size = Vector2(34, 0)
		kl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		plate.add_child(kl)
		plate.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		row.add_child(plate)
		var tl := UiTheme.label(String(c["t"]), "", true)
		tl.add_theme_color_override("font_color", ink)
		tl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(tl)
		col.add_child(row)
	dialog("%s의 연대기" % pname, "%s의 나라들이 겪은 일입니다. 나라가 바뀌어도 기록은 이어집니다." % pname,
		[["닫기", func(): pass]], -1.0, UiTheme.GILT, sc)


# ================================================================== dialogs

## A parchment scroll with a wax-red bookmark, an illustration and the
## choices on dark plates with their effects in brackets. Events stand to the
## right of the map, as in the reference; plain notices sit in the middle.
## options: [[label, callable, effects text?], ...]
## Which ink scene the next dialog paints over its sky; set just before dialog().
var _next_art := ""


func dialog(title: String, body: String, options: Array, seed := -1.0, tint := UiTheme.GILT, extra: Control = null) -> void:
	if not sim.realtime:
		autoplay = false        # in real time an open scroll only holds the clock (see main)
	var art_scene := _next_art
	_next_art = ""
	Sfx.play("scroll")
	_sync_speed()
	if _triumph_band != null and is_instance_valid(_triumph_band):
		# a headline band under the scroll would be half hidden: it gives way
		var tb := _triumph_band
		_triumph_band = null
		tb.create_tween().tween_property(tb, "modulate:a", 0.0, 0.15).finished.connect(tb.queue_free)
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.22 if seed >= 0.0 else 0.4)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_STOP
	_dialog_layer.add_child(shade)
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", UiFrames.scroll())
	if seed >= 0.0:
		_place(card, Control.PRESET_CENTER_RIGHT, -64, 0, -64, 0)
		card.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	else:
		_place(card, Control.PRESET_CENTER, 0, 0, 0, 0)
		card.grow_horizontal = Control.GROW_DIRECTION_BOTH
	card.grow_vertical = Control.GROW_DIRECTION_BOTH
	shade.add_child(card)
	var ink := Color("2b1d10")
	var v := _vbox(10)
	card.add_child(v)
	var hr := _hbox(6)
	v.add_child(hr)
	var sp := Control.new()
	sp.custom_minimum_size = Vector2(28, 0)
	hr.add_child(sp)
	var h := Label.new()
	h.text = title
	h.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	h.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if UiTheme.display != null:
		h.add_theme_font_override("font", UiTheme.display)
	h.add_theme_font_size_override("font_size", 30)
	h.add_theme_color_override("font_color", ink)
	hr.add_child(h)
	var bm := TextureRect.new()
	bm.texture = UiFrames.bookmark(58)
	bm.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	bm.custom_minimum_size = Vector2(28, 40)
	bm.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	hr.add_child(bm)
	# the middle (art, body, extra) scrolls when the scroll is taller than the window
	var scr := ScrollContainer.new()
	scr.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scr.follow_focus = false
	var mid := _vbox(10)
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scr.add_child(mid)
	v.add_child(scr)
	if seed >= 0.0:
		# the illustration in a dark wooden mount
		var mount := PanelContainer.new()
		var ms := StyleBoxFlat.new()
		ms.bg_color = Color("3a2614")
		ms.border_color = Color("1e130a")
		ms.set_border_width_all(2)
		ms.set_content_margin_all(4)
		ms.shadow_color = Color(0, 0, 0, 0.25)
		ms.shadow_size = 3
		mount.add_theme_stylebox_override("panel", ms)
		var pic := ColorRect.new()
		pic.custom_minimum_size = Vector2(520, 210)
		var mat := ShaderMaterial.new()
		mat.shader = preload("res://shaders/event_canvas.gdshader")
		mat.set_shader_parameter("seed", seed)
		mat.set_shader_parameter("sky", tint)
		pic.material = mat
		mount.add_child(pic)
		var scene_id := art_scene if art_scene != "" else "city"
		var painted := EventArt.painting(scene_id)
		var ink_tex: Texture2D = null if painted != null else EventArt.tex(scene_id, int(seed))
		if painted != null:
			pic.clip_contents = true
			var pr := TextureRect.new()
			pr.texture = painted
			pr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			pr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
			pr.set_anchors_preset(Control.PRESET_FULL_RECT)
			pr.mouse_filter = Control.MOUSE_FILTER_IGNORE
			pic.add_child(pr)
		if ink_tex != null:
			var art := TextureRect.new()
			art.texture = ink_tex
			art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			art.stretch_mode = TextureRect.STRETCH_SCALE
			art.set_anchors_preset(Control.PRESET_FULL_RECT)
			art.mouse_filter = Control.MOUSE_FILTER_IGNORE
			pic.add_child(art)
			mat.set_shader_parameter("ink_mode", true)
		mid.add_child(mount)
	if body != "":
		var b := UiTheme.label(body, "", true)
		b.custom_minimum_size = Vector2(528, 0)
		b.add_theme_color_override("font_color", ink)
		b.add_theme_font_size_override("font_size", 16)
		mid.add_child(b)
	if extra != null:
		mid.add_child(extra)
	var fit := func(): _fit_dialog(card, scr, mid)
	mid.minimum_size_changed.connect(fit)
	shade.resized.connect(fit)
	fit.call_deferred()
	var keys := ["1", "2", "3", "4", "5", "6"]
	var choices: Array = []
	shade.set_meta("choices", choices)
	for i in options.size():
		var o: Array = options[i]
		var cb: Callable = o[1]
		var eff := str(o[2]).replace("\n", ", ") if o.size() > 2 else ""
		var btn := Button.new()
		btn.focus_mode = Control.FOCUS_NONE
		btn.custom_minimum_size = Vector2(528, 38)
		_plate_button(btn, 3.0)
		if o.size() > 2 and str(o[2]) != "":
			btn.tooltip_text = "%s\n%s" % [o[0], str(o[2])]
		var rt := RichTextLabel.new()
		rt.bbcode_enabled = true
		rt.fit_content = true
		rt.scroll_active = false
		rt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		rt.mouse_filter = Control.MOUSE_FILTER_IGNORE
		rt.add_theme_color_override("default_color", Color("f1e6cc"))
		if UiTheme.regular != null:
			rt.add_theme_font_override("normal_font", UiTheme.regular)
		if UiTheme.bold != null:
			rt.add_theme_font_override("bold_font", UiTheme.bold)
		rt.add_theme_font_size_override("normal_font_size", 15)
		rt.add_theme_font_size_override("bold_font_size", 15)
		var label: String = o[0]
		if options.size() > 1:
			label = "%s. %s" % [keys[mini(i, keys.size() - 1)], label]
		var txt := label.replace("[", "[lb]")
		if eff != "":
			txt += "  (" + RichTip.colorize(eff, false) + ")"
		rt.text = "[center]" + txt + "[/center]"
		rt.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		rt.offset_left = 12
		rt.offset_right = -12
		rt.offset_top = 9
		btn.add_child(rt)
		btn.pressed.connect(func():
			shade.queue_free()
			cb.call()
			refresh())
		v.add_child(btn)
		choices.append(btn)
		# taller plates when the effects wrap
		var grow := func(): btn.custom_minimum_size.y = maxf(38.0, rt.get_content_height() + 16.0)
		rt.resized.connect(grow)
		rt.finished.connect(grow)


## Caps the scrolling middle so title and choices always stay on screen.
func _fit_dialog(card: Control, scr: ScrollContainer, mid: Control) -> void:
	if not is_instance_valid(card) or not is_instance_valid(scr) or not is_instance_valid(mid):
		return
	var want := mid.get_combined_minimum_size().y
	var vh := get_viewport().get_visible_rect().size.y
	scr.custom_minimum_size.y = 0
	scr.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	var chrome := card.get_combined_minimum_size().y
	var room := vh - 24.0 - chrome
	scr.custom_minimum_size.y = clampf(want, minf(want, 80.0), maxf(room, 80.0))
	scr.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO if want > room else ScrollContainer.SCROLL_MODE_DISABLED
	card.offset_top = 0
	card.offset_bottom = 0


## Number keys pick a choice on the topmost scroll; Enter takes a lone choice.
func pick_dialog_choice(i: int) -> bool:
	var top: Node = null
	for c in _dialog_layer.get_children():
		if not c.is_queued_for_deletion():
			top = c
	if top == null or not top.has_meta("choices"):
		return false
	var choices: Array = top.get_meta("choices")
	if i < 0:
		if choices.size() != 1:
			return false
		i = 0
	if i >= choices.size() or not is_instance_valid(choices[i]):
		return false
	var b: Button = choices[i]
	if b.disabled:
		return false
	b.pressed.emit()
	return true


func has_dialog() -> bool:
	for c in _dialog_layer.get_children():
		if not c.is_queued_for_deletion():
			return true
	return false


## Esc with nothing on screen to close opens the game menu; with the ledger
## open (and no unit or land picked) Esc closes the ledger first.
## Returns true when it did something.
func esc_close_or_menu(has_selection: bool) -> bool:
	if has_dialog() or has_selection or selected_pid > 0:
		return false
	if _tree != null and is_instance_valid(_tree) and not _tree.is_queued_for_deletion():
		return false
	if _nation_panel != null and is_instance_valid(_nation_panel) and _nation_panel.visible:
		toggle_ledger()
		return true
	_show_game_menu()
	return true


func show_event(index: int) -> void:
	var pe: Dictionary = sim.pending_events[index]
	var ev := sim.politics.event_by_id(pe["id"])
	var opts := []
	var ev_id: String = pe["id"]
	var vars: Dictionary = pe.get("vars", {})
	for i in ev.get("options", []).size():
		var o: Dictionary = ev["options"][i]
		var oi: int = i
		opts.append([_ev_fill(String(o["text"]), vars), func():
			for j in sim.pending_events.size():
				if sim.pending_events[j]["id"] == ev_id:
					sim.politics.choose_event_option(j, oi)
					break
			show_next_event(), UiText.effects(o.get("effects", {}), sim)])
	var tint := UiTheme.GILT
	if ev_id in ["famine", "plague", "strike", "market_crash", "war_weariness", "barbarians"]:
		tint = Color("a68a70")
	elif ev_id in ["bumper", "sage", "merchants", "victory_parade"]:
		tint = Color("c9b26a")
	_next_art = EventArt.scene_for(ev_id)
	dialog(_ev_fill(String(ev.get("title", "")), vars), _ev_fill(String(ev.get("desc", "")), vars), opts, float(hash(ev_id) % 97), tint)


## Fills {ruler}, {ruler이}, {title}, {old의} in event text; particles follow the name.
func _ev_fill(t: String, vars: Dictionary) -> String:
	var ruler := String(vars.get("ruler", ""))
	if ruler == "":
		ruler = "통치자"
	var old := String(vars.get("old", ""))
	for p in [["이", "가"], ["가", "가"], ["은", "는"], ["는", "는"], ["을", "를"], ["를", "를"]]:
		t = t.replace("{ruler%s}" % p[0], Simulation.jo(ruler, p[1]))
	t = t.replace("{ruler}", ruler).replace("{title}", String(vars.get("title", "통치자")))
	t = t.replace("{old의}", (old + "의") if old != "" else "앞선 통치자의")
	return t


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
	_next_art = "procession"
	var accept := ["받아들인다", func():
		sim.pending_peace.erase(offer)
		if w in sim.wars:
			sim.diplomacy.make_peace(w, fid, terms)]
	var refuse := ["거절한다", func(): sim.pending_peace.erase(offer)]
	# giving land away must never sit on the first slot (key 1, a reflex click)
	var opts := [accept, refuse]
	if terms == "demand":
		accept[0] = "받아들인다 (지역 %d개를 내줌)" % int(offer["provinces"])
		opts = [refuse, accept]
	dialog("강화 제안", body, opts, 3.0, Color("9cb0a8"))


func show_civil_war(old_id: int, new_id: int) -> void:
	var o := sim.nation(old_id)
	var r := sim.nation(new_id)
	_next_art = "camp"
	dialog("내전", "%s 나라가 둘로 갈라졌습니다. %s %d개 지역을 차지하고 %s 체제를 내세웁니다.\n어느 편을 이끌지 고르세요." % [
		o.name, Simulation.jo(r.name, "가"), r.province_count, sim.rules.ideology_name(r.gov)],
		[["%s 이끈다 (기존 정부)" % Simulation.jo(o.name, "를"), func(): pass],
		["%s 이끈다 (%s)" % [Simulation.jo(r.name, "를"), sim.rules.ideology_name(r.gov)], func(): player_switch_requested.emit(new_id)]],
		11.0, Color("8a3b2e"))


func show_exiled() -> void:
	_next_art = "ruins"
	Hints.mark_seen("exiled")      # the scroll says it; no second card with the same title
	if hints != null and is_instance_valid(hints):
		hints.dismiss("exiled")
	var me := sim.player_nation()
	var cands := sim.ethnicity.candidates_for_player(me.id) if me != null else []
	var opts := [["망명 정부로 기다린다", func(): pass], ["지켜보기로 바꾼다", func(): player_switch_requested.emit(0)]]
	var body := "마지막 땅까지 점령당했습니다. 망명 정부로 남아 옛 땅의 주인이 흔들릴 때를 기다릴 수 있습니다. 남은 금은 옛 땅의 지지자에게 보내 봉기를 앞당길 수 있습니다."
	if not cands.is_empty():
		var pname := sim.ethnicity.eth_name(sim.ethnicity.player_people())
		body += "\n\n%s의 이야기는 다른 나라로 이어 갈 수도 있습니다. 그 나라의 땅과 군대로 새로 시작하며, 지금까지의 기록은 이어집니다." % pname
		opts.push_front(["%s의 다른 나라로 이어 한다" % pname, func(): show_people_continue(me.id, false)])
	dialog("나라를 잃었습니다", body, opts, 21.0, Color("8a8a96"))


## The fallen player's choice of where their people's story goes on: up to five
## living nations, closest ties first. `ending`: offered at the end of the game
## ("fallen"); turning it down shows the real epilogue.
func show_people_continue(old_id: int, ending: bool) -> void:
	var cands := sim.ethnicity.candidates_for_player(old_id)
	var pname := sim.ethnicity.eth_name(sim.ethnicity.player_people())
	var opts := []
	for c in cands.slice(0, 5):
		var cn := sim.nation(int(c[0]))
		var cid := int(c[0])
		opts.append(["%s (%s, 땅 %d곳)" % [cn.name, String(c[1]), cn.province_count], func(): people_continue_requested.emit(cid)])
	if ending:
		opts.append(["여기서 끝낸다", func(): show_epilogue("fallen_final")])
	else:
		opts.append(["망명 정부로 기다린다", func(): pass])
	_next_art = "procession"
	dialog("%s의 이야기를 잇기" % pname, "어느 나라로 이어 갈지 고르세요. 가까운 사이부터 적었습니다. 고른 나라의 땅과 군대로 이어 하며, 다른 나라의 땅이나 군대를 옮겨 오지는 않습니다.", opts, 22.0, UiTheme.GILT)


func show_era_change() -> void:
	dialog("새 시대", "%s. 칼과 성벽의 시대가 지나고 공장과 전선의 시대가 왔습니다. 지금부터 한 턴은 석 달이고, 전쟁은 사단으로 전선을 밀어 치릅니다." % sim.years_label(),
		[["계속", func(): pass]], 31.0, Color("7d8a96"))


## The first-game guide: seven short steps over the real screen.
## Advice for first wars, empty treasuries and the like, shown once each.
func start_hints() -> void:
	if _hud == null or not is_instance_valid(_hud):
		return
	if hints != null and is_instance_valid(hints):
		hints.queue_free()
	hints = Hints.new()
	hints.setup(self, sim)
	_hud.add_child(hints)


var tutorial: Tutorial


## The separate tutorial's step card (tutorial.gd), over the HUD.
func start_tutorial() -> void:
	if _hud == null or not is_instance_valid(_hud) or sim.player_nation() == null:
		return
	if tutorial != null and is_instance_valid(tutorial):
		tutorial.queue_free()
	tutorial = Tutorial.new()
	tutorial.setup(self, sim)
	_hud.add_child(tutorial)


func start_guide() -> void:
	if _hud == null or not is_instance_valid(_hud) or sim.player_nation() == null:
		return
	if guide != null and is_instance_valid(guide):
		guide.queue_free()
	guide = Guide.new()
	guide.setup(self, sim)
	_hud.add_child(guide)


func _show_game_menu() -> void:
	dialog("메뉴", ("스페이스: 시간 멈추기와 흐르기\n+ / -: 빠르기\n" if sim.realtime else "스페이스: 턴 넘기기\n") + "1~6: 지도 바꾸기 (두루마리가 떠 있으면 그 번호 고르기)\n왼쪽 클릭: 지역과 내 부대 고르기\n왼쪽 끌기: 상자 안 사단 고르기 (Shift 더하기)\n군 사단을 끌어 적 땅에 놓기: 공세 화살표\n오른쪽 클릭: 고른 부대 보내기\n오른쪽·가운데 끌기: 지도 옮기기\nEsc: 취소 (취소할 것이 없으면 이 메뉴)\nTab: 장부 접고 펴기\nU: 병종 도감\nM: 소리 끄고 켜기\nF5 저장, F9 불러오기\nF11 전체 화면", [["계속하기", func(): pass], ["길잡이 다시 보기", func():
		Hints.reset()
		start_guide()]] + ([["튜토리얼 끝내기", func():
			if tutorial != null and is_instance_valid(tutorial):
				tutorial.end(true)
			else:
				menu_requested.emit()]] if Tutorial.on(sim) else []) + [["빠른 저장 (F5)", func(): save_requested.emit()],
		["빠른 저장 불러오기 (F9)", func(): quickload_requested.emit()], ["만든 이와 사용 허가", func(): show_credits()], ["처음 화면으로", func(): menu_requested.emit()]], -1.0, UiTheme.GILT, _sound_panel())


## Who made what, and the licences that come with the fonts, the data and the engine.
func show_credits() -> void:
	var t := "[b]Blüte (블뤼테) %s[/b]\n" % Edition.NAME + ("이 판은 무료로 나누는 데모입니다. 누구나 받아서 해 볼 수 있습니다.\n" if Edition.FREE else "") + "설계, 코드, 그림, 소리: Blüte 제작진. 소리와 음악은 모두 숫자로 합성해 만들었습니다 (녹음이나 남의 소리 없음).\n\n"
	t += "[b]지도와 자료[/b]\n지도: Natural Earth (퍼블릭 도메인).\n고대 정착지: Pleiades (pleiades.stoa.org), CC BY 3.0. 이름과 위치 일부를 이 게임에 맞게 고르고 고쳤습니다.\n\n"
	t += "[b]글꼴[/b] (SIL Open Font License 1.1)\n함렛: Copyright 2020 The Hahmlet Project Authors\nCinzel: Copyright 2020 The Cinzel Project Authors\n프리텐다드 (기호): Copyright (c) 2021, Kil Hyung-jin\n\n"
	t += "[b]엔진[/b]\nGodot Engine (godotengine.org), MIT 사용 허가.\n\n" + Engine.get_license_text().replace("[", "[lb]") + "\n\n"
	var parts := []
	for c in Engine.get_copyright_info():
		parts.append(String(c["name"]))
	t += "[b]엔진 안의 다른 구성 요소[/b]\n" + ", ".join(parts) + "\n각 구성 요소의 사용 허가는 함께 배포된 LICENSES.txt에 있습니다."
	var rt := RichTextLabel.new()
	rt.bbcode_enabled = true
	rt.text = t
	rt.custom_minimum_size = Vector2(620, 380)
	rt.scroll_active = true
	rt.add_theme_color_override("default_color", SCROLL_INK)
	rt.add_theme_font_size_override("normal_font_size", 14)
	rt.add_theme_font_size_override("bold_font_size", 16)
	if UiTheme.regular:
		rt.add_theme_font_override("normal_font", UiTheme.regular)
	if UiTheme.bold:
		rt.add_theme_font_override("bold_font", UiTheme.bold)
	dialog("만든 이와 사용 허가", "", [["닫기", func(): pass]], -1.0, UiTheme.GILT, rt)


const SCROLL_INK := Color("2b1d10")

## Three volume sliders and a mute box, saved as they move.
func _sound_panel() -> Control:
	var box := _vbox(4)
	if Sfx.inst == null:
		return box
	var head := UiTheme.label("소리", "Lead")
	head.add_theme_color_override("font_color", SCROLL_INK)
	box.add_child(head)
	for row in [["master", "전체"], ["music", "음악"], ["sfx", "효과음"]]:
		var h := _hbox(10)
		var l := UiTheme.label(row[1], "Small")
		l.add_theme_color_override("font_color", SCROLL_INK)
		l.custom_minimum_size.x = 70
		h.add_child(l)
		var sl := HSlider.new()
		sl.min_value = 0.0
		sl.max_value = 1.0
		sl.step = 0.05
		sl.value = float(Sfx.inst.vol[row[0]])
		sl.custom_minimum_size = Vector2(260, 24)
		sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sl.focus_mode = Control.FOCUS_NONE
		var track := StyleBoxFlat.new()
		track.bg_color = Color("c9b48a")
		track.set_corner_radius_all(3)
		track.content_margin_top = 3
		track.content_margin_bottom = 3
		var fill := track.duplicate()
		fill.bg_color = Color("8a5a24")
		sl.add_theme_stylebox_override("slider", track)
		sl.add_theme_stylebox_override("grabber_area", fill)
		sl.add_theme_stylebox_override("grabber_area_highlight", fill)
		var key: String = row[0]
		var pct := UiTheme.label("%d%%" % int(round(sl.value * 100)), "Small")
		pct.add_theme_color_override("font_color", SCROLL_INK)
		pct.custom_minimum_size.x = 48
		sl.value_changed.connect(func(v: float):
			Sfx.inst.set_volume(key, v)
			pct.text = "%d%%" % int(round(v * 100))
			if key != "music":
				Sfx.play("click"))
		h.add_child(sl)
		h.add_child(pct)
		box.add_child(h)
	var mute := CheckBox.new()
	mute.text = "소리 끄기 (M)"
	mute.button_pressed = Sfx.inst.muted
	mute.add_theme_color_override("font_color", SCROLL_INK)
	mute.add_theme_color_override("font_pressed_color", SCROLL_INK)
	mute.add_theme_color_override("font_hover_color", SCROLL_INK)
	for st in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
		mute.add_theme_stylebox_override(st, StyleBoxEmpty.new())
	mute.focus_mode = Control.FOCUS_NONE
	mute.toggled.connect(func(on: bool): Sfx.inst.set_muted(on))
	box.add_child(mute)
	var fs := CheckBox.new()
	fs.text = "전체 화면 (F11)"
	fs.button_pressed = DisplayPrefs.is_fullscreen()
	for k in ["font_color", "font_pressed_color", "font_hover_color"]:
		fs.add_theme_color_override(k, SCROLL_INK)
	for st in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
		fs.add_theme_stylebox_override(st, StyleBoxEmpty.new())
	fs.focus_mode = Control.FOCUS_NONE
	fs.toggled.connect(func(on: bool): DisplayPrefs.set_fullscreen(on))
	box.add_child(fs)
	var sh := _hbox(6)
	var sl2 := UiTheme.label("화면 크기", "Small")
	sl2.add_theme_color_override("font_color", SCROLL_INK)
	sl2.custom_minimum_size.x = 70
	sh.add_child(sl2)
	var now := DisplayPrefs.ui_scale()
	var ob := OptionButton.new()
	ob.focus_mode = Control.FOCUS_NONE
	ob.tooltip_text = "글자와 화면을 그리는 크기. '자동'은 윈도우의 디스플레이 배율과 창 크기에 맞춥니다 (지금 %d%%)." % int(round(DisplayPrefs.auto_scale(get_tree()) * 100.0))
	var pick := 0
	for k in DisplayPrefs.SCALES.size():
		var opt: Array = DisplayPrefs.SCALES[k]
		var lbl: String = opt[1]
		if float(opt[0]) <= 0.0:
			lbl = "자동 (%d%%)" % int(round(DisplayPrefs.auto_scale(get_tree()) * 100.0))
		ob.add_item(lbl, k)
		if absf(float(opt[0]) - now) < 0.01:
			pick = k
	ob.select(pick)
	ob.item_selected.connect(func(idx: int):
		Sfx.play("click")
		DisplayPrefs.set_ui_scale(float(DisplayPrefs.SCALES[idx][0]), get_tree()))
	sh.add_child(ob)
	box.add_child(sh)
	if not sim.realtime:   # "전투 연출" only paces turn-based (civ) moves
		var bh := _hbox(6)
		var bl := UiTheme.label("전투 연출", "Small")
		bl.add_theme_color_override("font_color", SCROLL_INK)
		bl.custom_minimum_size.x = 70
		bl.tooltip_text = "다른 나라 차례의 공격과 행군을 어떻게 보여 줄지 정합니다. 우리 부대의 공격은 언제나 끝까지 보여 줍니다."
		bl.mouse_filter = Control.MOUSE_FILTER_PASS
		bh.add_child(bl)
		var bgroup := ButtonGroup.new()
		var btips := ["다른 나라의 공격과 행군도 우리 것과 같은 빠르기로 보여 줍니다",
			"다른 나라의 차례는 더 빨리 보여 줍니다",
			"우리를 공격할 때만 보여 주고, 나머지는 결과만 남깁니다"]
		for opt in DisplayPrefs.BATTLE_FX:
			var b2 := Button.new()
			b2.text = opt[1]
			b2.toggle_mode = true
			b2.button_group = bgroup
			b2.button_pressed = int(opt[0]) == DisplayPrefs.battle_fx()
			b2.focus_mode = Control.FOCUS_NONE
			b2.tooltip_text = btips[int(opt[0])]
			var v: int = opt[0]
			b2.pressed.connect(func(): DisplayPrefs.set_battle_fx(v))
			bh.add_child(b2)
		box.add_child(bh)
	box.add_child(_choice_row("화면", "처음이라면 간단히를 고르세요. 꼭 필요한 숫자만 보이고, 나머지는 마우스를 올리면 나옵니다.",
		[[1, "간단히"], [0, "자세히"]], DisplayPrefs.get_int("simple_view", 1, 0, 1),
		{1: "꼭 필요한 숫자만 보여 줍니다", 0: "모든 숫자와 세부 항목을 보여 줍니다"},
		func(v: int):
			DisplayPrefs.set_int("simple_view", v)
			if sim != null:
				sim.player_auto_army = v == 1 and not WarStacks.on()
			refresh()))
	box.add_child(_choice_row("전쟁", "전선은 군에 국경을 맡기고 공세 화살표로 공격합니다 (기본). 묶음은 한 땅의 우리 부대를 하나로 보고, 오른쪽 클릭으로 보내면 전투가 저절로 치러집니다.",
		[[1, "전선"], [0, "묶음"]], DisplayPrefs.get_int("war_style", 1, 0, 1),
		{1: "전선, 공세 화살표, 후퇴선. 군이 알아서 싸움", 0: "고르고, 오른쪽 클릭으로 보내기. 전투는 자동"},
		func(v: int):
			DisplayPrefs.set_int("war_style", v)
			if sim != null:
				sim.player_auto_army = DisplayPrefs.simple() and v == 1
				if v == 0:
					WarStacks.drop_player_armies(sim)
			if army_bar != null:
				army_bar._sig = ""
				army_bar.sel = 0
				army_bar.refresh()
			refresh()))
	box.add_child(_choice_row("도시 건물", "우리 도시가 해마다 알맞은 건물을 스스로 짓게 할지 정합니다. 직접 지어도 됩니다.",
		[[1, "자동"], [0, "직접"]], DisplayPrefs.get_int("auto_build", 1, 0, 1),
		{1: "금이 넉넉하면 도시가 해마다 스스로 짓습니다", 0: "건물은 직접 고릅니다"},
		func(v: int):
			DisplayPrefs.set_int("auto_build", v)
			if sim != null:
				sim.player_auto_build = v == 1))
	box.add_child(_choice_row("연구·노선 자동 선택", "연구나 노선이 끝났을 때 다음 것을 저절로 고를지 정합니다. 끄면 빈 슬롯으로 남고, 직접 고를 때까지 연구 점수는 모아 둡니다.",
		[[0, "직접"], [1, "자동"]], DisplayPrefs.get_int("auto_pick", 0, 0, 1),
		{0: "끝나면 \"빈 연구 슬롯\"으로 남습니다. 연구 나무에서 직접 고르세요", 1: "끝나는 대로 알맞은 다음 것을 스스로 고릅니다"},
		func(v: int):
			DisplayPrefs.set_int("auto_pick", v)
			if sim != null:
				sim.player_auto_pick = v == 1))
	box.add_child(_choice_row("지도 위 부대", "부대를 그림으로 보일지, 전쟁 지도처럼 깃발과 사단 수를 적은 판으로 보일지 정합니다. 판은 한 칸의 사단을 하나로 묶어 보여 줍니다.",
		[[1, "숫자판"], [0, "그림"]], DisplayPrefs.get_int("unit_look", 1, 0, 1),
		{0: "병사 그림이 걷고 싸웁니다", 1: "깃발, 사단 수, 병력·조직력 막대만 간결하게"},
		func(v: int): DisplayPrefs.set_int("unit_look", v)))
	box.add_child(_choice_row("역사 흐름", "켜면 나라들이 실제 역사에서 싸운 상대와 그 무렵에 싸우려 하고, 큰 나라는 역사의 그 해에 이름과 왕조가 바뀝니다. 국경을 억지로 옮기지는 않습니다.",
		[[1, "역사대로"], [0, "자유롭게"]], 1 if sim.history.on else 0,
		{1: "로마는 마케도니아와 카르타고를, 한은 흉노를 노립니다. 당신의 나라도 역사의 갈림길을 만납니다", 0: "나라들이 힘과 이웃만 보고 움직입니다"},
		func(v: int): sim.history.on = v == 1))
	box.add_child(_choice_row("큰 순간", "전쟁 선포, 수도 함락, 나라의 멸망, 불가사의 완성 같은 드문 일을 몇 초 동안 화면 가득 보여 줍니다. 클릭하면 바로 넘어갑니다.",
		DisplayPrefs.MOMENTS, DisplayPrefs.get_int("moments", 1, 0, 1),
		{1: "드문 큰일이 생기면 화면 가득 보여 줍니다", 0: "알림과 소식으로만 알려 줍니다"},
		func(v: int): DisplayPrefs.set_int("moments", v)))
	if sim.realtime:
		box.add_child(_choice_row("전투가 시작되면", "우리 군대의 전투가 시작될 때 시간을 멈출지 정합니다.",
			[[1, "멈추기"], [0, "계속 흐르기"]], DisplayPrefs.get_int("pause_battle", 0, 0, 1),
			{1: "전투가 시작되면 시계를 멈추고 알려 줍니다", 0: "소리로만 알리고 시간은 계속 흐릅니다"},
			func(v: int): DisplayPrefs.set_int("pause_battle", v)))
		box.add_child(_choice_row("전투 결과 카드", "우리 전투가 끝나면 왜 이기고 졌는지 카드로 보여 줍니다 (1분에 한 번까지). 카드가 떠 있는 동안은 시간이 멈춥니다.",
			[[2, "창으로 보기"], [1, "짧은 알림"], [0, "끄기"]], DisplayPrefs.get_int("battle_card", 1, 0, 2),
			{2: "우리 전투가 끝나면 보여 줍니다 (1분에 한 번까지)", 1: "부대 넷 이상이 싸운 전투만 보여 줍니다", 0: "알림으로만 남기고, 알림을 누르면 볼 수 있습니다"},
			func(v: int): DisplayPrefs.set_int("battle_card", v)))
		box.add_child(_choice_row("결전 선택", "우리 큰 전투가 시작되면 작전(정면 돌격, 방어 진형 등)을 고르는 작은 카드를 띄웁니다. 10초 안에 안 고르면 장군에게 맡깁니다.",
			[[1, "켜기"], [0, "끄기"]], DisplayPrefs.get_int("tactic_card", 1, 0, 1),
			{1: "큰 전투가 시작되면 작전을 고릅니다 (몇 분에 한 번)", 0: "장군이 알아서 싸웁니다"},
			func(v: int): DisplayPrefs.set_int("tactic_card", v)))
	box.add_child(_choice_row("사건 장면 보기", "나라가 무너지거나 큰 일이 생기면 지도가 그곳을 2초쯤 비추고 원래 보던 곳으로 돌아옵니다. 시간은 멈추지 않고, 아무 곳이나 누르면 바로 돌아옵니다.",
		[[1, "켜기"], [0, "끄기"]], DisplayPrefs.get_int("event_scene", 1, 0, 1),
		{1: "큰 사건을 잠깐 보여 줍니다 (30초에 한 번까지)", 0: "기록에만 남깁니다"},
		func(v: int): DisplayPrefs.set_int("event_scene", v)))
	box.add_child(_choice_row("지도 효과", "지도를 그리는 정도입니다. 화면이 끊기면 낮음으로 바꿔 보세요.",
		DisplayPrefs.EFFECTS, DisplayPrefs.effects(),
		{0: "물결, 구름 그림자, 깃발 펄럭임, 붓 자국을 끄고 가장 빠르게 그립니다",
			1: "보기 좋은 지도와 빠르기의 균형입니다",
			2: "바다 물결과 국경 빛을 가장 곱게 그립니다. 그래픽 카드가 좋을 때 고르세요"},
		func(v: int):
			DisplayPrefs.set_int("effects", v)
			graphics_changed.emit()))
	box.add_child(_choice_row("도시 이름", "지도에 한꺼번에 보이는 도시 이름의 수입니다.",
		DisplayPrefs.LABELS, DisplayPrefs.label_density(),
		{0: "큰 도시 위주로 적게 보여 줍니다", 1: "기본", 2: "작은 도시 이름도 더 보여 줍니다"},
		func(v: int):
			DisplayPrefs.set_int("labels", v)
			graphics_changed.emit()))
	box.add_child(_choice_row("프레임 제한", "1초에 그리는 화면 수의 한도입니다. 노트북은 30으로 두면 배터리와 열이 줄어듭니다.",
		DisplayPrefs.FPS_CAP, DisplayPrefs.fps_cap(),
		{0: "1초에 30번까지 그립니다. 배터리와 발열이 줄어듭니다", 1: "1초에 60번까지 그립니다", 2: "그래픽 카드가 할 수 있는 만큼 그립니다 (수직 동기화 끔)"},
		func(v: int):
			DisplayPrefs.set_int("fps_cap", v)
			DisplayPrefs.apply_fps_cap()))
	box.add_child(_choice_row("FPS 표시", "화면 오른쪽 위에 1초에 그리는 화면 수를 보여 줍니다. F2로도 켜고 끕니다.",
		[[1, "켜기"], [0, "끄기"]], DisplayPrefs.get_int("show_fps", 0, 0, 1),
		{1: "오른쪽 위에 FPS를 보여 줍니다", 0: "숨깁니다"},
		func(v: int): set_fps_visible(v == 1)))
	return box


var _fps_label: Label
var _fps_acc := 0.0


## A small frame counter in the top right corner, for telling how the game runs.
func set_fps_visible(on: bool) -> void:
	DisplayPrefs.set_int("show_fps", 1 if on else 0)
	if on and _fps_label == null:
		_fps_label = Label.new()
		_fps_label.add_theme_font_size_override("font_size", 14)
		_fps_label.add_theme_color_override("font_color", Color("fbeccb"))
		_fps_label.add_theme_color_override("font_outline_color", Color(0.05, 0.04, 0.03))
		_fps_label.add_theme_constant_override("outline_size", 5)
		_fps_label.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
		_fps_label.offset_left = -150
		_fps_label.offset_right = -8
		_fps_label.offset_top = 2
		_fps_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		_fps_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_fps_label.z_index = 100
		root.add_child(_fps_label)
	if _fps_label != null:
		_fps_label.visible = on
		_fps_acc = 1.0


func _tick_fps(d: float) -> void:
	if _fps_label == null or not _fps_label.visible:
		return
	_fps_acc += d
	if _fps_acc < 0.5:
		return
	_fps_acc = 0.0
	var f := Engine.get_frames_per_second()
	_fps_label.text = "%d FPS  %.1f ms" % [f, 1000.0 / maxf(f, 1.0)]
	_fps_label.add_theme_color_override("font_color", UiTheme.GOOD if f >= 55 else (Color("e8c060") if f >= 30 else UiTheme.BAD))


## A labelled row of toggle buttons for one setting in the settings box.
func _choice_row(title: String, tip: String, opts: Array, current: int, tips: Dictionary, apply: Callable) -> Control:
	var row := _hbox(6)
	var l := UiTheme.label(title, "Small")
	l.add_theme_color_override("font_color", SCROLL_INK)
	l.custom_minimum_size.x = 70
	l.tooltip_text = tip
	l.mouse_filter = Control.MOUSE_FILTER_PASS
	row.add_child(l)
	var group := ButtonGroup.new()
	for opt in opts:
		var b := Button.new()
		b.text = opt[1]
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = int(opt[0]) == current
		b.focus_mode = Control.FOCUS_NONE
		b.tooltip_text = String(tips.get(int(opt[0]), ""))
		var v: int = opt[0]
		b.pressed.connect(func(): apply.call(v))
		row.add_child(b)
	return row


## Map-mode buttons for screens without the minimap (the nation picker).
func _mode_bar(parent: Control) -> void:
	var holder := _framed(false, false)
	_place(holder, Control.PRESET_BOTTOM_RIGHT, -14, -14, -14, -14)
	holder.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	holder.grow_vertical = Control.GROW_DIRECTION_BEGIN
	parent.add_child(holder)
	var bar := _hbox(2)
	holder.add_child(bar)
	_mode_btns.clear()
	var icons := {MapView.Mode.POLITICAL: "nation", MapView.Mode.IDEOLOGY: "politics", MapView.Mode.DIPLOMACY: "diplomacy",
		MapView.Mode.POPULATION: "population", MapView.Mode.TERRAIN: "farm", MapView.Mode.PROVINCE: "city", MapView.Mode.MILITARY: "war",
		MapView.Mode.PEOPLE: "amphora"}
	for m in MODES:
		var b := UiTheme.icon_button(icons.get(m[0], "nation"), m[1], 18, "GhostButton")
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_NONE
		b.tooltip_text = "%s 지도 (숫자 %s)" % [m[1], m[2]]
		var mode_id: int = m[0]
		b.pressed.connect(func(): mode_requested.emit(mode_id))
		bar.add_child(b)
		_mode_btns[mode_id] = b
