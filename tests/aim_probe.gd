extends SceneTree
## Aim calibration: lets the AI play a people's nation for 1,000 years and
## prints the aims at a few points.  -- godot --headless --path . -s res://tests/aim_probe.gd -- --tag=GJS --turns=100 --ai=1
func _initialize() -> void:
	var tag := "GJS"
	var turns := 100
	var use_ai := true
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--tag="): tag = a.substr(6)
		if a.begins_with("--turns="): turns = int(a.substr(8))
		if a.begins_with("--ai="): use_ai = a.substr(5) == "1"
	var sim := Simulation.new()
	sim.setup()
	sim.new_game("res://data/scenarios/ancient.json", tag, 777)
	var eth: Ethnicity = sim.ethnicity
	eth.chron_begin(sim.player)
	var t0 := Time.get_ticks_msec()
	for i in turns + 1:
		if i in [0, 10, 25, 50, 75, 100]:
			var parts: Array = []
			for a in eth.aims():
				parts.append("%s=%.2f" % [String(a["id"]).substr(0, 4), float(a["value"])])
			var tot := eth.aims_total()
			var pn := sim.player_nation()
			print("AIM %s t%d %s | %d/%d %s | alive=%s prov=%d" % [tag, i, " ".join(parts), int(tot[0]), int(tot[1]), tot[2], str(pn != null and pn.is_alive()), pn.province_count if pn != null else 0])
		if i == turns:
			break
		var pn2 := sim.player_nation()
		if use_ai and pn2 != null and pn2.is_alive():
			sim.ai.plan(pn2)
		sim.end_turn()
	print("AIM %s done in %d s" % [tag, (Time.get_ticks_msec() - t0) / 1000])
	quit()
