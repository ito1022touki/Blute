extends SceneTree
## A button that costs money lights up as soon as the money is there, not at
## the next panel rebuild (which in real time comes once a month, and never
## while the mouse rests on the panel). And it greys out again when the money
## is spent elsewhere.

var fails := 0
var main: Node


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	if not ok:
		fails += 1


func live_buttons(n: Node, out: Array) -> Array:
	for c in n.get_children():
		if c is Button and c.has_meta("live_why"):
			out.append(c)
		live_buttons(c, out)
	return out


func frames(k: int) -> void:
	for i in k:
		await process_frame
	if k >= 10:
		await create_timer(0.4).timeout     # the purse is looked at a few times a second
		await process_frame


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
	var ui: GameUI = main.ui
	ui._clear(ui._dialog_layer)
	if ui.guide != null and is_instance_valid(ui.guide):
		ui.guide.visible = false
	ui.autoplay = false          # paused: nothing rebuilds the panels on its own
	ui._prov_open = "짓기"

	# ---- buildings in the capital
	han.gold = 0.0
	han.production = 0.0     # production stands in for gold now: no money means neither
	han.manpower = 9999.0
	ui.selected_pid = han.capital
	ui.refresh()
	await frames(3)
	var poor := live_buttons(ui._prov_box, []).filter(func(b): return (b as Button).disabled and String(b.get_meta("live_why")).contains("금"))
	check(poor.size() > 0, "with no gold, some building is greyed for gold (%d)" % poor.size())
	var b: Button = poor[0] if poor.size() > 0 else null
	var tip0 := String(b.tooltip_text) if b != null else ""
	han.gold = 100000.0
	han.production = 9999.0
	await frames(20)                       # about a third of a second, no rebuild
	check(b != null and is_instance_valid(b) and b.is_inside_tree(), "the same button is still there (no rebuild)")
	check(b != null and not b.disabled, "it lights up once the gold is there")
	check(b != null and not String(b.tooltip_text).ends_with(String(tip0.get_slice("\n\n", tip0.get_slice_count("\n\n") - 1))), "its reason line is gone from the tooltip")
	han.gold = 0.0
	han.production = 0.0     # production stands in for gold now: no money means neither
	await frames(20)
	check(b != null and b.disabled, "it greys out again when the gold is gone")
	check(b != null and String(b.tooltip_text) == tip0, "and the tooltip says the same as before (%s)" % (String(b.tooltip_text).right(30).replace("\n", "/") if b != null else ""))

	# ---- settling an empty neighbour
	han.gold = 100000.0
	han.production = 9999.0
	var empty := -1
	for p in sim.provinces_of(han.id):
		for q in sim.neighbors_of(p):
			if sim.nations.owner_of[q] == 0 and sim.economy.can_settle(han, q) == "":
				empty = q
				break
		if empty >= 0:
			break
	if empty < 0:
		print("  (no empty land next to Han: settle part skipped)")
	else:
		han.gold = 0.0
		han.production = 0.0     # production stands in for gold now: no money means neither
		ui.selected_pid = empty
		ui.refresh()
		await frames(3)
		var st := live_buttons(ui._prov_box, []).filter(func(x): return String((x as Button).text).contains("개척"))
		check(st.size() == 1 and (st[0] as Button).disabled, "with no gold, settling is greyed")
		han.gold = 100000.0
		han.production = 9999.0
		await frames(20)
		check(st.size() == 1 and not (st[0] as Button).disabled, "settling lights up as soon as the gold is there")

	print("checks done, bad=%d" % fails)
	quit(1 if fails > 0 else 0)
