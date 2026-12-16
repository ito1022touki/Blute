extends SceneTree
## Each people's own ability, building and units (1.1).
##   godot --headless --path . -s res://tests/test_people_traits.gd

var failures := 0


func check(cond: bool, label: String) -> void:
	print(("PASS " if cond else "FAIL ") + label)
	if not cond:
		failures += 1


func _init() -> void:
	var sim := Simulation.new()
	check(sim.setup() == OK, "rules and map load")
	check(sim.new_game("res://data/scenarios/ancient.json", "BUY", 4242) == OK, "ancient as Buyeo")
	# 1. the data covers every people, and every unit and building named exists
	var bad := []
	for e in sim.ethnicity.list:
		var t := PeopleTraits.of_people(String(e["id"]))
		if t.is_empty() or (t.get("units", []) as Array).is_empty():
			bad.append(e["id"])
			continue
		if sim.rules.building(String(t["building"]["base"])).is_empty():
			bad.append("%s building" % e["id"])
		for uid in t["units"]:
			if sim.rules.unit(String(uid)).is_empty():
				bad.append("%s unit %s" % [e["id"], uid])
	check(bad.is_empty(), "all %d peoples have an ability, a building and units that exist %s" % [sim.ethnicity.list.size(), str(bad)])
	check(sim.rules.unit("spearman")["id"] == "spearman" and int(sim.rules.unit_index["spearman"]) == 0, "old unit numbers kept (spearman is 0)")
	# 2. the ability counts in the nation's stats
	var me := sim.player_nation()
	check(sim.ethnicity.of_nation(me.id) == "yemaek", "Buyeo is Yemaek")
	check(sim.stat(me, "combat") >= 0.06 - 0.0001, "천손의 기마 전사: combat +6%% (%.2f)" % sim.stat(me, "combat"))
	# 3. the building: walls are 산성 for the Yemaek and do more
	var pid := me.capital
	var wi := int(sim.rules.building_index["walls"])
	var d0 := sim.building_stat(pid, "defense")
	sim.buildings[pid] = sim.buildings[pid] | (1 << wi)
	var d1 := sim.building_stat(pid, "defense")
	check(is_equal_approx(d1 - d0, 0.5 + 0.3), "산성: walls +0.5 and the people's +0.3 defense (%.2f)" % (d1 - d0))
	check(PeopleTraits.building_name(sim, me.id, "walls", "성벽") == "산성", "walls go by 산성")
	var rom := sim.nation_by_tag("ROM")
	check(PeopleTraits.building_name(sim, rom.id, "walls", "성벽") == "성벽", "for Rome walls stay 성벽")
	# 4. units open to the whole people, not only listed tags
	var gjs_warrior := int(sim.rules.unit_index["gojoseon_warrior"])
	var gcav := int(sim.rules.unit_index["goguryeo_cav"])
	check(PeopleTraits.unit_open(sim, me, sim.rules.units[gcav]), "Buyeo may raise Goguryeo horsemen")
	check(PeopleTraits.unit_open(sim, sim.nation_by_tag("GJS"), sim.rules.units[gcav]), "Gojoseon, Yemaek too, may raise them (people, not tag)")
	check(not PeopleTraits.unit_open(sim, rom, sim.rules.units[gcav]), "Rome may not")
	check(PeopleTraits.unit_open(sim, sim.nation_by_tag("WAA"), sim.rules.unit("wa_bowman")), "왜 has its own bowmen")
	check(not PeopleTraits.unit_open(sim, rom, sim.rules.unit("wa_bowman")), "Rome does not")
	check(gjs_warrior >= 0, "gojoseon warrior exists")
	# 5. the card text
	var lines := PeopleTraits.summary("yemaek", sim.rules)
	check(lines.size() == 3 and String(lines[1]).contains("산성"), "the card lists ability, building and units (%s)" % str(lines))
	# 6. a save and load keeps it all working
	check(sim.save_to("user://pt.json") == OK, "saved")
	var s2 := Simulation.new()
	s2.setup()
	check(s2.load_from("user://pt.json") == OK, "loaded")
	check(is_equal_approx(s2.building_stat(pid, "defense"), d1), "산성 still counts after loading")
	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)
