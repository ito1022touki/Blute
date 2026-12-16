extends SceneTree
## The fallback line works when it is needed: in the middle of an offensive,
## with divisions attacking and standing on land they took, and for an army
## that has no front but a painted line.
##   godot --headless --path . -s res://tests/test_fallback.gd

var failures := 0


func check(cond: bool, label: String) -> void:
	print(("PASS " if cond else "FAIL ") + label)
	if not cond:
		failures += 1


func _init() -> void:
	var sim := Simulation.new()
	check(sim.setup() == OK, "rules and map load")
	sim.realtime = true
	check(sim.new_game("res://data/scenarios/ancient.json", "ROM", 4242) == OK, "ancient as Rome")
	var me := sim.player_nation()
	var foe := sim.nation_by_tag("INS")
	sim.diplomacy.declare_war(me.id, foe.id)
	var ids := []
	for u in sim.military.land_units_of(me.id):
		ids.append(int(u["id"]))
	var a := sim.fronts.create(me.id, ids)
	sim.fronts.set_front(a, foe.id)
	for d in 30:
		sim.advance_day()
	var info: Dictionary = sim.fronts.army_line_info(a)
	var across: Array = info["across"]
	check(not across.is_empty(), "a front against the Insubres")
	var us := sim.fronts.units_in(a)
	check(us.size() >= 3, "divisions in the army (%d)" % us.size())
	# one stands on enemy land it walked into (as after a win, laying siege)
	var deep := int(across[0])
	us[0]["p"] = deep
	us[0]["path"] = []
	us[0]["fs"] = deep
	# one is attacking across the border
	var tgt := int(across[-1])
	var from := -1
	for pr in info["pairs"]:
		if int(pr[1]) == tgt:
			from = int(pr[0])
	us[1]["p"] = from
	us[1]["path"] = [tgt]
	us[1]["atk"] = tgt
	sim.military.mark_dirty()
	sim.campaign._attack(us[1], tgt)
	a["go"] = true
	a["arrow"] = tgt
	check(sim.campaign.in_fight(us[1]), "one division is in a fight")
	# fall back
	var org0 := sim.campaign.org(us[1])
	sim.fronts.set_fallback(a, true)
	check(sim.campaign.org(us[1]) < org0 - sim.campaign.max_org(us[1]) * 0.15, "breaking off costs order (%.0f -> %.0f)" % [org0, sim.campaign.org(us[1])])
	var org1 := sim.campaign.org(us[0])
	sim.fronts.set_fallback(a, true)
	check(is_equal_approx(sim.campaign.org(us[0]), org1), "and only once: falling back again costs nothing more")
	check(not sim.campaign.in_fight(us[1]) and not us[1].has("atk"), "falling back calls the attack off at once")
	check(not bool(a["go"]), "the offensive is stopped")
	var fbl: Array = sim.fronts.army_fallback(a)
	for d in 60:
		sim.advance_day()
	var on := 0
	var bad := []
	for u in sim.fronts.units_in(a):
		if int(u["p"]) in fbl:
			on += 1
		else:
			bad.append(int(u["p"]))
	check(on == sim.fronts.units_in(a).size(), "every division stands on the fallback line (%d of %d, off: %s)" % [on, sim.fronts.units_in(a).size(), str(bad)])
	check(int(us[0]["p"]) != deep, "also the one that stood on taken land walked back")
	# release: back to the front
	sim.fronts.set_fallback(a, false)
	for d in 40:
		sim.advance_day()
	var line: Array = sim.fronts.army_line(a)
	var back := 0
	for u in sim.fronts.units_in(a):
		if int(u["p"]) in line:
			back += 1
	check(back >= mini(line.size(), sim.fronts.units_in(a).size()), "released, they go back to the front (%d)" % back)
	# an army with no front holds a painted line
	var b := sim.fronts.create(me.id, [int(sim.fronts.units_in(a)[0]["id"]), int(sim.fronts.units_in(a)[1]["id"])])
	check(int(b["vs"]) == 0, "a new army with no front")
	var home := []
	for p in sim.provinces_of(me.id):
		if not (p in line) and not (p in fbl) and home.size() < 2:
			home.append(p)
	sim.fronts.set_fallback_line(b, home)
	for d in 60:
		sim.advance_day()
	var hb := 0
	for u in sim.fronts.units_in(b):
		if int(u["p"]) in home:
			hb += 1
	check(hb == sim.fronts.units_in(b).size(), "an army with no front walks to its painted line (%d)" % hb)
	print("FAILURES: %d" % failures)
	quit(1 if failures > 0 else 0)
