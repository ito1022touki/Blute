extends SceneTree
## Where the time of one turn goes, part by part, over a long game.
##   godot --headless --path . -s res://tests/turn_profile.gd -- [--turns=50] [--seed=11]
func _init() -> void:
	var turns := 50
	var seed := 11
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--turns="): turns = int(a.substr(8))
		if a.begins_with("--seed="): seed = int(a.substr(7))
	var sim := Simulation.new()
	sim.setup()
	sim.new_game("res://data/scenarios/ancient.json", "MAC", seed)
	var tot := {}
	var worst := 0
	var ai_tot := {}
	for t in turns:
		var t0 := Time.get_ticks_usec()
		var parts := {}
		var a := Time.get_ticks_usec()
		sim.military.resolve_all_pending()
		sim._stat_cache.clear()
		var order := sim.alive_nations()
		if sim.civ.on():
			sim.civ.begin_ai_phase()
		parts["prep"] = Time.get_ticks_usec() - a
		a = Time.get_ticks_usec()
		for n in order:
			if n.id != sim.player and n.is_alive():
				for step in ["_crisis", "_upkeep_guard", "_peace", "_war", "_alliances", "_small_realm", "_settle", "_build", "_recruit", "_move_units"]:
					var b := Time.get_ticks_usec()
					sim.ai.call(step, n)
					ai_tot[step] = int(ai_tot.get(step, 0)) + Time.get_ticks_usec() - b
		parts["ai.plan"] = Time.get_ticks_usec() - a
		a = Time.get_ticks_usec()
		sim.ai.auto_orders(sim.player_nation())
		sim.military.resolve_movement()
		sim.military.resolve_sieges()
		parts["movement"] = Time.get_ticks_usec() - a
		a = Time.get_ticks_usec()
		sim.economy.process_turn()
		parts["economy"] = Time.get_ticks_usec() - a
		a = Time.get_ticks_usec()
		sim.diplomacy.process_turn()
		sim.politics.process_turn()
		sim.diplomacy.watch_player()
		parts["diplo+politics"] = Time.get_ticks_usec() - a
		a = Time.get_ticks_usec()
		sim.officers.process_turn()
		sim.rulers.process_turn()
		sim._stat_cache.clear()
		sim.turn += 1
		sim.year += float(sim.rules.eras[sim.era]["years_per_turn"])
		sim.legacy.process_turn()
		sim._record_stats()
		parts["rest"] = Time.get_ticks_usec() - a
		var all := Time.get_ticks_usec() - t0
		worst = maxi(worst, all)
		for k in parts:
			tot[k] = int(tot.get(k, 0)) + int(parts[k])
		if t % 10 == 9:
			print("turn %d: %d ms  %s" % [t + 1, all / 1000, str(parts.keys().map(func(k): return "%s %d" % [k, parts[k] / 1000]))])
	print("avg ms per part:")
	for k in tot:
		print("  %s %.1f" % [k, float(tot[k]) / turns / 1000.0])
	print("worst turn ms %d" % (worst / 1000))
	print("ai steps, avg ms per turn:")
	for k in ai_tot:
		print("  %s %.1f" % [k, float(ai_tot[k]) / turns / 1000.0])
	quit()
