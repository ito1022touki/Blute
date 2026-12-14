extends SceneTree
## Union by treaty: a small realm can join a small neighbour without a war, the land,
## men and gold move over, the other realm is gone for good, and a save keeps it.
##   godot --headless --path . -s res://tests/test_union.gd

var failures := 0


func check(cond: bool, label: String) -> void:
	print(("PASS " if cond else "FAIL ") + label)
	if not cond:
		failures += 1


func _init() -> void:
	var sim := Simulation.new()
	check(sim.setup() == OK, "rules and map load")
	check(sim.new_game("res://data/scenarios/ancient.json", "AET", 777) == OK, "ancient as Aetolia")
	var me := sim.player_nation()
	var other: NationRegistry.Nation = null
	for o in sim.neighbor_nations(me.id):
		if sim.diplomacy.is_small(sim.nation(o)):
			other = sim.nation(o)
			break
	check(other != null, "a small neighbour exists")
	if other == null:
		quit(1)
		return
	check(sim.diplomacy.union_refusal(me.id, other.id) != "", "no union at the start, relations are too cold")
	sim.diplomacy.change_relation(me.id, other.id, 200.0)
	me.gold = 5000.0
	check(sim.diplomacy.union_refusal(me.id, other.id) == "", "friendly and rich: the union can be proposed")
	var odds: Array = sim.diplomacy.union_odds(me.id, other.id)
	check(float(odds[0]) > 0.4 and not (odds[1] as Array).is_empty(), "odds with reasons (%s)" % str(odds))
	var before := me.province_count
	var theirs := other.province_count
	var signed := false
	for i in 30:
		me.modifiers = me.modifiers.filter(func(m): return m.get("id") != "union_cd")
		sim.diplomacy.change_relation(me.id, other.id, 200.0)
		if sim.diplomacy.propose_union(me.id, other.id):
			signed = true
			break
	check(signed, "they sign within a few tries")
	check(me.province_count == before + theirs, "their land is ours (%d -> %d)" % [before, me.province_count])
	check(not other.is_alive() and not other.exiled, "the other realm is gone, not in exile")
	check(me.gold < 5000.0, "the envoys cost gold")
	for i in 3:
		sim.end_turn()
		while not sim.pending_events.is_empty():
			sim.politics.choose_event_option(0, 0)
	check(not other.is_alive(), "it does not come back")
	var path := "user://test_union.json"
	check(sim.save_to(path) == OK, "save")
	var sim2 := Simulation.new()
	sim2.setup()
	check(sim2.load_from(path) == OK, "load")
	check(sim2.player_nation().province_count == me.province_count, "a save keeps the joined land")
	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)
