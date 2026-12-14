extends SceneTree
## Sound: every file loads, effects play, music loops and cross-fades, volumes persist.
##   godot --headless --path . -s res://tests/test_sound.gd

var failures := 0


func check(cond: bool, label: String) -> void:
	print(("PASS " if cond else "FAIL ") + label)
	if not cond:
		failures += 1


func _init() -> void:
	var s := Sfx.new()
	root.add_child(s)
	await process_frame
	check(Sfx.inst == s, "one sound node for the game")
	var missing := []
	for n in Sfx.FX:
		if not s._streams.has(n):
			missing.append(n)
	check(missing.is_empty(), "all %d effects load %s" % [Sfx.FX.size(), str(missing)])
	for t in ["music_peace", "music_war"]:
		var st = s._streams.get(t)
		check(st is AudioStreamOggVorbis and st.loop, "%s loads and loops (%.0f s)" % [t, st.get_length() if st else 0.0])
	Sfx.play("click")
	check(s._pool.any(func(p): return p.playing and p.stream == s._streams["click"]), "a click plays")
	Sfx.play("click")
	check(s._pool.filter(func(p): return p.playing).size() == 1, "two clicks at once are one sound")
	Sfx.music("peace")
	check(s._music[s._front].playing and s._track == "peace", "peace music starts")
	Sfx.music("war")
	check(s._music[s._front].stream == s._streams["music_war"], "war music takes over")
	for i in 200:
		await process_frame
	var b := Button.new()
	root.add_child(b)
	await process_frame
	check(b.pressed.get_connections().size() > 0, "a new button gets a click")
	var keep: float = s.vol["music"]
	s.set_volume("music", 0.3)
	var s2 := Sfx.new()
	s2._load_settings()
	check(is_equal_approx(s2.vol["music"], 0.3), "the music volume is kept between games")
	s.set_volume("music", keep)
	s2.free()
	s.set_muted(true)
	check(AudioServer.is_bus_mute(0), "M mutes everything")
	s.set_muted(false)
	check(not AudioServer.is_bus_mute(0), "and brings it back")
	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)
