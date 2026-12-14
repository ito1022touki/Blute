extends SceneTree
## How long the computer takes for each turn, start to finish of an age.
func _init() -> void:
	var sim := Simulation.new()
	var t0 := Time.get_ticks_msec()
	sim.setup()
	sim.new_game("res://data/scenarios/ancient.json", "ROM", 4242)
	print("setup+new game ms: ", Time.get_ticks_msec() - t0)
	var worst := 0
	var total := 0
	for i in 70:
		var s := Time.get_ticks_msec()
		sim.end_turn()
		var d := Time.get_ticks_msec() - s
		total += d
		worst = maxi(worst, d)
		if i % 10 == 9:
			print("turn %d: %d ms" % [i + 1, d])
	print("average %d ms, worst %d ms" % [total / 70, worst])
	quit()
