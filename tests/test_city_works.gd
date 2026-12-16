extends SceneTree
## Building with production (CityWorks, 1.1): no money up front; the work is
## paid from production month by month, the first started first; a work with
## no production waits; gold buys the rest at once; a queue starts by itself;
## saves keep it all, and an old save loads with its works paid.
##   godot --headless --path . -s res://tests/test_city_works.gd
var fails := 0
func ok(c: bool, what: String) -> void:
	print(("ok   " if c else "FAIL ") + what)
	if not c: fails += 1

func _initialize() -> void:
	var sim := Simulation.new()
	sim.setup()
	sim.realtime = true
	sim.new_game("res://data/scenarios/ancient.json", "ROM", 5)
	var me := sim.player_nation()
	var pid := -1
	for p in sim.provinces_of(me.id):
		if sim.build_item[p] == -1 and sim.economy.can_build(me, p, "farm") == "" and sim.economy.can_build(me, p, "market") == "":
			pid = p
			break
	ok(pid > 0, "a province of Rome can take a farm")
	me.gold = 0.0
	me.production = 0.0
	ok(sim.economy.can_build(me, pid, "farm") == "", "with no money at all a farm can still be started")
	var farm := sim.rules.building("farm")
	var work := CityWorks.work_of(farm)
	ok(sim.economy.build(me, pid, "farm"), "started")
	ok(me.gold == 0.0 and me.production == 0.0, "nothing paid up front")
	ok(is_equal_approx(sim.build_owed[pid], work), "the whole work owed (%d)" % int(work))
	var left0 := sim.build_left[pid]
	sim.economy._construction()
	ok(sim.build_left[pid] == left0 and CityWorks.stalled(sim, pid), "no production: the work waits (%d months left)" % sim.build_left[pid])
	me.production = 1000.0
	var due := CityWorks.month_due(sim, pid)
	sim.economy._construction()
	ok(sim.build_left[pid] == left0 - 1 and is_equal_approx(me.production, 1000.0 - due), "a month paid (%.1f) and the timer moved" % due)
	# the queue
	ok(CityWorks.can_queue(sim, me, pid, "market") == "", "a market can wait in the queue")
	ok(CityWorks.enqueue(sim, me, pid, "market"), "queued")
	ok(not CityWorks.enqueue(sim, me, pid, "market"), "not twice")
	# save and load in the middle
	sim.save_to("user://cw_a.json")
	var sim2 := Simulation.new()
	sim2.setup()
	sim2.load_from("user://cw_a.json")
	ok(is_equal_approx(sim2.build_owed[pid], sim.build_owed[pid]) and CityWorks.queue_of(sim2, pid).size() == 1, "a save keeps what is owed and the queue")
	# buy the rest
	me.gold = 500.0
	var cost := CityWorks.buy_cost(sim, pid)
	ok(cost > 0 and CityWorks.can_buy(sim, me, pid) == "", "buying costs %d gold" % cost)
	ok(CityWorks.buy(sim, me, pid), "bought")
	ok(sim.has_building(pid, "farm"), "the farm stands at once")
	ok(is_equal_approx(me.gold, 500.0 - cost), "gold paid")
	var mi := int(sim.rules.building_index["market"])
	ok(sim.build_item[pid] == mi and CityWorks.queue_of(sim, pid).is_empty(), "the queued market started by itself")
	# an old save: nothing owed
	var d2 := sim.to_dict()
	d2.erase("works")
	var fh := FileAccess.open("user://cw_b.json", FileAccess.WRITE)
	fh.store_string(JSON.stringify(d2))
	fh.close()
	var sim3 := Simulation.new()
	sim3.setup()
	sim3.load_from("user://cw_b.json")
	ok(sim3.build_owed[pid] == 0.0 and sim3.build_item[pid] == mi, "an old save loads with its works paid")
	var l3 := sim3.build_left[pid]
	sim3.player_nation().production = 0.0
	sim3.economy._construction()
	ok(sim3.build_left[pid] == l3 - 1, "and they go on without production")
	# AI realms build and use their production in a run
	var sim4 := Simulation.new()
	sim4.setup()
	sim4.realtime = true
	sim4.new_game("res://data/scenarios/ancient.json", "", 7)
	var b0 := 0
	for p in range(1, sim4.buildings.size()):
		b0 += String.num_int64(sim4.buildings[p], 2).count("1")
	for dd in 360 * 10:
		sim4.advance_day()
	var b1 := 0
	for p in range(1, sim4.buildings.size()):
		b1 += String.num_int64(sim4.buildings[p], 2).count("1")
	var wa := sim4.nation_by_tag("WAA")
	print("  buildings %d -> %d in 10 years" % [b0, b1])
	ok(b1 - b0 >= 150, "the world built at least 150 buildings in 10 years (%d)" % (b1 - b0))
	ok(wa.production < 100.0, "왜 spends its production instead of sitting on it (%.0f)" % wa.production)
	print("FAILURES: %d" % fails)
	quit(1 if fails > 0 else 0)
