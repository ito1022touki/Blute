extends SceneTree
## Real time, nobody playing: run the world for some years and report what the
## war looked like: battles (who won, how long, why), sieges, armies, wars, and
## how long a day, a month and the ten-year step take.
##   godot --headless --path . -s res://tests/realtime_run.gd -- --years=10 --seed=3 [--player=ROM]
func _init() -> void:
	var years := 10
	var seed := 3
	var tag := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--years="): years = int(a.substr(8))
		if a.begins_with("--seed="): seed = int(a.substr(7))
		if a.begins_with("--player="): tag = a.substr(9)
	var sim := Simulation.new()
	sim.setup()
	sim.realtime = true
	sim.new_game("res://data/scenarios/ancient.json", tag, seed)
	var t_day := 0.0
	var t_month := 0.0
	var t_decade := 0.0
	var worst := 0.0
	var worst_day := 0
	var days := years * Simulation.DAYS_PER_YEAR
	var battles0 := sim.next_battle_id
	var fights_max := 0
	var wars_seen := {}
	var lands0 := {}
	for n in sim.alive_nations():
		lands0[n.id] = n.province_count
	for i in days:
		var t0 := Time.get_ticks_usec()
		sim.advance_day()
		var dt := float(Time.get_ticks_usec() - t0) / 1000.0
		if sim.day % Simulation.DAYS_PER_MONTH == 0:
			if sim.month_index() % Simulation.MONTHS_PER_TURN == 0:
				t_decade += dt
			else:
				t_month += dt
		else:
			t_day += dt
		if dt > worst:
			worst = dt
			worst_day = sim.day
		fights_max = maxi(fights_max, sim.campaign.fights.size())
		for w in sim.wars:
			wars_seen[int(w["id"])] = true
	var months := years * 12
	print("RT %d years: %s" % [years, sim.date_label()])
	print("RT time: day avg %.2f ms, month avg %.1f ms, decade total %.0f ms, worst %.0f ms on day %d" % [
		t_day / maxf(days - months, 1), t_month / maxf(months, 1), t_decade, worst, worst_day])
	print("RT units=%d wars now=%d wars seen=%d fights now=%d max at once=%d battles=%d recruits queued=%d" % [
		sim.units.size(), sim.wars.size(), wars_seen.size(), sim.campaign.fights.size(), fights_max,
		sim.next_battle_id - battles0, sim.recruit_queue.size()])
	var shown := 0
	for b in sim.battles:
		if not b.get("realtime", false):
			continue
		var w: Dictionary = b["a"] if b["winner"] == "a" else b["d"]
		var l: Dictionary = b["d"] if b["winner"] == "a" else b["a"]
		print("  BATTLE %s %s (%s, %d days): %s %d units beat %s %d units, losses %.0f/%.0f, why: %s" % [
			b["year"], b["place"], b["terrain"], int(b.get("days", 0)), w["name"], int(w["count"]), l["name"], int(l["count"]),
			float(w["loss"]), float(l["loss"]), b.get("why", "")])
		shown += 1
	var growth := []
	for n in sim.alive_nations():
		growth.append([n.province_count - int(lands0.get(n.id, 0)), n.name, n.province_count, sim.military.units_of(n.id).size(), int(n.gold)])
	growth.sort_custom(func(a, b): return a[0] > b[0])
	for g in growth.slice(0, 6):
		print("  GAIN %+d %s: %d provinces, %d units, gold %d" % g)
	for g in growth.slice(growth.size() - 4):
		print("  LOSS %+d %s: %d provinces, %d units, gold %d" % g)
	var p := sim.player_nation()
	if p != null:
		print("RT player %s: gold %.0f, manpower %.0f, production %.0f, units %d, stability %.0f" % [p.name, p.gold, p.manpower, p.production, sim.military.units_of(p.id).size(), p.stability])
	quit()
