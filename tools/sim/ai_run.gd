extends SceneTree
## AI-against-AI run for balance: every nation is played by the computer.
## Prints the mix of governments and what kinds of upheaval happened.
##   godot --headless --path . -s res://tools/sim/ai_run.gd -- [--turns=100] [--seed=1]

func _init() -> void:
	var turns := 100
	var seed_value := 1
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--turns="):
			turns = int(a.substr(8))
		elif a.begins_with("--seed="):
			seed_value = int(a.substr(7))
	var sim := Simulation.new()
	sim.setup()
	sim.new_game("res://data/scenarios/ancient.json", "", seed_value)
	var t0 := Time.get_ticks_msec()
	_report(sim, "start")
	for i in turns:
		sim.end_turn()
		if (i + 1) % 20 == 0:
			_report(sim, "turn %d" % (i + 1))
	var kinds := {}
	for n in sim.nations.nations.values():
		for h in n.history:
			var k: String = String(h["text"]).split(":")[0]
			kinds[k] = int(kinds.get(k, 0)) + 1
	print("upheavals: ", kinds)
	var biggest := sim.alive_nations()
	biggest.sort_custom(func(a, b): return a.province_count > b.province_count)
	var top := []
	for n in biggest.slice(0, 8):
		top.append("%s %d (%s)" % [n.name, n.province_count, sim.rules.ideology_name(n.gov)])
	print("largest: ", ", ".join(top))
	print("time %d ms" % (Time.get_ticks_msec() - t0))
	quit()


func _report(sim: Simulation, label: String) -> void:
	var govs := {}
	var land := {}
	for n in sim.alive_nations():
		govs[n.gov] = int(govs.get(n.gov, 0)) + 1
		land[n.gov] = int(land.get(n.gov, 0)) + n.province_count
	var parts := []
	for k in govs:
		parts.append("%s %d (땅 %d)" % [sim.rules.ideology_name(k), govs[k], land[k]])
	print("%s %s: %d nations, %s" % [label, sim.years_label(), sim.alive_nations().size(), ", ".join(parts)])
