extends SceneTree
## Land battles the grand-strategy way (1.1): attack against defense or
## breakthrough, parried blows hit 1 in 10 and the rest 4 in 10, a division out
## of order leaves on its own and one from behind takes its place.
##   godot --headless --path . -s res://tests/test_hoi_combat.gd

var failures := 0


func check(cond: bool, label: String) -> void:
	print(("PASS " if cond else "FAIL ") + label)
	if not cond:
		failures += 1


func _stage(sim: Simulation, me, foe, n_att: int, n_def: int, kind_a: String, kind_d: String) -> Dictionary:
	var target := 0
	var from := 0
	for fu in sim.military.land_units_of(foe.id):
		for q in sim.neighbors_of(int(fu["p"])):
			if sim.military.passable(me.id, q) and sim.military.enemy_units_at(me.id, q).is_empty() and sim.military.terrain_key(int(fu["p"])) == "plains":
				from = q
				target = int(fu["p"])
				break
		if from != 0:
			break
	if target == 0:
		return {}
	for u in sim.units:
		if int(u["p"]) in [target, from]:
			u["hp"] = 0.0
	sim.military._remove_dead()
	var mine := []
	var theirs := []
	for i in n_att:
		var u: Dictionary = sim.military.land_units_of(me.id)[i]
		u["t"] = int(sim.rules.unit_index[kind_a])
		u["p"] = from
		u["hp"] = 100.0
		u.erase("org")
		u["path"] = [target]
		mine.append(u)
	for i in n_def:
		var v: Dictionary = sim.military.land_units_of(foe.id)[i]
		v["t"] = int(sim.rules.unit_index[kind_d])
		v["p"] = target
		v["hp"] = 100.0
		v.erase("org")
		v["path"] = []
		v["dug"] = 0
		theirs.append(v)
	sim.military.mark_dirty()
	for u in mine:
		sim.campaign._attack(u, target)
	return {"f": sim.campaign.fight_at(target), "mine": mine, "theirs": theirs, "target": target}


func _run(sim: Simulation, f: Dictionary) -> int:
	for i in 200:
		if sim.campaign.fight_by_id(int(f["id"])).is_empty():
			return i
		sim.campaign._fight_day(f)
	return 999


func _init() -> void:
	# 1. the rule of the blow
	check(is_equal_approx(HoiCombat.hits(10.0, 10.0), 1.0), "10 blows all parried: 1 hit")
	check(is_equal_approx(HoiCombat.hits(10.0, 0.0), 4.0), "10 blows none parried: 4 hits")
	check(is_equal_approx(HoiCombat.hits(20.0, 10.0), 5.0), "20 blows, 10 parried: 1 + 4 hits")
	var sim := Simulation.new()
	check(sim.setup() == OK, "rules and map load")
	var spear: Dictionary = sim.rules.units[int(sim.rules.unit_index["spearman"])]
	var cav: Dictionary = sim.rules.units[int(sim.rules.unit_index["cavalry"])]
	var ss := HoiCombat.stats(spear, 100.0, "plains", 0.35, false)
	var cs := HoiCombat.stats(cav, 100.0, "plains", 0.35, true)
	check(float(ss["def"]) > float(ss["brk"]) * 2.0, "spearmen hold but do not break a line (방어 %.1f, 돌파 %.1f)" % [ss["def"], ss["brk"]])
	check(float(cs["brk"]) > float(ss["brk"]) * 2.0, "horsemen break lines (돌파 %.1f)" % cs["brk"])
	check(float(HoiCombat.stats(cav, 100.0, "marsh", 0.35, true)["att"]) < float(cs["att"]), "horses are weaker in the marsh")
	check(float(HoiCombat.stats(spear, 50.0, "plains", 0.35, false)["def"]) < float(ss["def"]), "a half-strength division parries less")

	# 2. an even fight lasts days, not hours or months
	check(sim.new_game("res://data/scenarios/ancient.json", "ROM", 4242) == OK, "ancient as Rome")
	var me := sim.player_nation()
	var foe := sim.nation_by_tag("CAR")
	sim.diplomacy.declare_war(me.id, foe.id)
	var st := _stage(sim, me, foe, 2, 2, "swordsman", "swordsman")
	check(not st.is_empty() and not (st["f"] as Dictionary).is_empty(), "a fight between swordsmen began")
	var f: Dictionary = st["f"]
	sim.campaign._fight_day(f)
	var hoi: Dictionary = f.get("hoi", {})
	check(not hoi.is_empty() and float(hoi["a_att"]) > 0.0 and float(hoi["d_def"]) > 0.0 and float(hoi["a_brk"]) > 0.0, "the day shows attack, defense and breakthrough (%s)" % str(hoi))
	var days := _run(sim, f) + 1
	check(days >= 4 and days <= 40, "an even fight takes %d days" % days)

	# 3. one beaten division leaves alone; the fight goes on
	var sim2 := Simulation.new()
	sim2.setup()
	sim2.new_game("res://data/scenarios/ancient.json", "ROM", 4242)
	var me2 := sim2.player_nation()
	var foe2 := sim2.nation_by_tag("CAR")
	sim2.diplomacy.declare_war(me2.id, foe2.id)
	var st2 := _stage(sim2, me2, foe2, 3, 3, "swordsman", "swordsman")
	var f2: Dictionary = st2["f"]
	var gone: Dictionary = st2["theirs"][0]
	gone["org"] = 0.0
	sim2.campaign._fight_day(f2)
	check(int(gone["p"]) != int(st2["target"]) or float(gone["hp"]) <= 0.0, "the defender out of order fell back on its own")
	check(not sim2.campaign.fight_by_id(int(f2["id"])).is_empty(), "the others fight on")
	var a_tired: Dictionary = st2["mine"][0]
	a_tired["org"] = 0.0
	sim2.campaign._fight_day(f2)
	check(not sim2.campaign.in_fight(a_tired) and (a_tired["path"] as Array).is_empty(), "the attacker out of order stopped and left the fight")

	# 4. reserves step in: a narrow ground, more men than room
	var sim3 := Simulation.new()
	sim3.setup()
	sim3.new_game("res://data/scenarios/ancient.json", "ROM", 4242)
	var me3 := sim3.player_nation()
	var foe3 := sim3.nation_by_tag("CAR")
	sim3.diplomacy.declare_war(me3.id, foe3.id)
	var st3 := _stage(sim3, me3, foe3, 9, 1, "swordsman", "spearman")
	var f3: Dictionary = st3["f"]
	sim3.campaign._fight_day(f3)
	var h3: Dictionary = f3.get("hoi", {})
	if not h3.is_empty():
		check(int(h3["a_line"]) <= 8 and int(h3["a_res"]) >= 1, "more men than the width: some wait behind (%d in line, %d waiting)" % [h3["a_line"], h3["a_res"]])
	else:
		check(sim3.campaign.fight_by_id(int(f3["id"])).is_empty(), "the lone spearman was swept away on the first day")

	# 5. many against few wins; the attack beyond the defense is what kills
	var sim4 := Simulation.new()
	sim4.setup()
	sim4.new_game("res://data/scenarios/ancient.json", "ROM", 4242)
	var me4 := sim4.player_nation()
	var foe4 := sim4.nation_by_tag("CAR")
	sim4.diplomacy.declare_war(me4.id, foe4.id)
	var st4 := _stage(sim4, me4, foe4, 5, 1, "swordsman", "levy")
	var f4: Dictionary = st4["f"]
	var d4 := _run(sim4, f4)
	var won := true
	for v in st4["theirs"]:
		if int(v["p"]) == int(st4["target"]) and float(v["hp"]) > 5.0:
			won = false
	check(won and d4 <= 10, "five swordsmen sweep a levy away in %d days" % d4)
	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)
