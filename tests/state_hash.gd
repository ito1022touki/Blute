extends SceneTree
## A fingerprint of the world after N turns, to check that a speed-up changed nothing.
##   godot --headless --path . -s res://tests/state_hash.gd -- --turns=30 --seed=11
func _init() -> void:
	var turns := 30
	var seed := 11
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--turns="): turns = int(a.substr(8))
		if a.begins_with("--seed="): seed = int(a.substr(7))
	var sim := Simulation.new()
	sim.setup()
	sim.new_game("res://data/scenarios/ancient.json", "MAC", seed)
	for t in turns:
		sim.end_turn()
	var h := 0
	for u in sim.units:
		h = (h * 31 + int(u["id"]) * 7 + int(u["p"]) * 13 + int(round(float(u["hp"])))) % 1000000007
	for p in range(1, sim.controller.size()):
		h = (h * 31 + sim.controller[p]) % 1000000007
	print("STATE units=%d wars=%d hash=%d" % [sim.units.size(), sim.wars.size(), h])
	quit()
