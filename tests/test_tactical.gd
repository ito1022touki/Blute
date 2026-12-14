extends SceneTree
## Battles the player commands: a battle the player is in waits for them, the
## tactical field plays it out, and the result lands back in the world.
##   godot --headless --path . -s res://tests/test_tactical.gd

var failures := 0


func check(cond: bool, label: String) -> void:
	print(("PASS " if cond else "FAIL ") + label)
	if not cond:
		failures += 1


func _stage(sim: Simulation, foe_id: int) -> bool:
	var me := sim.player_nation()
	var foe_units := sim.military.land_units_of(foe_id)
	var mine := sim.military.land_units_of(me.id)
	if foe_units.is_empty() or mine.is_empty():
		return false
	var target := 0
	var from := 0
	for fu in foe_units:
		for q in sim.neighbors_of(int(fu["p"])):
			if sim.military.passable(me.id, q) and sim.military.enemy_units_at(me.id, q).is_empty():
				from = q
				target = int(fu["p"])
				break
		if from != 0:
			break
	if from == 0:
		return false
	var group := []
	for u in mine.slice(0, 5):
		u["p"] = from
		u["path"] = [target]
		u["mv"] = 2.0
		group.append(u)
	sim.military.mark_dirty()
	sim.military.interactive = true
	return sim.military._defer_battle(group, target, sim.military.enemy_units_at(me.id, target))


func _init() -> void:
	var sim := Simulation.new()
	check(sim.setup() == OK, "rules and map load")
	check(sim.new_game("res://data/scenarios/ancient.json", "ROM", 777) == OK, "ancient as Rome")
	var me := sim.player_nation()
	var foe := sim.nation_by_tag("CAR")
	check(me != null and foe != null, "Rome and Carthage exist")
	sim.diplomacy.declare_war(me.id, foe.id)

	# 1. commanded battle
	check(_stage(sim, foe.id), "a player battle waits instead of resolving")
	check(sim.military.pending.size() == 1, "one battle pending")
	var pb: Dictionary = sim.military.pending[0]
	var sides: Array = sim.military.pending_sides(pb)
	var str_before := 0.0
	for u in sides[0] + sides[1]:
		str_before += float(u["hp"])
	var tb: TacticalBattle = sim.military.start_tactical(pb)
	check(tb != null, "tactical battle starts")
	var rounds := 0
	while tb.phase != "done" and rounds < 20:
		tb.step()
		rounds += 1
	for l in tb.log_lines:
		print("   log %d: %s" % [int(l["round"]), l["text"]])
	check(tb.phase == "done", "battle ends within the round limit (%d steps)" % rounds)
	sim.military.finish_tactical(pb, tb)
	check(sim.military.pending.is_empty(), "pending cleared after the battle")
	var str_after := 0.0
	for u in sim.units:
		if u.get("pb", false):
			check(false, "no unit keeps the waiting flag")
			break
	for u in sides[0] + sides[1]:
		str_after += maxf(0.0, float(u["hp"]))
	check(str_after < str_before, "the battle cost men (%.0f to %.0f)" % [str_before, str_after])

	# 2. a battle left waiting is settled at the end of the turn
	if _stage(sim, foe.id):
		check(sim.military.pending.size() == 1, "second battle pending")
		sim.military.interactive = false
		sim.end_turn()
		check(sim.military.pending.is_empty(), "end of turn settles a waiting battle")
	else:
		print("SKIP second battle: no place to stage it")

	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)
