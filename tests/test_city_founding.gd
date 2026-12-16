extends SceneTree
## Founding new cities (1.1): named by the land and the founding people, saved,
## and able to grow into great cities.
##   godot --headless --path . -s res://tests/test_city_founding.gd

var failures := 0


func check(cond: bool, label: String) -> void:
	print(("PASS " if cond else "FAIL ") + label)
	if not cond:
		failures += 1


func _site(sim: Simulation, n) -> int:
	var best := -1
	for pid in sim.provinces_of(n.id):
		if sim.cities.cities_in(pid).is_empty() and (best < 0 or sim.pop[pid] > sim.pop[best]):
			best = pid
	return best


func _init() -> void:
	var sim := Simulation.new()
	check(sim.setup() == OK, "rules and map load")
	check(sim.new_game("res://data/scenarios/ancient.json", "HAN", 4242) == OK, "ancient as Han")
	var me := sim.player_nation()
	var pid := _site(sim, me)
	check(pid > 0, "Han has land with no town on record")
	sim.pop[pid] = maxf(sim.pop[pid], 30.0)
	sim.pop_cap[pid] = maxf(sim.pop_cap[pid], 200.0)
	# 1. the rules
	me.gold = 0.0
	me.production = 0.0
	check(CityFounding.can_found(sim, me, pid).contains("금"), "with no money: no city")
	me.gold = 500.0
	me.production = 500.0
	check(CityFounding.can_found(sim, me, pid) == "", "with money: a city may be founded")
	check(CityFounding.can_found(sim, me, me.capital) == "이미 도시가 있습니다", "not where a city stands")
	var rom := sim.nation_by_tag("ROM")
	check(CityFounding.can_found(sim, rom, pid) == "우리 땅이 아닙니다", "not in someone else's land")
	# 2. the name is the land's and the people's, not ours
	var land := sim.cities.area_name(pid)
	if land == "":
		land = sim.plain_province_name(pid)
	var nm := CityFounding.name_for(sim, me.id, pid)
	check(nm.ends_with("성") and land.begins_with(nm.trim_suffix("성").trim_prefix("새 ")), "Han names it after the land: %s (%s)" % [nm, land])
	check(CityFounding.name_for(sim, rom.id, pid).begins_with("콜로니아 "), "Rome would call it %s" % CityFounding.name_for(sim, rom.id, pid))
	check(CityFounding.name_for(sim, sim.nation_by_tag("MAC").id, pid).ends_with("폴리스"), "Macedon would call it a -polis")
	# 3. founding
	var n0 := sim.cities.list.size()
	var u0: float = sim.urban[pid]
	var c := CityFounding.found(sim, me, pid)
	check(not c.is_empty() and String(c["name"]) == nm, "founded %s" % nm)
	check(sim.cities.list.size() == n0 + 1 and sim.cities.main_city(pid)["name"] == nm, "it is the province's city")
	check(sim.place_name(pid) == nm, "the place is called by it")
	check(is_equal_approx(me.gold, 500.0 - CityFounding.GOLD) and is_equal_approx(me.production, 500.0 - CityFounding.PROD), "it cost %d gold and %d production" % [int(CityFounding.GOLD), int(CityFounding.PROD)])
	check(sim.urban[pid] > u0, "people moved in at once")
	check(CityFounding.can_found(sim, me, pid) == "이미 도시가 있습니다", "not twice")
	var tgt_parts: Array = sim.cities.target_share(pid, me)[1]
	var pull := false
	for p in tgt_parts:
		if String(p[0]) == "새로 세운 도시":
			pull = true
	check(pull, "the new city draws people to its towns")
	# 4. a save keeps it
	check(sim.save_to("user://cf.json") == OK, "saved")
	var s2 := Simulation.new()
	s2.setup()
	check(s2.load_from("user://cf.json") == OK, "loaded")
	check(s2.cities.main_city(pid).get("name", "") == nm and s2.cities.founded.size() == 1, "the founded city is still there after loading")
	check(s2.cities.list.size() == sim.cities.list.size(), "and the city list matches")
	# an old save (no "founded") still loads
	var d := sim.to_dict()
	d.erase("founded")
	var f := FileAccess.open("user://cf_old.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(d))
	f.close()
	var s3 := Simulation.new()
	s3.setup()
	check(s3.load_from("user://cf_old.json") == OK and s3.cities.founded.is_empty(), "an old save loads with no founded cities")
	# 5. it grows into a great city
	sim.pop[pid] = 120.0
	sim.pop_cap[pid] = 400.0
	sim.urban[pid] = 45.0
	sim.cities.process_turn()
	check(bool(sim.cities.main_city(pid)["great"]), "with 40,000 and more it is a great city (%.0f천)" % sim.cities.city_pop(sim.cities.main_city(pid)))
	# 6. the computer founds cities too
	var s4 := Simulation.new()
	s4.setup()
	s4.realtime = true
	s4.new_game("res://data/scenarios/ancient.json", "", 7)
	for dd in 360 * 6:
		s4.advance_day()
	check(s4.cities.founded.size() >= 1, "in six years the world founded %d cities" % s4.cities.founded.size())
	var names := []
	for r in s4.cities.founded.slice(0, 6):
		names.append(String(r["name"]))
	print("  e.g. ", ", ".join(names))
	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)
