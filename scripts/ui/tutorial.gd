class_name Tutorial
extends Control
## The separate tutorial (메뉴 > 튜토리얼): a small realm of its own (진국 in the
## south of the Korean peninsula, weak 마한 next door, 제주 across a short sea)
## and a small scroll card that asks for one thing at a time. A step finishes
## only when the game sees it done. Its own scenario, its own save file: nothing
## of it reaches a normal game. Skippable at any time.

const SCENARIO := "res://data/scenarios/tutorial.json"
const SAVE := "user://saves/tutorial.json"
const INK := Color("2b1d10")
const SEAL := Color("8a2a1a")

var ui                                  ## GameUI
var sim: Simulation
var step := 0
var _start := {}
var _card: PanelContainer
var _count: Label
var _title: Label
var _body: Label
var _dots: Control
var _ring_t := 0.0
var _poll := 0.0
var _war_seen := false
var finished := false
var S: Array = STEPS                    ## the steps in use (stack or fronts war), set in setup
var _stack_used := false

## [title, two short lines, highlight target, done check]
const STEPS := [
	["지도 둘러보기", "오른쪽 버튼을 누른 채 끌면 지도가 움직입니다.\n마우스 휠로 가까이, 멀리 보세요.", "", "camera"],
	["부대 고르기", "지도 위 우리 병사를 왼쪽 클릭하세요.\n고른 부대는 금빛 테두리가 생깁니다.", "", "unit"],
	["군 고르기", "아래쪽 군 카드를 누르세요.\n그 군의 부대가 모두 골라집니다.", "army_cards", "army"],
	["사단 하나 고르기", "카드 아래 작은 그림들이 군에 든 사단입니다.\n그중 하나를 누르세요.", "roster", "division"],
	["움직이기", "가고 싶은 우리 땅을 오른쪽 클릭하세요.\n시간이 흐르면 그 길로 걸어갑니다.", "", "moved"],
	["연구 고르기", "아래 연구 단추를 누르고 배울 기술 하나를 고르세요.\n기술은 시간이 지나면 저절로 배웁니다.", "research", "research"],
	["노선 고르기", "왼쪽 노선을 누르고 나라가 갈 길 하나를 고르세요.\n노선은 몇 년에 걸쳐 나라를 바꿉니다.", "route", "route"],
	["땅 개척하기", "Shift를 누른 채 주인 없는 빈 땅 두 곳을 누르세요.\n그다음 나오는 '개척 (2곳)'을 누르세요.", "settle", "settle"],
	["전쟁 선포", "서쪽 이웃 마한의 땅을 누르세요.\n카드에서 '선전포고'를 누르세요.", "", "war"],
	["전선 긋기", "군 카드의 '전선 긋기'를 누르고\n마한 땅을 한 번 누르세요.", "orders", "front"],
	["공세 화살표", "'공세 화살표'를 누르고 공격할 마한 땅을 누르세요.\n군이 그곳을 노립니다.", "orders", "arrow"],
	["전선 지우기", "'전선 지우기'를 누르거나 Delete 키를 누르세요.\n잘못 그어도 이렇게 지우면 됩니다.", "orders", "clear"],
	["마한 이기기", "전선과 화살표를 다시 긋고 '공격 개시'를 누르세요.\n항복 막대가 80%가 되면 마한이 항복합니다. (+로 빠르게)", "speed", "won"],
	["배 만들기", "징병을 누르면 항구가 있는 수도의 카드가 열립니다.\n그곳에서 배 하나를 고르세요.", "recruit", "ship"],
	["바다 건너기", "부대를 고르고 바다 건너 제주를 오른쪽 클릭하세요.\n항해술이 있어 뱃길로 건넙니다.", "", "island"],
	["저장하기", "F5를 누르거나 Esc 메뉴의 '빠른 저장'을 누르세요.\n튜토리얼 저장은 보통 게임과 따로 둡니다.", "", "saved"],
]

## The same lessons for stack war (묶음 부대, the default): no armies, fronts
## or arrows; a stack is every unit of ours in one province.
const STACK_STEPS := [
	["지도 둘러보기", "오른쪽 버튼을 누른 채 끌면 지도가 움직입니다.\n마우스 휠로 가까이, 멀리 보세요.", "", "camera"],
	["부대 고르기", "지도 위 우리 병사를 왼쪽 클릭하세요.\n그 땅의 부대가 한 묶음으로 모두 골라집니다.", "", "unit"],
	["묶음 카드", "아래쪽 카드 하나가 한 땅의 묶음입니다.\n카드를 누르면 그 묶음을 고르고 지도가 그리로 갑니다.", "army_cards", "stack"],
	["움직이기", "가고 싶은 우리 땅을 오른쪽 클릭하세요.\n묶음은 가장 느린 부대에 맞춰 함께 걷습니다.", "", "moved"],
	["연구 고르기", "아래 연구 단추를 누르고 배울 기술 하나를 고르세요.\n기술은 시간이 지나면 저절로 배웁니다.", "research", "research"],
	["노선 고르기", "왼쪽 노선을 누르고 나라가 갈 길 하나를 고르세요.\n노선은 몇 년에 걸쳐 나라를 바꿉니다.", "route", "route"],
	["땅 개척하기", "Shift를 누른 채 주인 없는 빈 땅 두 곳을 누르세요.\n그다음 나오는 '개척 (2곳)'을 누르세요.", "settle", "settle"],
	["전쟁 선포", "서쪽 이웃 마한의 땅을 누르세요.\n카드에서 '선전포고'를 누르세요.", "", "war"],
	["공격하기", "부대를 고르고 마한 땅을 오른쪽 클릭하세요.\n적의 땅이면 공격입니다. 전투와 공성은 저절로 됩니다.", "", "attack"],
	["마한 이기기", "남은 마한 땅도 오른쪽 클릭으로 공격하세요.\n항복 막대가 80%가 되면 마한이 항복합니다. (+로 빠르게)", "speed", "won"],
	["배 만들기", "징병을 누르면 항구가 있는 수도의 카드가 열립니다.\n그곳에서 배 하나를 고르세요.", "recruit", "ship"],
	["바다 건너기", "부대를 고르고 바다 건너 제주를 오른쪽 클릭하세요.\n항해술이 있어 뱃길로 건넙니다.", "", "island"],
	["저장하기", "F5를 누르거나 Esc 메뉴의 '빠른 저장'을 누르세요.\n튜토리얼 저장은 보통 게임과 따로 둡니다.", "", "saved"],
]

## The steps for the war style in use.
static func steps() -> Array:
	return STACK_STEPS if WarStacks.on() else STEPS


static func on(s: Simulation) -> bool:
	return s != null and s.scenario_id == "tutorial"


static func info(s: Simulation) -> Dictionary:
	var d = Rules.read_json(SCENARIO)
	return d.get("tutorial", {}) if typeof(d) == TYPE_DICTIONARY else {}


static func player_id(s: Simulation) -> int:
	var n := s.nation_by_tag(String(info(s).get("player", "JIN")))
	return n.id if n != null else 0


## Shape the fresh tutorial world once the player's nation is set: a ready
## army of five near the border, a harbour, gold to spend, empty research and
## 노선 slots for the player to fill, and a weak neighbour.
static func prepare(s: Simulation) -> void:
	var inf := info(s)
	var me := s.player_nation()
	if me == null:
		return
	if FileAccess.file_exists(SAVE):
		DirAccess.remove_absolute(SAVE)
	s.player_auto_pick = false
	s.player_auto_army = false
	me.research_tech = ""
	s.pick_queue = {"tech": [], "route": []}
	me.gold = maxf(me.gold, 900.0)
	me.production = maxf(me.production, 300.0)
	me.manpower = maxf(me.manpower, 30000.0)
	me.techs["sailing"] = true
	var port := int(inf.get("port", me.capital))
	var hb: int = s.rules.building_index.get("harbor", -1)
	if hb >= 0:
		s.buildings[port] |= 1 << hb
	if not s.fronts.armies_of(me.id).is_empty() or s.military.units_of(me.id).any(func(u): return u.has("tut")):
		return          # already set up (a screenshot run chooses the nation twice)
	var types := s.military.best_unit_types(me)
	var spots := [1833, 1837, 1832, 1836, 1834]
	var ids := []
	for u in s.military.units_of(me.id):
		ids.append(int(u["id"]))
	var mix := s.military._starting_mix(types, 5)
	for i in mix.size():
		var pid: int = spots[i % spots.size()]
		var u: Dictionary = s.military._new_unit(me.id, int(mix[i]), pid)
		u["tut"] = true
		ids.append(int(u["id"]))
	if not WarStacks.on() and s.fronts.armies_of(me.id).is_empty() and not ids.is_empty():
		s.fronts.create(me.id, ids)
	var foe := s.nation_by_tag(String(inf.get("enemy", "MAH")))
	if foe != null:
		for u in s.military.units_of(foe.id):
			u["hp"] = 35.0
		# and one fresh unit holding the border town, and a fourth province, so the
		# war takes more than one battle and the surrender bar is seen to fill
		# (more defenders stall the offensive at ~77%: they fall back to the last town)
		var ftypes := s.military.best_unit_types(foe)
		var fspots := [1835]
		var fmix := s.military._starting_mix(ftypes, fspots.size())
		for i in fmix.size():
			s.military._new_unit(foe.id, int(fmix[i]), fspots[i])
		foe.gold = 0.0
		foe.manpower = 0.0
	s.military.mark_dirty()
	s.units_changed.emit()


func setup(u, s: Simulation) -> void:
	ui = u
	sim = s
	S = steps()
	if ui != null and ui.has_signal("army_command"):
		ui.army_command.connect(func(kind: String, _aid: int):
			if kind == "stack":
				_stack_used = true)
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build()
	begin(0)
	# screenshots and checks: --tutstep=N opens step N (1-based) with what it needs on screen
	for arg in OS.get_cmdline_user_args():
		if String(arg).begins_with("--tutstep="):
			var k := clampi(int(String(arg).get_slice("=", 1)) - 1, 0, S.size() - 1)
			var arm := _armies()
			if k >= 2 and not arm.is_empty() and S == STEPS:
				ui.army_bar.sel = int(arm[0]["id"])
				ui.army_command.emit("select", int(arm[0]["id"]))
			begin(k)


# ------------------------------------------------------------------ the card

func _build() -> void:
	_card = PanelContainer.new()
	_card.add_theme_stylebox_override("panel", UiFrames.scroll())
	_card.custom_minimum_size = Vector2(400, 0)
	# placed by _place_card: top middle under the top bar, or another free side
	# when what the step asks for would sit under it
	_card.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_card.position = Vector2(600, 96)
	_card.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_card)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	_card.add_child(v)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	v.add_child(head)
	_count = UiTheme.label("", "Lead")
	_count.add_theme_color_override("font_color", SEAL)
	head.add_child(_count)
	_title = UiTheme.label("", "Heading")
	_title.add_theme_color_override("font_color", INK)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_title)
	var skip := UiTheme.button("건너뛰기")
	skip.focus_mode = Control.FOCUS_NONE
	skip.tooltip_text = "튜토리얼을 끝냅니다. 메뉴에서 다시 할 수 있습니다"
	skip.pressed.connect(func(): end(true))
	head.add_child(skip)
	_body = UiTheme.label("", "", true)
	_body.add_theme_color_override("font_color", INK)
	_body.custom_minimum_size = Vector2(370, 0)
	v.add_child(_body)
	# how far along: one bead per step, the done ones inked in
	_dots = Control.new()
	_dots.custom_minimum_size = Vector2(0, 10)
	_dots.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dots.draw.connect(func():
		var n := S.size()
		var w := _dots.size.x
		for i in n:
			var p := Vector2(w * (float(i) + 0.5) / float(n), 5.0)
			if i < step:
				_dots.draw_circle(p, 3.5, Color(INK, 0.85))
			elif i == step:
				_dots.draw_circle(p, 4.5, SEAL)
			else:
				_dots.draw_arc(p, 3.0, 0.0, TAU, 12, Color(INK, 0.45), 1.2, true))
	v.add_child(_dots)


func begin(i: int) -> void:
	step = i
	var me := sim.player_nation()
	var cam: Camera2D = ui._camera if ui != null else null
	_show_land()
	_start = {"cam": cam.position if cam != null else Vector2.ZERO, "zoom": cam.zoom.x if cam != null else 1.0,
		"pos": _positions(), "settle": _settle_count(), "ships": _ship_count(),
		"research": me.research_tech if me != null else ""}
	if _card == null:
		return
	_count.text = "%d / %d" % [i + 1, S.size()]
	_title.text = S[i][0]
	_body.text = S[i][1]
	_dots.queue_redraw()
	_card_at = -1
	_place_card()
	queue_redraw()


# ------------------------------------------------------------------ where things sit

const MAP_STEPS := ["war", "front", "arrow", "clear", "attack", "won", "island"]
var _card_at := -1         ## which of the card's places is in use

## The land the step is about (마한, or 제주 and the port it is reached from).
func _land() -> Array:
	var check := String(S[step][3])
	if not check in MAP_STEPS:
		return []
	if check == "island":
		return [int(info(sim).get("island", 1840)), int(info(sim).get("port", 1836))]
	var f := _foe()
	if f == null or not f.is_alive():
		return []
	return Array(sim.provinces_of(f.id))


## That land's box on the screen, in this control's coordinates.
func _land_rect() -> Rect2:
	var pids := _land()
	if pids.is_empty() or ui == null or not ui.is_inside_tree():
		return Rect2()
	var ct: Transform2D = ui.get_viewport().get_canvas_transform()
	var r := Rect2()
	var got := false
	for pid in pids:
		var sp: Vector2 = ct * Vector2(ui._map_data.get_province(int(pid))["center"])
		r = Rect2(sp, Vector2.ZERO) if not got else r.expand(sp)
		got = true
	return r.grow(48.0)


## Map steps: bring the land into the open middle-right of the screen (away from
## the card at the top, the menu on the left and the army cards at the bottom),
## close enough to click.
func _show_land() -> void:
	var pids := _land()
	if pids.is_empty() or ui == null or ui._camera == null:
		return
	var cam: Camera2D = ui._camera
	if not ui.is_inside_tree():
		return
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for pid in pids:
		var c: Vector2 = ui._map_data.get_province(int(pid))["center"]
		lo = lo.min(c)
		hi = hi.max(c)
	var vp: Vector2 = ui.get_viewport().get_visible_rect().size
	var span := (hi - lo).max(Vector2(40, 40))
	var z := minf(vp.x * 0.28 / span.x, vp.y * 0.30 / span.y)
	if cam.has_method("min_zoom"):
		z = clampf(z, cam.min_zoom(), 3.0)
	cam.zoom = Vector2.ONE * z
	var want := Vector2(vp.x * 0.68, vp.y * 0.5)
	cam.position = (lo + hi) * 0.5 - (want - vp * 0.5) / z
	if cam.has_method("clamp_view"):
		cam.clamp_view()


## What the card must not cover: the ringed control and the step's land.
func _keep_clear() -> Array:
	var out := []
	var t := _target()
	if _shown(t):
		out.append(_ring_rect(t).grow(14.0))
	var lr := _land_rect()
	if lr.size != Vector2.ZERO:
		out.append(lr)
	if String(S[step][3]) in MAP_STEPS and ui != null and ui.army_bar != null and is_instance_valid(ui.army_bar) and ui.army_bar.visible:
		out.append(ui.army_bar.get_global_rect().grow(6.0))
	return out


## The card goes to the first of its places that covers none of that:
## top middle, top right, top left (past the menu), right middle.
func _place_card() -> void:
	if _card == null or not is_instance_valid(_card) or ui == null or not ui.is_inside_tree():
		return
	var vp: Vector2 = ui.get_viewport().get_visible_rect().size
	var cs := _card.get_combined_minimum_size()
	var left := 264.0
	var spots := [Vector2((vp.x - cs.x) * 0.5, 96.0), Vector2(vp.x - cs.x - 70.0, 110.0),
		Vector2(left, 96.0), Vector2(vp.x - cs.x - 70.0, vp.y * 0.36)]
	var avoid := _keep_clear()
	var pick := 0
	var least := INF
	for k in spots.size():
		var r := Rect2(spots[k], cs)
		var over := 0.0
		for a in avoid:
			if (a as Rect2).intersects(r):
				over += (a as Rect2).intersection(r).get_area()
		if over < least - 1.0:
			least = over
			pick = k
		if over <= 0.0:
			break
	if pick != _card_at:
		_card_at = pick
		_card.position = spots[pick]
		_card.size = cs


func _advance() -> void:
	Sfx.play("coin")
	if step + 1 >= S.size():
		end(false)
		return
	begin(step + 1)


## The end card; `skipped` when the player left early.
func end(skipped: bool) -> void:
	if finished:
		return
	finished = true
	if ui != null:
		ui.dialog("튜토리얼 끝", ("튜토리얼을 건너뛰었습니다. 메뉴에서 언제든 다시 할 수 있습니다." if skipped
			else "잘 하셨습니다. 이제 진짜 나라를 이끌어 보세요."),
			[["새 게임", func(): ui.start_requested.emit("res://data/scenarios/ancient.json")],
			["메뉴", func(): ui.menu_requested.emit()]], -1.0, UiTheme.GILT)
	queue_free()


# ------------------------------------------------------------------ checks

func _foe() -> NationRegistry.Nation:
	return sim.nation_by_tag(String(info(sim).get("enemy", "MAH")))


func _positions() -> Dictionary:
	var out := {}
	var me := sim.player_nation()
	if me == null:
		return out
	for u in sim.military.units_of(me.id):
		out[int(u["id"])] = int(u["p"])
	return out


func _settle_count() -> int:
	var me := sim.player_nation()
	if me == null:
		return 0
	var c := SettleQueue.queued(sim, me.id).size() + sim.provinces_of(me.id).size()
	for pid in range(1, sim.build_item.size()):
		if sim.build_item[pid] == -2 and sim.build_by[pid] == me.id:
			c += 1
	return c


func _ship_count() -> int:
	var me := sim.player_nation()
	if me == null:
		return 0
	var c := 0
	for u in sim.military.units_of(me.id):
		if sim.military.is_naval(u):
			c += 1
	for r in sim.recruit_queue:
		if int(r["n"]) == me.id and int(r["t"]) >= 0 and bool(sim.rules.units[int(r["t"])].get("naval", false)):
			c += 1
	return c


func _picked() -> Array:
	return ui.selected_unit_ids() if ui != null else []


func _armies() -> Array:
	var me := sim.player_nation()
	return sim.fronts.armies_of(me.id) if me != null else []


func done(check: String) -> bool:
	var me := sim.player_nation()
	if me == null:
		return false
	match check:
		"camera":
			var cam: Camera2D = ui._camera if ui != null else null
			return cam != null and (cam.position.distance_to(_start["cam"]) > 60.0 / maxf(cam.zoom.x, 0.05)
				or absf(cam.zoom.x - float(_start["zoom"])) > 0.08 * float(_start["zoom"]))
		"unit":
			return not _picked().is_empty()
		"army":
			return ui != null and ui.army_bar != null and ui.army_bar.sel > 0
		"division":
			return _picked().size() == 1 and ui.army_bar.sel > 0
		"moved":
			var was: Dictionary = _start["pos"]
			for u in sim.military.units_of(me.id):
				if not (u["path"] as Array).is_empty() or int(was.get(int(u["id"]), int(u["p"]))) != int(u["p"]):
					return true
			return false
		"research":
			return (me.research_tech != "" and me.research_tech != String(_start["research"])) or not (sim.pick_queue["tech"] as Array).is_empty()
		"route":
			return me.route_node != "" or not (sim.pick_queue["route"] as Array).is_empty()
		"settle":
			return _settle_count() >= int(_start["settle"]) + 2
		"war":
			var f := _foe()
			var w := f == null or not f.is_alive() or sim.diplomacy.at_war_with(me.id, f.id)
			_war_seen = _war_seen or w
			return w
		"front":
			return _armies().any(func(a): return int(a["vs"]) > 0) or _won()
		"arrow":
			return _armies().any(func(a): return int(a["arrow"]) > 0) or _won()
		"clear":
			return _armies().all(func(a): return int(a["vs"]) == 0 and int(a["arrow"]) == 0) or _won()
		"stack":
			return _stack_used and not _picked().is_empty()
		"attack":
			if _won():
				return true
			var f := _foe()
			for u in sim.military.units_of(me.id):
				var path: Array = u["path"]
				var to := int(path[path.size() - 1]) if not path.is_empty() else int(u["p"])
				if f != null and (sim.nations.owner_of[to] == f.id or sim.controller[int(u["p"])] == me.id and sim.nations.owner_of[int(u["p"])] == f.id):
					return true
			return false
		"won":
			return _won()
		"ship":
			return _ship_count() > int(_start["ships"])
		"island":
			var isle := int(info(sim).get("island", 1840))
			for u in sim.military.units_of(me.id):
				if int(u["p"]) == isle and not sim.military.is_naval(u):
					return true
			return sim.nations.owner_of[isle] == me.id
		"saved":
			return FileAccess.file_exists(SAVE)
	return false


func _won() -> bool:
	var me := sim.player_nation()
	var f := _foe()
	if f == null or not f.is_alive():
		return true
	if sim.diplomacy.at_war_with(me.id, f.id):
		_war_seen = true
		return false
	return _war_seen


# ------------------------------------------------------------------ highlight

func _target() -> Control:
	if ui == null:
		return null
	match String(S[step][2]):
		"army_cards": return ui.army_bar._cards if ui.army_bar != null else null
		"roster", "orders":
			if ui.army_bar == null:
				return null
			var row: Control = ui.army_bar._roster if String(S[step][2]) == "roster" else ui.army_bar._orders
			# no army picked yet: the row is empty, so ring the army cards to pick one first
			return row if _shown(row) else ui.army_bar._cards
		"research": return ui._action_btns.get("연구")
		"recruit": return ui._action_btns.get("징병")
		"speed": return ui._speed_btns.get("toggle")
		"route":
			for b in ui._drawer_btns:
				if is_instance_valid(b) and String(b.text).contains("노선"):
					return b
		"settle":
			if ui.settle_picker != null and ui.settle_picker.panel != null and is_instance_valid(ui.settle_picker.panel):
				return ui.settle_picker.panel
	return null


## Is the control on screen with some size (an empty row has no height)?
func _shown(c: Control) -> bool:
	return c != null and is_instance_valid(c) and c.is_visible_in_tree() and c.size.x >= 2.0 and c.size.y >= 2.0


func _process(delta: float) -> void:
	if finished:
		return
	_ring_t += delta
	queue_redraw()
	_poll += delta
	if _poll < 0.25:
		return
	_poll = 0.0
	_place_card()
	if String(S[step][3]) == "won":
		var f := _foe()
		if f != null and f.is_alive():
			_body.text = "%s\n마한의 항복 막대 %d%% (80%%면 항복, +로 빠르게)" % [String(S[step][1]).get_slice("\n", 0), int(sim.diplomacy.surrender_progress(f.id))]
	if done(String(S[step][3])):
		_advance()


## A row of chips or buttons: what is in it, not the empty width around it.
func _ring_rect(t: Control) -> Rect2:
	var r := t.get_global_rect()
	if t is Container and t.get_child_count() > 0:
		var got := false
		for c in t.get_children():
			if c is Control and (c as Control).visible:
				var cr := (c as Control).get_global_rect()
				r = cr if not got else r.merge(cr)
				got = true
	r.position -= get_global_rect().position
	return r


## The sea step: a pulsing pin and the name over 제주, which has no town to show it.
func _draw_isle_pin() -> void:
	if String(S[step][3]) != "island" or ui == null:
		return
	var isle := int(info(sim).get("island", 1840))
	var sp: Vector2 = ui.get_viewport().get_canvas_transform() * Vector2(ui._map_data.get_province(isle)["center"])
	sp -= get_global_rect().position
	var pulse := 0.5 + 0.5 * sin(_ring_t * 4.0)
	var gold := Color(1.0, 0.8, 0.3)
	draw_arc(sp, 14.0 + pulse * 10.0, 0.0, TAU, 32, Color(gold, 0.9 - 0.6 * pulse), 3.0, true)
	draw_circle(sp, 5.0, Color(0, 0, 0, 0.6))
	draw_circle(sp, 3.5, gold)
	var head := sp + Vector2(0, -30.0 - pulse * 4.0)
	draw_line(sp + Vector2(0, -6), head, Color(0, 0, 0, 0.6), 4.0)
	draw_line(sp + Vector2(0, -6), head, gold, 2.0)
	draw_circle(head, 8.0, Color(0, 0, 0, 0.6))
	draw_circle(head, 6.5, SEAL)
	var f := get_theme_default_font()
	var fs := 18
	var txt := "제주"
	var at := head + Vector2(12.0, 6.0)
	draw_string_outline(f, at, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 5, Color(0, 0, 0, 0.8))
	draw_string(f, at, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, gold)


func _draw() -> void:
	_draw_isle_pin()
	var t := _target()
	if not _shown(t):
		return
	var r := _ring_rect(t)
	var pulse := 0.5 + 0.5 * sin(_ring_t * 4.0)
	var rr := r.grow(5.0 + pulse * 4.0)
	var gold := Color(1.0, 0.8, 0.3)
	draw_rect(rr.grow(2.0), Color(0, 0, 0, 0.55), false, 6.0)
	draw_rect(rr, Color(gold, 0.75 + 0.25 * pulse), false, 3.0)
	draw_rect(rr.grow(6.0 + pulse * 4.0), Color(gold, 0.35 * (1.0 - pulse)), false, 2.0)
	if rr.position.x < 120.0 and rr.size.x > rr.size.y * 2.5:
		# a button in the left-hand list: point from the right, off the words of the button above
		var tr := Vector2(rr.end.x + 6.0 + pulse * 6.0, rr.get_center().y)
		draw_colored_polygon(PackedVector2Array([tr, tr + Vector2(16, -11), tr + Vector2(16, 11)]), Color(0, 0, 0, 0.55))
		draw_colored_polygon(PackedVector2Array([tr + Vector2(2, 0), tr + Vector2(14, -8), tr + Vector2(14, 8)]), gold)
		return
	var up := rr.position.y > 80.0
	var tip := Vector2(rr.get_center().x, (rr.position.y - 6.0 - pulse * 6.0) if up else (rr.end.y + 6.0 + pulse * 6.0))
	var s := -1.0 if up else 1.0
	draw_colored_polygon(PackedVector2Array([tip, tip + Vector2(-11, 16 * s), tip + Vector2(11, 16 * s)]), Color(0, 0, 0, 0.55))
	draw_colored_polygon(PackedVector2Array([tip + Vector2(0, 2 * s), tip + Vector2(-8, 14 * s), tip + Vector2(8, 14 * s)]), gold)
