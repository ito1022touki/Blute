extends SceneTree
## 30 turns as one nation, played by the AI's rules (a stand-in for an active player),
## measuring how often something happens that the player sees or must decide.
##   godot --headless --path . -s res://tests/fun_check.gd -- --nation=ROM [--turns=30] [--passive]
func _init() -> void:
	var tag := "ROM"
	var turns := 30
	var passive := false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--nation="): tag = a.substr(9)
		if a.begins_with("--turns="): turns = int(a.substr(8))
		if a == "--passive": passive = true
	var sim := Simulation.new()
	sim.setup()
	sim.new_game("res://data/scenarios/ancient.json", tag, 777)
	var me := sim.player_nation()
	var c := {"offers": 0, "events": 0}   # a dictionary: lambdas copy plain numbers
	sim.peace_offered.connect(func(_o): c["offers"] += 1)
	sim.event_fired.connect(func(nid, _e): if nid == me.id: c["events"] += 1)
	var quiet := 0
	var longest_quiet := 0
	var run := 0
	var decisions_by_turn := []
	var notices_total := 0
	var big_total := 0
	var war_turns := 0
	var my_battles := 0
	var timeline := []
	var start_prov := me.province_count
	for t in turns:
		var seen := sim.log_lines.size()
		var ev0: int = c["events"]
		var of0: int = c["offers"]
		var amb0: int = sim.legacy.data[me.id]["done"].size()
		if not passive:
			sim.ai.plan(me)
		sim.end_turn()
		# answer what the player would have been asked
		while not sim.pending_events.is_empty():
			sim.politics.choose_event_option(0, 0)
		for o in sim.pending_peace.duplicate():
			sim.pending_peace.erase(o)
		var notices := 0
		var big := 0
		var lines := []
		for i in range(seen, sim.log_lines.size()):
			var l: Dictionary = sim.log_lines[i]
			if AlertRules.is_notice(l):
				notices += 1
				lines.append(String(l["text"]).left(46))
			if AlertRules.big_pause(l, sim.player):
				big += 1
			if String(l.get("kind", "")) == "battle" and me.id in l.get("about", []):
				my_battles += 1
		var amb_now: int = sim.legacy.data[me.id]["done"].size()
		var decisions: int = (c["events"] - ev0) + (c["offers"] - of0) + big + (amb_now - amb0)
		notices_total += notices
		big_total += big
		if sim.diplomacy.is_at_war(me.id): war_turns += 1
		decisions_by_turn.append(decisions)
		if notices == 0 and decisions == 0:
			quiet += 1
			run += 1
			longest_quiet = maxi(longest_quiet, run)
		else:
			run = 0
		timeline.append("%s %s  알림 %d 결정 %d  %s" % [sim.years_label(), "전쟁" if sim.diplomacy.is_at_war(me.id) else "평화", notices, decisions, " / ".join(lines.slice(0, 2))])
	for l in timeline: print("  ", l)
	print("nation %s (%s), %d turns%s" % [me.name, tag, turns, " passive" if passive else ""])
	print("quiet turns (nothing at all) %d, longest quiet run %d" % [quiet, longest_quiet])
	print("notices %d (%.1f a turn), big pauses %d, events %d, peace offers %d" % [notices_total, notices_total / float(turns), big_total, c["events"], c["offers"]])
	print("turns at war %d, battles touching us %d, ambitions done %d" % [war_turns, my_battles, sim.legacy.data[me.id]["done"].size()])
	print("provinces %d -> %d, fame %.0f, rank %d" % [start_prov, me.province_count, sim.legacy.score(me.id), sim.legacy.rank_of(me.id)])
	quit()
