extends SceneTree
## The sea, Civ style, for the computer: the Wa (항해술) at war with Jin across
## the strait build warships in their own coastal towns within about two years
## and land an army on the Korean coast within about ten years, by the same
## rules as the player (no harbour building, no missions).
var fails := 0

func ok(c: bool, what: String) -> void:
	if not c:
		fails += 1
		print("FAIL: ", what)
	else:
		print("ok: ", what)


func _init() -> void:
	var NA = load("res://scripts/sim/naval_ai.gd")
	var sim := Simulation.new()
	sim.setup()
	sim.new_game("res://data/scenarios/ancient.json", "ROM", 11)
	sim.realtime = true
	sim.player = 0
	var wa := sim.nation_by_tag("WAA")
	var jin := sim.nation_by_tag("JIN")
	ok(wa.techs.has("sailing"), "the Wa know 항해술")
	var korea := {}
	for p in sim.provinces_of(jin.id):
		korea[int(p)] = true
	var hb := int(sim.rules.building_index["harbor"])
	for p in sim.provinces_of(wa.id):
		sim.buildings[p] &= ~(1 << hb)     # no harbour buildings anywhere: Civ style needs none
	sim.diplomacy.declare_war(wa.id, jin.id)
	var ship_day := -1
	var land_day := -1
	for d in 3600:
		if not sim.diplomacy.at_war_with(wa.id, jin.id):
			sim.diplomacy.declare_war(wa.id, jin.id)
		wa.gold = maxf(wa.gold, 300.0)
		sim.advance_day()
		if ship_day < 0 and not NA.warships_of(sim, wa.id).is_empty():
			ship_day = d
		if land_day < 0:
			for u in sim.military.land_units_of(wa.id):
				if korea.has(int(u["p"])):
					land_day = d
					break
		if ship_day >= 0 and land_day >= 0:
			break
	ok(ship_day >= 0 and ship_day <= 760, "the Wa build a warship within about two years (day %d)" % ship_day)
	ok(land_day >= 0, "the Wa land an army in Korea within ten years (day %d; crossings %d, turned back %d)" % [land_day, int(sim.get_meta("sea_crossings", 0)), int(sim.get_meta("sea_turned_back", 0))])
	print("FAILURES: %d" % fails)
	quit()
