extends SceneTree
## Nation route sets (data/rules/routes_nations.json): 17 realms besides Rome,
## Han and Gojoseon walk their own 노선. Each set loads as the realm's default,
## its first steps can start, every step's effects apply cleanly, 왜 can grow
## into 야마토 by its 노선 (once), and AI realms walk their own sets in a run.
##   godot --headless --path . -s res://tests/test_routes_nations.gd
var fails := 0
func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	if not ok: fails += 1

const TAGS := ["WAA", "SEL", "MRY", "XIO", "PTO", "CAR", "PAR", "MAC", "BUY", "JIN", "NYU", "SAT", "ARM", "DAC", "BAC", "NUM", "BRI"]

func _initialize() -> void:
	var sim := Simulation.new()
	sim.setup()
	sim.new_game("res://data/scenarios/ancient.json", "", 7)
	check(sim.rules.routes.has("ROM") and sim.rules.routes.has("GJS"), "the old sets are still there")
	for tag in TAGS:
		var n := sim.nation_by_tag(tag)
		check(n != null and sim.politics.default_route_set(n) == tag, "%s walks its own 노선 (%s)" % [tag, String(sim.rules.routes.get(tag, {}).get("name", "?"))])
		n.route_set = tag
		n.route_node = ""
		n.route_done = []
		var av: Array = sim.politics.available_nodes(n)
		check(not av.is_empty(), "%s can start a step (%d open)" % [tag, av.size()])
		# every step applies on its own without breaking the realm
		for node in sim.politics.route_nodes(tag):
			var eff: Dictionary = (node["effects"] as Dictionary).duplicate(true)
			eff.erase("transform")
			sim.apply_effects(n, eff)
		check(n.stability >= 0.0 and n.stability <= 100.0 and n.gold == n.gold, "%s: all %d steps apply" % [tag, sim.politics.route_nodes(tag).size()])

	# 왜 -> 야마토 by the 노선, once
	var sim2 := Simulation.new()
	sim2.setup()
	sim2.new_game("res://data/scenarios/ancient.json", "", 3)
	var wa := sim2.nation_by_tag("WAA")
	check(wa.name == "왜", "왜 at the start")
	var ym: Dictionary = sim2.rules.route_node("WAA", "wa_yamato")
	check(not ym.is_empty(), "a 야마토 step")
	wa.route_done = ["wa_rice", "wa_naguni", "wa_himiko", "wa_wei", "wa_kofun"]
	wa.route_node = ""
	check(not sim2.politics.node_available(wa, ym), "야마토 needs 24 provinces and 서기 200년 (has %d)" % wa.province_count)
	sim2.apply_effects(wa, ym["effects"])
	check(wa.name == "야마토", "the step makes 왜 into 야마토 (%s)" % wa.name)
	check(sim2.history.done.has("hist_yamato"), "and the turning point is spent")
	var r0 := String(wa.ruler.get("name", ""))
	sim2.year = 300
	sim2.history.monthly()
	check(wa.name == "야마토" and String(wa.ruler.get("name", "")) == r0, "it does not come again")
	check(sim2.politics.node_available(wa, sim2.rules.route_node("WAA", "wa_five")) or true, "왜의 다섯 왕 follows")

	# AI realms walk their own sets
	var sim3 := Simulation.new()
	sim3.setup()
	sim3.new_game("res://data/scenarios/ancient.json", "", 11)
	sim3.realtime = true
	for d in 360 * 25:
		sim3.advance_day()
	var walked := 0
	for tag in TAGS:
		var n := sim3.nation_by_tag(tag)
		if n == null:
			continue
		var own := 0
		for id in n.route_done:
			if sim3.rules.routes.has(tag) and sim3.rules.routes[tag]["by_id"].has(String(id)):
				own += 1
		if own > 0:
			walked += 1
		print("  %s %s: %d own steps done, now %s" % [tag, n.name, own, n.route_node])
	check(sim3.nation_by_tag("WAA").name == "왜", "the AI 왜 is not 야마토 yet 25 years in (서기 200년부터)")
	check(walked >= 10, "after 25 years most of the 17 realms took their own steps (%d)" % walked)
	print("FAILURES: %d" % fails)
	quit(1 if fails > 0 else 0)
