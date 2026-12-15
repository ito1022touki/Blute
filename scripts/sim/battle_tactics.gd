class_name BattleTactics
extends RefCounted
## Choices that make a fight more than a line on the map:
##  - a tactic for a big battle (picked on a small card, or by the computer),
##  - a general's orders with a cooldown (강행군, 돌격 명령, 굳건한 방어, 재정비),
##  - after a win: chase the beaten enemy or rest the men.
## Everything is kept in the fight and army dictionaries, so saves carry it.
## Effects stay modest (10-25%) so the balance of the war holds.
##
## Fight keys: tac_a / tac_d (tactic id), tac_a_ok / tac_d_ok (night raid worked).
## Army keys:  ab {ability: last day it works}, abr {ability: first day it can be used again},
##             won {day, pid, losers: [unit ids]} for a few days after a victory.

const ENABLED := true

const TACTICS := {
	"default": {"name": "장군에게 맡김", "desc": "따로 명령하지 않고 장군이 알아서 싸웁니다"},
	"charge": {"name": "정면 돌격", "desc": "공격 ▲20%, 대신 우리 피해 ▲15%", "atk": 20.0, "loss": 15.0},
	"flank": {"name": "측면 우회", "desc": "기병이 옆으로 돕니다: 공격 ▲15%, 측면 공격 ▲30%", "atk": 15.0, "loss": 0.0},
	"hold": {"name": "방어 진형", "desc": "공격 ▼10%, 우리 피해 ▼25%", "atk": -10.0, "loss": -25.0},
	"volley": {"name": "궁수 일제 사격", "desc": "첫 사흘 공격 ▲25%, 그 뒤엔 그대로", "atk": 25.0, "loss": 0.0},
	"night": {"name": "야습", "desc": "성공하면 공격 ▲25%, 들키면(10번에 4번) 공격 ▼15%", "atk": 25.0, "loss": 0.0},
}

const ABILITIES := {
	"march": {"name": "강행군", "desc": "5일 동안 행군이 25% 빨라집니다", "days": 5, "cd": 30},
	"charge": {"name": "돌격 명령", "desc": "5일 동안 전투에서 공격 ▲15%", "days": 5, "cd": 30},
	"hold": {"name": "굳건한 방어", "desc": "6일 동안 전투에서 우리 피해 ▼20%", "days": 6, "cd": 30},
	"rally": {"name": "재정비", "desc": "곧바로 부대의 질서를 25% 되찾습니다", "days": 0, "cd": 40},
}

## a general's traits decide which two orders he knows
const TRAIT_ABILITY := {"aggressive": "charge", "cautious": "hold", "horse": "march", "logistics": "march",
	"beloved": "rally", "siege": "charge", "loyal": "hold", "ambitious": "charge"}

const WON_DAYS := 5          ## days the chase / rest choice stays open after a win
const CHASE_DMG := 6.0       ## extra hp the beaten units lose when chased
const CHASE_ORG := 0.15      ## the chasers' own order spent
const REST_ORG := 0.20       ## order regained by resting after a win


# ------------------------------------------------------------------ tactics

static func _has_class(units: Array, mil: Military, classes: Array) -> bool:
	for u in units:
		if String(mil.unit_def(u).get("class", "")) in classes:
			return true
	return false


## The tactics that fit this side of the fight: 2-3 plus the default.
static func options(sim: Simulation, f: Dictionary, attacking: bool) -> Array:
	var c := sim.campaign
	var units: Array = c.attackers_of(f) if attacking else c.defenders_of(f)
	var out := ["default"]
	if attacking:
		out.append("charge")
	else:
		out.append("hold")
	if _has_class(units, sim.military, ["heavy_cav", "light_cav", "horse_archer", "chariot"]):
		out.append("flank")
	if _has_class(units, sim.military, ["missile", "horse_archer"]) and out.size() < 4:
		out.append("volley")
	if out.size() < 4:
		var g := {}
		if not units.is_empty():
			g = sim.fronts.general_for(units[0], int(units[0]["n"]), int(units[0]["p"]))
		if attacking and sim.officers.has_trait(g, "aggressive"):
			out.append("night")
		elif attacking:
			out.append("hold")
		else:
			out.append("charge")
	return out


static func pick(sim: Simulation, f: Dictionary, attacking: bool, id: String) -> void:
	if not TACTICS.has(id):
		id = "default"
	var k := "tac_a" if attacking else "tac_d"
	f[k] = id
	if id == "night":
		f[k + "_ok"] = sim.rng.randf() >= 0.4


## The computer's sides choose at the start of a fight.
static func ai_pick(sim: Simulation, f: Dictionary) -> void:
	if not ENABLED:
		return
	for att in [true, false]:
		var nid := int(f["an"] if att else f["dn"])
		if nid == sim.player:
			continue
		if sim.rng.randf() < 0.5:
			var opts := options(sim, f, att)
			pick(sim, f, att, String(opts[sim.rng.randi() % opts.size()]))


## Adds this side's tactic and orders to the fight's numbers; returns the
## multiplier for the losses this side takes today.
static func side_mods(sim: Simulation, f: Dictionary, attacking: bool, S: Dictionary, units: Array) -> float:
	if not ENABLED:
		return 1.0
	var mil := sim.military
	var loss := 1.0
	var k := "tac_a" if attacking else "tac_d"
	var tid := String(f.get(k, "default"))
	var t: Dictionary = TACTICS.get(tid, {})
	var day := int(f["days"])
	match tid:
		"charge", "hold":
			mil._mod(S, "작전: " + String(t["name"]), float(t["atk"]))
			loss *= 1.0 + float(t["loss"]) / 100.0
		"flank":
			mil._mod(S, "작전: 측면 우회", float(t["atk"]))
			S["flank"] = float(S["flank"]) * 1.3
		"volley":
			if day < 3:
				mil._mod(S, "작전: 궁수 일제 사격", float(t["atk"]))
		"night":
			if day < 3:
				if bool(f.get(k + "_ok", true)):
					mil._mod(S, "작전: 야습 성공", 25.0)
				else:
					mil._mod(S, "작전: 야습이 들킴", -15.0)
	# the general's orders
	var a := {}
	for u in units:
		a = sim.fronts.army_of(u)
		if not a.is_empty():
			break
	if not a.is_empty():
		var nid := int(a["n"])
		if nid != sim.player and sim.rng.randf() < 0.08:
			for id in abilities_of(sim, a):
				if id in ["charge", "hold", "rally"] and can_use(sim, a, id) == "":
					use(sim, a, id)
					break
		if active(sim, a, "charge"):
			mil._mod(S, "장군 명령: 돌격", 15.0)
		if active(sim, a, "hold"):
			S["mods"].append(["장군 명령: 굳건한 방어 (피해 ▼20%)", 0])
			loss *= 0.8
	return loss


# ------------------------------------------------------------------ abilities

static func abilities_of(sim: Simulation, a: Dictionary) -> Array:
	var g := sim.fronts.general_of(a)
	if g.is_empty():
		return []
	var out := []
	for t in g["traits"]:
		var id := String(TRAIT_ABILITY.get(String(t), ""))
		if id != "" and not (id in out):
			out.append(id)
	for id in ["charge", "march"]:
		if out.size() >= 2:
			break
		if not (id in out):
			out.append(id)
	return out.slice(0, 2)


static func active(sim: Simulation, a: Dictionary, id: String) -> bool:
	var ab: Dictionary = a.get("ab", {})
	return ab.has(id) and int(ab[id]) >= sim.day


## Days until the order can be given again (0 = ready).
static func cooldown_left(sim: Simulation, a: Dictionary, id: String) -> int:
	var r: Dictionary = a.get("abr", {})
	return maxi(0, int(r.get(id, 0)) - sim.day)


## "" when the order can be given, else why not.
static func can_use(sim: Simulation, a: Dictionary, id: String) -> String:
	if not ENABLED or not ABILITIES.has(id):
		return "없는 명령"
	if not (id in abilities_of(sim, a)):
		return "이 장군은 모르는 명령입니다"
	var cd := cooldown_left(sim, a, id)
	if cd > 0:
		return "%d일 뒤에 다시 쓸 수 있습니다" % cd
	return ""


static func use(sim: Simulation, a: Dictionary, id: String) -> bool:
	if can_use(sim, a, id) != "":
		return false
	var d: Dictionary = ABILITIES[id]
	if not a.has("ab"):
		a["ab"] = {}
	if not a.has("abr"):
		a["abr"] = {}
	a["abr"][id] = sim.day + int(d["cd"])
	if int(d["days"]) > 0:
		a["ab"][id] = sim.day + int(d["days"]) - 1
	if id == "rally":
		for u in sim.fronts.units_in(a):
			u["org"] = minf(sim.campaign.max_org(u), sim.campaign.org(u) + sim.campaign.max_org(u) * 0.25)
	if id == "march":
		# legs already under way shorten too
		for u in sim.fronts.units_in(a):
			if u.has("legn"):
				u["legn"] = maxf(float(u.get("leg", 0.0)), float(u["legn"]) * 0.75)
	return true


## Travel time multiplier for a unit (강행군).
static func march_mult(sim: Simulation, u: Dictionary) -> float:
	if not ENABLED:
		return 1.0
	var aid := int(u.get("ar", 0))
	if aid <= 0:
		return 1.0
	var a := sim.fronts.army(aid)
	return 0.75 if not a.is_empty() and active(sim, a, "march") else 1.0


# ------------------------------------------------------------------ after a win

## Called when a fight ends: the winners' army may chase or rest for a few days.
static func on_won(sim: Simulation, winners: Array, losers: Array, pid: int) -> void:
	if not ENABLED or winners.is_empty():
		return
	var ids := []
	for v in losers:
		if float(v["hp"]) > 5.0:
			ids.append(int(v["id"]))
	var seen := {}
	for u in winners:
		var a := sim.fronts.army_of(u)
		if a.is_empty() or seen.has(int(a["id"])):
			continue
		seen[int(a["id"])] = true
		a["won"] = {"day": sim.day, "pid": pid, "losers": ids}
		# the computer decides at once
		if int(a["n"]) != sim.player and sim.rng.randf() < 0.3:
			after_win(sim, a, "chase" if not ids.is_empty() and sim.rng.randf() < 0.5 else "rest")


static func can_after_win(sim: Simulation, a: Dictionary) -> bool:
	if not a.has("won"):
		return false
	return sim.day - int(a["won"].get("day", -99)) <= WON_DAYS


## "chase" or "rest". Returns a short line for the player.
static func after_win(sim: Simulation, a: Dictionary, kind: String) -> String:
	if not can_after_win(sim, a):
		return ""
	var w: Dictionary = a["won"]
	a.erase("won")
	var mine := sim.fronts.units_in(a)
	if kind == "chase":
		var losers := []
		for id in w.get("losers", []):
			var v := sim.military.find_unit(int(id))
			if not v.is_empty() and float(v["hp"]) > 5.0:
				losers.append(v)
		if losers.is_empty():
			return "달아난 적이 이미 멀리 갔습니다"
		var lost := sim.military._hit(losers, CHASE_DMG)
		for u in mine:
			u["org"] = maxf(0.0, sim.campaign.org(u) - sim.campaign.max_org(u) * CHASE_ORG)
		sim.military.mark_dirty()
		return "추격: 달아나는 적 %d개 부대가 평균 %d씩 더 잃었습니다 (우리 질서 ▼%d%%)" % [losers.size(), int(round(lost)), int(CHASE_ORG * 100)]
	for u in mine:
		u["org"] = minf(sim.campaign.max_org(u), sim.campaign.org(u) + sim.campaign.max_org(u) * REST_ORG)
	return "정비: 부대의 질서가 %d%% 돌아왔습니다" % int(REST_ORG * 100)
