extends SceneTree
## Computer-only run of the unit-per-province war, with numbers.
##   godot --headless --path . -s res://tests/civ_probe.gd -- [--seed=N] [--turns=N]
func _init() -> void:
	var seed := 4242
	var turns := 30
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--seed="): seed = int(a.substr(7))
		if a.begins_with("--turns="): turns = int(a.substr(8))
	var sim := Simulation.new()
	sim.setup()
	sim.new_game("res://data/scenarios/ancient.json", "", seed)
	print("civ on: ", sim.civ.on(), " units ", sim.units.size(), " alive ", sim.alive_nations().size())
	var cities := 0
	for p in range(1, sim.nations.owner_of.size()):
		if sim.civ.is_city(p): cities += 1
	print("city provinces: ", cities)
	var slow := 0.0
	for t in turns:
		var t0 := Time.get_ticks_msec()
		sim.end_turn()
		var dt := (Time.get_ticks_msec() - t0) / 1000.0
		slow = maxf(slow, dt)
		var stacked := 0
		var seen := {}
		for u in sim.units:
			if sim.civ.is_naval(u): continue
			var p := int(u["p"])
			if seen.has(p): stacked += 1
			seen[p] = true
		var wars := 0
		for n in sim.alive_nations():
			if sim.diplomacy.is_at_war(n.id): wars += 1
		if t % 5 == 4 or t == 0:
			print("t%d %.2fs units %d stacked %d at-war %d alive %d stats %s" % [t + 1, dt, sim.units.size(), stacked, wars, sim.alive_nations().size(), str(sim.civ.stats)])
	print("slowest turn %.2fs" % slow)
	quit()
