extends SceneTree
## Fights with choices: the tactic card of a big battle, a general's orders
## with cooldowns, and chase / rest after a win.
##   godot --headless --path . -s res://tests/test_battle_cards.gd

var failures := 0


func check(cond: bool, label: String) -> void:
	print(("PASS " if cond else "FAIL ") + label)
	if not cond:
		failures += 1


func _side() -> Dictionary:
	return {"mods": [], "mult": 1.0, "morale_mult": 1.0, "flank": 1.0}


func _init() -> void:
	var sim := Simulation.new()
	check(sim.setup() == OK, "rules and map load")
	check(sim.new_game("res://data/scenarios/ancient.json", "ROM", 4242) == OK, "ancient as Rome")
	var me := sim.player_nation()
	var foe := sim.nation_by_tag("CAR")
	sim.diplomacy.declare_war(me.id, foe.id)
	# stage a real-time fight: three of ours next to one of theirs
	var target := 0
	var from := 0
	for fu in sim.military.land_units_of(foe.id):
		for q in sim.neighbors_of(int(fu["p"])):
			if sim.military.passable(me.id, q) and sim.military.enemy_units_at(me.id, q).is_empty():
				from = q
				target = int(fu["p"])
				break
		if from != 0:
			break
	check(target != 0, "found a place to attack")
	var mine := sim.military.land_units_of(me.id).slice(0, 3)
	for u in mine:
		u["p"] = from
		u["path"] = [target]
	sim.military.mark_dirty()
	for u in mine:
		sim.campaign._attack(u, target)
	var f := sim.campaign.fight_at(target)
	check(not f.is_empty(), "a real-time fight began")
	check(sim.campaign.attackers_of(f).size() == 3, "all three of ours are in it")

	# 1. the card: options, a pick, and the default after the time runs out
	var opts := BattleTactics.options(sim, f, true)
	check(opts.size() >= 3 and opts[0] == "default" and "charge" in opts, "attack options: default, charge and more (%s)" % str(opts))
	var ui := GameUI.new()
	ui.autoplay = true
	var card := BattleCard.new()
	root.add_child(card)
	card.setup(sim, ui, f, true)
	var buttons := 0
	for c in card.get_child(0).get_children():
		if c is Button:
			buttons += 1
	check(buttons >= opts.size(), "the card shows a button for each tactic (%d)" % buttons)
	check(not ui.autoplay, "time stops while the card is up")
	card._process(4.0)
	check(card.picked == "", "after 4 s nothing is picked yet")
	card._process(7.0)
	check(card.picked == "default" and String(f.get("tac_a", "")) == "default", "after 10 s the general is left to fight")
	check(ui.autoplay, "time runs again")

	# 2. a pick changes the battle's numbers
	var S := _side()
	var lm := BattleTactics.side_mods(sim, f, true, S, [])
	check(is_equal_approx(float(S["mult"]), 1.0) and is_equal_approx(lm, 1.0), "the default changes nothing")
	BattleTactics.pick(sim, f, true, "charge")
	S = _side()
	lm = BattleTactics.side_mods(sim, f, true, S, [])
	check(is_equal_approx(float(S["mult"]), 1.2) and is_equal_approx(lm, 1.15), "정면 돌격: attack +20%%, losses +15%% (%.2f, %.2f)" % [S["mult"], lm])
	BattleTactics.pick(sim, f, true, "hold")
	S = _side()
	lm = BattleTactics.side_mods(sim, f, true, S, [])
	check(is_equal_approx(float(S["mult"]), 0.9) and is_equal_approx(lm, 0.75), "방어 진형: attack -10%, losses -25%")
	var card2 := BattleCard.new()
	root.add_child(card2)
	card2.setup(sim, ui, f, true)
	card2.choose("charge")
	check(String(f["tac_a"]) == "charge", "a click on the card sets the tactic")
	# the fight still runs with a tactic set
	for i in 5:
		if sim.campaign.fight_by_id(int(f["id"])).is_empty():
			break
		sim.campaign._fight_day(f)
	check(int(f["days"]) >= 1, "the fight goes on with the tactic")
	var has_mod := false
	for md in f.get("mods_a", []):
		if String(md[0]).begins_with("작전"):
			has_mod = true
	check(has_mod, "the tactic shows in the battle's reasons")

	# 3. a general's order goes on cooldown and wears off
	var uids := []
	for u in sim.military.land_units_of(me.id).slice(3, 5):
		uids.append(int(u["id"]))
	var a := sim.fronts.create(me.id, uids)
	check(not a.is_empty(), "an army is formed")
	var g := sim.fronts.general_of(a)
	if g.is_empty():
		g = sim.officers.hire(me, uids[0])
	if g.is_empty():
		g = sim.officers._new(me, 3)
		sim.generals.append(g)
	a["gen"] = int(g["id"])
	var abl := BattleTactics.abilities_of(sim, a)
	check(abl.size() == 2, "a general knows two orders (%s)" % str(abl))
	check(BattleTactics.can_use(sim, a, "charge") == "" or not ("charge" in abl), "a fresh order is ready")
	var id: String = abl[0]
	check(BattleTactics.use(sim, a, id), "the order is given: " + id)
	check(not BattleTactics.use(sim, a, id), "it cannot be given twice")
	check(BattleTactics.cooldown_left(sim, a, id) > 20, "it is on cooldown")
	var dur := int(BattleTactics.ABILITIES[id]["days"])
	if dur > 0:
		check(BattleTactics.active(sim, a, id), "it works now")
	sim.day += 8
	check(not BattleTactics.active(sim, a, id), "it wore off after a few days")
	sim.day += 40
	check(BattleTactics.cooldown_left(sim, a, id) == 0 and BattleTactics.can_use(sim, a, id) == "", "ready again later")
	# 돌격 명령 adds to a fight
	a["abr"] = {}
	if true:
		a["ab"] = {"charge": sim.day + 3}
		var S2 := _side()
		var units := sim.fronts.units_in(a)
		BattleTactics.side_mods(sim, {"days": 0}, true, S2, units)
		check(is_equal_approx(float(S2["mult"]), 1.15), "돌격 명령 gives +15%")
		a["ab"] = {"march": sim.day + 3}
		check(is_equal_approx(BattleTactics.march_mult(sim, units[0]), 0.75), "강행군 shortens the march")
		a["ab"] = {}
		check(is_equal_approx(BattleTactics.march_mult(sim, units[0]), 1.0), "and stops after")

	# 4. after a win: chase hurts the fleeing enemy and costs order
	var fl := sim.military.land_units_of(foe.id).slice(0, 1)
	var units2 := sim.fronts.units_in(a)
	BattleTactics.on_won(sim, units2, fl, int(units2[0]["p"]))
	check(BattleTactics.can_after_win(sim, a), "the chase / rest choice is open after a win")
	var hp0 := float(fl[0]["hp"])
	var o0 := sim.campaign.org(units2[0])
	var msg := BattleTactics.after_win(sim, a, "chase")
	check(float(fl[0]["hp"]) < hp0, "chasing hurts the fleeing enemy: " + msg)
	check(sim.campaign.org(units2[0]) <= o0, "and costs our order")
	check(not BattleTactics.can_after_win(sim, a), "the choice is used up")
	BattleTactics.on_won(sim, units2, fl, int(units2[0]["p"]))
	sim.day += BattleTactics.WON_DAYS + 1
	check(not BattleTactics.can_after_win(sim, a), "the choice closes after a few days")

	# 5. the computer picks tactics by itself, and a month of real-time war runs
	var picked := 0
	for i in 40:
		var ff := {"an": foe.id, "dn": me.id, "pid": target, "id": -1}
		BattleTactics.ai_pick(sim, ff)
		if ff.has("tac_a"):
			picked += 1
	check(picked > 5 and picked < 35, "the computer sometimes picks a tactic (%d of 40)" % picked)
	for i in 30:
		sim.advance_day()
	check(true, "30 days of war ran")

	if is_instance_valid(card):
		card.free()
	ui.free()
	print("RESULT: %s (%d failures)" % ["OK" if failures == 0 else "FAILED", failures])
	quit(1 if failures > 0 else 0)
