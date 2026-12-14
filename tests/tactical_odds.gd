extends SceneTree
## Does a battle left to the computer on the tactical field end about the same
## way as the automatic (three-phase) battle? Same armies, many trials.
##   godot --headless --path . -s res://tests/tactical_odds.gd -- [--trials=200] [--dump]
func _init() -> void:
	var trials := 200
	var dump := false
	var equal := false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--trials="): trials = int(a.substr(9))
		if a == "--dump": dump = true
		if a == "--equal": equal = true
	var sim := Simulation.new()
	sim.setup()
	sim.new_game("res://data/scenarios/ancient.json", "", 11)
	var a := sim.nation_by_tag("ROM")
	var d := sim.nation_by_tag("CAR")
	for t in ["sailing", "horseback", "bronze", "iron_working", "archery"]:
		a.techs[t] = true
		d.techs[t] = true
	var ta := sim.military.best_unit_types(a)
	var td := sim.military.best_unit_types(d)
	# provinces of several terrains held by the defender's side of the map
	var places := {}
	for pid in range(1, sim.nations.owner_of.size()):
		var k := sim.military.terrain_key(pid)
		if not places.has(k) and sim.neighbors_of(pid).size() > 0:
			places[k] = pid
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var rows := {}
	var auto_w := 0
	var tac_w := 0
	var auto_l := [0.0, 0.0]
	var tac_l := [0.0, 0.0]
	var timeouts := 0
	var to_wins := 0
	var dumped := 0
	var saved_gen: Array = sim.generals.duplicate(true)
	for i in trials:
		var pid: int = places.values()[i % places.size()]
		var from: int = sim.neighbors_of(pid)[0]
		var na := rng.randi_range(2, 7)
		var nd := na if equal else rng.randi_range(1, 6)
		var att := []
		var def := []
		for k in na:
			att.append(sim.military._new_unit(a.id, ta[rng.randi() % ta.size()], from))
		for k in nd:
			def.append(sim.military._new_unit(d.id, td[rng.randi() % td.size()], pid))
		var snap := []
		for u in att + def:
			snap.append(u.duplicate(true))
		# automatic
		var w1 := sim.military.battle(att, pid, def)
		var la := 0.0
		var ld := 0.0
		for k in att.size():
			la += 100.0 - float(att[k]["hp"])
		for k in def.size():
			ld += 100.0 - float(def[k]["hp"])
		auto_l[0] += la / na
		auto_l[1] += ld / nd
		_restore(sim, att + def, snap, saved_gen)
		# tactical, computer on both sides
		var tb := TacticalBattle.new(sim)
		tb.setup(att, def, pid, "")
		if dump and na == nd and dumped < 3:
			dumped += 1
			print("--- %d vs %d on %s, auto winner %s" % [na, nd, sim.military.terrain_key(pid), "a" if w1 else "d"])
			for b in tb.blocks:
				print("   ", b["side"], " ", b["name"], " att ", b["att"], " def ", b["def"], " sector ", b["sector"], " row ", b["row"], " order ", b["order"])
			tb.player_side = ""
			while tb.phase != "done":
				tb.step()
				print("   r%d  gaps %s  a str %.0f mor %.0f   d str %.0f mor %.0f" % [tb.round_no, str(tb.gaps), tb.strength_of("a"), tb.morale_of("a"), tb.strength_of("d"), tb.morale_of("d")])
			print("   winner ", tb.winner, "  doctrines ", tb.doctrine)
		tb.play_out()
		var w2 := tb.winner == "a"
		if tb.round_no >= TacticalBattle.MAX_ROUNDS:
			timeouts += 1
			to_wins += 1 if w2 else 0
		tac_l[0] += float(tb.losses["a"]) / na
		tac_l[1] += float(tb.losses["d"]) / nd
		_restore(sim, att + def, snap, saved_gen)
		for u in att + def:
			sim.units.erase(u)
		sim.military.mark_dirty()
		auto_w += 1 if w1 else 0
		tac_w += 1 if w2 else 0
		var key := "%s %s" % [sim.military.terrain_key(pid), "more" if na > nd else ("equal" if na == nd else "fewer")]
		if not rows.has(key):
			rows[key] = [0, 0, 0]
		rows[key][0] += 1
		rows[key][1] += 1 if w1 else 0
		rows[key][2] += 1 if w2 else 0
	print("attacker wins: auto %d%%, tactical %d%%  (%d trials)" % [100 * auto_w / trials, 100 * tac_w / trials, trials])
	print("battles that ran out of rounds: %d%%, attacker won %d of them" % [100 * timeouts / trials, to_wins])
	print("avg loss per unit, attacker/defender: auto %.1f/%.1f, tactical %.1f/%.1f" % [auto_l[0] / trials, auto_l[1] / trials, tac_l[0] / trials, tac_l[1] / trials])
	var keys := rows.keys()
	keys.sort()
	for k in keys:
		var r: Array = rows[k]
		print("  %-22s n=%3d  auto %3d%%  tactical %3d%%" % [k, r[0], 100 * r[1] / r[0], 100 * r[2] / r[0]])
	quit()


func _restore(sim: Simulation, units: Array, snap: Array, gens: Array) -> void:
	for k in units.size():
		var u: Dictionary = units[k]
		u.clear()
		u.merge(snap[k], true)
	if sim.units.size() > 0:
		for u in units:
			if not (u in sim.units):
				sim.units.append(u)
	sim.generals = gens.duplicate(true)
	sim.military.mark_dirty()
