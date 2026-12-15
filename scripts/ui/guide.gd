class_name Guide
extends Control
## The first game's guide: an old scribe at the edge of the screen walks the
## player through seven real actions, one at a time, with a gold ring round
## the thing to press. Each step finishes by itself when the player does it
## (or with "다음" when it only explains). It can be skipped, and once
## finished it does not come back unless asked for from the menu.

const SETTINGS := "user://settings.cfg"

var ui: GameUI
var sim: Simulation
var step := 0
var _start := {}             ## what the world looked like when the step began
var _card: PanelContainer
var _title: Label
var _body: Label
var _count: Label
var _next: Button
var _ring_t := 0.0
var _poll := 0.0
var _goals_seen := false
var _research_picked := false

## [title, text, target, done check]; target and check name methods below
const STEPS := [
	["이곳이 우리 나라입니다", "금빛 화살표가 가리키는 곳이 수도입니다. 목표는 서기 500년까지 명성을 가장 높이 쌓는 것입니다. 땅, 백성, 큰 도시, 이룬 야망, 이긴 전쟁이 모두 명성이 됩니다.", "", ""],
	["먼저 연구를 고르세요", "아래쪽 연구 단추를 누르고, 배울 기술 하나를 고르세요. 색은 분류입니다: 빨강 군사, 금색 경제, 주황 건설, 파랑 학문, 보라 통치.", "research_btn", "chose_research"],
	["건물을 하나 지으세요", "건설 단추를 누르면 수도의 카드가 열립니다. 농장이나 시장처럼 금과 생산이 되는 건물을 하나 고르세요.", "build_btn", "built"],
	["군대를 하나 모으세요", "징병 단추를 누르고 부대 하나를 고르세요. 군대가 없으면 이웃이 쉽게 쳐들어옵니다.", "recruit_btn", "recruited"],
	["야망을 확인하세요", "왼쪽 목표와 명성을 눌러 보세요. 야망은 몇 턴 안에 이룰 작은 목표이고, 이루면 명성과 안정을 줍니다.", "goals_btn", "saw_goals"],
	["부대를 움직여 보세요", "지도에서 우리 병사를 왼쪽 클릭해 고르세요. 금빛 점이 이번 턴 갈 수 있는 곳입니다. 그곳을 오른쪽 클릭하면 움직입니다. 적 위에 마우스를 올리면 싸움 결과 예상이 나오고, 오른쪽 클릭하면 공격합니다.", "", "moved"],
	["턴을 넘기세요", "왼쪽 위 다음 턴 단추(또는 스페이스)를 누르면 10년이 흐릅니다. 아직 명령을 받지 않은 부대가 있으면 먼저 그 부대를 보여 주니, 한 번 더 누르면 넘어갑니다. 큰 일이 생기면 화면 오른쪽에 알림이 뜹니다.", "next_btn", "turn_passed"],
	["이제 혼자서 해 보세요", "아래 명령 칸이 이번 턴에 할 일을 알려 줍니다. 빨간 숫자는 나빠지는 것, 초록은 좋아지는 것입니다. 마우스를 올리면 왜 그런지 나옵니다.", "", ""],
]


## In real time the last steps teach the clock instead of the turn button
## (keys are STEPS indexes: 4 야망, 5 부대, 6 시간, 7 혼자서).
const RT_STEPS := {
	4: ["야망을 확인하세요", "왼쪽 목표와 명성을 눌러 보세요. 야망은 몇 년 안에 이룰 작은 목표이고, 이루면 명성과 안정을 줍니다.", "goals_btn", "saw_goals"],
	5: ["부대를 움직여 보세요", "지도에서 우리 병사를 왼쪽 클릭해 고르세요. 가고 싶은 곳을 오른쪽 클릭하면 길과 걸리는 날수가 나오고, 시간이 흐르면 그 길로 걸어갑니다. 적군이 있는 곳으로 보내면 며칠에 걸쳐 싸웁니다.", "", "moved"],
	6: ["시간을 흐르게 하세요", "왼쪽 위 시계 단추(또는 스페이스)로 시간을 흐르게 하고 멈춥니다. +와 -로 빠르기를 바꿉니다. 전투나 큰 일이 생기면 알림이 뜨고, 멈춰 놓고 천천히 명령해도 됩니다.", "next_btn", "turn_passed"],
	7: ["이제 혼자서 해 보세요", "아래 명령 칸이 지금 할 일을 알려 줍니다. 빨간 숫자는 나빠지는 것, 초록은 좋아지는 것입니다. 마우스를 올리면 왜 그런지 나옵니다.", "", ""],
}


func _step(i: int) -> Array:
	if sim != null and sim.realtime and RT_STEPS.has(i):
		return RT_STEPS[i]
	return STEPS[i]


static func should_offer() -> bool:
	var c := ConfigFile.new()
	if c.load(SETTINGS) != OK:
		return true
	return not bool(c.get_value("guide", "done", false))


static func mark_done() -> void:
	var c := ConfigFile.new()
	c.load(SETTINGS)
	c.set_value("guide", "done", true)
	c.save(SETTINGS)


func setup(u: GameUI, s: Simulation) -> void:
	ui = u
	sim = s
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build()
	_begin(0)
	_refresh_army_bar.call_deferred()


func _build() -> void:
	_card = PanelContainer.new()
	_card.add_theme_stylebox_override("panel", UiFrames.scroll())
	_card.custom_minimum_size = Vector2(380, 0)
	# Sits in the lower-left corner beside the left menu, above the bottom bar, so the
	# middle of the map (the capital, where the camera starts) stays in view.
	_card.anchor_left = 0.0
	_card.anchor_right = 0.0
	_card.anchor_top = 1.0
	_card.anchor_bottom = 1.0
	_card.offset_left = 262
	_card.offset_right = 682
	_card.offset_top = -310
	_card.offset_bottom = -160
	_card.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_card.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_card)
	var ink := Color("2b1d10")
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	_card.add_child(v)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	v.add_child(head)
	var face := TextureRect.new()
	face.texture = UiFrames.ruler_portrait({"robe": Color("5a4a3a"), "culture": "mediterranean", "gov": "theocracy", "age": 66, "seed": 4242}, 64)
	face.custom_minimum_size = Vector2(56, 66)
	face.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	face.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	head.add_child(face)
	var hv := VBoxContainer.new()
	hv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hv.add_theme_constant_override("separation", 0)
	head.add_child(hv)
	_count = UiTheme.label("", "Caption")
	_count.add_theme_color_override("font_color", Color("7a2418"))
	hv.add_child(_count)
	_title = UiTheme.label("", "Heading", true)
	_title.add_theme_color_override("font_color", ink)
	hv.add_child(_title)
	_body = UiTheme.label("", "", true)
	_body.add_theme_color_override("font_color", ink)
	_body.custom_minimum_size = Vector2(340, 0)
	v.add_child(_body)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	v.add_child(row)
	var off := UiTheme.button("안내 끄기")
	off.focus_mode = Control.FOCUS_NONE
	off.tooltip_text = "메뉴에서 다시 볼 수 있습니다"
	off.pressed.connect(_finish)
	row.add_child(off)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(sp)
	_next = UiTheme.button("다음")
	_next.focus_mode = Control.FOCUS_NONE
	_next.pressed.connect(func(): _advance())
	row.add_child(_next)


func _begin(i: int) -> void:
	step = i
	var me := sim.player_nation()
	_start = {"turn": sim.turn, "day": sim.day, "units": sim.military.units_of(me.id).size() if me != null else 0,
		"builds": _builds(), "research": me.research_tech if me != null else ""}
	_goals_seen = false
	_research_picked = false
	var s: Array = _step(i)
	_count.text = "길잡이 %d / %d" % [i + 1, STEPS.size()]
	_title.text = s[0]
	_body.text = s[1]
	var check: String = s[3]
	_next.text = "시작하기" if i == STEPS.size() - 1 else ("다음" if check == "" else "건너뛰기")
	_next.theme_type_variation = "" if check != "" else "AccentButton"
	queue_redraw()


func _advance() -> void:
	Sfx.play("click")
	if step + 1 >= STEPS.size():
		_finish()
		return
	_begin(step + 1)


func _finish() -> void:
	mark_done()
	queue_free()
	_refresh_army_bar.call_deferred()


## The army bar's "Ctrl+1" hint gives way to the guide's card while it is up.
func _refresh_army_bar() -> void:
	if ui != null and is_instance_valid(ui) and ui.army_bar != null and is_instance_valid(ui.army_bar):
		ui.army_bar._sig = ""
		ui.army_bar.refresh()


func note_goals_opened() -> void:
	_goals_seen = true


func _builds() -> int:
	var me := sim.player_nation()
	if me == null:
		return 0
	var c := 0
	for pid in sim.nations.provinces_of(me.id):
		var mask := int(sim.buildings[pid]) if pid < sim.buildings.size() else 0
		while mask != 0:
			c += mask & 1
			mask >>= 1
	for pid in sim.build_by.size():
		if sim.build_by[pid] == me.id and pid < sim.build_left.size() and sim.build_left[pid] > 0:
			c += 1
	return c


func note_research() -> void:
	_research_picked = true


func _done(check: String) -> bool:
	var me := sim.player_nation()
	if me == null:
		return false
	match check:
		"chose_research":
			return _research_picked or (me.research_tech != "" and me.research_tech != String(_start["research"]))
		"built":
			return _builds() > int(_start["builds"])
		"recruited":
			return sim.military.units_of(me.id).size() > int(_start["units"])
		"saw_goals":
			return _goals_seen
		"moved":
			for u in sim.military.units_of(me.id):
				if not (u["path"] as Array).is_empty() or bool(u.get("acted", false)):
					return true
			return false
		"turn_passed":
			return (sim.day > int(_start.get("day", 0)) + 20) if sim.realtime else sim.turn > int(_start["turn"])
	return false


func _target() -> Control:
	var s: Array = _step(step)
	match String(s[2]):
		"research_btn": return ui._action_btns.get("연구")
		"build_btn": return ui._action_btns.get("건설")
		"recruit_btn": return ui._action_btns.get("징병")
		"goals_btn": return ui._drawer_btns[1] if ui._drawer_btns.size() > 1 else null
		"next_btn": return ui._speed_btns.get("toggle" if sim.realtime else "next")
	return null


func _process(delta: float) -> void:
	_ring_t += delta
	queue_redraw()
	_poll += delta
	if _poll < 0.25:
		return
	_poll = 0.0
	var check: String = _step(step)[3]
	if check != "" and _done(check):
		Sfx.play("coin")
		_advance()


func _draw() -> void:
	if step == 0:
		_draw_capital_arrow()
	var t := _target()
	if t == null or not is_instance_valid(t) or not t.is_visible_in_tree():
		return
	var r := t.get_global_rect()
	r.position -= get_global_rect().position
	var pulse := 0.5 + 0.5 * sin(_ring_t * 4.0)
	var rr := r.grow(5.0 + pulse * 4.0)
	var gold := Color(1.0, 0.8, 0.3)
	# Dark halo first so the gold reads on both the sea and the wooden bars.
	draw_rect(rr.grow(2.0), Color(0, 0, 0, 0.55), false, 6.0)
	draw_rect(rr, Color(gold, 0.75 + 0.25 * pulse), false, 3.0)
	draw_rect(rr.grow(6.0 + pulse * 4.0), Color(gold, 0.35 * (1.0 - pulse)), false, 2.0)
	# A small pointer above the target, bobbing with the pulse.
	var tip := Vector2(rr.get_center().x, rr.position.y - 6.0 - pulse * 6.0)
	if rr.position.x < 120.0 and rr.size.x > rr.size.y * 2.5:
		# a button in the left-hand list: point from the right, so the arrow
		# does not sit on the words of the button above
		tip = Vector2(rr.end.x + 6.0 + pulse * 6.0, rr.get_center().y)
		draw_colored_polygon(PackedVector2Array([tip, tip + Vector2(16, -11), tip + Vector2(16, 11)]), Color(0, 0, 0, 0.55))
		draw_colored_polygon(PackedVector2Array([tip + Vector2(2, 0), tip + Vector2(14, -8), tip + Vector2(14, 8)]), gold)
	elif rr.position.y < 60.0:
		tip = Vector2(rr.get_center().x, rr.end.y + 6.0 + pulse * 6.0)
		draw_colored_polygon(PackedVector2Array([tip, tip + Vector2(-11, 16), tip + Vector2(11, 16)]), Color(0, 0, 0, 0.55))
		draw_colored_polygon(PackedVector2Array([tip + Vector2(0, 2), tip + Vector2(-8, 14), tip + Vector2(8, 14)]), gold)
	else:
		draw_colored_polygon(PackedVector2Array([tip, tip + Vector2(-11, -16), tip + Vector2(11, -16)]), Color(0, 0, 0, 0.55))
		draw_colored_polygon(PackedVector2Array([tip + Vector2(0, -2), tip + Vector2(-8, -14), tip + Vector2(8, -14)]), gold)


## Step one: a gold arrow from the guide's card to the capital on the map.
func _draw_capital_arrow() -> void:
	var me := sim.player_nation()
	if me == null or me.capital <= 0 or sim.map == null:
		return
	var c: Vector2 = sim.map.get_province(me.capital)["center"]
	var at := get_viewport().get_canvas_transform() * c - get_global_rect().position
	if not Rect2(Vector2.ZERO, size).has_point(at):
		return
	var cr := _card.get_global_rect()
	cr.position -= get_global_rect().position
	var from := Vector2(cr.end.x - 30.0, cr.position.y + 10.0)
	var pulse := 0.5 + 0.5 * sin(_ring_t * 4.0)
	var dir := (at - from).normalized()
	var tip := at - dir * (22.0 + pulse * 6.0)
	if from.distance_to(tip) < 30.0:
		return
	var gold := Color(1.0, 0.8, 0.3)
	draw_line(from, tip, Color(0, 0, 0, 0.55), 7.0, true)
	draw_line(from, tip, Color(gold, 0.9), 3.5, true)
	var side := dir.orthogonal()
	var head := PackedVector2Array([tip + dir * 4.0, tip - dir * 16.0 + side * 10.0, tip - dir * 16.0 - side * 10.0])
	draw_colored_polygon(head, gold)
	draw_arc(at, 18.0 + pulse * 5.0, 0.0, TAU, 32, Color(0, 0, 0, 0.5), 5.0, true)
	draw_arc(at, 18.0 + pulse * 5.0, 0.0, TAU, 32, Color(gold, 0.85), 2.5, true)
