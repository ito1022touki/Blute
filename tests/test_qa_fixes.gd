extends SceneTree
## QA fixes: orders to an army that no longer exists do nothing (no script
## error), and Esc with nothing to cancel opens the game menu.

var fails := 0
var main: Node


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	if not ok:
		fails += 1


func esc() -> void:
	var e := InputEventKey.new()
	e.keycode = KEY_ESCAPE
	e.pressed = true
	main.get_viewport().push_input(e, true)
	var r := InputEventKey.new()
	r.keycode = KEY_ESCAPE
	r.pressed = false
	main.get_viewport().push_input(r, true)


func clear_screen() -> void:
	main.ui._clear(main.ui._dialog_layer)
	main.ui._moment_pick = {}
	if main.ui._moment_view != null and is_instance_valid(main.ui._moment_view):
		main.ui._moment_view.free()
	main.ui._moment_view = null


func _initialize() -> void:
	root.size = Vector2i(1600, 900)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	main._on_start("res://data/scenarios/ancient.json")
	await process_frame
	var sim: Simulation = main.sim
	var han := sim.nation_by_tag("HAN")
	var xio := sim.nation_by_tag("XIO")
	main._on_nation_chosen(han.id)
	await process_frame
	sim.diplomacy.declare_war(han.id, xio.id)
	var ids := []
	for u in sim.military.land_units_of(han.id):
		ids.append(int(u["id"]))
	var a := sim.fronts.create(han.id, ids)
	var aid := int(a["id"])
	sim.fronts.set_front(a, xio.id)
	main.ui.army_bar.sel = aid
	main.ui.army_bar._sig = ""
	main.ui.army_bar.refresh()
	check(not sim.fronts.army(aid).is_empty(), "army %d exists" % aid)

	# #10: the army goes away; its old buttons' orders must be harmless
	sim.fronts.disband_army(a)
	check(sim.fronts.army(aid).is_empty(), "army disbanded")
	for kind in ["go", "stop", "disband", "add", "front", "arrow", "fallback", "clear", "select", "tmpl:0"]:
		main._army_command(kind, aid)
	check(main.ui.army_bar.sel == 0, "army bar forgets the gone army")
	check(main._army_pick == "", "no map pick started for a gone army")
	check(sim.fronts.units_in({}).is_empty(), "units_in of nothing is empty")
	sim.fronts.launch({})
	sim.fronts.stop_attack({})
	sim.fronts.disband_army({})
	check(true, "launch / stop / disband of nothing pass quietly")

	# #8: Esc with nothing to cancel opens the game menu
	clear_screen()
	main.unit_layer.selected_ids.clear()
	main._click(0)
	if main.ui._nation_panel.visible:
		main.ui.toggle_ledger()
	await process_frame
	check(not main.ui.has_dialog(), "screen is clear before Esc")
	esc()
	await process_frame
	check(main.ui.has_dialog(), "Esc with nothing picked opens the game menu")
	# with a unit picked, Esc only cancels the pick
	clear_screen()
	await process_frame
	var u: Dictionary = sim.military.land_units_of(han.id)[0]
	main.unit_layer.selected_ids[int(u["id"])] = true
	esc()
	await process_frame
	check(not main.ui.has_dialog(), "Esc with a unit picked opens no menu")
	check(main.unit_layer.selected_ids.is_empty(), "Esc cleared the pick")
	# with the ledger open, Esc closes the ledger
	main.ui.toggle_ledger()
	await process_frame
	check(main.ui._nation_panel.visible, "ledger open")
	esc()
	await process_frame
	check(not main.ui._nation_panel.visible and not main.ui.has_dialog(), "Esc closes the ledger, no menu")

	# hovering a unit mark lights it; off the mark it goes dark again
	main.unit_layer.queue_redraw()
	await process_frame
	await process_frame
	var hs: Array = main.unit_layer.hits
	check(not hs.is_empty(), "unit marks recorded (%d)" % hs.size())
	if not hs.is_empty():
		var h: Array = hs[0]
		main.unit_layer.hover_at((h[0] as Rect2).get_center(), false)
		check(main.unit_layer._hover_key == int((main.unit_layer.hit_ids((h[0] as Rect2).get_center()) as Array)[0]), "hovered mark lit")
		main.unit_layer.hover_at((h[0] as Rect2).get_center(), true)
		check(main.unit_layer._hover_key == -1, "over a panel nothing is lit")

	# #6: the land card and the open ledger do not overlap (also at 125% and 150%)
	for sc in [1.0, 1.25, 1.5]:
		root.content_scale_factor = sc
		await process_frame
		clear_screen()
		main._click(sim.player_nation().capital)
		for page in ["나라", "목표", "정치"]:
			if main.ui._nation_panel.visible:
				main.ui.toggle_ledger()
			main.ui.open_drawer(page)
			for i in 3:
				await process_frame
			var ov: Rect2 = main.ui._nation_panel.get_global_rect().intersection(main.ui._prov_panel.get_global_rect())
			check(ov.size.x <= UiAudit.TOL * 2 or ov.size.y < 1.0, "ledger '%s' clear of the land card at %d%% (overlap %dpx)" % [page, int(sc * 100), int(ov.size.x)])
	root.content_scale_factor = 1.0

	print("FAILURES ", fails)
	quit(1 if fails > 0 else 0)
