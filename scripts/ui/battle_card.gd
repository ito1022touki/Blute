class_name BattleCard
extends PanelContainer
## A small card when a big battle of ours begins: pick one of 2-3 tactics.
## Time stops only while the card is up, and at most AUTO_SEC real seconds:
## then the general is left to fight as he sees fit (the default).
## Esc or the close button also leaves it to the general.

const AUTO_SEC := 10.0

var sim: Simulation
var ui: GameUI
var fight_id := 0
var attacking := true
var left := AUTO_SEC
var picked := ""
var _was_playing := false
var _count: Label

signal chosen(id: String)


func setup(s: Simulation, g: GameUI, f: Dictionary, att: bool) -> void:
	sim = s
	ui = g
	fight_id = int(f["id"])
	attacking = att
	mouse_filter = Control.MOUSE_FILTER_STOP
	process_mode = Node.PROCESS_MODE_ALWAYS
	custom_minimum_size = Vector2(520, 0)
	set_meta("ui_name", "결전 작전 카드")
	add_to_group(&"tactic_card")     # the event scene's banner steps aside while this is up
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	add_child(box)
	var head := HBoxContainer.new()
	box.add_child(head)
	var foe := String(f["dn_name"] if att else f["an_name"])
	var t := UiTheme.label("결전: %s — %s 군과 맞붙습니다" % [sim.place_name(int(f["pid"])), foe], "Heading")
	t.add_theme_font_size_override("font_size", 20)
	t.add_theme_color_override("font_color", UiTheme.GILT)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(t)
	var x := Button.new()
	x.text = "✕"
	x.tooltip_text = "닫기 (Esc): 장군에게 맡깁니다"
	x.focus_mode = Control.FOCUS_NONE
	x.pressed.connect(func(): choose("default"))
	head.add_child(x)
	var sub := UiTheme.label("우리가 %s 쪽입니다. 작전을 하나 고르세요." % ("공격하는" if att else "막는"), "", true)
	sub.add_theme_color_override("font_color", UiTheme.IVORY_DIM)
	box.add_child(sub)
	var n := 0
	for id in BattleTactics.options(sim, f, att):
		n += 1
		var tac: Dictionary = BattleTactics.TACTICS[id]
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size = Vector2(0, 44)
		b.text = "%d. %s   %s" % [n, tac["name"], tac["desc"]]
		b.tooltip_text = String(tac["desc"])
		var atk := float(tac.get("atk", 0.0))
		var loss := float(tac.get("loss", 0.0))
		if id == "default":
			b.add_theme_color_override("font_color", UiTheme.IVORY)
		elif loss > 0.0 or atk < 0.0:
			b.add_theme_color_override("font_color", Color("ffd2b8"))     # a gain with a price
		else:
			b.add_theme_color_override("font_color", UiTheme.GOOD)
		b.pressed.connect(func(): choose(id))
		box.add_child(b)
	_count = UiTheme.label("", "Caption")
	_count.add_theme_color_override("font_color", UiTheme.IVORY_DIM)
	box.add_child(_count)
	_tick_label()
	_was_playing = ui.autoplay
	ui.autoplay = false


func _tick_label() -> void:
	if _count != null:
		_count.text = "%d초 뒤에는 장군에게 맡깁니다 (숫자 키로 고르기, Esc 닫기)" % int(ceil(left))


func _process(delta: float) -> void:
	if picked != "":
		return
	left -= delta
	_tick_label()
	if left <= 0.0:
		choose("default")


func _input(e: InputEvent) -> void:
	if picked != "" or not (e is InputEventKey) or not e.pressed or e.echo:
		return
	var k := (e as InputEventKey).keycode
	if k == KEY_ESCAPE:
		choose("default")
		get_viewport().set_input_as_handled()
	elif k >= KEY_1 and k <= KEY_5:
		var f := sim.campaign.fight_by_id(fight_id)
		var opts := BattleTactics.options(sim, f, attacking) if not f.is_empty() else []
		var i := int(k - KEY_1)
		if i < opts.size():
			choose(String(opts[i]))
			get_viewport().set_input_as_handled()


## Applies the pick to the fight (if it still goes on), lets time run again, and goes away.
func choose(id: String) -> void:
	if picked != "":
		return
	picked = id
	var f := sim.campaign.fight_by_id(fight_id)
	if not f.is_empty():
		BattleTactics.pick(sim, f, attacking, id)
		if id != "default":
			ui.toast("작전: %s" % BattleTactics.TACTICS[id]["name"])
	if _was_playing:
		ui.autoplay = true
	chosen.emit(id)
	queue_free()
