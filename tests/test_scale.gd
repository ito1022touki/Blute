extends SceneTree
## The interface size setting is remembered, kept in a safe range, and the
## command console steps aside when the bottom bar would not fit.
var fails := 0
func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	if not ok: fails += 1

func _initialize() -> void:
	var before := DisplayPrefs.ui_scale()
	DisplayPrefs.set_ui_scale(1.1, self)
	check(absf(DisplayPrefs.ui_scale() - 1.1) < 0.001, "1.1 is remembered")
	check(absf(root.content_scale_factor - 1.1) < 0.001, "1.1 is applied")
	DisplayPrefs.set_ui_scale(3.0, self)
	check(DisplayPrefs.ui_scale() <= 1.5001, "too large is held at 1.5")
	DisplayPrefs.set_ui_scale(0.3, self)
	check(DisplayPrefs.ui_scale() >= 0.7999, "too small is held at 0.8")
	DisplayPrefs.set_ui_scale(0.0, self)
	check(DisplayPrefs.ui_scale() == 0.0, "0 means automatic")
	check(DisplayPrefs.effective_scale() >= 0.8 and DisplayPrefs.effective_scale() <= 1.5, "automatic lands in 80-150%")
	DisplayPrefs.set_ui_scale(before, self)
	root.content_scale_factor = 1.0
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	main._on_start("res://data/scenarios/ancient.json")
	await process_frame
	main._on_nation_chosen(main.sim.nation_by_tag("ROM").id)
	await process_frame
	var ui: GameUI = main.ui
	ui._fit_bottom()
	var w := root.get_visible_rect().size.x
	check(ui._console_frame.visible == (w >= 1590.0), "console shows only when it fits (width %d)" % int(w))
	print("FAILURES %d" % fails)
	quit(1 if fails > 0 else 0)
