extends SceneTree
## Which events a player sees over one age, and how often the same one comes back.
func _init() -> void:
	var tag := "ROM"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--nation="): tag = a.substr(9)
	var sim := Simulation.new()
	sim.setup()
	sim.new_game("res://data/scenarios/ancient.json", tag, 99)
	var seen := {}
	var order := []
	sim.event_fired.connect(func(nid, ev):
		if nid == sim.player:
			seen[ev["id"]] = int(seen.get(ev["id"], 0)) + 1
			order.append("%d:%s" % [sim.turn, ev["id"]]))
	for i in 70:
		while not sim.pending_events.is_empty():
			sim.politics.choose_event_option(0, 0)
		sim.end_turn()
		if i % 6 == 0:
			var me := sim.nation(sim.player)
			prints("t", i, "prov", me.province_count, "alive", me.is_alive(), "war", sim.diplomacy.is_at_war(me.id))
	print("events seen %d, distinct %d" % [order.size(), seen.size()])
	print(seen)
	print(" ".join(order))
	quit()
