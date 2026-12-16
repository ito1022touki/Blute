extends SceneTree
## Left-button drags on the map: box select, offensive arrow from a division,
## painted front stretch, painted fallback line, a plain click still answering
## an army tool, and Esc cancelling a drag. Mouse events are fed to the viewport.

var fails := 0
var main: Node


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	if not ok:
		fails += 1


func scr(world: Vector2) -> Vector2:
	return main.get_viewport().get_canvas_transform() * world


func press(at: Vector2, down: bool, shift := false) -> void:
	var e := InputEventMouseButton.new()
	e.shift_pressed = shift
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = down
	e.position = at
	e.global_position = at
	main.get_viewport().push_input(e, true)


func move(at: Vector2) -> void:
	var e := InputEventMouseMotion.new()
	e.position = at
	e.global_position = at
	main.get_viewport().push_input(e, true)


## press, drag through the points, release, all in one frame
func drag(pts: Array) -> void:
	move(pts[0])          # the pointer is there before the button goes down, as with a hand
	press(pts[0], true)
	for i in range(1, pts.size()):
		var a: Vector2 = pts[i - 1]
		var b: Vector2 = pts[i]
		for k in range(1, 9):
			move(a.lerp(b, k / 8.0))
	press(pts[-1], false)


## Nothing of the interface under this point (a click there reaches the map).
func clear_of_ui(at: Vector2) -> bool:
	move(at)
	await process_frame
	var c: Control = main.get_viewport().gui_get_hovered_control()
	return c == null


func center(pid: int) -> Vector2:
	return main.map_data.get_province(pid)["center"]


func _initialize() -> void:
	DisplayPrefs._ints["war_style"] = 1     # fronts, arrows and fallback lines live in 전쟁: 자세히
	root.size = Vector2i(1600, 900)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	main._on_start("res://data/scenarios/ancient.json")
	await process_frame
	var sim: Simulation = main.sim
	var han := sim.nation_by_tag("HAN")
	var xio := sim.nation_by_tag("XIO")
	main._on_nation_chosen(han.id)
	await process_frame
	sim.diplomacy.declare_war(han.id, xio.id)
	var ids := []
	for u in sim.military.land_units_of(han.id):
		ids.append(int(u["id"]))
	var a := sim.fronts.create(han.id, ids)
	sim.fronts.set_front(a, xio.id)
	for k in 30:
		main._rt_day()
	main.ui._clear(main.ui._dialog_layer)
	main.ui._moment_pick = {}
	if main.ui._moment_view != null and is_instance_valid(main.ui._moment_view):
		main.ui._moment_view.free()
	main.ui._moment_view = null
	var us := sim.fronts.units_in(a)
	check(us.size() >= 3, "Han has an army of %d divisions" % us.size())
	# look at the army from close by
	var mid := Vector2.ZERO
	for u in us:
		mid += sim.campaign.visual_pos(u, sim.day_frac)
	mid /= us.size()
	main.camera.position = mid
	main.camera.zoom = Vector2(1.2, 1.2)
	await process_frame
	await process_frame
	var vp := Vector2(main.get_viewport().get_visible_rect().size)
	var safe := Rect2(vp * Vector2(0.25, 0.18), vp * Vector2(0.5, 0.5))

	# 1. box select: a box around every division that shows in the safe middle
	var inside := []
	for u in sim.units:
		if int(u["n"]) == han.id and safe.has_point(scr(sim.campaign.visual_pos(u, sim.day_frac))):
			inside.append(int(u["id"]))
	main.unit_layer.selected_ids.clear()
	drag([safe.position, safe.end])
	var got: Array = main.unit_layer.selected_ids.keys()
	check(not inside.is_empty() and got.size() >= inside.size(), "box picks the %d divisions inside (got %d)" % [inside.size(), got.size()])
	var stray := 0
	for uid in got:
		if not inside.has(int(uid)):
			var su := sim.military.find_unit(int(uid))
			if not safe.grow(6).has_point(scr(sim.campaign.visual_pos(su, sim.day_frac))):
				stray += 1
	check(stray == 0, "box picks nothing outside it (%d strays)" % stray)

	# 2. arrow: grab a division of the army, drop on enemy land across the line
	var info: Dictionary = sim.fronts.army_line_info(a)
	var across: Array = info["across"]
	check(not across.is_empty(), "the army faces enemy land")
	# a division and a target the player can reach: on the map, not under a panel
	var grab: Dictionary = {}
	for u in us:
		var at := scr(sim.campaign.visual_pos(u, sim.day_frac))
		if Rect2(Vector2(40, 120), vp - Vector2(80, 360)).has_point(at) and await clear_of_ui(at):
			grab = u
			break
	var tgt := -1
	if not grab.is_empty():
		var best := INF
		for q in across:
			var at2 := scr(center(int(q)))
			if Rect2(Vector2(40, 120), vp - Vector2(80, 360)).has_point(at2) and main.map_view.province_at_world(center(int(q))) == int(q) and await clear_of_ui(at2):
				var d := at2.distance_to(scr(sim.campaign.visual_pos(grab, sim.day_frac)))
				if d < best:
					best = d
					tgt = int(q)
	check(not grab.is_empty() and tgt > 0, "a division and an enemy province are on screen")
	if tgt > 0:
		drag([scr(sim.campaign.visual_pos(grab, sim.day_frac)), scr(center(tgt))])
		check(int(a["arrow"]) == tgt, "dragging from the army to enemy land sets the arrow (%d, wanted %d)" % [int(a["arrow"]), tgt])
		check(main.ui.army_bar.sel == int(a["id"]), "the army is picked in the bar")

	# 3. front: arm the tool, drag along two neighbouring provinces of the line
	var full: Array = sim.fronts.front_line(han.id, xio.id)
	var p1 := -1
	var p2 := -1
	for p in full:
		if not Rect2(Vector2(40, 120), vp - Vector2(80, 360)).has_point(scr(center(int(p)))):
			continue
		if main.map_view.province_at_world(center(int(p))) != int(p):
			continue
		for q in sim.neighbors_of(int(p)):
			if full.has(q) and main.map_view.province_at_world(center(q)) == q and Rect2(Vector2(40, 120), vp - Vector2(80, 360)).has_point(scr(center(q))):
				p1 = int(p)
				p2 = q
				break
		if p1 > 0:
			break
	check(p1 > 0, "two neighbouring line provinces on screen")
	if p1 > 0:
		main._army_command("front", int(a["id"]))
		drag([scr(center(p1)), scr(center(p2))])
		var seg: Array = a.get("seg", [])
		check(seg.has(p1) and seg.has(p2), "the painted stretch holds both provinces (%s)" % str(seg))
		check(seg.size() < full.size(), "the stretch is shorter than the whole border (%d < %d)" % [seg.size(), full.size()])
		check(sim.fronts.army_line(a).size() == seg.size(), "the army's line is the stretch")
		check(int(a["vs"]) == xio.id, "the stretch faces the Xiongnu")
	# 4. a plain click with the tool armed still takes the whole border
	main._army_command("front", int(a["id"]))
	if tgt > 0:
		press(scr(center(tgt)), true)
		press(scr(center(tgt)), false)
		check(not a.has("seg") and int(a["vs"]) == xio.id, "a click takes the whole border again")
	# 5. fallback: paint over two of our own provinces behind the line
	var own := []
	for p in sim.provinces_of(han.id):
		if full.has(p) or main.map_view.province_at_world(center(p)) != p:
			continue
		if Rect2(Vector2(40, 120), vp - Vector2(80, 360)).has_point(scr(center(p))):
			own.append(p)
	var f1 := -1
	var f2 := -1
	for p in own:
		for q in sim.neighbors_of(int(p)):
			if own.has(q):
				f1 = int(p)
				f2 = q
				break
		if f1 > 0:
			break
	check(f1 > 0, "two neighbouring own provinces on screen")
	if f1 > 0:
		main._army_command("fallback", int(a["id"]))
		drag([scr(center(f1)), scr(center(f2))])
		check(bool(a["fb"]), "painting a fallback line falls back")
		var fbl: Array = a.get("fbl", [])
		check(fbl.has(f1) and fbl.has(f2), "the fallback line holds the painted provinces (%s)" % str(fbl))
		check(sim.fronts.army_fallback(a).has(f1), "the army stands on the painted line")
		main._army_command("fallback", int(a["id"]))
		check(not bool(a["fb"]) and not a.has("fbl"), "the button takes the army back to the front")
	# 5b. Shift keeps what was picked before; a plain box replaces it
	main.unit_layer.selected_ids.clear()
	main.unit_layer.selected_ids[-77] = true          # a stand-in for an earlier pick
	press(safe.position, true)
	for k in range(1, 9):
		move(safe.position.lerp(safe.end, k / 8.0))
	press(safe.end, false, true)
	var with_shift: Array = main.unit_layer.selected_ids.keys()
	drag([safe.position, safe.end])
	var plain: Array = main.unit_layer.selected_ids.keys()
	check(with_shift.has(-77) and with_shift.size() == plain.size() + 1, "Shift adds to the earlier pick (%d kept + %d)" % [with_shift.size() - plain.size(), plain.size()])
	check(not plain.has(-77), "a box without Shift starts a new pick")
	# 6. Esc cancels a drag in progress
	main.unit_layer.selected_ids.clear()
	press(safe.position, true)
	move(safe.position + Vector2(60, 60))
	move(safe.end)
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.pressed = true
	main.get_viewport().push_input(esc, true)
	press(safe.end, false)
	check(main.unit_layer.selected_ids.is_empty(), "Esc cancels the box")
	check(main.drag_layer.kind == "", "nothing is left drawn after Esc")
	# 7. a click without a drag still picks a province
	press(scr(center(f1 if f1 > 0 else han.capital)), true)
	press(scr(center(f1 if f1 > 0 else han.capital)), false)
	check(main.ui.selected_pid == (f1 if f1 > 0 else han.capital), "a click still picks the province")
	# 8. a painted stretch survives a save
	if p1 > 0:
		main._army_command("front", int(a["id"]))
		drag([scr(center(p1)), scr(center(p2))])
		var d := sim.fronts.to_dict()
		var back: Dictionary = JSON.parse_string(JSON.stringify(d))
		sim.fronts.load_dict(back)
		var a2 := sim.fronts.army(int(a["id"]))
		check((a2.get("seg", []) as Array).has(p1) and typeof((a2["seg"] as Array)[0]) == TYPE_INT, "the stretch is kept through a save")
	# 9. a big-news banner never sits behind an event window
	var ui = main.ui
	ui.triumph("시험 함락", "시험", true)
	check(ui._triumph_band != null, "the banner shows on an empty screen")
	ui.dialog("시험 사건", "본문", [["확인", func(): pass]])
	check(ui._triumph_band == null, "an event window takes the banner away")
	ui.triumph("시험 함락 2", "시험", true)
	check(ui._triumph_band == null, "no banner opens while an event window is up")
	# 10. a front can be wiped from the army card, and Ctrl+Z puts it back
	var a3 := sim.fronts.army(int(a["id"]))
	sim.fronts.set_segment(a3, xio.id, [p1, p2] if p1 > 0 else [])
	sim.fronts.set_arrow(a3, tgt)
	main._army_command("clear", int(a3["id"]))
	check(int(a3["vs"]) == 0 and int(a3["arrow"]) == 0 and not a3.has("seg") and not bool(a3["fb"]), "전선 지우기 wipes the front, the arrow and the fallback")
	main._undo_order()
	check(int(a3["vs"]) == xio.id and int(a3["arrow"]) == tgt, "Ctrl+Z puts the front and arrow back (vs %d arrow %d)" % [int(a3["vs"]), int(a3["arrow"])])
	main.ui.army_bar.sel = int(a3["id"])
	var del := InputEventKey.new()
	del.keycode = KEY_DELETE
	del.pressed = true
	main._unhandled_input(del) if main.has_method("_unhandled_input") else main._input(del)
	check(int(a3["vs"]) == 0, "Delete wipes the picked army's front")
	# 11. a click on a unit's mark picks those units, not the land under them
	main.ui._clear(main.ui._dialog_layer)
	await process_frame
	main.unit_layer.selected_ids.clear()
	main.unit_layer.queue_redraw()
	await process_frame
	await process_frame
	var mark: Array = []
	for h in main.unit_layer.hits:
		var c: Vector2 = scr((h[0] as Rect2).get_center())
		if int(h[2]) == han.id and safe.has_point(c):
			mark = h
			break
	check(not mark.is_empty(), "a mark of ours is drawn on screen (%d marks)" % main.unit_layer.hits.size())
	if not mark.is_empty():
		var at3 := scr((mark[0] as Rect2).get_center())
		var want: Array = main.unit_layer.hit_ids(main.get_canvas_transform().affine_inverse() * at3, han.id)
		press(at3, true)
		press(at3, false)
		var picked: Array = main.unit_layer.selected_ids.keys()
		check(picked.size() == want.size() and picked.has(want[0]), "clicking a mark picks its %d divisions (got %d)" % [want.size(), picked.size()])
		if want.size() > 1:
			press(at3, true)
			press(at3, false)
			check(main.unit_layer.selected_ids.size() == 1, "a second click picks one division of the stack")
		# empty land far from any mark lets the pick go
		var empty := Vector2.ZERO
		for k in 40:
			var tp := safe.position + Vector2(fmod(k * 97.0, safe.size.x), fmod(k * 53.0, safe.size.y))
			var w3: Vector2 = main.get_canvas_transform().affine_inverse() * tp
			if main.unit_layer.hit_ids(w3).is_empty() and main._my_unit_near(tp).is_empty():
				empty = tp
				break
		if empty != Vector2.ZERO:
			press(empty, true)
			press(empty, false)
			check(main.unit_layer.selected_ids.is_empty(), "a click on empty land lets the pick go")
	# 12. the army's list: a division clicked there is commanded alone
	main._army_command("select", int(a3["id"]))
	main.ui.army_bar.sel = int(a3["id"])
	main.ui.army_bar._sig = ""
	main.ui.army_bar.refresh()
	check(main.ui.army_bar._roster.get_child_count() >= 2, "the army's divisions are listed (%d)" % main.ui.army_bar._roster.get_child_count())
	var one := int(sim.fronts.units_in(a3)[0]["id"])
	main._army_command("pick:%d" % one, int(a3["id"]))
	check(main.unit_layer.selected_ids.size() == 1 and main.unit_layer.selected_ids.has(one), "a division picked from the list is the only one picked")
	main._army_command("pick+:%d" % int(sim.fronts.units_in(a3)[1]["id"]), int(a3["id"]))
	check(main.unit_layer.selected_ids.size() == 2, "Shift on the list adds one")
	print("FAILURES %d" % fails)
	quit(1 if fails > 0 else 0)
