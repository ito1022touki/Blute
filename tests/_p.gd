extends SceneTree
func _init() -> void:
	var sim := Simulation.new()
	sim.setup()
	sim.new_game("res://data/scenarios/ancient.json", "", 4242)
	var who: NationRegistry.Nation = null
	for n in sim.alive_nations():
		if n.name == "대원": who = n
	for t in 14:
		var g0 := who.gold
		sim.end_turn()
		print("t%d gold %.1f -> %.1f  tax %.1f upk %.1f trib %.1f units %d stab %d prov %d" % [t, g0, who.gold, who.last.get("tax",0), who.last.get("upkeep",0), sim.diplomacy.tribute_paid(who.id), sim.military.units_of(who.id).size(), who.stability, who.province_count])
	quit()
