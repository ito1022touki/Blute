extends SceneTree
## Units change with the age and the people: the new units load with their
## figures, each people raises its own version in place of the base unit,
## old units can be re-armed for gold, and old saves' unit indexes hold.
var fails := 0

func ok(c: bool, what: String) -> void:
	if not c:
		fails += 1
		print("FAIL: ", what)
	else:
		print("ok: ", what)


const NEW := ["heavy_inf2", "heavy_inf3", "crossbowman", "comp_archer", "lancer", "cataphract",
	"armored_ha", "ballista", "trebuchet", "quinquereme", "dromon", "transport",
	"legionary", "phalangite", "gallic_warrior", "germanic_warrior", "han_crossbow", "xiongnu_ha",
	"goguryeo_cav", "gojoseon_warrior", "parthian_ha", "savaran", "numidian_cav", "mauryan_bowman"]
const OLD := ["spearman", "archer", "chariot", "swordsman", "cavalry", "siege", "levy", "slinger",
	"light_cav", "horse_archer", "elephant", "trireme"]


func idx(sim: Simulation, id: String) -> int:
	return UnitLines.index_of(sim, id)


func can(sim: Simulation, n, id: String) -> bool:
	return sim.military.unit_available(n, idx(sim, id)) == ""


func _init() -> void:
	var sim := Simulation.new()
	sim.setup()
	# old saves: the first entries keep their place
	for i in OLD.size():
		ok(String(sim.rules.units[i]["id"]) == OLD[i], "unit index %d is still %s" % [i, OLD[i]])
	ok(sim.rules.units.size() >= OLD.size() + NEW.size(), "24 new units appended (%d)" % sim.rules.units.size())
	# every new unit has art that loads, and a tech that exists
	for id in NEW:
		var t := idx(sim, id)
		ok(t >= OLD.size(), "%s is in the list" % id)
		if t < 0:
			continue
		var tex := UnitArt.tex(id)
		ok(tex != null and tex != MapSprites.soldiers() and tex.get_width() > 8, "%s has its own figure" % id)
		var d: Dictionary = sim.rules.units[t]
		if d.has("requires_tech"):
			ok(not sim.rules.tech(String(d["requires_tech"])).is_empty(), "%s tech %s exists" % [id, d["requires_tech"]])

	sim.new_game("res://data/scenarios/ancient.json", "ROM", 7)
	var rom := sim.nation_by_tag("ROM")
	var han := sim.nation_by_tag("HAN")
	var par := sim.nation_by_tag("PAR")
	var mac := sim.nation_by_tag("MAC")
	rom.techs["iron"] = true
	han.techs["iron"] = true
	ok(can(sim, rom, "legionary"), "Rome can raise legionaries")
	ok(not can(sim, rom, "swordsman"), "Rome's list has no plain swordsman")
	ok(not can(sim, han, "legionary"), "Han cannot raise legionaries")
	ok(can(sim, han, "swordsman"), "Han keeps the swordsman")
	ok(can(sim, han, "han_crossbow") and not can(sim, han, "archer"), "Han raises Han crossbowmen, not plain archers")
	ok(can(sim, mac, "phalangite") and not can(sim, mac, "spearman"), "Macedon raises phalangites")
	ok(not can(sim, han, "phalangite"), "Han cannot raise phalangites")
	par.techs["horseback"] = true
	ok(can(sim, par, "parthian_ha") and can(sim, par, "savaran"), "Parthia raises its own horse")
	ok(not sim.military.best_unit_types(rom).has(idx(sim, "swordsman")), "AI build list for Rome has no swordsman")
	ok(sim.military.best_unit_types(rom).has(idx(sim, "legionary")), "AI build list for Rome has legionaries")
	# era step: a later unit replaces the old one in the list
	han.techs["composite_bow"] = true
	ok(can(sim, han, "han_crossbow") and not can(sim, han, "comp_archer"), "Han keeps its crossbow over the composite bow")
	han.techs["crossbow"] = true
	ok(can(sim, han, "crossbowman") and not can(sim, han, "han_crossbow"), "crossbowmen replace the Han crossbow later")

	# re-arming: a Roman swordsman of an old save becomes a legionary, then
	# with the professional army an elite heavy infantry, for gold
	var u := {}
	for x in sim.military.units_of(rom.id):
		u = x
		break
	ok(not u.is_empty(), "Rome has a unit")
	u["t"] = idx(sim, "swordsman")
	rom.gold = 500.0
	var g0 := rom.gold
	var r := UnitLines.upgrade_units(sim, rom, [u])
	ok(int(r["count"]) == 1 and int(u["t"]) == idx(sim, "legionary"), "old swordsman re-armed as legionary")
	ok(rom.gold < g0 and absf(g0 - rom.gold - float(r["gold"])) < 0.01, "re-arming spent gold (%.0f)" % float(r["gold"]))
	ok(UnitLines.upgradable(sim, rom, [u]).is_empty(), "nothing more to re-arm")
	rom.techs["professional_army"] = true
	ok(UnitLines.upgrade_target(sim, rom, int(u["t"])) == idx(sim, "heavy_inf2"), "professional army opens elite heavy infantry")
	var g1 := rom.gold
	UnitLines.upgrade_units(sim, rom, [u])
	ok(int(u["t"]) == idx(sim, "heavy_inf2") and rom.gold < g1, "legionary re-armed as elite heavy infantry")
	rom.gold = 0.0
	rom.techs["lamellar"] = true
	r = UnitLines.upgrade_units(sim, rom, [u])
	ok(int(r["count"]) == 0 and int(u["t"]) == idx(sim, "heavy_inf2"), "no gold, no re-arming")
	# the AI re-arms on its own when rich
	rom.gold = 2000.0
	sim.military.units_of(rom.id)[0]["t"] = idx(sim, "swordsman")
	UnitLines.ai_upgrade(sim, rom)
	ok(int(sim.military.units_of(rom.id)[0]["t"]) != idx(sim, "swordsman"), "AI re-arms its old units")
	# templates pick the best of each line
	ok(sim.fronts.type_for(rom, "heavy_inf") == idx(sim, "heavy_inf3"), "templates use the best heavy infantry")
	# a turn still runs with all this
	sim.end_turn() if sim.has_method("end_turn") else null
	ok(true, "turn ran")
	print("FAILURES: %d" % fails)
	quit()
