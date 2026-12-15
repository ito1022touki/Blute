extends SceneTree
## Islands are reachable: every landmass has a sea lane, the Wa start with 항해술 and
## can march (by sea) from their capital to Okinawa (나하, 1768).
var fails := 0
func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	if not ok: fails += 1

func _initialize() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	main._on_start("res://data/scenarios/ancient.json")
	await process_frame
	var sim: Simulation = main.sim
	var wa := sim.nation_by_tag("WAA")
	main._on_nation_chosen(wa.id)
	await process_frame
	check(wa.techs.has("sailing"), "the Wa start with 항해술")
	check(sim.sea_links.has(1768), "Okinawa has a sea lane")
	var p: Array = sim.military.find_path(wa.id, wa.capital, 1768, 5000, false)
	check(not p.is_empty(), "an army can go from the Wa capital to Okinawa (%d steps)" % p.size())
	var han := sim.nation_by_tag("HAN")
	if han != null and not han.techs.has("sailing"):
		var q: Array = sim.military.find_path(han.id, han.capital, 1768, 5000, false)
		check(q.is_empty(), "without 항해술 there is no way over the sea")
	_done()

func _done() -> void:
	print("FAILURES: %d" % fails)
	quit(1 if fails > 0 else 0)
