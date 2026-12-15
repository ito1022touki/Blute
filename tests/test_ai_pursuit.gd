extends SceneTree
## The attacking AI follows a beaten army: a fresh unit next to an enemy army
## that fell back (routing, no order left) leaves its siege to finish it, a
## worn unit keeps the siege, and nobody chases an army that has rested.
##   godot --headless --path . -s res://tests/test_ai_pursuit.gd

var failures := 0


func check(cond: bool, label: String) -> void:
	print(("PASS " if cond else "FAIL ") + label)
	if not cond:
		failures += 1


func _init() -> void:
	var sim := Simulation.new()
	sim.setup()
	sim.new_game("res://data/scenarios/ancient.json", "GJS", 4242)
	sim.realtime = true
	var me := sim.nation_by_tag("ROM")
	var foe := sim.nation_by_tag("CAR")
	sim.diplomacy.declare_war(me.id, foe.id)
	# a foe province we sit in (taken over, under siege) and a neighbour of its
	# that the foe still holds, far from both capitals
	var at := 0
	var to := 0
	for pid in sim.provinces_of(foe.id):
		if pid == foe.capital:
			continue
		for q in sim.neighbors_of(pid):
			if q != foe.capital and sim.nations.owner_of[q] == foe.id and sim.military.step_targets(me.id, pid).has(q):
				at = pid
				to = q
				break
		if at != 0:
			break
	check(at != 0, "found two foe provinces side by side")
	for v in sim.units:
		if int(v["n"]) == foe.id and int(v["p"]) in [at, to]:
			v["p"] = foe.capital
	var mine := sim.military.land_units_of(me.id).slice(0, 3)
	for u in mine:
		u["p"] = at
		u["path"] = []
		u["hp"] = 100.0
		u["org"] = sim.campaign.max_org(u)
	var theirs: Dictionary = sim.military.land_units_of(foe.id)[0]
	theirs["p"] = to
	theirs["hp"] = 60.0
	theirs["org"] = 0.0
	theirs["rt"] = 12
	sim.military.mark_dirty()

	check(sim.ai._pursuit(me.id, [foe.id]) == [to], "the beaten army next to ours is a target to chase")
	sim.ai._move_group(me, mine, "ai")
	var chasing := 0
	for u in mine:
		if (u["path"] as Array) == [to]:
			chasing += 1
	check(chasing == 3, "fresh units leave the siege to finish it (%d of 3)" % chasing)

	# a worn unit stays on its siege
	for u in mine:
		u["path"] = []
	mine[0]["hp"] = 40.0
	sim.ai._move_group(me, mine, "ai")
	check((mine[0]["path"] as Array) != [to], "a worn unit does not chase")

	# once the enemy has rested, it is an ordinary army again
	for u in mine:
		u["path"] = []
		u["hp"] = 100.0
	theirs["rt"] = 0
	theirs["org"] = sim.campaign.max_org(theirs)
	check(sim.ai._pursuit(me.id, [foe.id]).is_empty(), "a rested army is not chased")

	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)
