extends VBoxContainer
## The player's fleets (함대) as cards at the bottom left, like the army cards.
## A card picks the fleet's ships on the map (the army bar's roster then lists
## them: a chip picks one ship alone; right-click a harbor or sea moves the pick).
## Ships picked in one harbor can be grouped into a fleet. There are no
## missions to give (Civ style): a warship escorts our army sailing next to it
## and blockades the enemy port it lies at; its card says which in one line.

const Fleets := preload("res://scripts/sim/fleets.gd")

var sim: Simulation
var ui: GameUI
var sel := 0                 ## the picked fleet
var _cards: VBoxContainer
var _orders: HFlowContainer
var _sig := ""


func setup(s: Simulation, g: GameUI) -> void:
	sim = s
	ui = g
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	alignment = BoxContainer.ALIGNMENT_END
	add_theme_constant_override("separation", 4)
	_orders = HFlowContainer.new()
	_orders.add_theme_constant_override("h_separation", 4)
	_orders.add_theme_constant_override("v_separation", 4)
	_orders.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_orders)
	_cards = VBoxContainer.new()
	_cards.alignment = BoxContainer.ALIGNMENT_END
	_cards.add_theme_constant_override("separation", 4)
	_cards.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_cards)


## Ships of ours among the picked units.
func _picked_ships() -> Array:
	var out := []
	for uid in ui.selected_unit_ids():
		var u := sim.military.find_unit(int(uid))
		if not u.is_empty() and int(u["n"]) == sim.player and sim.military.is_naval(u):
			out.append(u)
	return out


func refresh() -> void:
	if sim == null or sim.player == 0 or sim.era_rule("war_mode") != "units":
		visible = false
		return
	var me := sim.player
	var fleets := Fleets.fleets_of(sim, me)
	var ships := _picked_ships()
	# the pick is one whole fleet: that fleet is the picked one
	if not ships.is_empty():
		var f := int(ships[0].get("fl", 0))
		var all_one := f > 0
		for u in ships:
			if int(u.get("fl", 0)) != f:
				all_one = false
		if all_one and ships.size() == ui.selected_unit_ids().size():
			sel = f
	if not (sel in fleets):
		sel = 0
	var sig := "%d|%d|%d" % [sel, sim.day, ships.size()]
	for u in ships:
		sig += ",%d" % int(u["id"])
	for f in fleets:
		var fs := Fleets.ships_of(sim, me, f)
		sig += "|%d:%d:%s:%d" % [f, fs.size(), Fleets.status_text(sim, me, f), int(fs[0]["p"]) if not fs.is_empty() else 0]
	if sig == _sig:
		return
	_sig = sig
	visible = not fleets.is_empty() or not ships.is_empty()
	for c in _cards.get_children():
		_cards.remove_child(c)
		c.queue_free()
	for c in _orders.get_children():
		_orders.remove_child(c)
		c.queue_free()
	if not visible:
		return
	for f in fleets:
		_cards.add_child(_card(f))
	var shown := 0
	for u in ships:
		if int(u.get("fl", 0)) == 0 and shown < 3:
			_cards.add_child(_ship_card(u))
			shown += 1
	var loose := 0
	for u in ships:
		if int(u.get("fl", 0)) == 0 or int(u["fl"]) != sel:
			loose += 1
	if loose > 0 and (sel == 0 or ships.size() != Fleets.ships_of(sim, me, sel).size()):
		var why := Fleets.can_group(sim, me, ui.selected_unit_ids())
		var b := _small("함대 편성 (배 %d척)" % ships.size(),
			("고른 배를 한 함대로 묶습니다. 함대는 함께 움직입니다." if why == "" else why))
		b.disabled = why != ""
		b.pressed.connect(_group)
		_cards.add_child(b)
	if sel > 0:
		_build_orders(sel)


func _card(f: int) -> Control:
	var fs := Fleets.ships_of(sim, sim.player, f)
	var b := _card_for(fs, Fleets.fleet_name(f), f == sel)
	b.pressed.connect(func(): _pick_fleet(f if sel != f else 0))
	return b


## A card for one picked ship outside any fleet.
func _ship_card(u: Dictionary) -> Control:
	var nm: String = sim.military.unit_def(u).get("name", "배")
	return _card_for([u], nm, true)


func _card_for(fs: Array, title: String, picked: bool) -> Button:
	var b := Button.new()
	b.toggle_mode = true
	b.button_pressed = picked
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(210, 60)
	ui._plate_button(b, 4.0, true)
	var hp := 0.0
	var types := {}
	for u in fs:
		hp += float(u["hp"])
		var nm: String = sim.military.unit_def(u).get("name", "배")
		types[nm] = int(types.get(nm, 0)) + 1
	var strength := hp / maxf(fs.size() * 100.0, 1.0)
	var parts := []
	for k in types:
		parts.append("%s %d" % [k, types[k]])
	b.tooltip_text = "%s: %s\n오른쪽 클릭한 바다나 해안, 적 배로 갑니다.\n바다를 건너는 우리 군대 곁에 두면 지켜 주고, 적 항구에 두면 그 항구를 봉쇄합니다." % [title, ", ".join(parts)]
	var v := VBoxContainer.new()
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_theme_constant_override("separation", 2)
	v.set_anchors_preset(Control.PRESET_FULL_RECT)
	v.offset_left = 8
	v.offset_right = -8
	v.offset_top = 4
	v.offset_bottom = -4
	b.add_child(v)
	var top := HBoxContainer.new()
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(top)
	var nm := UiTheme.label("⚓ " + title, "Heading")
	nm.add_theme_font_size_override("font_size", 15)
	nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(nm)
	var cnt := UiTheme.label("배 %d척" % fs.size(), "Caption")
	cnt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(cnt)
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0, 6)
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
	var stt := Fleets.ship_status(sim, fs[0]) if not fs.is_empty() else ""
	var st := UiTheme.label(stt, "Caption")
	st.add_theme_color_override("font_color", UiTheme.GOOD if (stt.begins_with("호위") or stt.begins_with("봉쇄")) else UiTheme.IVORY_DIM)
	st.mouse_filter = Control.MOUSE_FILTER_IGNORE
	st.clip_text = true
	st.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	v.add_child(st)
	return b


func _small(text: String, tip: String) -> Button:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(0, 32)
	ui._plate_button(b, 3.0, true)
	b.add_theme_font_size_override("font_size", 14)
	return b


func _build_orders(f: int) -> void:
	var d := _small("함대 해체", "배는 남고 함대만 풀립니다.")
	d.pressed.connect(func():
		Fleets.disband(sim, sim.player, f)
		ui.toast("%s 풀었습니다" % Simulation.jo(Fleets.fleet_name(f), "를"))
		sel = 0
		_changed())
	_orders.add_child(d)


func _group() -> void:
	var f := Fleets.group(sim, sim.player, ui.selected_unit_ids())
	if f <= 0:
		ui.toast(Fleets.can_group(sim, sim.player, ui.selected_unit_ids()))
		return
	sel = f
	ui.toast("%s 편성했습니다. 오른쪽 클릭으로 보냅니다" % Simulation.jo(Fleets.fleet_name(f), "를"))
	_changed()


## Pick a fleet's ships on the map (the army bar shows them as a roster).
func _pick_fleet(f: int) -> void:
	sel = f
	ui.picked_units.clear()
	for u in Fleets.ships_of(sim, sim.player, f):
		ui.picked_units[int(u["id"])] = true
	_changed()


func _changed() -> void:
	_sig = ""
	refresh()
	# the main scene redraws the pick and the army bar on any army command
	ui.army_command.emit("fleet", 0)
