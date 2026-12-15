extends SceneTree
## Settling several provinces at once (SettleQueue): what can start starts and is paid
## for, what can't yet waits in line and starts later, a wrong pick is skipped, and
## the line survives a save and load.
##   godot --headless --path . -s res://tests/test_colonize.gd

var failures := 0


func check(cond: bool, label: String) -> void:
	print(("PASS " if cond else "FAIL ") + label)
	if not cond:
		failures += 1


func _owns_near(sim: Simulation, nid: int, pid: int) -> bool:
	for q in sim.neighbors_of(pid):
		if sim.nations.owner_of[q] == nid:
			return true
	return false


func _init() -> void:
	var sim := Simulation.new()
	sim.setup()
	sim.new_game("res://data/scenarios/ancient.json", "ROM", 777)
	# find a nation with two free provinces beside it and a third one step further out
	var me: NationRegistry.Nation = null
	var a1 := 0
	var a2 := 0
	var b := 0
	var foreign := 0
	for n in sim.alive_nations():
		var near := []
		for pid in range(1, sim.build_item.size()):
			if sim.nations.owner_of[pid] == 0 and sim.build_item[pid] == -1 and _owns_near(sim, n.id, pid) \
					and sim.map.get_province(pid).get("land", true) != false:
				near.append(pid)
		if near.size() < 2:
			continue
		for x in near:
			for q in sim.neighbors_of(x):
				if q != x and sim.nations.owner_of[q] == 0 and sim.build_item[q] == -1 and not near.has(q) \
						and not _owns_near(sim, n.id, q) and not (n.techs.has("sailing") and sim.sea_links.has(q)):
					b = q
					a1 = x
					break
			if b > 0:
				break
		if b > 0:
			me = n
			for x in near:
				if x != a1:
					a2 = x
					break
			break
	check(me != null, "found a nation with free land around it (%s)" % (me.name if me else "-"))
	if me == null:
		print("FAILURES: %d" % failures)
		quit(1)
		return
	sim.player = me.id
	for pid in range(1, sim.build_item.size()):
		if sim.nations.owner_of[pid] != 0 and sim.nations.owner_of[pid] != me.id:
			foreign = pid
			break
	sim.economy.settle_queue.clear()
	var c1 := sim.economy.settle_cost(a1)
	var c2 := sim.economy.settle_cost(a2)
	var cb := sim.economy.settle_cost(b)
	# money for exactly the first two
	me.gold = c1["gold"] + c2["gold"] + 0.5
	me.production = c1["production"] + c2["production"] + 0.5
	var g0 := me.gold
	var p0 := me.production
	var r := SettleQueue.start_many(sim, me, [a1, a2, foreign, b])
	check(r["started"] == [a1, a2], "the two beside our land start now: %s" % str(r["started"]))
	check(r["queued"] == [b], "the one further out waits in line: %s" % str(r["queued"]))
	check(r["skipped"].size() == 1 and int(r["skipped"][0][0]) == foreign, "land with an owner is skipped: %s" % str(r["skipped"]))
	check(absf(me.gold - (g0 - c1["gold"] - c2["gold"])) < 0.01, "gold charged for the two started only")
	check(absf(me.production - (p0 - c1["production"] - c2["production"])) < 0.01, "production charged for the two started only")
	check(sim.build_item[a1] == -2 and sim.build_item[a2] == -2 and sim.build_item[b] == -1, "two under way, the third not yet")
	check(SettleQueue.queued(sim, me.id) == [b], "the line holds the third")
	# picking the same land again does nothing twice
	var r2 := SettleQueue.start_many(sim, me, [a1, b])
	check(r2["started"].is_empty() and r2["queued"].is_empty() and SettleQueue.queued(sim, me.id) == [b], "no double start or double queue")
	# save and load keep the line
	var path := "user://test_colonize/s.json"
	DirAccess.make_dir_recursive_absolute("user://test_colonize")
	check(sim.save_to(path) == OK, "saved")
	sim.economy.settle_queue.clear()
	check(sim.load_from(path) == OK, "loaded")
	check(SettleQueue.queued(sim, me.id) == [b], "the line survives a save and load: %s" % str(sim.economy.settle_queue))
	me = sim.player_nation()
	# construction ticks (no AI turns, so nobody races us): once a1 is ours, b starts by itself
	var started_b := false
	var b_before_neighbour := false
	for i in 12:
		me.gold = maxf(me.gold, cb["gold"] + 50.0)
		me.production = maxf(me.production, cb["production"] + 20.0)
		var had_neighbour := _owns_near(sim, me.id, b)
		sim.economy._construction()
		if sim.build_item[b] == -2 and sim.build_by[b] == me.id:
			started_b = true
			b_before_neighbour = not had_neighbour and not _owns_near(sim, me.id, b)
			break
	check(sim.nations.owner_of[a1] == me.id, "the first settlement finished")
	check(started_b, "the waiting one started after its neighbour was settled")
	check(not b_before_neighbour, "and not before")
	check(SettleQueue.queued(sim, me.id).is_empty(), "the line is empty again")
	# a pick that is taken meanwhile is dropped from the line, not stuck
	sim.economy.settle_queue = [[me.id, foreign]]
	SettleQueue.pump(sim)
	check(sim.economy.settle_queue.is_empty(), "land taken by someone else leaves the line")
	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)
