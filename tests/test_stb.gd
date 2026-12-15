extends SceneTree
## Stabilization checks (0.7.2):
##  - the capital's name keeps off the army plate standing in it;
##  - a player's army left with nobody goes away (with its front), one waiting
##    for recruits stays;
##  - the map's place card hides while the mouse is over a window.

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


func clear_dialogs() -> void:
	var ui: GameUI = main.ui
	ui._clear(ui._dialog_layer)
	ui._moment_pick = {}
	if ui._moment_view != null and is_instance_valid(ui._moment_view):
		ui._moment_view.free()


func _initialize() -> void:
	root.size = Vector2i(1600, 900)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	main._on_start("res://data/scenarios/ancient.json")
	await process_frame
	var sim: Simulation = main.sim
	var me := sim.nation_by_tag("WAA")
	main._on_nation_chosen(me.id)
	await process_frame
	clear_dialogs()
	var ui: GameUI = main.ui
	if ui.guide != null and is_instance_valid(ui.guide):
		ui.guide.visible = false
	for i in 6:
		await process_frame

	# ---- 1. the capital's name and the army plate
	var cl = main.city_layer
	cl.queue_redraw()
	for i in 3:
		await process_frame
	var nr: Dictionary = cl.name_rects
	if nr.has(me.capital):
		var r: Rect2 = nr[me.capital]
		var hit := false
		for a in cl.army_rects:
			if (a as Rect2).intersects(r):
				hit = true
		check(not cl.army_rects.is_empty(), "an army stands at the capital (%d marks)" % cl.army_rects.size())
		check(not hit, "the capital's name keeps off the army plates")
	else:
		print("skip name layout (not drawn headless: %d names)" % nr.size())

	# ---- 2. empty armies go
	var land := []
	for u in sim.units:
		if int(u["n"]) == me.id and not sim.military.is_naval(u):
			land.append(int(u["id"]))
	check(land.size() >= 2, "two divisions to play with (%d)" % land.size())
	for a in sim.fronts.armies_of(me.id).duplicate():
		sim.fronts.disband_army(a)
	var a1 := sim.fronts.create(me.id, land.slice(0, 1))
	var a1id := int(a1["id"])
	var a2 := sim.fronts.create(me.id, land.slice(1, 2))
	sim.fronts.add_units(a2, land.slice(0, 1))
	check(sim.fronts.army(a1id).is_empty(), "the army whose last division moved away is gone")
	check(not sim.fronts.army(int(a2["id"])).is_empty(), "the army that got the men stays")
	# an army whose men all moved to a new army goes too
	var a3 := sim.fronts.create(me.id, land.slice(0, 2))
	check(sim.fronts.army(int(a2["id"])).is_empty(), "moving every division into a new army dissolves the old one")
	# one waiting for its recruits stays, until they are given up
	var a4 := sim.fronts.create(me.id, [])
	sim.recruit_queue.append({"n": me.id, "p": me.capital, "t": 0, "left": 30, "ar": int(a4["id"])})
	sim.fronts.add_units(a3, [])
	sim.fronts.tick_day()
	check(not sim.fronts.army(int(a4["id"])).is_empty(), "an empty army waiting for recruits is kept")
	sim.recruit_queue.pop_back()
	sim.fronts.tick_day()
	check(sim.fronts.army(int(a4["id"])).is_empty(), "with nobody left or coming, the daily check removes it")
	ui.army_bar._sig = ""
	ui.army_bar.refresh()
	await process_frame

	# ---- 4. the place card goes under the windows
	ui.hover_province(me.capital, 0.0)
	ui.hover_province(me.capital, 0.5)
	ui.hover_province(me.capital, 0.5)
	var tip = ui._hover_tip
	check(tip != null and is_instance_valid(tip) and tip.visible, "the place card shows")
	if tip != null and is_instance_valid(tip):
		check(tip.get_index() == 0, "the place card draws under every panel and dialog (index %d)" % tip.get_index())
		# the mouse over a panel: the card goes
		var lm: Control = ui._b_lm
		move(lm.get_global_rect().get_center())
		for i in 4:
			await process_frame
		check(main.get_viewport().gui_get_hovered_control() != null, "the mouse is over the menu")
		check(not tip.visible, "over a panel the place card hides")

	print("FAILS: %d" % fails)
	quit(1 if fails > 0 else 0)
