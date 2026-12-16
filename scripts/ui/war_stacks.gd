class_name WarStacks
extends RefCounted
## Stack war (묶음 부대), a choice in the settings (전쟁: 묶음); fronts are the
## default again since 1.0.1 (stacks made the player's wars harder: the computer
## still fights with whole armies on fronts). The player's land units in
## one province are one army on the map. Pick it with a click, send it with a
## right-click (into enemy land is an attack); battles and sieges settle
## themselves. No fronts, offensive arrows, fall-back lines, makeups or
## general's orders for the player: those stay for "전쟁: 전선" in the
## settings, and the computer still uses them to plan its own wars.
##
## This file holds the switch, the stacks themselves and the list of stacks
## that takes the place of the army cards above the bottom bar (ArmyBar asks
## here first). The march of a stack together is Military.order_group.

const MAX_CARDS := 8


## Stacks only when the settings say "묶음" (fronts are the default).
static func on() -> bool:
	if OS.get_cmdline_user_args().has("--war=fronts"):
		return false
	return DisplayPrefs.get_int("war_style", 1, 0, 1) == 0


## The nation's land units by province, biggest stack first:
## [{pid, units, hp, hp_max, state, color}].
static func stacks(sim: Simulation, nid: int) -> Array:
	var by := {}
	for u in sim.military.land_units_of(nid):
		var p := int(u["p"])
		if not by.has(p):
			by[p] = []
		by[p].append(u)
	var out := []
	for p in by:
		var us: Array = by[p]
		var hp := 0.0
		for u in us:
			hp += float(u["hp"])
		var st := state(sim, us)
		out.append({"pid": int(p), "units": us, "hp": hp, "hp_max": 100.0 * us.size(), "state": st[0], "color": st[1]})
	out.sort_custom(func(a, b):
		if (a["units"] as Array).size() != (b["units"] as Array).size():
			return (a["units"] as Array).size() > (b["units"] as Array).size()
		return int(a["pid"]) < int(b["pid"]))
	return out


## What a stack is doing, in a few words, and the colour to write it in.
static func state(sim: Simulation, us: Array) -> Array:
	for u in us:
		if sim.realtime and sim.campaign.in_fight(u):
			return ["전투 중", UiTheme.BAD]
	var pid := int(us[0]["p"]) if not us.is_empty() else 0
	if pid > 0 and float(sim.campaign.siege_prog.get(pid, 0.0)) > 0.0:
		return ["공성 중", UiTheme.GILT]
	for u in us:
		var path: Array = u["path"]
		if not path.is_empty():
			return ["%s 행군" % Simulation.jo(sim.place_name(int(path[path.size() - 1])), "로"), UiTheme.IVORY]
	return ["대기", UiTheme.IVORY_DIM]


## The player's armies in fronts mode leave them: in stack war the player has
## no armies, only stacks (their units stay where they stand).
static func drop_player_armies(sim: Simulation) -> void:
	if sim.player == 0:
		return
	for a in sim.fronts.armies_of(sim.player).duplicate():
		sim.fronts.disband_army(a)


## Fills the bar above the bottom panel with one card per stack.
static func fill(bar: ArmyBar) -> void:
	var sim := bar.sim
	var ui := bar.ui
	var list := stacks(sim, sim.player)
	var picked := ui.selected_unit_ids()
	var sig := "S|%d|%d" % [hash(picked), sim.day]
	for s in list:
		sig += "|%d:%d:%d:%s" % [int(s["pid"]), (s["units"] as Array).size(), int(s["hp"]), s["state"]]
	if sig == bar._sig:
		return
	bar._sig = sig
	bar.visible = true
	for box in [bar._cards, bar._orders, bar._roster]:
		for c in box.get_children():
			box.remove_child(c)
			c.queue_free()
	if list.is_empty():
		return
	var shown := 0
	for s in list:
		if shown >= MAX_CARDS:
			var more := UiTheme.label("+%d" % (list.size() - shown), "Caption")
			bar._cards.add_child(more)
			break
		bar._cards.add_child(_card(bar, s, picked))
		shown += 1


static func _card(bar: ArmyBar, s: Dictionary, picked: Array) -> Control:
	var sim := bar.sim
	var us: Array = s["units"]
	var on := not picked.is_empty()
	for u in us:
		if not picked.has(int(u["id"])):
			on = false
			break
	var b := Button.new()
	b.toggle_mode = true
	b.button_pressed = on
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(150, 54)
	b.set_meta("ui_name", "묶음 %s" % sim.place_name(int(s["pid"])))
	b.tooltip_text = "%s: 부대 %d개. 누르면 이 군을 고르고 그곳을 보여 줍니다.\n고른 뒤 지도를 오른쪽 클릭하면 그리로 갑니다. 적의 땅이면 공격합니다." % [
		sim.place_name(int(s["pid"])), us.size()]
	var v := VBoxContainer.new()
	v.set_anchors_preset(Control.PRESET_FULL_RECT)
	v.offset_left = 8
	v.offset_right = -8
	v.offset_top = 4
	v.offset_bottom = -4
	v.add_theme_constant_override("separation", 1)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var h := HBoxContainer.new()
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var nm := UiTheme.label(sim.place_name(int(s["pid"])), "Caption")
	nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nm.clip_text = true
	nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(nm)
	var cnt := UiTheme.label("⚔ %d" % us.size(), "Caption")
	cnt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(cnt)
	v.add_child(h)
	var bar_ := ProgressBar.new()
	bar_.max_value = 100.0
	bar_.value = float(s["hp"]) / maxf(float(s["hp_max"]), 1.0) * 100.0
	bar_.show_percentage = false
	bar_.custom_minimum_size = Vector2(0, 6)
	bar_.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var fill := StyleBoxFlat.new()
	fill.bg_color = UiTheme.GOOD if bar_.value >= 60.0 else (UiTheme.GILT if bar_.value >= 35.0 else UiTheme.BAD)
	bar_.add_theme_stylebox_override("fill", fill)
	v.add_child(bar_)
	var stl := UiTheme.label(String(s["state"]), "Caption")
	stl.add_theme_color_override("font_color", s["color"])
	stl.clip_text = true
	stl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(stl)
	b.add_child(v)
	var pid := int(s["pid"])
	b.pressed.connect(func(): bar.ui.army_command.emit("stack", pid))
	return b
