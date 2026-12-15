extends SceneTree
## Real time, nobody watching: the slowest days and what took the time in them.
##   godot --headless --path . -s res://tests/rt_spikes.gd -- --years=10 --seed=3
func _init() -> void:
	var years := 20
	var seed := 3
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--years="): years = int(a.substr(8))
		if a.begins_with("--seed="): seed = int(a.substr(7))
	var sim := Simulation.new()
	sim.setup()
	sim.realtime = true
	sim.new_game("res://data/scenarios/ancient.json", "GJS", seed)
	Prof.on = true
	var worst: Array = []
	var hist := {}
	var tot := 0.0
	for i in years * Simulation.DAYS_PER_YEAR:
		Prof.reset()
		var t0 := Time.get_ticks_usec()
		sim.advance_day()
		var dt := float(Time.get_ticks_usec() - t0) / 1000.0
		tot += dt
		var b := int(dt / 10.0) * 10
		hist[b] = int(hist.get(b, 0)) + 1
		if worst.size() < 8 or dt > float(worst[-1][0]):
			var top: Array = []
			for k in Prof.acc:
				top.append([float(Prof.acc[k]) / 1000.0, k])
			top.sort_custom(func(x, y): return x[0] > y[0])
			worst.append([dt, sim.day, sim.day % 30 == 0, top.slice(0, 10), sim.campaign.fights.size(), sim.units.size()])
			worst.sort_custom(func(x, y): return x[0] > y[0])
			worst = worst.slice(0, 8)
	print("PROF avg %.2f ms/day over %d days" % [tot / (years * Simulation.DAYS_PER_YEAR), years * Simulation.DAYS_PER_YEAR])
	var ks := hist.keys()
	ks.sort()
	for k in ks:
		print("PROF hist %3d-%3d ms: %d" % [k, k + 10, hist[k]])
	for w in worst:
		var parts: Array = []
		for t in w[3]:
			parts.append("%s %.1f" % [t[1], t[0]])
		print("PROF worst %.1f ms day %d month_end=%s fights=%d units=%d | %s" % [w[0], w[1], str(w[2]), w[4], w[5], ", ".join(parts)])
	quit()
