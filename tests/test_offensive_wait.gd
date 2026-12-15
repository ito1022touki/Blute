extends SceneTree
## Offensives no longer stop without a word (QA #3): an attack held back because
## the enemy is stronger shows "공세 대기 (우리 n : 적 m)", the plan keeps filling
## while it waits, and a taken objective moves the arrow on toward the enemy capital.
var fails := 0
func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	if not ok: fails += 1

func _initialize() -> void:
	root.size = Vector2i(1600, 900)
	var main: Node = load("res://scenes/main.tscn").instantiate()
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
	# a Han province on the Xiongnu border
	var h := -1
	var q := -1
	for p in sim.provinces_of(han.id):
		for r in sim.neighbors_of(p):
			if sim.controller[r] == xio.id and r != xio.capital and sim.military.passable(han.id, r):
				h = p
				q = r
				break
		if h > 0:
			break
	check(h > 0, "a border province (%d -> %d)" % [h, q])
	if h < 0:
		_done(); return
	var u: Dictionary = sim.military._new_unit(han.id, 0, h)
	var a := sim.fronts.create(han.id, [int(u["id"])])
	sim.fronts.set_front(a, xio.id)
	sim.fronts.set_arrow(a, q)
	a["go"] = true
	var foes := []
	for i in 6:
		foes.append(sim.military._new_unit(xio.id, 0, q))
	sim.fronts._strike(a, [u])
	check(a.has("wait"), "the attack waits for strength")
	var wt: String = sim.fronts.wait_text(a)
	print("  ", wt)
	check(wt.begins_with("공세 대기: 적이 더 강합니다 (우리 ") and wt.contains("증원이 필요합니다"), "the card says why")
	check(not u.has("atk"), "no hopeless attack")
	var st: Array = main.ui.army_bar._status(a)
	check(String(st[0]).begins_with("공세 대기"), "army card status: %s" % st[0])
	# the plan keeps filling while nobody fights
	a["plan"] = 0.0
	sim.fronts.tick_day()
	check(float(a["plan"]) > 0.0, "the plan fills while the attack waits (%.2f)" % float(a["plan"]))
	# the enemy stack melts away: the strike goes and the wait line goes
	for v in foes:
		v["hp"] = 1.0
	u.erase("atk")
	u["path"] = []
	sim.fronts._strike(a, [u])
	check(int(u.get("atk", -1)) == q, "with the edge the division strikes")
	check(not a.has("wait"), "no wait line once it strikes")
	# the objective falls: the arrow moves on toward the enemy capital
	sim.controller[q] = han.id
	sim.fronts._order(a)
	var nxt := int(a["arrow"])
	check(bool(a["go"]) and nxt > 0 and nxt != q, "the attack goes on to a new objective (%d)" % nxt)
	check(nxt > 0 and sim.controller[nxt] != han.id, "the new objective is enemy land")
	_done()

func _done() -> void:
	print("FAILURES: %d" % fails)
	quit(1 if fails > 0 else 0)
