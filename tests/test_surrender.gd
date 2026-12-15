extends SceneTree
## HOI-style surrender: occupation raises surrender progress, the capital counts
## a lot, at 80% a nation always capitulates (AI vs AI, AI vs player), the player
## keeps playing after giving up, and a save keeps the progress.
##   godot --headless --path . -s res://tests/test_surrender.gd

var failures := 0


## How many of loser's provinces held by `by` would go to `by` once
## cut-off bits are tidied away (tidy_borders.gd): the land a capitulation hands over.
func handed(sim: Simulation, loser: int, by: int) -> int:
	var by_new := {}
	for pid in sim.provinces_of(loser):
		var c := sim.controller[pid]
		if c != loser and c != 0:
			if not by_new.has(c):
				by_new[c] = PackedInt32Array()
			by_new[c].append(pid)
	var t := TidyBorders.tidy(sim, by_new)
	return t[by].size() if t.has(by) else 0


func check(cond: bool, label: String) -> void:
	print(("PASS " if cond else "FAIL ") + label)
	if not cond:
		failures += 1


func occupy(sim: Simulation, pid: int, by: int) -> void:
	sim.controller[pid] = by
	sim.ctrl_ver += 1


## Occupies `victim`'s land, biggest first, until progress reaches `target`
## (not past it when `stop_below`). Returns the provinces taken.
func occupy_to(sim: Simulation, victim: int, by: int, target: float, stop_below: bool) -> Array:
	var provs := Array(sim.provinces_of(victim))
	provs.sort_custom(func(a, b): return sim.diplomacy.victory_points(a) > sim.diplomacy.victory_points(b))
	var taken := []
	for pid in provs:
		if sim.controller[pid] != victim:
			continue
		if sim.diplomacy.surrender_progress(victim) >= target:
			break
		occupy(sim, pid, by)
		if stop_below and sim.diplomacy.surrender_progress(victim) >= target:
			occupy(sim, pid, victim)
			continue
		taken.append(pid)
	return taken


func _init() -> void:
	var sim := Simulation.new()
	check(sim.setup() == OK, "rules and map load")
	check(sim.new_game("res://data/scenarios/ancient.json", "HAN", 4242) == OK, "ancient as Han")
	var me := sim.player_nation()
	var xio := sim.nation_by_tag("XIO")
	sim.truces.clear()
	check(sim.diplomacy.declare_war(me.id, xio.id), "Han declares war on the Xiongnu")
	check(sim.diplomacy.surrender_progress(xio.id) < 1.0, "no land lost: progress near 0 (%.1f)" % sim.diplomacy.surrender_progress(xio.id))
	# one ordinary province
	var plain := 0
	for pid in sim.provinces_of(xio.id):
		if pid != xio.capital:
			plain = pid
			break
	occupy(sim, plain, me.id)
	var p1 := sim.diplomacy.surrender_progress(xio.id)
	check(p1 > 0.0, "occupying one province raises progress (%.1f)" % p1)
	occupy(sim, plain, xio.id)
	# the capital weighs much more than any other province
	var cap_vp := sim.diplomacy.victory_points(xio.capital)
	var most := 0.0
	for pid in sim.provinces_of(xio.id):
		if pid != xio.capital:
			most = maxf(most, sim.diplomacy.victory_points(pid))
	check(cap_vp > most * 2.0, "capital worth a lot (%.1f vs best other %.1f)" % [cap_vp, most])
	occupy(sim, xio.capital, me.id)
	var pc := sim.diplomacy.surrender_progress(xio.id)
	check(pc > p1 * 2.0 and pc > 10.0, "taking the capital alone raises progress a lot (%.1f)" % pc)
	var bd: Dictionary = sim.diplomacy.surrender.breakdown(xio.id)
	check(bool(bd["capital"]), "breakdown knows the capital is taken")
	occupy(sim, xio.capital, xio.id)
	# just below 80: no capitulation
	occupy_to(sim, xio.id, me.id, 80.0, true)
	var below := sim.diplomacy.surrender_progress(xio.id)
	check(below < 80.0 and below > 40.0, "occupied up to just below 80 (%.1f)" % below)
	sim.diplomacy.monthly()
	check(sim.diplomacy.at_war_with(me.id, xio.id), "below 80: still at war")
	# past 80 (leave some free land so the realm survives)
	var my_before := me.province_count
	var taken := occupy_to(sim, xio.id, me.id, 80.0, false)
	var held := 0
	for pid in sim.provinces_of(xio.id):
		if sim.controller[pid] == me.id:
			held += 1
	check(sim.diplomacy.surrender_progress(xio.id) >= 80.0, "now at %.1f" % sim.diplomacy.surrender_progress(xio.id))
	check(held < xio.province_count, "some Xiongnu land is still free (%d of %d held)" % [held, xio.province_count])
	var gets := handed(sim, xio.id, me.id)
	check(gets > 0 and gets <= held, "we will get the held land that joins ours (%d of %d)" % [gets, held])
	sim.diplomacy.monthly()
	check(not sim.diplomacy.at_war_with(me.id, xio.id), "AI crossing 80 always capitulates: war over")
	check(me.province_count == my_before + gets, "we take the occupied land (%d -> %d)" % [my_before, me.province_count])
	check(xio.is_alive() and not xio.exiled, "the Xiongnu keep what is left")
	var xu := 0
	for u in sim.units:
		if int(u["n"]) == xio.id:
			xu += 1
	check(xu == 0, "their armies are interned")
	check(sim.nations.owner_of[xio.capital] == xio.id, "they have a new capital on their own land")
	check(not taken.is_empty(), "some provinces were taken")

	# AI vs AI
	var a := sim.nation_by_tag("MRY")
	var b := sim.nation_by_tag("SAT")
	check(sim.diplomacy.declare_war(a.id, b.id), "Maurya declares war on Satavahana")
	var a_before := a.province_count
	occupy_to(sim, b.id, a.id, 80.0, false)
	var bheld := 0
	for pid in sim.provinces_of(b.id):
		if sim.controller[pid] == a.id:
			bheld += 1
	bheld = handed(sim, b.id, a.id)
	sim.diplomacy.monthly()
	check(not sim.diplomacy.at_war_with(a.id, b.id), "AI vs AI: Satavahana capitulates at 80")
	check(a.province_count == a_before + bheld, "Maurya takes what it held (%d)" % bheld)

	# AI vs player: the player gives up and keeps playing
	var gjs := sim.nation_by_tag("GJS")
	check(sim.diplomacy.declare_war(gjs.id, me.id), "Gojoseon declares war on Han")
	occupy_to(sim, me.id, gjs.id, 80.0, false)
	var lost := 0
	for pid in sim.provinces_of(me.id):
		if sim.controller[pid] == gjs.id:
			lost += 1
	var mine_before := me.province_count
	lost = handed(sim, me.id, gjs.id)
	sim.diplomacy.monthly()
	check(not sim.diplomacy.at_war_with(me.id, gjs.id), "the player capitulates at 80 too")
	check(me.province_count == mine_before - lost and me.province_count > 0, "we lose the occupied land only (%d left)" % me.province_count)
	check(me.is_alive() and not me.exiled and sim.player == me.id, "the player keeps playing")
	sim.end_turn()
	while not sim.pending_events.is_empty():
		sim.politics.choose_event_option(0, 0)
	check(sim.player_nation() != null and sim.player_nation().is_alive(), "a turn later we are still here")

	# real time: crossing 80 gives up within a day, not at the next month
	sim.truces.clear()
	var ra := sim.nation_by_tag("ROM")
	var rb := sim.nation_by_tag("CAR")
	check(ra != null and rb != null and sim.diplomacy.declare_war(ra.id, rb.id), "Rome declares war on Carthage")
	occupy_to(sim, rb.id, ra.id, 80.0, false)
	check(sim.diplomacy.surrender_progress(rb.id) >= 80.0, "Carthage at %.1f" % sim.diplomacy.surrender_progress(rb.id))
	var d0 := sim.day
	sim.advance_day()
	check(not sim.diplomacy.at_war_with(ra.id, rb.id), "capitulates within a day of crossing 80 (day %d -> %d)" % [d0, sim.day])

	# save keeps progress
	var c := sim.nation_by_tag("NYU")
	sim.truces.clear()
	var ok := sim.diplomacy.declare_war(me.id, c.id)
	check(ok, "Han declares war on Nanyue")
	occupy_to(sim, c.id, me.id, 40.0, false)
	var before := sim.diplomacy.surrender_progress(c.id)
	var path := "user://test_surrender.json"
	check(sim.save_to(path) == OK, "save")
	var sim2 := Simulation.new()
	sim2.setup()
	check(sim2.load_from(path) == OK, "load")
	var after := sim2.diplomacy.surrender_progress(sim2.nation_by_tag("NYU").id)
	check(absf(after - before) < 0.01 and before >= 40.0, "a save keeps the progress (%.1f / %.1f)" % [before, after])
	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)
