extends SceneTree
## The world on its own in real time, with historical mode on or off: which
## wars start, how many of them history really had, and which realms change
## name when their year comes.
##   godot --headless --path . -s res://tests/history_run.gd -- --years=20 --seed=3 [--off] [--jump=250]

func _init() -> void:
	var years := 20.0
	var seed := 3
	var off := false
	var jump := 0.0
	for x in OS.get_cmdline_user_args():
		if x.begins_with("--years="): years = float(x.substr(8))
		if x.begins_with("--seed="): seed = int(x.substr(7))
		if x == "--off": off = true
		if x.begins_with("--jump="): jump = float(x.substr(7))
	var sim := Simulation.new()
	sim.setup()
	sim.realtime = true
	sim.new_game("res://data/scenarios/ancient.json", "", seed)
	sim.history.on = not off
	if jump != 0.0:
		sim.year0 = jump
		sim.year = jump
	var seen := {}
	var total := 0
	var hist := 0
	var lines := []
	var days := int(years * Simulation.DAYS_PER_YEAR)
	for i in days:
		sim.advance_day()
		if i % 30 != 0:
			continue
		for w in sim.wars:
			if seen.has(int(w["id"])):
				continue
			seen[int(w["id"])] = true
			var a := sim.nation(int(w["attackers"][0]))
			var b := sim.nation(int(w["defenders"][0]))
			if a == null or b == null:
				continue
			total += 1
			var is_h := false
			for g in History.GOALS.get(a.tag, []):
				if g[0] == b.tag and sim.year >= float(g[1]) - 1 and sim.year <= float(g[2]) + 1:
					is_h = true
			if is_h:
				hist += 1
			lines.append("%s %s -> %s%s" % [sim.years_label(), a.tag, b.tag, "  (역사)" if is_h else ""])
	for l in lines:
		print(l)
	var names := []
	for t in ["ROM", "HAN", "GJS", "PAR", "CAR", "MAC", "XIO"]:
		var n := sim.nation_by_tag(t)
		names.append("%s=%s(%d)" % [t, n.name if n else "?", n.province_count if n else 0])
	print("RESULT wars=%d historical=%d share=%.0f%%" % [total, hist, 100.0 * hist / maxf(total, 1)])
	print("RESULT ", " ".join(names), " done=", sim.history.done.keys())
	quit(0)
