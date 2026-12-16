extends SceneTree
## Fronts that move with the war, and one border shared between armies (1.1).
##   godot --headless --path . -s res://tests/test_front_shift.gd

var failures := 0


func check(cond: bool, label: String) -> void:
	print(("PASS " if cond else "FAIL ") + label)
	if not cond:
		failures += 1


func _init() -> void:
	var sim := Simulation.new()
	check(sim.setup() == OK, "rules and map load")
	check(sim.new_game("res://data/scenarios/ancient.json", "HAN", 4242) == OK, "ancient as Han")
	var me := sim.player_nation()
	var fr := sim.fronts
	# the neighbour with the longest border
	var foe = null
	var most := 0
	for o in sim.alive_nations():
		if o.id == me.id:
			continue
		var n := 0
		for p in sim.provinces_of(me.id):
			for q in sim.neighbors_of(p):
				if sim.controller[q] == o.id:
					n += 1
					break
		if n > most:
			most = n
			foe = o
	sim.diplomacy.declare_war(me.id, foe.id)
	var whole: Array = fr.front_line(me.id, foe.id)
	check(whole.size() >= 6, "a long border with %s (%d)" % [foe.name, whole.size()])
	var land := sim.military.land_units_of(me.id)
	var ids := []
	for u in land:
		ids.append(int(u["id"]))
	check(ids.size() >= 6, "enough divisions (%d)" % ids.size())
	var third := ids.size() / 3
	var a1 := fr.create(me.id, ids.slice(0, third * 2))
	var a2 := fr.create(me.id, ids.slice(third * 2))
	fr.set_front(a1, foe.id)
	fr.set_front(a2, foe.id)
	var l1: Array = fr.army_line(a1)
	var l2: Array = fr.army_line(a2)
	var both := {}
	var overlap := 0
	for p in l1:
		both[p] = true
	for p in l2:
		if both.has(p):
			overlap += 1
		both[p] = true
	check(overlap == 0, "two armies on one enemy do not stand on each other")
	check(both.size() == whole.size(), "together they hold the whole border (%d+%d of %d)" % [l1.size(), l2.size(), whole.size()])
	check(l1.size() > l2.size(), "the bigger army holds the longer piece (%d vs %d)" % [l1.size(), l2.size()])
	# a painted stretch moves forward when the land across it is taken
	fr.set_segment(a2, foe.id, l2.slice(0, mini(2, l2.size())))
	var seg0: Array = fr.army_line(a2).duplicate()
	check(seg0.size() >= 1 and seg0.size() <= 2, "the painted stretch is the army's line (%d)" % seg0.size())
	check(fr.army_line(a1).size() == whole.size(), "the other army now holds the rest of the border alone")
	var took := -1
	for pr in fr.line_info(me.id, foe.id)["pairs"]:
		if int(pr[0]) in seg0:
			took = int(pr[1])
			break
	check(took > 0, "an enemy province across the stretch")
	# take it and everything of theirs next to the stretch
	for pr in fr.line_info(me.id, foe.id)["pairs"]:
		if int(pr[0]) in seg0:
			sim.controller[int(pr[1])] = me.id
	sim.day += 1
	var seg1: Array = fr.army_line(a2)
	var new_whole: Array = fr.front_line(me.id, foe.id)
	check(not seg1.is_empty() and seg1.size() < new_whole.size(), "after the advance the stretch is still a stretch, not the whole border (%d of %d)" % [seg1.size(), new_whole.size()])
	var moved := false
	for p in seg1:
		if sim.map.get_province(int(p)) != null and not (int(p) in seg0):
			moved = true
	check(moved, "and it moved onto the new border")
	for p in seg1:
		check(int(p) in new_whole, "%d is on today's border" % int(p))
	# how full the line is
	var fl := FrontShift.filled(sim, a1)
	check(int(fl[1]) == fr.army_line(a1).size() and int(fl[0]) <= int(fl[1]), "filled: %d of %d" % [fl[0], fl[1]])
	for d in 20:
		sim.day += 1
		fr._order(a1)
		for u in fr.units_in(a1):
			if not (u["path"] as Array).is_empty():
				u["p"] = int(u["path"][-1])
				u["path"] = []
		sim.military.mark_dirty()
	fl = FrontShift.filled(sim, a1)
	check(int(fl[0]) >= mini(int(fl[1]), fr.units_in(a1).size()) - 1, "the army fills its line (%d of %d)" % [fl[0], fl[1]])
	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)
