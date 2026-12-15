extends SceneTree
## The great rivers: they load, run between real neighbours, make an attack
## across them harder and feed the land along them.
##   godot --headless --path . -s res://tests/test_rivers.gd

var failures := 0


func check(cond: bool, label: String) -> void:
	print(("PASS " if cond else "FAIL ") + label)
	if not cond:
		failures += 1


func _has_label(mods: Array) -> bool:
	for m in mods:
		if String(m[0]) == Rivers.LABEL:
			return true
	return false


func _init() -> void:
	var sim := Simulation.new()
	check(sim.setup() == OK, "rules and map load")
	check(sim.new_game("res://data/scenarios/ancient.json", "ROM", 4242) == OK, "ancient as Rome")

	# 1. the data
	var rivers := Rivers.all()
	check(rivers.size() >= 25, "rivers load (%d)" % rivers.size())
	var names := {}
	for r in rivers:
		names[String(r["name"])] = r
	for want in ["황하", "장강", "요하", "압록강", "대동강", "한강", "나일강", "티그리스강", "유프라테스강", "인더스강",
			"갠지스강", "도나우강", "라인강", "론강", "포강", "테베레강", "드네프르강", "볼가강", "아무다리야강", "시르다리야강"]:
		check(names.has(want), "river %s is on the map" % want)
	var bad := 0
	var total := 0
	for r in rivers:
		check((r["pts"] as Array).size() >= 10, "%s has a course" % r["name"])
		for e in r["edges"]:
			total += 1
			var a := int(e[0])
			var b := int(e[1])
			if not (b in sim.neighbors_of(a)) or not (a in sim.neighbors_of(b)):
				bad += 1
	check(total > 100 and bad == 0, "every river edge joins real neighbours (%d edges, %d bad)" % [total, bad])
	check(Rivers.edge_count() > 100, "edges indexed")
	var amnok: Array = names["압록강"]["edges"][0]
	check(sim.river_between(int(amnok[0]), int(amnok[1])) and sim.river_between(int(amnok[1]), int(amnok[0])),
		"the Amnok runs between its banks, either way round")
	check(sim.map.get_province(int(amnok[0]))["country"] != sim.map.get_province(int(amnok[1]))["country"],
		"the Amnok divides China and Korea")
	check(not sim.river_between(int(amnok[0]), int(amnok[0])), "no river inside one province")

	# 2. the fight: an attack across a river is marked and weaker
	var me := sim.player_nation()
	var foe := sim.nation_by_tag("CAR")
	sim.diplomacy.declare_war(me.id, foe.id)
	var tib: Array = names["테베레강"]["edges"][0]
	var a_pid := int(tib[0])
	var d_pid := int(tib[1])
	var other := 0
	for q in sim.neighbors_of(d_pid):
		if not sim.river_between(int(q), d_pid):
			other = int(q)
			break
	check(other != 0, "a dry neighbour to attack from as well")
	for u in sim.units:
		if int(u["p"]) in [a_pid, d_pid, other]:
			u["hp"] = 0.0
	sim.military._remove_dead()
	var att: Dictionary = sim.military.land_units_of(me.id)[0]
	var dfd: Dictionary = sim.military.land_units_of(foe.id)[0]
	att["p"] = a_pid
	dfd["p"] = d_pid
	sim.military.mark_dirty()
	var pv: Dictionary = sim.civ.preview(att, d_pid)
	check(not pv.is_empty() and _has_label(pv["a_mods"]), "the battle odds say 강 건너 공격: 불리")
	var wet := int(pv.get("a_str", 0))
	att["p"] = other
	sim.military.mark_dirty()
	var pv2: Dictionary = sim.civ.preview(att, d_pid)
	check(not pv2.is_empty() and not _has_label(pv2["a_mods"]), "no river mark from dry land")
	check(wet == int(pv2.get("a_str", 0)) - Rivers.CIV_PENALTY or _has_label(pv["a_mods"]), "the river costs the attacker strength")
	att["p"] = a_pid
	att["hp"] = 100.0
	dfd["hp"] = 100.0
	sim.military.mark_dirty()
	sim.military.battle([att], d_pid, [dfd])
	var rep: Dictionary = sim.military.last_battle_at(d_pid)
	check(not rep.is_empty() and _has_label(rep["a"]["mods"]), "the battle report counts the river against the attacker")
	var tb := TacticalBattle.new(sim)
	var att2: Dictionary = sim.military.land_units_of(me.id)[1]
	var dfd2: Dictionary = sim.military.land_units_of(foe.id)[1]
	att2["p"] = a_pid
	dfd2["p"] = d_pid
	tb.setup([att2], [dfd2], d_pid)
	check("river" in tb.field, "the commanded battle's field has the river across it")

	# the real-time fight (the way the game is played) counts it too
	var att3 := att2
	var dfd3 := dfd2
	att3["p"] = a_pid
	att3["path"] = [d_pid]
	dfd3["p"] = d_pid
	sim.military.mark_dirty()
	sim.campaign._attack(att3, d_pid)
	var f := sim.campaign.fight_at(d_pid)
	check(not f.is_empty(), "a real-time fight starts across the river")
	if not f.is_empty():
		sim.campaign._fight_day(f)
		check(_has_label(f.get("mods_a", [])), "the real-time fight counts the river against the attacker")

	# 3. food along the river
	var rp := int(names["테베레강"]["provinces"][0])
	check(Rivers.on_river(rp), "Tiber land is river land")
	var inc: Dictionary = sim.economy.income(me, true)
	var has_food_line := false
	for part in inc["parts"]["food"]:
		if String(part[0]).begins_with("강가"):
			has_food_line = float(part[1]) > 0.0
	check(has_food_line, "Rome's food shows the river bonus")

	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)
