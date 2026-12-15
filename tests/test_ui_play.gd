extends SceneTree
## Plays through the real UI like a person: every drawer, the capital's place
## card, the hud buttons, the army bar (also while time runs), a year at full
## speed clicking through events, a mid-war quick save and load. Each click
## must leave its panel filled; the fleet cards must follow time.
var main: Node
var fails := 0
var clicks := 0
func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	if not ok: fails += 1
func move(at: Vector2) -> void:
	var e := InputEventMouseMotion.new()
	e.position = at; e.global_position = at
	main.get_viewport().warp_mouse(at)
	main.get_viewport().push_input(e, true)
func click(at: Vector2, btn := MOUSE_BUTTON_LEFT) -> void:
	move(at)
	await process_frame
	for p in [true, false]:
		var e := InputEventMouseButton.new()
		e.position = at; e.global_position = at; e.button_index = btn; e.pressed = p
		main.get_viewport().push_input(e, true)
		await process_frame
	clicks += 1
func frames(n: int) -> void:
	for i in n:
		await process_frame
func buttons_in(c: Node, out: Array) -> void:
	for ch in c.get_children():
		if ch is Button and (ch as Control).is_visible_in_tree() and not (ch as Button).disabled:
			out.append(ch)
		buttons_in(ch, out)
func labels_text(c: Node) -> String:
	var s := ""
	for ch in c.get_children():
		if ch is Label: s += (ch as Label).text + "|"
		elif ch is Button: s += (ch as Button).text + "|"
		elif ch is RichTextLabel: s += (ch as RichTextLabel).get_parsed_text() + "|"
		s += labels_text(ch)
	return s
func dismiss() -> void:
	var ui: GameUI = main.ui
	var n := 0
	while (ui.has_dialog() or ui.moment_showing()) and n < 12:
		n += 1
		var bs := []
		if ui.moment_showing() and ui._moment_view != null and is_instance_valid(ui._moment_view):
			buttons_in(ui._moment_view, bs)
		buttons_in(ui._dialog_layer, bs)
		if bs.is_empty():
			break
		var b: Button = bs[bs.size() - 1]
		await click(b.get_global_rect().get_center())
		await frames(3)
const SKIP := ["접기", "메뉴", "선전포고", "전쟁", "항복", "포기", "끝내기", "나가기", "메뉴로", "새 게임", "불러오기"]
func risky(b: Button) -> bool:
	for w in SKIP:
		if b.text.contains(w) or b.tooltip_text.begins_with(w): return true
	return false
## click every button in panel getter (re-collected after each click)
func click_all(get_panel: Callable, what: String, limit := 40) -> void:
	var done := {}
	for i in limit:
		var p: Node = get_panel.call()
		if p == null or not is_instance_valid(p) or not (p as Control).is_visible_in_tree():
			return
		var bs := []
		buttons_in(p, bs)
		var pick: Button = null
		for b in bs:
			var key := "%s/%s" % [b.text, b.tooltip_text.left(30)]
			if done.has(key) or risky(b): continue
			if not main.get_viewport().get_visible_rect().has_point(b.get_global_rect().get_center()): continue
			done[key] = true
			pick = b
			break
		if pick == null: return
		var ptxt := pick.text if pick.text != "" else pick.tooltip_text.left(20)
		print("click %s: [%s]" % [what, ptxt])
		await click(pick.get_global_rect().get_center())
		await frames(2)
		var p2: Node = get_panel.call()
		if p2 != null and is_instance_valid(p2) and (p2 as Control).is_visible_in_tree():
			check(labels_text(p2).length() > 0, "%s not blank after [%s]" % [what, ptxt])
		await dismiss()
		if main.ui._tree != null and is_instance_valid(main.ui._tree) and what != "tree":
			main.ui._tree.queue_free()
			await frames(2)

const FOE := {"HAN": "XIO", "ROM": "CAR"}
func play(tag: String) -> void:
	print("===== ", tag)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	main._on_start("res://data/scenarios/ancient.json")
	await process_frame
	var sim: Simulation = main.sim
	var me := sim.nation_by_tag(tag)
	main._on_nation_chosen(me.id)
	await frames(3)
	var ui: GameUI = main.ui
	if ui.guide != null and is_instance_valid(ui.guide): ui.guide.visible = false
	await dismiss()
	ui.autoplay = false
	ui._sync_clock()
	# drawers
	for d in GameUI.DRAWERS:
		if d[2] == "기술" or d[2] == "노선": continue
		ui.open_drawer(d[2]); await frames(3)
		check(ui._nation_panel.visible and labels_text(ui._tabs).length() > 0, "drawer %s shows" % d[2])
		await click_all(func(): return ui._nation_panel, "drawer " + d[2], 25)
	# province card of the capital
	ui.province_requested.emit(me.capital); await frames(3)
	await click_all(func(): return ui._prov_box, "province", 25)
	# trees: click a node the way a player does; the 노선 tree follows a set switch
	for t in ["research", "route"]:
		ui.open_tree(t); await frames(3)
		var tr = ui._tree
		var it: Dictionary = tr._items[tr._items.size() - 1] if tr._items.size() > 0 else {}
		if not it.is_empty():
			var at: Vector2 = tr.get_global_rect().position + (it["rect"] as Rect2).get_center() * tr._zoom + tr._pan
			await click(at)
			await frames(2)
			check(String(tr._status) != "", "tree %s: a click on a node answers (%s)" % [t, tr._status])
		if t == "route":
			me.route_set = sim.politics.REPEAT_SET
			var t1 := Time.get_ticks_msec()
			while Time.get_ticks_msec() - t1 < 800: await process_frame
			check(tr._built_set == sim.politics.REPEAT_SET, "open 노선 tree follows the switch to 시대의 과제")
		if ui._tree != null and is_instance_valid(ui._tree): ui._tree.queue_free()
		await frames(2)
	# hud buttons outside panels (bottom bar etc.)
	await click_all(func(): return ui._hud, "hud", 30)
	if ui._tree != null and is_instance_valid(ui._tree): ui._tree.queue_free()
	ui.show_unit_guide(); await frames(3); await dismiss()
	# run years at max speed, clicking through events, camera check
	ui.rt_speed = 5; ui.autoplay = true; ui._sync_clock()
	var d0 := sim.day
	var t0 := Time.get_ticks_msec()
	var moments := 0
	while sim.day - d0 < 360 and Time.get_ticks_msec() - t0 < 60000:
		ui.autoplay = true
		if ui.moment_showing():
			moments += 1
			var cam: Camera2D = main.camera if "camera" in main else null
			await dismiss()
			await frames(90)
		elif ui.has_dialog():
			await dismiss()
		await process_frame
	print("paused? ", sim.realtime, " autoplay ", ui.autoplay, " speed ", ui.rt_speed, " dialog ", ui.has_dialog(), " moment ", ui.moment_showing())
	print("days run %d moments %d" % [sim.day - d0, moments])
	check(sim.day - d0 > 300, "time runs (%d days)" % (sim.day - d0))
	# ---- war
	var foe := sim.nation_by_tag(FOE[tag])
	sim.diplomacy.declare_war(me.id, foe.id)
	await frames(3); await dismiss()
	var ids := []
	for u in sim.military.land_units_of(me.id): ids.append(int(u["id"]))
	var a := sim.fronts.create(me.id, ids)
	sim.fronts.set_front(a, foe.id)
	sim.fronts.set_arrow(a, foe.capital)
	sim.fronts.launch(a)
	ui.army_bar.sel = int(a["id"]); ui.army_bar.refresh()
	await frames(3)
	var held0 := sim.provinces_of(me.id).size()
	ui.rt_speed = 5; ui.autoplay = true; ui._sync_clock()
	var wd0 := sim.day
	var wt0 := Time.get_ticks_msec()
	var saw_wait := false
	while sim.day - wd0 < 360 and Time.get_ticks_msec() - wt0 < 60000:
		ui.autoplay = true
		if ui.has_dialog() or ui.moment_showing(): await dismiss()
		await process_frame
		if labels_text(ui.army_bar).contains("공세 대기"): saw_wait = true
	var ctl := 0
	for pid in sim.provinces_of(foe.id):
		if int(sim.controller[pid]) == me.id: ctl += 1
	print("occupied %d army status: %s" % [ctl, labels_text(ui.army_bar).replace("\n", " ").left(300)])
	print("war days %d wars %d fights %d saw_wait %s" % [sim.day - wd0, sim.wars.size(), sim.campaign.fights.size(), saw_wait])
	# hover army bar while running, click a button, it must update at once
	ui.autoplay = true
	await click_all(func(): return ui.army_bar, "army bar running", 8)
	await click_all(func(): return ui._war_strip, "war strip", 6)
	# save / load mid-war
	ui.autoplay = false
	sim.save_to(main.QUICKSAVE)
	var wars_before := sim.wars.size()
	main._quick_load(true)
	await frames(5); await dismiss()
	check(main.sim.wars.size() == wars_before, "quickload mid-war keeps wars (%d)" % main.sim.wars.size())
	sim = main.sim
	ui.autoplay = true
	for i in 120: 
		if ui.has_dialog() or ui.moment_showing(): await dismiss()
		await process_frame
	main.queue_free(); await frames(3)

## The fleet cards are rebuilt by the timed panel refresh, not only on a click.
func fleet_check() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	main._on_start("res://data/scenarios/ancient.json")
	await process_frame
	var sim: Simulation = main.sim
	var me := sim.nation_by_tag("ROM")
	main._on_nation_chosen(me.id)
	await frames(3)
	preload("res://scripts/sim/naval_demo.gd").setup(sim, me)
	var ui: GameUI = main.ui
	ui.refresh()
	move(Vector2(800, 300))
	await frames(2)
	ui.fleet_bar._sig = "stale"
	ui.refresh_part("wars")
	check(String(ui.fleet_bar._sig) != "stale", "timed refresh rebuilds the fleet cards")
	main.queue_free(); await frames(3)

func _initialize() -> void:
	root.size = Vector2i(1600, 900)
	await play("HAN")
	await fleet_check()
	print("clicks %d fails %d" % [clicks, fails])
	quit(1 if fails > 0 else 0)
