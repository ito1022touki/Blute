class_name DoneCards
extends VBoxContainer
## "완성: 신전" cards: when the player's building, settling, training,
## research or 노선 is finished, a small card slides in at the corner, up to
## three stacked, each fading after a few seconds. It listens to the same
## chronicle lines as the other notices (sim.notified), never stops the clock,
## and a click goes to the place it happened.

const MAX_CARDS := 3
const LIFE := 5.0            ## seconds a card stays before it fades
const W := 250.0
const GREEN := Color("3fe56f")

var sim: Simulation
var open_place: Callable = Callable()     ## func(pid) when a card is clicked
var shown := 0                            ## cards made so far (tests)
var hold := false                         ## screenshots: cards stay until clicked


func bind(s: Simulation, on_open := Callable()) -> void:
	sim = s
	open_place = on_open
	alignment = BoxContainer.ALIGNMENT_BEGIN
	add_theme_constant_override("separation", 4)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if not sim.notified.is_connected(_on_notified):
		sim.notified.connect(_on_notified)


func _exit_tree() -> void:
	if sim != null and sim.notified.is_connected(_on_notified):
		sim.notified.disconnect(_on_notified)


func _on_notified(_text: String, _kind: String) -> void:
	if sim == null or sim.log_lines.is_empty():
		return
	var d := classify(sim, sim.log_lines[-1])
	if not d.is_empty():
		add_card(d["icon"], d["what"], d["name"], int(d.get("pid", -1)))


## Whether a chronicle line is "the player finished something", and what:
## {"icon", "what", "name", "pid"} or {}.
static func classify(s: Simulation, l: Dictionary) -> Dictionary:
	var about: Array = l.get("about", [])
	if s.player == 0 or not (s.player in about):
		return {}
	var text := String(l.get("text", ""))
	var kind := String(l.get("kind", ""))
	var tag := String(l.get("tag", ""))
	var pid := int(l.get("pid", -1))
	if kind == "build" and text.ends_with(" 완공"):
		var at := text.rfind("에 ")
		var nm := text.substr(at + 2, text.length() - at - 2 - 3) if at >= 0 else text
		var icon := "settle"
		var b = s.rules.building_index.get(_bid_by_name(s, nm), null)
		if b != null:
			icon = String(s.rules.buildings[int(b)]["id"])
		if pid < 0:
			pid = _place_of(s, text.substr(0, maxi(at, 0)))
		return {"icon": icon, "what": "완성", "name": nm, "pid": pid}
	if kind == "build" and text.ends_with("땅을 개척했습니다."):
		return {"icon": "settle", "what": "개척", "name": "새 땅", "pid": pid}
	if tag == "wonder" and about.size() == 1:
		for k in s.wonder_at:
			if int(s.wonder_at[k]) == pid:
				return {"icon": String(k), "what": "완성", "name": String(s.rules.building(String(k)).get("name", "")), "pid": pid}
		return {"icon": "laurel", "what": "완성", "name": "불가사의", "pid": pid}
	if tag == "trained":
		var a := text.find("에서 ")
		var e := text.rfind(" 훈련")
		var nm := text.substr(a + 3, e - a - 3) if a >= 0 and e > a else "부대"
		return {"icon": "army", "what": "훈련 끝", "name": nm, "pid": pid}
	if kind == "tech" and text.contains("연구를 마쳤습니다"):
		var a := text.find(": ")
		var e := text.rfind(" 연구")
		var nm := text.substr(a + 2, e - a - 2) if a >= 0 and e > a else "연구"
		return {"icon": "research", "what": "연구 끝", "name": nm, "pid": -1}
	if kind == "route" and text.contains("노선 완료: "):
		return {"icon": "route", "what": "노선 완료", "name": text.substr(text.find("노선 완료: ") + 7), "pid": -1}
	return {}


static func _bid_by_name(s: Simulation, nm: String) -> String:
	for b in s.rules.buildings:
		if String(b["name"]) == nm:
			return String(b["id"])
	return ""


static func _place_of(s: Simulation, place: String) -> int:
	if place == "":
		return -1
	for pid in range(1, s.build_item.size()):
		if s.nations.owner_of[pid] == s.player and s.place_name(pid) == place:
			return pid
	return -1


func add_card(icon: String, what: String, name: String, pid := -1) -> Control:
	shown += 1
	while get_child_count() >= MAX_CARDS:
		var old := get_child(0)
		remove_child(old)
		old.queue_free()
	var card := _Card.new()
	card.setup(icon, what, name)
	card.custom_minimum_size = Vector2(W, 38)
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	card.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	card.tooltip_text = "%s: %s\n\n클릭: 그곳으로" % [what, name] if pid > 0 else "%s: %s" % [what, name]
	card.gui_input.connect(func(e):
		if e is InputEventMouseButton and e.pressed:
			if e.button_index == MOUSE_BUTTON_LEFT and pid > 0 and open_place.is_valid():
				open_place.call(pid)
			if is_instance_valid(card):
				card.queue_free())
	add_child(card)
	_dodge_wars()
	# slides in from the side, waits, then fades; the clock of the game is untouched
	card.modulate.a = 0.0
	card.slide = 40.0
	var tw := card.create_tween()
	tw.set_parallel(true)
	tw.tween_property(card, "modulate:a", 1.0, 0.25)
	tw.tween_property(card, "slide", 0.0, 0.3).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	if hold:
		return card
	tw.chain().tween_interval(LIFE)
	tw.chain().tween_property(card, "modulate:a", 0.0, 0.8)
	tw.chain().tween_callback(card.queue_free)
	return card


## The wars hang in the same corner under the date: while there is a war,
## the cards stand just to the right of the war bars instead of over them.
func _dodge_wars() -> void:
	var p := get_parent() as Control
	if p == null:
		return
	if not has_meta("home_left"):
		set_meta("home_left", offset_left)
	var left := float(get_meta("home_left"))
	for c in p.get_children():
		if c is Control and c != self and String(c.get_meta("ui_name", "")) == "전쟁 띠":
			var ws := c as Control
			if ws.visible and ws.get_child_count() > 0:
				left = maxf(left, ws.get_global_rect().end.x - p.get_global_rect().position.x + 8.0)
			break
	offset_left = left
	offset_right = left + W


## One card: a green seal with the thing's icon, "완성" and its name.
class _Card extends Control:
	var _tex: Texture2D
	var _what := ""
	var _name := ""
	var slide := 0.0:
		set(v):
			slide = v
			queue_redraw()

	func setup(icon: String, what: String, nm: String) -> void:
		_tex = UiIcons.tex(icon, 26, UiTheme.cat(icon))
		_what = what
		_name = nm
		process_mode = Node.PROCESS_MODE_ALWAYS

	func _draw() -> void:
		var o := Vector2(-slide, 0.0)
		var r := Rect2(o, size)
		draw_rect(r, Color(0.08, 0.07, 0.06, 0.92))
		draw_rect(r, UiTheme.GILT_DARK, false, 1.0)
		draw_rect(Rect2(o, Vector2(4.0, size.y)), DoneCards.GREEN)
		var c := o + Vector2(26.0, size.y * 0.5)
		draw_circle(c, 15.0, Color(0.12, 0.3, 0.18))
		draw_arc(c, 15.0, 0.0, TAU, 28, DoneCards.GREEN, 2.0, true)
		if _tex != null:
			draw_texture(_tex, c - _tex.get_size() * 0.5)
		var f: Font = UiTheme.bold if UiTheme.bold != null else ThemeDB.fallback_font
		var fr: Font = UiTheme.regular if UiTheme.regular != null else f
		var x := o.x + 50.0
		draw_string(f, Vector2(x, size.y * 0.5 - 4.0), _what, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, DoneCards.GREEN)
		draw_string(fr, Vector2(x, size.y * 0.5 + 13.0), _name, HORIZONTAL_ALIGNMENT_LEFT, size.x - 56.0, 15, UiTheme.IVORY)
