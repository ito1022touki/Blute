class_name Hints
extends Control
## One-off advice when something happens for the first time: the first war,
## the first time the treasury runs dry, stability falling low, losing the
## realm. The guide teaches the first turn; these teach the moments that come
## later, when the player is most likely to be lost. Each hint shows once per
## install, waits until no scroll is open, and can be switched off for good.

const SETTINGS := "user://settings.cfg"

## [key, title, text, check]
const HINTS := [
	["war", "전쟁이 시작되었습니다",
		"한 땅에는 한 부대만 설 수 있습니다. 우리 병사를 고르면 갈 수 있는 곳이 금빛 점으로, 칠 수 있는 적이 붉은 고리로 보입니다. 적 위에 마우스를 올리면 싸움 결과를 미리 보여 줍니다. 궁수는 반격을 받지 않고, 도시는 성벽 체력을 0으로 만든 뒤 근접 부대로 들어가야 빼앗습니다. 땅을 차지해 전쟁 점수가 오르면 외교에서 점령지를 요구하며 강화할 수 있습니다.",
		"at_war_civ"],
	["war_rt", "마우스로 전쟁 지휘하기",
		"1. 지도 빈 곳에서 왼쪽 버튼을 누른 채 끌면 상자 안의 사단을 고릅니다 (Shift를 누르면 더하기). Ctrl+1로 제1군을 만듭니다.\n2. 아래 군 카드의 '전선 긋기'를 누른 뒤 국경을 따라 끌면 그 구간만 맡깁니다. 한 번 누르면 국경 전체입니다.\n3. 군의 사단을 잡고 적의 땅까지 끌면 공세 화살표가 생깁니다.\n4. '후퇴선'을 누른 뒤 내 땅 위로 끌면 물러설 선을 그립니다. 끄는 중에 Esc를 누르면 취소됩니다.",
		"at_war_rt"],
	["war_stack", "전쟁은 이렇게 합니다",
		"1. 지도 위 우리 병사를 누르면 그 땅의 부대가 한 묶음으로 골라집니다. 아래 묶음 카드를 눌러도 됩니다 (Ctrl+1은 가장 큰 묶음).\n2. 적의 땅을 오른쪽 클릭하면 묶음이 함께 가서 공격합니다. 전투와 공성은 저절로 됩니다.\n3. 적의 수도와 큰 도시를 차지하면 항복 막대가 오르고, 80%가 되면 적이 항복해 땅을 모두 넘깁니다.\n전선과 화살표로 자세히 지휘하려면 설정의 '전쟁'을 '전선'으로 바꾸세요.",
		"at_war_stack"],
	["broke", "금고가 비었습니다",
		"금이 바닥나면 부대를 먹이지 못하고 나라가 흔들립니다. 쓸모없는 부대를 풀어 주고, 시장이나 항구를 지으세요. 급하면 대응책의 외국 지원 요청으로 금을 빌릴 수 있습니다.",
		"broke"],
	["unstable", "안정이 낮습니다",
		"안정이 낮으면 반란과 혁명, 쿠데타가 일어날 수 있습니다. 아래 대응책 단추에서 개혁이나 양보로 안정을 올리고, 신전을 지으세요. 전쟁이 길어지면 강화하는 것도 방법입니다.",
		"unstable"],
	["exiled", "나라를 잃었습니다",
		"마지막 땅을 잃어 망명 중입니다. 옛 땅의 주인이 흔들리면 다시 일어설 수 있습니다. 오른쪽 아래 명령 칸에서 지지자에게 금을 보내면 그 가능성이 커집니다.",
		"exiled"],
]

var ui: GameUI
var sim: Simulation
var _card: PanelContainer
var _title: Label
var _body: Label
var _showing := ""
var _poll := 0.0


static func _seen(key: String) -> bool:
	var c := ConfigFile.new()
	if c.load(SETTINGS) != OK:
		return false
	return bool(c.get_value("hints", "off", false)) or bool(c.get_value("hints", key, false))


static func _mark(key: String, value := true) -> void:
	var c := ConfigFile.new()
	c.load(SETTINGS)
	c.set_value("hints", key, value)
	c.save(SETTINGS)


## Counts a hint as seen without showing it (the exile scroll already says the
## same, so the hint would only repeat it), and hides it if it is up.
static func mark_seen(key: String) -> void:
	_mark(key)


func dismiss(key: String) -> void:
	if _showing == key:
		_showing = ""
		_card.visible = false


## Forget which hints were seen (the menu's "길잡이 다시 보기" does this too).
static func reset() -> void:
	var c := ConfigFile.new()
	if c.load(SETTINGS) != OK:
		return
	if c.has_section("hints"):
		c.erase_section("hints")
	c.save(SETTINGS)


func setup(u: GameUI, s: Simulation) -> void:
	ui = u
	sim = s
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build()
	_card.visible = false


func _build() -> void:
	_card = PanelContainer.new()
	_card.add_theme_stylebox_override("panel", UiFrames.scroll())
	_card.custom_minimum_size = Vector2(400, 0)
	# the same open water the guide uses, so the two never fight for one spot
	_card.anchor_left = 0.44
	_card.anchor_right = 0.44
	_card.anchor_top = 1.0
	_card.anchor_bottom = 1.0
	_card.offset_left = -220
	_card.offset_right = 220
	_card.offset_top = -330
	_card.offset_bottom = -178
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
	var tag := UiTheme.label("길잡이의 조언", "Caption")
	tag.add_theme_color_override("font_color", Color("7a2418"))
	hv.add_child(tag)
	_title = UiTheme.label("", "Heading", true)
	_title.add_theme_color_override("font_color", ink)
	hv.add_child(_title)
	_body = UiTheme.label("", "", true)
	_body.add_theme_color_override("font_color", ink)
	_body.custom_minimum_size = Vector2(360, 0)
	v.add_child(_body)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	v.add_child(row)
	var off := UiTheme.button("조언 그만 보기")
	off.focus_mode = Control.FOCUS_NONE
	off.tooltip_text = "메뉴의 길잡이 다시 보기로 되살릴 수 있습니다"
	off.pressed.connect(func():
		_mark("off")
		_close())
	row.add_child(off)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(sp)
	var ok := UiTheme.button("알겠습니다")
	ok.theme_type_variation = "AccentButton"
	ok.focus_mode = Control.FOCUS_NONE
	ok.pressed.connect(_close)
	row.add_child(ok)


func _close() -> void:
	if _showing != "":
		_mark(_showing)
	_showing = ""
	_card.visible = false
	Sfx.play("click")


func _process(delta: float) -> void:
	_poll -= delta
	if _poll > 0.0:
		return
	_poll = 0.5
	if _showing != "" or sim == null or ui == null:
		return
	# the first-turn guide and open scrolls come first
	if ui.guide != null and is_instance_valid(ui.guide):
		return
	if ui.has_dialog():
		return
	var key := pending()
	if key != "":
		show_hint(key)


## The first hint whose moment has come and that has not been seen, or "".
func pending() -> String:
	var me := sim.player_nation()
	if me == null:
		return ""
	for h in HINTS:
		if _seen(h[0]):
			continue
		if _holds(String(h[3]), me):
			return h[0]
	return ""


func _holds(check: String, me: NationRegistry.Nation) -> bool:
	match check:
		"at_war_civ":
			return not me.exiled and not sim.realtime and sim.diplomacy.is_at_war(me.id)
		"at_war_rt":
			return not me.exiled and sim.realtime and not WarStacks.on() and sim.diplomacy.is_at_war(me.id)
		"at_war_stack":
			return not me.exiled and sim.realtime and WarStacks.on() and sim.diplomacy.is_at_war(me.id)
		"broke":
			return not me.exiled and me.gold < 0.0
		"unstable":
			return not me.exiled and me.stability < 35.0
		"exiled":
			return me.exiled
	return false


func show_hint(key: String) -> void:
	for h in HINTS:
		if h[0] == key:
			_showing = key
			_title.text = h[1]
			_body.text = h[2]
			_card.visible = true
			Sfx.play("scroll")
			return
