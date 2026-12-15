extends SceneTree
## Realms stay in one piece: land a winner would hold cut off by someone
## else's land goes to the co-winner beside it or stays with its old owner,
## and a small bit walled in by one other realm goes over in a few years.

var fails := 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	if not ok:
		fails += 1


func _init() -> void:
	var sim := Simulation.new()
	sim.setup()
	sim.realtime = true
	sim.new_game("res://data/scenarios/ancient.json", "", 3)
	var han := sim.nation_by_tag("HAN")
	var rom := sim.nation_by_tag("ROM")
	# a Han province on its border with some other realm, not the capital
	var p := -1
	var x := 0
	for q in sim.provinces_of(han.id):
		if q == han.capital:
			continue
		for r in sim.neighbors_of(q):
			var o := sim.nations.owner_of[r]
			if o != han.id and o != 0 and o != rom.id:
				p = q
				x = o
				break
		if p >= 0:
			break
	check(p >= 0, "found a Han border province (%d, next to %s)" % [p, sim.nation(x).tag if x != 0 else "-"])

	var far := TidyBorders.tidy(sim, {rom.id: PackedInt32Array([p])})
	check(not far.has(rom.id) or not (p in far[rom.id]), "Rome far away does not get a Han province cut off from Rome")
	var co := TidyBorders.tidy(sim, {rom.id: PackedInt32Array([p]), x: PackedInt32Array()})
	check(co.has(x) and p in co[x], "the co-winner whose land it touches takes it instead")
	var near := TidyBorders.tidy(sim, {x: PackedInt32Array([p])})
	check(near.has(x) and p in near[x], "a winner beside it keeps it")
	var fallen := TidyBorders.tidy(sim, {rom.id: PackedInt32Array([p])}, false)
	check(fallen.has(rom.id) and p in fallen[rom.id], "a fallen realm keeps nothing: with nobody beside, the winner keeps it")
	var total := 0
	for c in co:
		total += co[c].size()
	check(total == 1, "nothing is lost or doubled")

	# an island-like Han province walled in by Han land, given to Rome, drifts back
	var inner := -1
	for q in sim.provinces_of(han.id):
		if q == han.capital or sim.neighbors_of(q).is_empty():
			continue
		var all_han := true
		for r in sim.neighbors_of(q):
			if sim.nations.owner_of[r] != han.id:
				all_han = false
				break
		if all_han:
			inner = q
			break
	check(inner >= 0, "found a Han province with only Han neighbours")
	sim.nations.transfer(PackedInt32Array([inner]), rom.id)
	sim.controller[inner] = rom.id
	var back_year := -1
	for y in 40:
		sim.day = y * Simulation.DAYS_PER_YEAR
		TidyBorders.drift_nation(sim, rom)
		if sim.nations.owner_of[inner] == han.id:
			back_year = y
			break
	check(back_year >= 0 and back_year <= 25, "the walled-in Roman bit goes over to Han in a few years (%d)" % back_year)
	check(sim.controller[inner] == han.id, "and Han holds it too")
	check(rom.is_alive() and rom.province_count > 10, "Rome's own body is untouched")

	print("checks done, bad=%d" % fails)
	quit(1 if fails > 0 else 0)
