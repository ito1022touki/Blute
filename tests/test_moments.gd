extends SceneTree
## Big moments: which news takes the whole screen, and that a captured capital
## is news at all.
var fails := 0

func ok(c: bool, what: String) -> void:
	if not c:
		fails += 1
		print("FAIL: ", what)
	else:
		print("ok: ", what)


func _init() -> void:
	var sim := Simulation.new()
	sim.setup()
	sim.new_game("res://data/scenarios/ancient.json", "MAC", 11)
	var me := sim.nation_by_tag("MAC")
	var foe := sim.nation_by_tag("THR")
	sim.player = me.id
	# a war we are declared on
	sim.diplomacy.declare_war(foe.id, me.id)
	var l: Dictionary = sim.log_lines[-1]
	ok(String(l["tag"]) == "war_declared", "declaring war is logged")
	var mo := MomentView.classify(l, sim)
	ok(String(mo.get("kind", "")) == "war" and int(mo["pri"]) >= 90, "a war on us is a grave moment")
	ok(String(mo["title"]).contains(foe.name), "it names who declared")
	# our own declaration is a moment too, but a lesser one
	var third := sim.nation_by_tag("ILL")
	if third != null:
		sim.diplomacy.declare_war(me.id, third.id)
		var m2 := MomentView.classify(sim.log_lines[-1], sim)
		ok(String(m2.get("kind", "")) == "war_ours" and int(m2["pri"]) < 90, "our own declaration is lesser")
	# their capital taken
	var cap := foe.capital
	var n0 := sim.log_lines.size()
	sim.military.capture(cap, me.id)
	var found := {}
	for i in range(n0, sim.log_lines.size()):
		if String(sim.log_lines[i]["tag"]) == "capital_fall":
			found = sim.log_lines[i]
	ok(not found.is_empty(), "a fallen capital is news")
	var m3 := MomentView.classify(found, sim)
	ok(String(m3.get("kind", "")) == "capital_taken", "taking their capital is our moment")
	# a plain city is not
	var plain := 0
	for p in sim.provinces_of(foe.id):
		if p != cap:
			plain = p
			break
	n0 = sim.log_lines.size()
	sim.military.capture(plain, me.id)
	var any := false
	for i in range(n0, sim.log_lines.size()):
		if String(sim.log_lines[i]["tag"]) == "capital_fall":
			any = true
	ok(not any, "an ordinary province is no capital news")
	# routine news is never a moment
	ok(MomentView.classify({"tag": "", "kind": "info", "about": [me.id], "text": "x"}, sim).is_empty(), "routine news stays small")
	ok(MomentView.classify({"tag": "election", "kind": "politics", "about": [me.id], "text": "x"}, sim).is_empty(), "an election is not a moment")
	# in spectator mode nothing takes the screen
	sim.player = 0
	ok(MomentView.classify(l, sim).is_empty(), "no moments while only watching")
	sim.player = me.id
	# a long run: moments stay rare
	var counts := {}
	var per_turn := {}
	sim.notified.connect(func(_t, _k):
		var mm := MomentView.classify(sim.log_lines[-1], sim)
		if not mm.is_empty():
			counts[mm["kind"]] = int(counts.get(mm["kind"], 0)) + 1
			per_turn[sim.turn] = true)
	for t in 40:
		sim.end_turn()
	print("moment candidates over 40 turns: ", counts, " on ", per_turn.size(), " turns")
	ok(per_turn.size() <= 30, "most turns pass without a moment")
	print("FAILURES ", fails)
	quit(1 if fails > 0 else 0)
