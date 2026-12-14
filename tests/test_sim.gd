extends SceneTree
## Headless simulation test: run the ancient and modern scenarios as a spectator,
## check that the world keeps moving and that a save loads back identically.
##   godot --headless --path . -s res://tests/test_sim.gd -- [--turns=60] [--modern-turns=40]

var failures := 0


func check(cond: bool, label: String) -> void:
	print(("PASS " if cond else "FAIL ") + label)
	if not cond:
		failures += 1


## Same state up to the last digit JSON keeps of a float.
func _norm(v):
	match typeof(v):
		TYPE_DICTIONARY:
			var d := {}
			for k in v:
				d[str(k)] = _norm(v[k])
			return d
		TYPE_ARRAY, TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_FLOAT32_ARRAY:
			var a := []
			for x in v:
				a.append(_norm(x))
			return a
		TYPE_FLOAT, TYPE_INT:
			return snappedf(float(v), 0.0001)
	return v


func _same(a: Dictionary, b: Dictionary) -> bool:
	return JSON.stringify(_norm(a), "", true) == JSON.stringify(_norm(b), "", true)


func _diff(a, b, path: String) -> void:
	if typeof(a) == TYPE_DICTIONARY and typeof(b) == TYPE_DICTIONARY:
		for k in a:
			if not b.has(k):
				print("  only in saved: ", path, "/", k)
			elif JSON.stringify(a[k]) != JSON.stringify(b[k]):
				_diff(a[k], b[k], path + "/" + str(k))
		return
	if (typeof(a) == TYPE_ARRAY and typeof(b) == TYPE_ARRAY) and a.size() == b.size():
		for i in a.size():
			if JSON.stringify(a[i]) != JSON.stringify(b[i]):
				_diff(a[i], b[i], path + "/" + str(i))
				return
		return
	print("  differs at ", path, ": ", str(a).left(120), " vs ", str(b).left(120))


func _init() -> void:
	var turns := 60
	var mturns := 40
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--turns="):
			turns = int(a.substr(8))
		elif a.begins_with("--modern-turns="):
			mturns = int(a.substr(15))
	var t0 := Time.get_ticks_msec()
	var sim := Simulation.new()
	check(sim.setup() == OK, "rules and map load")
	check(sim.new_game("res://data/scenarios/ancient.json", "", 12345) == OK, "ancient scenario loads")
	var start_alive := sim.alive_nations().size()
	var start_owned := sim._owned_count()
	print("ancient: %d nations, %d provinces owned, %d units" % [start_alive, start_owned, sim.units.size()])
	var t1 := Time.get_ticks_msec()
	var max_turn_ms := 0
	var wars_seen := 0
	var gov_changes := 0
	var events_before := 0
	for i in turns:
		var ts := Time.get_ticks_msec()
		sim.end_turn()
		max_turn_ms = maxi(max_turn_ms, Time.get_ticks_msec() - ts)
		wars_seen = maxi(wars_seen, sim.wars.size())
		if i % 10 == 9:
			var s: Dictionary = sim.stats_history[-1]
			print("  turn %d (%s): alive %d, wars %d, units %d, owned %d, govs %s" % [sim.turn, sim.years_label(), s["alive"], s["wars"], s["units"], s["owned"], s["govs"]])
	for n in sim.nations.nations.values():
		gov_changes += n.history.size()
	print("ancient %d turns in %d ms (slowest turn %d ms)" % [turns, Time.get_ticks_msec() - t1, max_turn_ms])
	check(sim.turn == turns, "turn counter advanced")
	check(sim._owned_count() > start_owned, "land was settled or conquered (%d -> %d)" % [start_owned, sim._owned_count()])
	check(wars_seen > 0, "wars happened (max at once %d)" % wars_seen)
	check(gov_changes > 0, "governments changed or nations split (%d history entries)" % gov_changes)
	var techs := 0
	for n in sim.alive_nations():
		techs += n.techs.size()
	check(techs > start_alive * 4, "research progressed")
	var bad_gold := 0
	for n in sim.alive_nations():
		if is_nan(n.gold) or is_nan(n.stability):
			bad_gold += 1
	check(bad_gold == 0, "no NaN in nation state")

	# save / load round trip
	var path := "user://test_save.json"
	check(sim.save_to(path) == OK, "save written")
	var before := sim.to_dict()
	var sim2 := Simulation.new()
	sim2.setup(sim.map)
	check(sim2.load_from(path) == OK, "save loads")
	var after := sim2.to_dict()
	check(_same(before, after), "loaded state matches saved state")
	if not _same(before, after):
		_diff(_norm(sim.to_dict()), _norm(sim2.to_dict()), "")
	sim.end_turn()
	sim2.end_turn()
	var same := _same(sim.to_dict(), sim2.to_dict())
	check(same, "same turn after load gives same result")
	if not same:
		_diff(_norm(sim.to_dict()), _norm(sim2.to_dict()), "")
	if not same:
		_diff(_norm(sim.to_dict()), _norm(sim2.to_dict()), "")

	# era transition
	sim.politics.transition_to_modern()
	check(sim.era == "modern" and sim.units.is_empty(), "transition to modern")
	for i in 8:
		sim.end_turn()
	check(sim.year > 1936.0, "modern turns run after transition")

	# modern scenario
	var sim3 := Simulation.new()
	sim3.setup(sim.map)
	check(sim3.new_game("res://data/scenarios/modern.json", "", 777) == OK, "modern scenario loads")
	print("modern: %d nations" % sim3.alive_nations().size())
	var t2 := Time.get_ticks_msec()
	var mwars := 0
	for i in mturns:
		sim3.end_turn()
		mwars = maxi(mwars, sim3.wars.size())
		if i % 10 == 9:
			var s: Dictionary = sim3.stats_history[-1]
			print("  turn %d (%s): alive %d, wars %d, govs %s" % [sim3.turn, sim3.years_label(), s["alive"], s["wars"], s["govs"]])
	print("modern %d turns in %d ms" % [mturns, Time.get_ticks_msec() - t2])
	check(mwars > 0, "modern wars happened (max %d)" % mwars)

	# playing as a nation: the player's turn does not get AI orders
	var sim4 := Simulation.new()
	sim4.setup(sim.map)
	sim4.new_game("res://data/scenarios/ancient.json", "GJS", 99)
	var me := sim4.player_nation()
	check(me != null and me.name != "", "player nation found (%s)" % (me.name if me else "-"))
	var cap := me.capital
	check(sim4.economy.can_build(me, cap, "barracks") == "", "player can build in capital")
	sim4.economy.build(me, cap, "barracks")
	sim4.end_turn()
	check(sim4.has_building(cap, "barracks"), "barracks finished")

	# small realms: harbour dues, protection, mercenaries
	var sim5 := Simulation.new()
	sim5.setup(sim.map)
	sim5.new_game("res://data/scenarios/ancient.json", "RHO", 5)
	var rho := sim5.player_nation()
	var d5 := sim5.diplomacy
	check(d5.is_small(rho), "Rhodes counts as a small realm")
	check(d5.entrepot_fee(rho) > 0.0, "Rhodes earns harbour dues at peace (%.1f)" % d5.entrepot_fee(rho))
	var inc5: Dictionary = sim5.economy.income(rho, true)
	var has_fee := false
	for part in inc5["parts"]["tax"]:
		if String(part[0]).begins_with("중계 무역"):
			has_fee = true
	check(has_fee, "harbour dues show in the tax breakdown")
	var guard := 0
	for o in sim5.neighbor_nations(rho.id):
		if d5.protection_refusal(rho.id, o) == "":
			guard = o
			break
	check(guard != 0, "a strong neighbour can take Rhodes under protection")
	if guard != 0:
		d5.ask_protection(rho.id, guard)
		check(d5.allied(rho.id, guard) and d5.is_protected(rho.id), "protection makes an alliance")
		check(d5.protection_refusal(rho.id, guard) != "", "cannot ask twice")
	var peaceful := 0
	for o in sim5.neighbor_nations(rho.id):
		if not d5.is_at_war(o):
			peaceful = o
			break
	if peaceful != 0:
		check(d5.merc_refusal(rho.id, peaceful) != "", "no mercenaries for a nation at peace")
	var big := sim5.nation_by_tag("ROM") if sim5.has_method("nation_by_tag") else null
	if big != null:
		check(not d5.is_small(big), "Rome is not a small realm")
	print("total %d ms" % (Time.get_ticks_msec() - t0))
	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)
