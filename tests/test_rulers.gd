extends SceneTree
## Rulers: every nation has one, they age and die, the player's succession is a scene,
## event text fills the ruler's name, and the ruler survives a save.
##   godot --headless --path . -s res://tests/test_rulers.gd

var failures := 0


func check(cond: bool, label: String) -> void:
	print(("PASS " if cond else "FAIL ") + label)
	if not cond:
		failures += 1


func _init() -> void:
	var sim := Simulation.new()
	check(sim.setup() == OK, "rules and map load")
	check(sim.new_game("res://data/scenarios/ancient.json", "ROM", 777) == OK, "ancient as Rome")
	var me := sim.player_nation()
	var crowned := 0
	for n in sim.alive_nations():
		if not n.ruler.is_empty():
			crowned += 1
	check(crowned == sim.alive_nations().size(), "every nation has a ruler (%d)" % crowned)
	var first := String(me.ruler.get("name", ""))
	var age0 := int(me.ruler.get("age", 0))
	sim.end_turn()
	check(String(me.ruler.get("name", "")) != first or int(me.ruler.get("age", 0)) == age0 + 10,
		"the ruler ages ten years a turn, or was replaced")
	# force the throne to change hands
	# (an elected magistrate can also step down at term's end, which is no death scene, so try a few times)
	var found := {}
	for attempt in 20:
		sim.pending_events.clear()
		me.ruler["age"] = 79
		sim.end_turn()
		for pe in sim.pending_events:
			if pe["id"] == "new_ruler":
				found = pe
		if not found.is_empty():
			break
	check(not found.is_empty(), "the player's succession comes as a decision")
	var vars: Dictionary = found.get("vars", {})
	check(String(vars.get("ruler", "")) != "", "the decision names the new ruler (%s)" % vars.get("ruler", ""))
	check(int(me.ruler.get("age", 99)) < 79, "a new, younger ruler sits (%d)" % int(me.ruler.get("age", 0)))
	var has_mod := false
	for m in me.modifiers:
		if m.get("id") == "ruler":
			has_mod = true
	check(has_mod, "the ruler's traits act as a modifier")
	# trait effects
	sim.rulers.add_trait(me, "beloved")
	check(sim.rulers.has_trait(me, "beloved"), "an event can give a trait")
	check((me.ruler["traits"] as Array).size() <= 3, "at most three traits")
	# every ancient event resolves its text without a stray brace
	var ui_text_ok := true
	for ev in sim.rules.events:
		for key in ["title", "desc"]:
			var t := String(ev.get(key, ""))
			for p in [["이", "가"], ["가", "가"], ["은", "는"], ["는", "는"], ["을", "를"], ["를", "를"]]:
				t = t.replace("{ruler%s}" % p[0], "x")
			t = t.replace("{ruler}", "x").replace("{title}", "x").replace("{old의}", "x")
			if t.contains("{"):
				ui_text_ok = false
				print("  unfilled: ", ev["id"], " ", t)
	check(ui_text_ok, "event text has no unfilled names")
	# save and load keep the ruler
	var path := "user://test_rulers.json"
	check(sim.save_to(path) == OK, "save")
	var sim2 := Simulation.new()
	sim2.setup()
	check(sim2.load_from(path) == OK, "load")
	var me2 := sim2.player_nation()
	check(me2.ruler.get("name") == me.ruler.get("name") and me2.ruler.get("traits") == me.ruler.get("traits"),
		"the ruler survives a save")
	sim2.end_turn()
	check(not me2.ruler.is_empty(), "a turn after loading still has a ruler")
	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)
