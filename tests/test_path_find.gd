extends SceneTree
## Path finding: on 600 random marches by land and by sea, the faster search
## gives exactly the paths of the old one (kept here to compare), and is faster.
##   godot --headless --path . -s res://tests/test_path_find.gd

var failures := 0


func check(cond: bool, label: String) -> void:
	print(("PASS " if cond else "FAIL ") + label)
	if not cond:
		failures += 1


func old_path(m, nid: int, from: int, target: int, max_nodes := 2500, naval := false) -> Array:
	if from == target or not m.passable(nid, target):
		return []
	var dist := {from: 0.0}
	var prev := {}
	var open := [[0.0, from]]
	var visited := 0
	while not open.is_empty():
		var bi := 0
		for i in open.size():
			if open[i][0] < open[bi][0]:
				bi = i
		var cur: Array = open[bi]
		open.remove_at(bi)
		var p := int(cur[1])
		if p == target:
			break
		visited += 1
		if visited > max_nodes:
			return []
		for q in m.step_targets(nid, p, naval):
			if not m.passable(nid, q):
				continue
			var c: float = 1.0 if naval else m.move_cost(nid, p, q)
			if c >= 99.0:
				c = 4.0
			var nd: float = cur[0] + c
			if nd < float(dist.get(q, INF)):
				dist[q] = nd
				prev[q] = p
				open.append([nd, q])
	if not prev.has(target):
		return []
	var path := []
	var at := target
	while at != from:
		path.push_front(at)
		at = int(prev[at])
	return path

func pcost(m, sim, nid: int, from: int, path: Array, naval: bool) -> float:
	var c := 0.0
	var at := from
	for q in path:
		if naval:
			c += 1.0
		else:
			var mc: float = m.move_cost(nid, at, int(q))
			c += 4.0 if mc >= 99.0 else mc
		at = int(q)
	return c

func _init() -> void:
	var sim := Simulation.new()
	sim.setup()
	sim.new_game("res://data/scenarios/ancient.json", "ROM", 4242)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var same := 0
	var eqcost := 0
	var newfound := 0
	var diff := 0
	var t_old := 0
	var t_new := 0
	var nations := sim.alive_nations()
	for i in 600:
		var n = nations[rng.randi() % nations.size()]
		var provs: Array = Array(sim.provinces_of(n.id))
		if provs.is_empty():
			continue
		var a: int = provs[rng.randi() % provs.size()]
		var b: int = rng.randi_range(1, sim.map.max_id)
		var naval := i % 10 == 0
		var mx := 1500 if i % 2 == 0 else 300
		var t0 := Time.get_ticks_usec()
		var po := old_path(sim.military, n.id, a, b, mx, naval)
		var t1 := Time.get_ticks_usec()
		var pn := sim.military.find_path(n.id, a, b, mx, naval)
		var t2 := Time.get_ticks_usec()
		t_old += t1 - t0
		t_new += t2 - t1
		if po == pn:
			same += 1
		elif not po.is_empty() and not pn.is_empty() and absf(pcost(sim.military, sim, n.id, a, po, naval) - pcost(sim.military, sim, n.id, a, pn, naval)) < 0.001:
			eqcost += 1
		elif po.is_empty() and not pn.is_empty():
			newfound += 1
		else:
			diff += 1
			if diff <= 5:
				print("DIFF ", a, "->", b, " old ", po.size(), " ", pcost(sim.military, sim, n.id, a, po, naval), " new ", pn.size(), " ", pcost(sim.military, sim, n.id, a, pn, naval), " naval=", naval, " max=", mx)
	print("CMP same=%d same_cost=%d found_now=%d diff=%d old %.0f ms new %.0f ms" % [same, eqcost, newfound, diff, t_old / 1000.0, t_new / 1000.0])
	check(same == 600, "every path is exactly the old one (%d of 600)" % same)
	check(t_new <= t_old, "not slower (%.0f ms against %.0f ms)" % [t_new / 1000.0, t_old / 1000.0])
	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)
