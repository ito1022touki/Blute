extends SceneTree
## Game difficulty: easy lifts the player, hard lifts everyone else; both survive a save.
var fails := 0
func ok(c: bool, what: String) -> void:
	if not c:
		fails += 1
		print("FAIL: ", what)
	else:
		print("ok: ", what)

func _init() -> void:
	for lv in 3:
		var sim := Simulation.new()
		sim.setup()
		sim.new_game("res://data/scenarios/ancient.json", "MAC", 5)
		var me := sim.nation_by_tag("MAC")
		var rom := sim.nation_by_tag("ROM")
		var t0 := sim.stat(me, "tax")
		var r0 := sim.stat(rom, "tax")
		sim.apply_difficulty(me.id, lv)
		var dt := sim.stat(me, "tax") - t0
		var dr := sim.stat(rom, "tax") - r0
		if lv == 0:
			ok(dt > 0.2 and absf(dr) < 0.001, "easy: player +tax, others unchanged")
		elif lv == 1:
			ok(absf(dt) < 0.001 and absf(dr) < 0.001, "normal: nothing changes")
		else:
			ok(absf(dt) < 0.001 and dr > 0.1, "hard: others +tax, player unchanged")
		var grace: int = sim.ai._player_grace_days()
		ok(grace == (20 * 360 if lv == 0 else 720), "level %d: the player is left alone for %d days" % [lv, grace])
		sim.end_turn()
		var path := "user://test_difficulty.json"
		sim.save_to(path)
		var s2 := Simulation.new()
		s2.setup()
		s2.load_from(path)
		ok(absf(s2.stat(s2.nation_by_tag("MAC"), "tax") - sim.stat(me, "tax")) < 0.001, "level %d survives a save" % lv)
	print("FAILURES: ", fails)
	quit()
