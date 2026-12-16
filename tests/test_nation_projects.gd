extends SceneTree
## National projects (1.2): production the full stock cannot hold builds
## something instead of being lost.
##   godot --headless --path . -s res://tests/test_nation_projects.gd

var failures := 0


func check(cond: bool, label: String) -> void:
	print(("PASS " if cond else "FAIL ") + label)
	if not cond:
		failures += 1


func _month(sim: Simulation, n) -> void:
	n.production = 40.0 + float(sim.economy.income(n)["production"]) * 6.0   # the stock is full: this month's production spills
	sim.economy.process_month_part(n.id % Simulation.DAYS_PER_MONTH)


func _init() -> void:
	var sim := Simulation.new()
	check(sim.setup() == OK, "rules and map load")
	sim.realtime = true
	check(sim.new_game("res://data/scenarios/ancient.json", "ROM", 4242) == OK, "ancient as Rome")
	var me := sim.player_nation()
	check(NationProjects.of(sim, me.id) == "auto", "every realm starts on 알아서")
	# scholars: research moves
	NationProjects.choose(sim, me.id, "scholars")
	var tid := me.research_tech
	var p0 := float(me.research_progress) if "research_progress" in me else 0.0
	_month(sim, me)
	var add := float(sim.economy.income(me)["production"]) * Economy.MONTH * Economy.RT_GOLD
	check(String(me.last.get("project", "")) == "scholars" and float(me.last.get("project_spill", 0.0)) > 0.0 and float(me.last.get("project_spill", 0.0)) <= add + 0.2, "a full stock spills into the scholars (%.1f)" % float(me.last.get("project_spill", 0.0)))
	check(String(me.last.get("project_did", "")).begins_with("연구"), "and research moved (%s)" % me.last.get("project_did", ""))
	# rites: stability
	NationProjects.choose(sim, me.id, "rites")
	me.stability = 40.0
	_month(sim, me)
	check(me.stability > 40.0, "제사와 축제 raise stability (%.2f)" % me.stability)
	# reclaim: the hungriest land grows more
	NationProjects.choose(sim, me.id, "reclaim")
	var f0 := {}
	for pid in sim.provinces_of(me.id):
		f0[pid] = sim.economy.fertility(pid)
	_month(sim, me)
	var up := 0
	for pid in sim.provinces_of(me.id):
		if sim.economy.fertility(pid) > float(f0[pid]) + 0.0001:
			up += 1
	check(up == 1, "개간 raised the fertility of one land (%s)" % me.last.get("project_did", ""))
	# drill: experience, least seasoned first
	NationProjects.choose(sim, me.id, "drill")
	var xp0 := 0
	for u in sim.military.land_units_of(me.id):
		xp0 += int(u.get("xp", 0))
	for i in 6:
		_month(sim, me)
	var xp1 := 0
	for u in sim.military.land_units_of(me.id):
		xp1 += int(u.get("xp", 0))
	me.production = 99999.0
	sim.economy.process_month_part(me.id % Simulation.DAYS_PER_MONTH)
	check(float(me.last.get("project_spill", 0.0)) <= add + 0.2, "a stock far over the limit spills no more than a month's production")
	check(xp1 > xp0, "군사 훈련 gave experience (%d -> %d)" % [xp0, xp1])
	# grow: a chosen city draws people, for good
	var gpid := -1
	for pid in sim.provinces_of(me.id):
		if pid != me.capital and not sim.cities.cities_in(pid).is_empty() and sim.pop[pid] > 20.0:
			gpid = pid
			break
	check(gpid > 0, "a city of ours besides the capital")
	check(NationProjects.grow_city(sim, me.id) == me.capital, "with none chosen, the capital is the one grown")
	NationProjects.choose_city(sim, me.id, gpid)
	check(NationProjects.of(sim, me.id) == "grow" and NationProjects.grow_city(sim, me.id) == gpid, "choosing a city sets 도시 키우기 on it")
	var u0: float = sim.urban[gpid]
	var t0 := float(sim.cities.target_share(gpid, me)[0])
	for i in 12:
		_month(sim, me)
	check(sim.urban[gpid] > u0, "people moved in (%.1f -> %.1f thousand)" % [u0, sim.urban[gpid]])
	var t1 := float(sim.cities.target_share(gpid, me)[0])
	check(t1 > t0, "its towns' share rises for good (%.3f -> %.3f)" % [t0, t1])
	var named := false
	for p in sim.cities.target_share(gpid, me)[1]:
		if String(p[0]) == "나라 사업으로 키움":
			named = true
	check(named, "the city's growth says why")
	sim.city_growth[gpid] = 9.0
	_month(sim, me)
	check(float(sim.city_growth[gpid]) <= NationProjects.GROW_SHARE_MAX, "the lasting share has a ceiling")
	sim.city_growth[gpid] = 0.05
	# taken by another realm, the growth sleeps; taken back, it wakes
	var keep: int = sim.nations.owner_of[gpid]
	sim.nations.owner_of[gpid] = sim.nation_by_tag("INS").id
	check(NationProjects.growth_for(sim, gpid) == 0.0, "a grown city taken by another realm loses the effect")
	sim.nations.owner_of[gpid] = keep
	check(is_equal_approx(NationProjects.growth_for(sim, gpid), 0.05), "taken back, the effect returns")
	# 사업 몫: with room in the stock, a share is still given first
	NationProjects.set_share(sim, me.id, 0.25)
	me.production = 0.0
	me.last.erase("project")
	sim.economy.process_month_part(me.id % Simulation.DAYS_PER_MONTH)
	check(me.last.has("project") and float(me.last.get("project_spill", 0.0)) > 0.0, "a monthly share runs the project with no spill (%.1f)" % float(me.last.get("project_spill", 0.0)))
	NationProjects.set_share(sim, me.id, 0.0)
	sim.city_growth[gpid] = 0.05
	# auto picks what is needed
	NationProjects.choose(sim, me.id, "auto")
	me.stability = 20.0
	me.last["food_ratio"] = 1.2
	check(NationProjects.pick(sim, me) == "rites", "알아서: a shaken realm holds rites")
	me.stability = 70.0
	me.discontent = 0.0
	me.last["food_ratio"] = 0.8
	check(NationProjects.pick(sim, me) == "reclaim", "알아서: a hungry realm reclaims land")
	# no spill, no project
	me.last.erase("project")
	me.production = 0.0
	sim.economy.process_month_part(me.id % Simulation.DAYS_PER_MONTH)
	check(not me.last.has("project"), "with room in the stock nothing spills")
	# save keeps the choice; an old save starts on auto
	NationProjects.choose(sim, me.id, "drill")
	check(sim.save_to("user://np.json") == OK, "saved")
	var s2 := Simulation.new()
	s2.setup()
	check(s2.load_from("user://np.json") == OK and NationProjects.of(s2, me.id) == "drill", "the choice is kept")
	check(NationProjects.share(s2, me.id) == 0.0 and s2.city_grower.get(gpid, -1) == me.id, "the share and the builder are kept")
	check(NationProjects.grow_city(s2, me.id) == gpid and is_equal_approx(float(s2.city_growth.get(gpid, 0.0)), 0.05), "the grown city and its share are kept")
	var d := sim.to_dict()
	d.erase("projects")
	var f := FileAccess.open("user://np_old.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(d))
	f.close()
	var s3 := Simulation.new()
	s3.setup()
	check(s3.load_from("user://np_old.json") == OK and NationProjects.of(s3, me.id) == "auto", "an old save starts on 알아서")
	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)
