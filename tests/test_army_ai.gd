extends SceneTree
## The computer's army sense (scripts/sim/army_ai.gd): armies sized to the
## threat, a narrow spearhead where the enemy is thin, offensives aimed at the
## capital, worn-out divisions resting behind the line, and easy difficulty
## keeping only the gentle parts.
var fails := 0
func ok(c: bool, what: String) -> void:
	if not c:
		fails += 1
		print("FAIL: ", what)
	else:
		print("ok: ", what)


func _init() -> void:
	# difficulty: easy turns the spearhead off, normal keeps it
	for lv in [0, 1]:
		var sim := Simulation.new()
		sim.setup()
		sim.new_game("res://data/scenarios/ancient.json", "MAC", 5)
		sim.apply_difficulty(sim.nation_by_tag("MAC").id, lv)
		ok(ArmyAI.easy(sim) == (lv == 0), "level %d: easy=%s" % [lv, str(ArmyAI.easy(sim))])
		ok(ArmyAI.smart(sim) == (lv != 0), "level %d: spearhead and reserves only above easy" % lv)

	var sim := Simulation.new()
	sim.setup()
	sim.realtime = true
	sim.new_game("res://data/scenarios/ancient.json", "", 3)
	var a := sim.nation_by_tag("HAN")
	var b := sim.nation_by_tag("XIO")
	ok(a != null and b != null, "nations exist")
	# (a) a weaker side at war wants more soldiers, a peaceful one does not
	var base := 10.0
	ok(is_equal_approx(ArmyAI.threat_target(sim, b, base), base), "at peace the army target is unchanged")
	sim.diplomacy.declare_war(a.id, b.id)
	sim.ai.no_peace = true
	var weak_side := b if sim.military.strength(b) < sim.military.strength(a) else a
	var strong_side := a if weak_side == b else b
	var tw := ArmyAI.threat_target(sim, weak_side, base)
	ok(tw > base and tw <= base * 1.6 + 0.001, "the weaker side at war raises its target (%.1f)" % tw)
	ok(ArmyAI.threat_target(sim, strong_side, base) >= base, "the stronger side never lowers it")

	# (b) the spearhead: the two thinnest line provinces, nearest the objective
	var line := [1, 2, 3, 4, 5]
	var threat := {1: 50.0, 2: 5.0, 3: 40.0, 4: 2.0, 5: 60.0}
	var f := ArmyAI.focus(line, threat, {}, sim, a.id, b.id, sim.fronts)
	ok(f.size() == 2 and f.has(2) and f.has(4), "spearhead on the two thinnest provinces: %s" % str(f.keys()))

	# (c) the enemy capital is worth the most
	if b.capital > 0:
		ok(ArmyAI.value_of(sim, b.capital, b.id) >= 4.0 * (float(sim.pop[b.capital]) + 1.0) - 0.01, "the capital counts four times its people")

	# (f) an attack over a river counts the crossing penalty
	ok(is_equal_approx(ArmyAI.river_factor([], 5), 1.0), "no attackers: no river factor")
	var wet := false
	for pa in range(1, sim.nations.owner_of.size()):
		if not Rivers.on_river(pa):
			continue
		for pb in sim.neighbors_of(pa):
			if Rivers.between(pa, pb):
				var fct := ArmyAI.river_factor([{"p": pa}, {"p": pb}], pb)
				ok(absf(fct - (1.0 - Rivers.ATTACK_PENALTY * 0.5)) < 0.001, "half the attackers cross a river: x%.2f" % fct)
				wet = true
				break
		if wet:
			break
	ok(wet, "a river edge exists to test")

	# a real war: armies form, aim, and fight without errors; worn divisions rest
	var aimed := false
	var rested := 0
	var p0 := {a.id: a.province_count, b.id: b.province_count}
	var t0 := Time.get_ticks_msec()
	for d in 240:
		sim.advance_day()
		for ar in sim.fronts.armies:
			if int(ar["arrow"]) > 0:
				aimed = true
		if d % 6 == 0:
			for u in sim.units:
				if (int(u["n"]) == a.id or int(u["n"]) == b.id) and ArmyAI.weak(sim, u) and not sim.campaign.in_fight(u):
					var near := false
					for q in sim.neighbors_of(int(u["p"])):
						if sim.diplomacy.at_war_with(int(u["n"]), sim.controller[q]):
							near = true
							break
					if not near:
						rested += 1
	var ms := Time.get_ticks_msec() - t0
	ok(aimed, "the computer's armies pick an objective")
	print("war 240 days: HAN %d->%d XIO %d->%d provinces, weak-rest unit checks %d, %d ms" % [p0[a.id], a.province_count, p0[b.id], b.province_count, rested, ms])
	ok(a.province_count + b.province_count > 0, "both still counted")
	print("FAILURES: ", fails)
	quit()
