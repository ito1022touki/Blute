extends SceneTree
## Two computer nations at war in real time, nobody playing: how their armies
## behave on the front. Reports armies, divisions on the line, offensives,
## battles, land changing hands, and the signs of bad movement: divisions that
## turn back and forth (jitter) and divisions wandering alone far from any army.
##   godot --headless --path . -s res://tests/front_war.gd -- --a=PTO --b=SEL --years=2 --seed=3

func _init() -> void:
	var ta := "PTO"
	var tb := "SEL"
	var years := 2.0
	var seed := 3
	for x in OS.get_cmdline_user_args():
		if x.begins_with("--a="): ta = x.substr(4)
		if x.begins_with("--b="): tb = x.substr(4)
		if x.begins_with("--years="): years = float(x.substr(8))
		if x.begins_with("--seed="): seed = int(x.substr(7))
	var sim := Simulation.new()
	sim.setup()
	sim.realtime = true
	sim.new_game("res://data/scenarios/ancient.json", "", seed)
	var na := sim.nation_by_tag(ta)
	var nb := sim.nation_by_tag(tb)
	if na == null or nb == null:
		print("FAIL no such nations ", ta, " ", tb)
		quit(1)
		return
	sim.diplomacy.declare_war(na.id, nb.id)
	sim.ai.no_peace = OS.get_cmdline_user_args().has("--nopeace")
	var lands0 := {na.id: na.province_count, nb.id: nb.province_count}
	var units0 := {na.id: sim.military.land_units_of(na.id).size(), nb.id: sim.military.land_units_of(nb.id).size()}
	var b0 := sim.next_battle_id
	var last_target := {}     # uid -> last path end
	var prev_target := {}     # uid -> the one before
	var flips := 0
	var orders := 0
	var lonely_days := 0
	var offensives := {}
	var cut_days := {}
	var worst := 0.0
	var total := 0.0
	var days := int(years * Simulation.DAYS_PER_YEAR)
	var report_every := maxi(days / 8, 30)
	for i in days:
		var t0 := Time.get_ticks_usec()
		sim.advance_day()
		var dt := float(Time.get_ticks_usec() - t0) / 1000.0
		total += dt
		worst = maxf(worst, dt)
		for u in sim.units:
			var nid := int(u["n"])
			if nid != na.id and nid != nb.id or sim.military.is_naval(u):
				continue
			var path: Array = u["path"]
			if path.is_empty():
				continue
			var uid := int(u["id"])
			var tgt := int(path[-1])
			if int(last_target.get(uid, -1)) != tgt:
				orders += 1
				if int(prev_target.get(uid, -2)) == tgt:
					flips += 1          # sent back to where it was just going before
				prev_target[uid] = int(last_target.get(uid, -1))
				last_target[uid] = tgt
		if sim.diplomacy.at_war_with(na.id, nb.id):
			for u in sim.military.land_units_of(na.id) + sim.military.land_units_of(nb.id):
				if int(u.get("ar", 0)) == 0:
					lonely_days += 1
				var up := int(u["p"])
				if sim.controller[up] != int(u["n"]) and sim.military.supply_level(int(u["n"]), up) == 0:
					cut_days[int(u["n"])] = int(cut_days.get(int(u["n"]), 0)) + 1
		for a in sim.fronts.armies:
			if bool(a["go"]):
				offensives["%d:%d" % [int(a["id"]), int(a["arrow"])]] = true
		if (i + 1) % report_every == 0:
			var line := ""
			for n in [na, nb]:
				var on_line := 0
				var arm := sim.fronts.armies_of(n.id)
				var st := []
				for a in arm:
					st.append("%s vs%d go=%s fb=%s plan=%d r=%.2f n=%d" % [a["name"], int(a["vs"]), str(a["go"]), str(a["fb"]), int(a["plan"]), float(a.get("ratio", 0.0)), sim.fronts.units_in(a).size()])
					for u in sim.fronts.units_in(a):
						if int(u.get("fs", -1)) == int(u["p"]):
							on_line += 1
				var held := 0
				for q in range(1, sim.controller.size()):
					if sim.controller[q] == n.id:
						held += 1
				line += " | %s held=%d units=%d onLine=%d [%s]" % [n.tag, held, sim.military.land_units_of(n.id).size(), on_line, "; ".join(st)]
			print("day %d war=%s fights=%d%s" % [i + 1, str(sim.diplomacy.at_war_with(na.id, nb.id)), sim.campaign.fights.size(), line])
	if OS.get_cmdline_user_args().has("--debug"):
		for n in [na, nb]:
			for a in sim.fronts.armies_of(n.id):
				var info := sim.fronts.line_info(n.id, int(a["vs"])) if int(a["vs"]) != 0 else {"line": [], "across": []}
				print("ARMY %s %s vs%d arrow=%d(%s ctrl %d) line=%d across=%d" % [n.tag, a["name"], int(a["vs"]), int(a["arrow"]), sim.place_name(int(a["arrow"])) if int(a["arrow"]) > 0 else "-", sim.controller[int(a["arrow"])] if int(a["arrow"]) > 0 else 0, (info["line"] as Array).size(), (info["across"] as Array).size()])
				for u in sim.fronts.units_in(a):
					var foes := 0
					for q in sim.neighbors_of(int(u["p"])):
						if sim.diplomacy.at_war_with(n.id, sim.controller[q]):
							foes += 1
					print("  u%d %s p=%d(%s ctrl=%d) fs=%d path=%s atk=%d fight=%s rt=%d org=%.2f hp=%d hostileNb=%d siege=%d" % [int(u["id"]), sim.military.unit_def(u)["name"], int(u["p"]), sim.place_name(int(u["p"])), sim.controller[int(u["p"])], int(u.get("fs", -1)), str(u["path"]), int(u.get("atk", 0)), str(sim.campaign.in_fight(u)), int(u.get("rt", 0)), sim.campaign.org_ratio(u), int(u["hp"]), foes, sim.siege[int(u["p"])]])
	var battles := sim.next_battle_id - b0
	print("RESULT %s prov %d->%d units %d->%d | %s prov %d->%d units %d->%d" % [ta, lands0[na.id], na.province_count, units0[na.id], sim.military.land_units_of(na.id).size(),
		tb, lands0[nb.id], nb.province_count, units0[nb.id], sim.military.land_units_of(nb.id).size()])
	print("RESULT cut_off_unit_days %s=%d %s=%d" % [na.tag, int(cut_days.get(na.id, 0)), nb.tag, int(cut_days.get(nb.id, 0))])
	print("RESULT battles=%d offensives=%d orders=%d flips=%d (%.1f%%) lonely_unit_days=%d" % [battles, offensives.size(), orders, flips, 100.0 * flips / maxf(orders, 1.0), lonely_days])
	print("RESULT day avg %.2f ms worst %.1f ms" % [total / days, worst])
	quit()
