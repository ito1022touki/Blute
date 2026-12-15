extends SceneTree
## Where peoples live (민족 분포): every held province starts with its holder's
## people and culture, shares always sum to 1, land a realm holds for long leans
## towards its people (culture faster than people), a change of majority is
## recorded once, nothing moves under occupation, a realm's make-up is weighted by
## population, the distribution survives save and load, and the monthly step is cheap.
##   godot --headless --path . -s res://tests/test_people_spread.gd

var failures := 0


func check(cond: bool, label: String) -> void:
	print(("PASS " if cond else "FAIL ") + label)
	if not cond:
		failures += 1


func _sums_ok(arr: Array) -> Array:
	var bad: Array = []
	for pid in range(1, arr.size()):
		var d: Dictionary = arr[pid]
		if d.is_empty():
			continue
		var s := 0.0
		for k in d:
			s += float(d[k])
			if float(d[k]) <= 0.0:
				bad.append(pid)
		if absf(s - 1.0) > 0.002:
			bad.append(pid)
	return bad


func _initialize() -> void:
	var sim := Simulation.new()
	sim.setup()
	sim.new_game("res://data/scenarios/ancient.json", "ROM", 99)
	var eth: Ethnicity = sim.ethnicity
	check(eth.prov_people.size() == sim.map.max_id + 1, "one record per province")

	# every held province has a people and a culture
	var missing := 0
	var held := 0
	for pid in range(1, sim.map.max_id + 1):
		if sim.nations.owner_of[pid] != 0:
			held += 1
			if eth.people_at(pid).is_empty() or eth.culture_at(pid).is_empty():
				missing += 1
	check(held > 500 and missing == 0, "every held province has a people and culture (%d held)" % held)
	check(_sums_ok(eth.prov_people).is_empty() and _sums_ok(eth.prov_culture).is_empty(), "shares sum to 1 at the start")
	var rome_cap: int = sim.nation_by_tag("ROM").capital
	check(Ethnicity.majority(eth.people_at(rome_cap)) == "latin", "로마's capital is mostly 라틴인")
	var gjs_cap: int = sim.nation_by_tag("GJS").capital
	check(Ethnicity.majority(eth.people_at(gjs_cap)) == "yemaek" and Ethnicity.majority(eth.culture_at(gjs_cap)) == "east_asia",
		"왕검성 is 예맥 by people, 동아시아 by culture")
	var spread := 0
	var empty_far := 0
	for pid in range(1, sim.map.max_id + 1):
		if sim.nations.owner_of[pid] == 0 and not sim.map.get_province(pid).is_empty():
			if eth.people_at(pid).is_empty():
				empty_far += 1
			else:
				spread += 1
	check(spread > 0 and empty_far > 0, "empty land near realms takes their people (%d), far land stays unrecorded (%d)" % [spread, empty_far])
	var pt := eth.place_line(sim.nation_by_tag("PTO").capital)
	check("나일 사람들" in pt and "헬레네스" in pt, "the place line shows mixed peoples: %s" % pt)

	# a realm's make-up
	var comp := eth.composition(sim.nation_by_tag("SEL").id)
	var cs := 0.0
	for x in comp:
		cs += float(x[1])
	check(comp.size() >= 3 and absf(cs - 1.0) < 0.002, "셀레우코스 is made of several peoples, shares sum to 1")
	check(String(comp[0][0]) == "iranian", "most of 셀레우코스's people are 이란인")

	# give a Gojoseon province to Han and let a century and a half pass
	var han = sim.nation_by_tag("HAN")
	var gjs = sim.nation_by_tag("GJS")
	var target := gjs_cap
	for q in sim.map.get_province(gjs_cap)["neighbors"]:
		if sim.nations.owner_of[int(q)] == gjs.id:
			target = int(q)
			break
	sim.nations.transfer(PackedInt32Array([target]), han.id)
	sim.controller[target] = han.id
	var occupied := 0
	for pid in sim.provinces_of(gjs.id):
		if pid != gjs_cap and pid != target:
			occupied = pid
			break
	sim.controller[occupied] = han.id        # held by Han soldiers, still Gojoseon's
	var occ_before: Dictionary = eth.people_at(occupied).duplicate()
	for i in 15:
		eth.decade()
	var tp := eth.people_at(target)
	var tc := eth.culture_at(target)
	check(float(tp.get("huaxia", 0.0)) > 0.4 and float(tp.get("huaxia", 0.0)) < 0.9, "150 years under 한: the people lean to 화하 but not all the way (%.2f)" % float(tp.get("huaxia", 0.0)))
	check(float(tc.get("east_asia", 0.0)) > 0.99, "culture stays 동아시아 (한 is the same culture)")
	check(eth.people_at(occupied) == occ_before, "an occupied province does not change")
	check(_sums_ok(eth.prov_people).is_empty() and _sums_ok(eth.prov_culture).is_empty(), "shares still sum to 1")
	var rec := eth.changes.filter(func(c): return int(c["pid"]) == target and String(c["kind"]) == "people")
	check(rec.size() == 1 and String(rec[0]["from"]) == "yemaek" and String(rec[0]["to"]) == "huaxia", "the change of majority is recorded once")

	# a Mediterranean culture province taken by a steppe people: culture moves faster than people
	var srm = sim.nation_by_tag("SRM")
	var bos := 0
	for pid in sim.provinces_of(sim.nation_by_tag("PON").id):
		bos = pid
		break
	sim.nations.transfer(PackedInt32Array([bos]), srm.id)
	sim.controller[bos] = srm.id
	for i in 3:
		eth.decade()
	var bp := eth.people_at(bos)
	var bc := eth.culture_at(bos)
	check(float(bc.get("steppe", 0.0)) > float(bp.get("saka", 0.0)), "culture follows the ruler faster than people (%.2f > %.2f)" % [float(bc.get("steppe", 0.0)), float(bp.get("saka", 0.0))])

	# save and load
	DirAccess.make_dir_recursive_absolute("user://test_eth")
	var path := "user://test_eth/spread.json"
	check(sim.save_to(path) == OK, "saved")
	var sim2 := Simulation.new()
	sim2.setup(sim.map)
	sim2.new_game("res://data/scenarios/ancient.json", "HAN", 1)
	check(sim2.load_from(path) == OK, "loaded")
	var tp2 := sim2.ethnicity.people_at(target)
	check(absf(float(tp2.get("huaxia", 0.0)) - float(tp.get("huaxia", 0.0))) < 0.002, "the distribution comes back")
	check(sim2.ethnicity.changes.size() == eth.changes.size(), "and the record of changes")

	# a realm of several peoples: each where it lived, the realm's mix kept
	var fresh := Simulation.new()
	fresh.setup(sim.map)
	fresh.new_game("res://data/scenarios/ancient.json", "ROM", 7)
	var fe := fresh.ethnicity
	var rom := fresh.nation_by_tag("ROM")
	var by_country := {}
	for pid in fresh.provinces_of(rom.id):
		var cc := String(fresh.map.get_province(pid)["country"])
		var m := Ethnicity.majority(fe.people_at(pid))
		by_country[cc + ":" + m] = int(by_country.get(cc + ":" + m, 0)) + 1
	check(int(by_country.get("ITA:latin", 0)) >= 20 and int(by_country.get("ESP:iberian_lusitanian", 0)) >= 10 and not by_country.has("ESP:latin"),
		"Rome: Italy is Latin, Spain Iberian (%s)" % [by_country])
	var rc := fe.composition(rom.id)
	check(String(rc[0][0]) == "latin" and float(rc[0][1]) > 0.55, "and Rome as a whole is still mostly Latin (%.2f)" % float(rc[0][1]))
	var sel := fresh.nation_by_tag("SEL")
	var iraq := 0
	var iraq_arab := 0
	for pid in fresh.provinces_of(sel.id):
		if String(fresh.map.get_province(pid)["country"]) == "IRQ":
			iraq += 1
			if Ethnicity.majority(fe.people_at(pid)) == "arab":
				iraq_arab += 1
			if iraq == 1:
				check(fe.people_at(pid).size() >= 2, "a Seleucid province keeps some of the realm's mix")
	check(iraq > 0 and iraq_arab == iraq, "Seleucid Mesopotamia is not Iranian (%d of %d)" % [iraq_arab, iraq])
	var ana := 0
	var ana_hel := 0
	for pid in fresh.provinces_of(sel.id):
		if String(fresh.map.get_province(pid)["country"]) == "TUR":
			ana += 1
			if Ethnicity.majority(fe.people_at(pid)) == "hellene":
				ana_hel += 1
	check(ana > 0 and ana_hel * 4 >= ana * 3, "Seleucid Anatolia is mostly Greek, not Iranian (%d of %d)" % [ana_hel, ana])
	var pto := fresh.nation_by_tag("PTO")
	var cyr := 0
	var cyr_hel := 0
	for pid in fresh.provinces_of(pto.id):
		if String(fresh.map.get_province(pid)["country"]) == "CYN":
			cyr += 1
			if Ethnicity.majority(fe.people_at(pid)) == "hellene":
				cyr_hel += 1
	check(cyr > 0 and cyr_hel == cyr, "Ptolemaic Cyrene is Greek (%d of %d)" % [cyr_hel, cyr])
	var gj := fresh.nation_by_tag("GJS")
	check(fe.people_at(gj.capital).size() == 1, "a realm of one people is left as it was")

	# real time: the monthly step is cheap
	sim2.realtime = true
	var t0 := Time.get_ticks_usec()
	for m in 12:
		sim2.ethnicity.monthly(m)
	var ms := float(Time.get_ticks_usec() - t0) / 1000.0
	check(ms < 60.0, "a year of monthly steps takes %.1f ms" % ms)

	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)
