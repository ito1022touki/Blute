extends SceneTree
## 사건 장면: a big notice glides the camera there and back.
##   godot --headless --path . -s res://tests/test_event_camera.gd

const EC := preload("res://scripts/ui/event_camera.gd")

var failures := 0


func check(cond: bool, label: String) -> void:
	print(("PASS " if cond else "FAIL ") + label)
	if not cond:
		failures += 1


func _run(ec, secs: float) -> void:
	var t := 0.0
	while t < secs:
		ec.step(0.05)
		t += 0.05


func _initialize() -> void:
	DisplayPrefs.set_int(EC.PREF, 1)
	var md := MapData.new()
	check(md.load_from("res://data/map/provinces.json", "res://data/map/province_ids.png") == OK or md.max_id > 0, "map loads")
	var sim := Simulation.new()
	check(sim.setup(md) == OK, "rules load")
	check(sim.new_game("res://data/scenarios/ancient.json", "ROM", 7) == OK, "ancient as Rome")

	var cam := MapCamera.new()
	root.add_child.call_deferred(cam)
	var world := Node2D.new()
	root.add_child.call_deferred(world)
	var ec = EC.new()
	root.add_child.call_deferred(ec)
	await process_frame
	await process_frame
	check(cam.is_inside_tree(), "camera in the tree")
	cam.setup(Vector2(md.width, md.height))
	ec.set_process(false)       # the test steps the clock itself
	ec.setup(cam, sim, md, world)
	var busy := [false]
	ec.busy_check = func(): return busy[0]

	# somewhere far from the place of the event
	var me := sim.player_nation()
	var home := Vector2(md.width * 0.2, md.height * 0.5)
	cam.position = home
	cam.zoom = Vector2.ONE * cam.min_zoom() * 1.7
	var home_zoom := cam.zoom
	var victim := 0
	for n in sim.nations.nations.values():
		if n != null and n.is_alive() and n.id != sim.player and n.capital > 0:
			victim = n.id
			break
	check(victim != 0, "a realm to fall")
	var vn := sim.nation(victim)

	# 1. a realm falls: the camera goes there
	sim.notify("%s 무너졌습니다" % vn.name, "world", [victim], vn.capital, "collapse")
	check(ec.state != ec.IDLE, "a collapse notice starts a scene")
	_run(ec, 0.7)
	var center: Vector2 = md.get_province(vn.capital)["center"]
	var d := absf(fposmod(cam.position.x - center.x + md.width * 0.5, md.width) - md.width * 0.5)
	check(d < 2.0, "camera is over the fallen capital (dx %.1f)" % d)
	check(cam.zoom.x > home_zoom.x, "camera zoomed in for the scene")
	check(ec._banner.visible and ec._label.text.contains(vn.name), "banner shows the line")
	check(ec._ring.visible, "ring marks the place")

	# 2. after the hold it comes back to exactly where it was
	_run(ec, EC.HOLD_TIME + EC.BACK_TIME + 0.2)
	check(ec.state == ec.IDLE, "scene over")
	check(cam.position == home and cam.zoom == home_zoom, "camera back at the same place and zoom")
	check(not ec._banner.visible and not ec._ring.visible, "banner and ring gone")

	# 3. a second big event within 30 s: no move
	sim.notify("또 다른 나라가 무너졌습니다", "world", [victim], vn.capital, "collapse")
	check(ec.state == ec.IDLE and cam.position == home, "second event within 30 s does not move the camera")
	_run(ec, EC.COOLDOWN)

	# 4. small news never moves it
	sim.notify("장군이 물러났습니다", "info", [me.id], me.capital)
	check(ec.state == ec.IDLE, "small news does not move the camera")

	# 5. busy player: skipped
	busy[0] = true
	sim.notify("수도 함락", "world", [victim], vn.capital, "capital_fall")
	check(ec.state == ec.IDLE, "no scene while the player is busy")
	busy[0] = false

	# 6. setting off: nothing
	DisplayPrefs.set_int(EC.PREF, 0)
	sim.notify("수도 함락", "world", [victim], vn.capital, "capital_fall")
	check(ec.state == ec.IDLE, "setting off disables the scene")
	DisplayPrefs.set_int(EC.PREF, 1)

	# 7. a key skips back at once
	sim.notify("%s 하나의 나라가 되었습니다" % vn.name, "world", [victim], vn.capital, "union")
	check(ec.state != ec.IDLE, "union starts a scene")
	_run(ec, 1.0)
	check(cam.position != home, "camera moved away")
	var key := InputEventKey.new()
	key.pressed = true
	key.keycode = KEY_SPACE
	ec._input(key)
	check(ec.state == ec.IDLE and cam.position == home and cam.zoom == home_zoom, "a key goes straight back")

	# 8. a realm takes a new name: the hook in history gives a place
	_run(ec, EC.COOLDOWN + 1.0)
	var before := sim.log_lines.size()
	var tids := []
	for t in sim.history.TRANSFORMS:
		tids.append(String(t["id"]))
	if not tids.is_empty():
		sim.history.transform(vn, String(tids[0]))
		var l: Dictionary = sim.log_lines[-1]
		check(sim.log_lines.size() > before and String(l.get("tag", "")) == "transform" and int(l.get("pid", -1)) == vn.capital, "transformation notice carries a place")
		check(ec.state != ec.IDLE, "transformation starts a scene")
		ec.skip()

	# 9. a neighbour's coup counts, a far realm's does not
	_run(ec, EC.COOLDOWN + 1.0)
	var near: Dictionary = ec._near_nations()
	var far := 0
	for n in sim.nations.nations.values():
		if n != null and n.is_alive() and n.id != sim.player and not near.has(n.id):
			far = n.id
			break
	check(not ec.wants("coup", [far]), "a far coup is only logged")
	if not near.is_empty():
		check(ec.wants("coup", [near.keys()[0]]), "a neighbour's coup is shown")

	# 10. a big moment window moves the map to the place, then gives it back
	ec.skip()
	cam.position = Vector2(1000, 900)
	cam.zoom = Vector2(1.7, 1.7)
	var home_p := cam.position
	var home_z := cam.zoom
	var far_pid := sim.player_nation().capital
	var mv := MomentView.new()
	root.add_child(mv)
	mv.play({"kind": "war", "title": "시험", "text": "시험"}, cam, Vector2(md.get_province(far_pid)["center"]) + Vector2(2500, 0))
	for i in 20:
		mv._process(0.1)
	check(cam.position.distance_to(home_p) > 50.0, "the moment moved the map")
	var ended := [false]
	mv.finished.connect(func(): ended[0] = true)
	for i in 40:
		if ended[0]:
			break
		mv._process(0.1)
	check(ended[0], "the moment ended")
	check(cam.position.distance_to(home_p) < 2.0 and cam.zoom.distance_to(home_z) < 0.01, "after the moment the map is back where the player was looking")

	# 11. a moment that cuts into an event scene returns to where the player was before both
	_run(ec, EC.COOLDOWN + 1.0)
	cam.position = Vector2(1400, 1000)
	cam.zoom = Vector2(1.5, 1.5)
	var home2 := cam.position
	ec.busy_check = Callable()
	check(ec.show_scene(far_pid, "시험 장면"), "an event scene starts")
	_run(ec, 0.4)
	var mv2 := MomentView.new()
	root.add_child(mv2)
	mv2.play({"kind": "war", "title": "시험", "text": "시험"}, cam, Vector2(md.get_province(far_pid)["center"]))
	check(ec.state == ec.IDLE, "the moment takes the camera from the event scene")
	var ended2 := [false]
	mv2.finished.connect(func(): ended2[0] = true)
	for i in 60:
		if ended2[0]:
			break
		mv2._process(0.1)
		_run(ec, 0.1)
	check(ended2[0] and cam.position.distance_to(home2) < 2.0, "after both, the map is back where the player was looking")

	DisplayPrefs.set_int(EC.PREF, 1)
	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)
