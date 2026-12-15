extends SceneTree
## Peoples (민족) layer: every start nation has a people, the data is sound, the
## player's people is saved and restored, a version 1 save (no peoples) still
## loads and gets peoples, and a nation born in play takes its parent's people.
##   godot --headless --path . -s res://tests/test_ethnicity.gd

var failures := 0


func check(cond: bool, label: String) -> void:
	print(("PASS " if cond else "FAIL ") + label)
	if not cond:
		failures += 1


func _init() -> void:
	var sim := Simulation.new()
	sim.setup()
	sim.new_game("res://data/scenarios/ancient.json", "GJS", 4242)
	var eth: Ethnicity = sim.ethnicity
	check(eth.has_data(), "peoples data loads")
	check(eth.list.size() >= 20, "at least 20 peoples (%d)" % eth.list.size())

	# data sound: every tag in the data exists, every start nation has a people, shares sum to 1
	var tags := {}
	for n in sim.nations.nations.values():
		tags[n.tag] = true
	var bad_tags: Array = []
	for x in eth.list:
		for r in x["nations"]:
			if not tags.has(String(r["tag"])):
				bad_tags.append(String(r["tag"]))
		for k in ["id", "name", "background", "homeland", "traits", "difficulty"]:
			if not x.has(k):
				bad_tags.append("%s missing %s" % [x.get("id", "?"), k])
	check(bad_tags.is_empty(), "every people names real nations and has its fields %s" % str(bad_tags))
	var no_people: Array = []
	for n in sim.nations.nations.values():
		if eth.of_nation(n.id) == "":
			no_people.append(n.tag)
	check(no_people.is_empty(), "every start nation has a people %s" % str(no_people))
	var bad_mix: Array = []
	for t in eth.people_of_tag:
		var s := 0.0
		for k in eth.people_of_tag[t]:
			s += float(eth.people_of_tag[t][k])
			if not eth.by_id.has(String(k)):
				bad_mix.append("%s:%s" % [t, k])
		if absf(s - 1.0) > 0.001:
			bad_mix.append("%s sums %.3f" % [t, s])
	check(bad_mix.is_empty(), "start shares of each nation's people sum to 1 %s" % str(bad_mix))

	# a few known ties
	check(eth.of_nation(sim.nation_by_tag("GJS").id) == "yemaek", "고조선 is 예맥")
	check(eth.of_nation(sim.nation_by_tag("HAN").id) == "huaxia", "한 is 화하")
	check(eth.of_nation(sim.nation_by_tag("SEL").id) == "hellene", "셀레우코스 goes by its ruling dynasty (헬레네스)")
	var yem := eth.playable("yemaek")
	check(yem.size() >= 2 and int(yem[0]) in [sim.nation_by_tag("GJS").id, sim.nation_by_tag("BUY").id],
		"예맥 offers its core nations first")
	check(yem.has(sim.nation_by_tag("JIN").id), "예맥 also offers 진국 as kin")

	# no choice -> the player's people follows the nation played
	check(eth.player_people() == "yemaek", "player's people defaults to their nation's")
	eth.set_player("han_people")
	check(eth.player_people() == "han_people", "a chosen people is kept")
	eth.set_player("no_such")
	check(eth.player_eth == "", "an unknown people is refused")
	eth.set_player("han_people")

	# save and load keep it
	DirAccess.make_dir_recursive_absolute("user://test_eth")
	var path := "user://test_eth/s.json"
	check(sim.save_to(path) == OK, "save with peoples")
	var d: Dictionary = Rules.read_json(path)
	check(int(d.get("version", 0)) == Simulation.SAVE_VERSION and Simulation.SAVE_VERSION == 2, "save is version 2")
	check(d.has("ethnicity"), "save holds the peoples")
	var sim2 := Simulation.new()
	sim2.setup(sim.map)
	sim2.new_game("res://data/scenarios/ancient.json", "ROM", 1)
	check(sim2.load_from(path) == OK, "the save loads")
	check(sim2.ethnicity.player_eth == "han_people", "the chosen people comes back")
	check(sim2.ethnicity.of_nation(sim2.nation_by_tag("GJS").id) == "yemaek", "nations keep their people")

	# version 1 save (as written before peoples): loads and is migrated
	d.erase("ethnicity")
	d["version"] = 1
	var p1 := "user://test_eth/v1.json"
	var f := FileAccess.open(p1, FileAccess.WRITE)
	f.store_string(JSON.stringify(d))
	f.close()
	var sim3 := Simulation.new()
	sim3.setup(sim.map)
	sim3.new_game("res://data/scenarios/ancient.json", "ROM", 1)
	check(sim3.load_from(p1) == OK, "a version 1 save loads")
	check(sim3.ethnicity.player_people() == "yemaek", "migrated: the player's people is their nation's")
	check(sim3.ethnicity.of_nation(sim3.nation_by_tag("HAN").id) == "huaxia", "migrated: nations get peoples")
	var turn0 := sim3.turn
	sim3.end_turn()
	check(sim3.turn == turn0 + 1, "the migrated game plays on")
	var p3 := "user://test_eth/v1_resaved.json"
	check(sim3.save_to(p3) == OK and int(Rules.read_json(p3).get("version", 0)) == 2, "and saves as version 2")

	# a nation born in play takes its parent's people
	var han = sim.nation_by_tag("HAN")
	var nid := sim.nations.create_nation("HX1", "시험 반란국", Color.RED)
	var child = sim.nations.get_nation(nid)
	child.parent = han.id
	child.culture = "east_asia"
	check(eth.of_nation(nid) == "huaxia", "a breakaway nation takes its parent's people")
	check(eth.playable("huaxia").has(han.id), "화하 offers 한")

	# a newer save is still refused
	d["version"] = 99
	f = FileAccess.open(p1, FileAccess.WRITE)
	f.store_string(JSON.stringify(d))
	f.close()
	check(sim3.load_from(p1) != OK, "a save from a newer version is refused")

	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)
