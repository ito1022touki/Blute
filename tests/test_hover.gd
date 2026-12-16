extends SceneTree
## Hover details must hold still while time runs at full speed: the map's
## place card, the top bar's tooltips, a skill-tree node's tooltip and an
## army card's tooltip each stay the same, shown, for a few seconds of play.
## The panels rebuilt on a timer must not free the control under the mouse.

var fails := 0
var main: Node


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	if not ok:
		fails += 1


func move(at: Vector2) -> void:
	var e := InputEventMouseMotion.new()
	e.position = at
	e.global_position = at
	main.get_viewport().warp_mouse(at)
	main.get_viewport().push_input(e, true)


## The tooltip window Godot shows, if one is up.
func tip_window() -> Window:
	return _find_tip(root)


func _find_tip(n: Node) -> Window:
	for c in n.get_children(true):
		if c is PopupPanel and (c as Window).visible:
			return c
		var w := _find_tip(c)
		if w != null:
			return w
	return null


## Runs the game for about `secs` seconds, calling `probe` each frame;
## returns how many frames ran.
func run_for(secs: float, probe: Callable) -> int:
	var t0 := Time.get_ticks_msec()
	var n := 0
	while Time.get_ticks_msec() - t0 < int(secs * 1000.0):
		main.ui.autoplay = true      # an event card may stop the clock: keep it running
		if main.ui.has_dialog() or main.ui.moment_showing():
			clear_dialogs()
		await process_frame
		probe.call()
		n += 1
	return n


func clear_dialogs() -> void:
	var ui: GameUI = main.ui
	ui._clear(ui._dialog_layer)
	ui._moment_pick = {}
	if ui._moment_view != null and is_instance_valid(ui._moment_view):
		ui._moment_view.free()
	ui._moment_view = null


func center_of(c: Control) -> Vector2:
	return c.get_global_rect().get_center()


## Hover a control with a tooltip and watch its tip for 3 s of full-speed play.
func watch_tip(c: Control, what: String) -> void:
	var at := center_of(c)
	move(at + Vector2(1, 0))
	await run_for(0.2, func(): pass)
	move(at)
	var day0: int = main.sim.day
	var st := {"tip": null, "shown": false, "drops": 0, "swaps": 0, "freed": false, "hover_lost": 0}
	var wr: WeakRef = weakref(c)
	await run_for(3.2, func():
		var cc = wr.get_ref()
		if cc == null or not (cc as Control).is_inside_tree():
			st["freed"] = true
		else:
			var hc: Control = main.get_viewport().gui_get_hovered_control()
			if hc != cc and (hc == null or not (cc as Control).is_ancestor_of(hc)):
				st["hover_lost"] += 1
		var w := tip_window()
		if w != null:
			if st["tip"] != null and st["tip"] != w:
				st["swaps"] += 1
			st["tip"] = w
			st["shown"] = true
		elif st["shown"]:
			st["drops"] += 1)
	print("  %s: days run %d, shown %s, drops %d, swaps %d, hover lost %d frames" % [what, main.sim.day - day0, st["shown"], st["drops"], st["swaps"], st["hover_lost"]])
	check(main.sim.day - day0 >= 20, "%s: time ran at full speed while hovered (%d days)" % [what, main.sim.day - day0])
	check(not st["freed"], "%s: the hovered control was not rebuilt away" % what)
	check(st["shown"], "%s: its tooltip came up" % what)
	check(st["drops"] == 0 and st["swaps"] == 0, "%s: the tooltip stayed up, one window, no blinking" % what)
	move(Vector2(5, 450))
	await run_for(0.2, func(): pass)


func _initialize() -> void:
	root.size = Vector2i(1600, 900)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	main._on_start("res://data/scenarios/ancient.json")
	await process_frame
	var sim: Simulation = main.sim
	var han := sim.nation_by_tag("HAN")
	main._on_nation_chosen(han.id)
	await process_frame
	for k in 5:
		main._rt_day()
	var ui: GameUI = main.ui
	clear_dialogs()
	if ui.guide != null and is_instance_valid(ui.guide):
		ui.guide.visible = false
	ui.rt_speed = 5
	ui.autoplay = true
	ui._sync_clock()
	await run_for(0.5, func(): pass)

	# ---- a place on the map: the hover card
	var pid := 0
	var at := Vector2.ZERO
	var best := INF
	# the province under the middle of the screen, away from the panels
	for dy in [0, 40, -40, 80, -80, 120]:
		for dx in [0, 60, -60, 120, -120, 200]:
			var s := Vector2(800 + dx, 450 + dy)
			move(s)
			await process_frame
			if main.get_viewport().gui_get_hovered_control() == null:
				var w: Vector2 = main.get_viewport().get_canvas_transform().affine_inverse() * s
				var h: int = main.map_view.province_at_world(w)
				if h > 0 and absf(s.x - 800.0) < best:
					best = absf(s.x - 800.0) + absf(s.y - 450.0)
					pid = h
					at = s
		if pid > 0:
			break
	check(pid > 0, "a land province under the cursor (%d)" % pid)
	move(at)
	var hs := {"card": null, "shown": false, "drops": 0, "swaps": 0, "rebuilds": 0, "key": ""}
	var day0 := sim.day
	await run_for(3.2, func():
		var c = ui._hover_tip
		if c != null and is_instance_valid(c) and c.visible:
			if hs["card"] != null and hs["card"] != c:
				hs["swaps"] += 1
			hs["card"] = c
			hs["shown"] = true
		elif hs["shown"]:
			hs["drops"] += 1)
	print("  map card: days run %d, drops %d, swaps %d" % [sim.day - day0, hs["drops"], hs["swaps"]])
	check(sim.day - day0 >= 20, "map: time ran at full speed (%d days)" % (sim.day - day0))
	check(hs["shown"], "map: the place card came up")
	check(hs["drops"] == 0 and hs["swaps"] == 0, "map: the place card stayed up, one card, no blinking")
	if hs["card"] != null:
		check((hs["card"] as Control).mouse_filter == Control.MOUSE_FILTER_IGNORE, "map: the card lets the mouse through")
		var r: Rect2 = (hs["card"] as Control).get_global_rect()
		check(not r.has_point(at), "map: the card sits beside the cursor, not under it")
	move(Vector2(5, 450))
	await run_for(0.2, func(): pass)

	# ---- the top bar: a figure with a tooltip
	var top_c: Control = null
	for c in ui._top_stats.find_children("*", "Control", true, false):
		if (c as Control).tooltip_text != "" and (c as Control).mouse_filter != Control.MOUSE_FILTER_IGNORE:
			top_c = c
			break
	check(top_c != null, "top bar: a figure with a tooltip")
	if top_c != null:
		await watch_tip(top_c, "top bar")

	# ---- an army card in the army bar
	var ab = ui.army_bar
	var card: Control = null
	if ab != null and is_instance_valid(ab) and ab.visible:
		for c in ab._cards.find_children("*", "Control", true, false):
			if (c as Control).tooltip_text != "" and (c as Control).is_visible_in_tree() and (c as Control).mouse_filter != Control.MOUSE_FILTER_IGNORE:
				card = c
				break
	if card != null:
		await watch_tip(card, "army card")
	else:
		print("  (no army card with a tooltip shown: skipped)")

	# ---- a skill-tree node
	ui.open_tree("research")
	await run_for(0.4, func(): pass)
	print("  autoplay after opening the tree: %s, dialog %s" % [ui.autoplay, ui.has_dialog()])
	ui.autoplay = true
	var tree = ui._tree
	check(tree != null and is_instance_valid(tree), "skill tree open")
	if tree != null and is_instance_valid(tree):
		var it: Dictionary = tree._items[0]
		var sp: Vector2 = (it["rect"] as Rect2).get_center() * tree._zoom + tree._pan + tree.get_global_rect().position
		move(sp)
		await run_for(0.2, func(): pass)
		var st := {"tip": null, "shown": false, "drops": 0, "swaps": 0}
		day0 = sim.day
		var k := 0
		await run_for(3.2, func():
			k += 1
			if k % 7 == 0:
				move(sp + Vector2(k % 3, 0))    # a hand never holds quite still
			var w := tip_window()
			if w != null:
				if st["tip"] != null and st["tip"] != w:
					st["swaps"] += 1
				st["tip"] = w
				st["shown"] = true
			elif st["shown"]:
				st["drops"] += 1)
		print("  skill tree: days run %d, drops %d, swaps %d" % [sim.day - day0, st["drops"], st["swaps"]])
		check(sim.day - day0 >= 20, "skill tree: time ran on under the page (%d days)" % (sim.day - day0))
		check(st["shown"], "skill tree: the node's tooltip came up")
		check(st["drops"] == 0 and st["swaps"] == 0, "skill tree: the tooltip stayed up while the mouse wobbled")
		tree.close()

	# ---- the timer-driven rebuild skips a panel under the mouse
	await run_for(0.3, func(): pass)
	ui.autoplay = false
	clear_dialogs()
	await process_frame
	# found after the dialogs close: a rebuild in between frees the old figure
	if top_c == null or not is_instance_valid(top_c):
		top_c = null
		for c in ui._top_stats.find_children("*", "Control", true, false):
			if (c as Control).tooltip_text != "" and (c as Control).mouse_filter != Control.MOUSE_FILTER_IGNORE:
				top_c = c
				break
	if top_c != null:
		move(center_of(top_c))
		await process_frame
		await process_frame
		var hc: Control = main.get_viewport().gui_get_hovered_control()
		print("  hovered: %s (figure %s)" % [hc, top_c])
		check(hc != null and ui._top_stats.is_ancestor_of(hc), "the mouse rests on the top bar")
		ui.refresh_part("top")
		check(is_instance_valid(top_c) and top_c.is_inside_tree(), "refresh_part('top') keeps the hovered figure")
		move(Vector2(5, 450))
		await process_frame
		ui.refresh_part("top")
		await process_frame
		check(not is_instance_valid(top_c) or not top_c.is_inside_tree(), "with the mouse away the top bar is rebuilt as before")

	# ---- a notice token: new notices arriving must not rebuild or push it
	ui.autoplay = false
	clear_dialogs()
	for i in 2:
		ui._add_notice({"tag": "battle", "kind": "war", "year": "기원전", "text": "시험 알림 %d" % i, "pid": -1})
	await process_frame
	var tok: Control = null
	for c in ui._notice_col.get_children():
		if (c as Control).is_visible_in_tree():
			tok = c
	check(tok != null, "notices: a token is shown")
	if tok != null:
		var tat := center_of(tok)
		move(tat)
		await process_frame
		await process_frame
		# the column may have been rebuilt before the mouse got there: the token now under it
		var hc: Control = main.get_viewport().gui_get_hovered_control()
		tok = null
		for c in ui._notice_col.get_children():
			if hc != null and (c == hc or (c as Node).is_ancestor_of(hc)):
				tok = c
		check(tok != null, "notices: the mouse rests on a token")
	if tok != null:
		var tat := center_of(tok)
		var r0 := tok.get_global_rect()
		var tag_i := 0
		for i in 6:
			ui._add_notice({"tag": "capture", "kind": "war%d" % i, "year": "기원전", "text": "새 알림 %d" % i, "pid": -1})
			ui.refresh_part("wars")
			move(tat + Vector2(i % 3, 0))
			await process_frame
			tag_i += 1
		check(is_instance_valid(tok) and tok.is_inside_tree(), "notices: the hovered token was not rebuilt by new notices")
		check(is_instance_valid(tok) and tok.get_global_rect().position.distance_to(r0.position) < 2.0, "notices: the hovered token did not move")
		move(Vector2(5, 450))
		await process_frame
		ui.refresh_part("wars")
		for h in ui.held_parts():
			ui.refresh_part(h)
		await process_frame
		check(ui._notice_col.get_child_count() >= 3, "notices: caught up once the mouse left (%d tokens)" % ui._notice_col.get_child_count())

	# ---- the view glides (an event scene) under a resting mouse: the card hides, no flicking
	if pid > 0:
		ui.autoplay = false
		clear_dialogs()
		move(at)
		await run_for(0.8, func(): pass)
		var cam: Camera2D = main.camera
		var shown_while := 0
		for i in 20:
			cam.position += Vector2(6, 3)
			await process_frame
			if i > 0 and ui._hover_tip != null and is_instance_valid(ui._hover_tip) and ui._hover_tip.visible:
				shown_while += 1
		check(shown_while == 0, "map: the place card stays hidden while the view glides (%d frames shown)" % shown_while)
		# the rule itself (headless has no real cursor over the moving map)
		main._card_pid(pid)
		check(main._card_pid(pid) == pid, "map: a resting view keeps the card's place")
		cam.position += Vector2(4, 0)
		check(main._card_pid(pid) == 0, "map: a gliding view hides the card")
		await run_for(0.8, func(): pass)
		check(ui._hover_tip != null and is_instance_valid(ui._hover_tip) and ui._hover_tip.visible, "map: the card comes back once the view rests")
		move(Vector2(5, 450))
		await process_frame

	print("FAILURES: %d" % fails)
	quit(1 if fails > 0 else 0)
