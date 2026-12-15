class_name TacticalBattle
extends RefCounted
## A field battle the player commands by hand. The field has three sectors
## (left, centre, right) and a reserve. Each block is one real unit of the
## army. Both sides give orders, then a round resolves for both at once:
## movement, missiles, melee, morale and routs. The result is written back to
## the real units, the generals, the war score and the battle chronicle in the
## same shape as an automatic battle, so the rest of the game cannot tell them
## apart except by the better (or worse) outcome.
##
## Sides are "a" (attacker) and "d" (defender). Sector 0..2 = left, centre,
## right from the defender's map side; sector 3 = reserve.

const MAX_ROUNDS := 12
const ROUT_AT := 25.0
const SECTOR_NAME := ["왼쪽", "가운데", "오른쪽", "예비"]

const FORMATIONS := {
	"line": {"name": "횡대", "att": 1.0, "def": 1.0, "missile": 1.0, "charge_res": 1.0, "flank_vuln": 1.0, "morale": 0.0,
		"desc": "기본 대형. 고르게 싸웁니다."},
	"deep": {"name": "밀집 종대", "att": 0.95, "def": 1.15, "missile": 1.15, "charge_res": 1.5, "flank_vuln": 0.8, "morale": 10.0,
		"desc": "깊게 서서 돌격을 버팁니다. 화살에는 더 맞습니다."},
	"wedge": {"name": "쐐기", "att": 1.2, "def": 0.85, "missile": 1.0, "charge_res": 0.8, "flank_vuln": 1.2, "morale": 0.0,
		"desc": "돌격과 돌파에 강하지만 막기에는 약합니다."},
	"testudo": {"name": "방패벽", "att": 0.6, "def": 1.25, "missile": 0.3, "charge_res": 1.2, "flank_vuln": 1.0, "morale": 5.0,
		"desc": "방패를 겹쳐 화살을 막습니다. 공격은 약합니다."},
	"skirmish": {"name": "산개", "att": 0.7, "def": 0.7, "missile": 0.6, "charge_res": 0.5, "flank_vuln": 0.9, "morale": 0.0,
		"desc": "흩어져 화살을 피하고 더 잘 쏩니다. 맞붙으면 약합니다."},
}

const ORDERS := {
	"advance": {"name": "전진", "icon": "war", "desc": "적에게 다가가 맞붙습니다."},
	"hold": {"name": "버티기", "icon": "hold", "desc": "제자리를 지킵니다. 방어 +15%."},
	"charge": {"name": "돌격", "icon": "assault", "desc": "달려들어 첫 충돌에 큰 충격을 줍니다. 지칩니다."},
	"flank": {"name": "측면 우회", "icon": "horse", "desc": "옆 구역으로 돌아가 적의 옆을 칩니다. 기병만 됩니다."},
	"shoot": {"name": "사격", "icon": "bow", "desc": "가까운 적에게 활과 돌을 날립니다."},
	"fall_back": {"name": "물러나기", "icon": "auto", "desc": "예비대로 물러나 사기를 회복합니다."},
	"rally": {"name": "다시 모으기", "icon": "general", "desc": "장군이 흩어진 병사를 모읍니다. 장군이 있는 부대만."},
}

var sim: Simulation
var mil: Military
var pid := 0
var from_pid := 0
var terr := "plains"
var a_nid := 0
var d_nid := 0
var player_side := ""                 ## "a", "d" or "" (both computer)
var field: Array = ["", "", ""]       ## per sector: "", "hill", "forest", "river", "marsh", "town"
var ford := -1                         ## a river sector with a ford: crossing there costs little
var gaps: Array = [2, 2, 2]           ## distance between the lines per sector: 2 far, 1 bow range, 0 melee
var blocks: Array = []
var round_no := 0
var phase := "deploy"                 ## deploy, fight, done
var winner := ""
var log_lines: Array = []             ## [{round, text, side}] for the battle log
var events: Array = []                ## this round's happenings for the picture: [{kind, ...}]
var doctrine := {"a": "", "d": ""}
var gen := {"a": {}, "d": {}}         ## general dicts (may be empty)
var gen_fate := {"a": "", "d": ""}    ## "", "killed", "captured"
var losses := {"a": 0.0, "d": 0.0}
var round_losses: Array = []          ## per round {a, d, note}
var captured := {"a": 0, "d": 0}      ## blocks of that side taken prisoner
var retreated := ""
var rng := RandomNumberGenerator.new()
var _landed := false


func _init(s: Simulation) -> void:
	sim = s
	mil = s.military


# ------------------------------------------------------------------ setup

func setup(attackers: Array, defenders: Array, at_pid: int, player := "") -> void:
	pid = at_pid
	from_pid = int(attackers[0]["p"])
	a_nid = int(attackers[0]["n"])
	d_nid = int(defenders[0]["n"])
	player_side = player
	terr = mil.terrain_key(pid)
	rng.seed = hash("%d:%d:%d" % [sim.turn, pid, a_nid])
	gen["a"] = sim.officers.commander(a_nid, from_pid)
	gen["d"] = sim.officers.commander(d_nid, pid)
	for a in attackers:
		if bool(a.get("landed", false)):
			_landed = true
	_make_field()
	var bid := 0
	for pair in [["a", attackers], ["d", defenders]]:
		for u in pair[1]:
			blocks.append(_block(bid, u, String(pair[0])))
			bid += 1
	for side in ["a", "d"]:
		doctrine[side] = _pick_doctrine(side)
		auto_deploy(side)
	# the player starts from the plan their own officers would pick, and changes what they like
	if player_side != "":
		ai_orders(player_side)


func _block(bid: int, u: Dictionary, side: String) -> Dictionary:
	var d := mil.unit_def(u)
	var g: Dictionary = gen[side]
	var has_gen := not g.is_empty() and int(g["at"]) == int(u["id"])
	return {"id": bid, "uid": int(u["id"]), "side": side, "cls": String(d.get("class", "")), "name": String(d["name"]),
		"type": String(d.get("id", "")), "att": float(d["attack"]), "def": float(d["defense"]), "ranged": float(d.get("ranged", 0)),
		"shock": float(d.get("shock", 0)), "flankp": float(d.get("flank", 0)), "pursuit": float(d.get("pursuit", 0)),
		"mbase": float(d.get("morale", 1.0)), "str": float(u["hp"]), "str0": float(u["hp"]), "morale": 100.0 * float(d.get("morale", 1.0)),
		"sector": 1, "row": 0, "formation": "line", "order": "hold", "flank_to": -1, "fatigue": 0.0,
		"routed": false, "gone": false, "gen": has_gen, "charged": false, "contact": false}


## The ground: the province's terrain sets what each sector may hold.
func _make_field() -> void:
	var odds := {"plains": [["hill", 0.3], ["forest", 0.2], ["river", 0.3]],
		"desert": [["hill", 0.25], ["river", 0.1]],
		"tundra": [["forest", 0.5], ["marsh", 0.2]],
		"hills": [["hill", 0.65], ["forest", 0.3]],
		"mountains": [["hill", 0.8], ["forest", 0.2]],
		"marsh": [["marsh", 0.7], ["river", 0.3]],
		"ice": [["hill", 0.3]]}
	var opts: Array = odds.get(terr, odds["plains"])
	for s in 3:
		for o in opts:
			if rng.randf() < float(o[1]) * (0.7 if s == 1 else 1.0):
				field[s] = String(o[0])
				break
	# a river runs across the whole field when there is one
	if "river" in field:
		var rs := field.find("river")
		field = ["", "", ""]
		field[rs] = "river"
		field[1] = "river"
	# a great river on the map between the two lands runs across the whole field
	if Rivers.between(from_pid, pid):
		field = ["river", "river", "river"]
	# a walled or large town stands behind the defender's centre
	if sim.has_building(pid, "walls") or sim.pop[pid] > 300.0:
		field[1] = "town"
	# a river can be waded somewhere: the place to cross
	ford = -1
	var wet := []
	for s in 3:
		if field[s] == "river":
			wet.append(s)
	if wet.size() > 1 or (wet.size() == 1 and rng.randf() < 0.4):
		ford = int(wet[rng.randi() % wet.size()])


func terrain_name() -> String:
	return String(Military.TERRAIN_NAME.get(terr, terr))


## One sentence on the ground as it is drawn: "평야이고, 가운데와 오른쪽에 강이 흐릅니다. 가운데에 여울이 있습니다."
func field_sentence() -> String:
	var by := {}
	for s in 3:
		var f := String(field[s])
		if f == "":
			continue
		if not by.has(f):
			by[f] = []
		by[f].append(SECTOR_NAME[s])
	if by.is_empty():
		return "트인 %s에서 싸웁니다." % terrain_name()
	var verb := {"river": ["강이 흐르고", "강이 흐릅니다"], "hill": ["언덕이 솟아 있고", "언덕이 솟아 있습니다"],
		"forest": ["숲이 우거지고", "숲이 우거져 있습니다"], "marsh": ["늪이 있고", "늪이 있습니다"],
		"town": ["마을이 있고", "마을이 있습니다"]}
	var keys := by.keys()
	var parts := []
	for k in keys.size():
		var f := String(keys[k])
		var where: Array = by[f]
		var w := "온 전장에"
		if where.size() == 1:
			w = "%s에" % where[0]
		elif where.size() == 2:
			w = "%s %s에" % [Simulation.jo(String(where[0]), "와"), where[1]]
		parts.append("%s %s" % [w, verb[f][1 if k == keys.size() - 1 else 0]])
	var out := "전장은 %s이고, %s." % [terrain_name(), ", ".join(parts)]
	if ford >= 0:
		out += " %s 강에는 건너기 쉬운 여울이 있습니다." % SECTOR_NAME[ford]
	return out


func feature_name(f: String) -> String:
	return {"hill": "언덕", "forest": "숲", "river": "강", "marsh": "늪", "town": "마을 어귀"}.get(f, "트인 땅")


func feature_desc(f: String) -> String:
	return {"hill": "방어하는 쪽이 높은 곳을 차지합니다. 방어 +25%, 사격 +20%",
		"forest": "화살 -40%, 기병과 전차와 코끼리 -40%",
		"river": "공격하는 쪽이 건너야 합니다. 공격 -20%, 다가가기 느림. 여울에서는 -7%",
		"marsh": "모두 -15%, 기병 -40%",
		"town": "방어하는 쪽 +20%"}.get(f, "")


# ------------------------------------------------------------------ queries

func side_blocks(side: String, include_gone := false) -> Array:
	var out := []
	for b in blocks:
		if b["side"] == side and (include_gone or not bool(b["gone"])):
			out.append(b)
	return out


func active(side: String) -> Array:
	var out := []
	for b in blocks:
		if b["side"] == side and not bool(b["gone"]) and not bool(b["routed"]):
			out.append(b)
	return out


func in_sector(side: String, s: int, front_only := true) -> Array:
	var out := []
	for b in active(side):
		if int(b["sector"]) == s and (not front_only or int(b["row"]) == 0):
			out.append(b)
	return out


func front_cap() -> int:
	return 3 if terr in ["plains", "desert"] else 2


func block_by_id(bid: int) -> Dictionary:
	for b in blocks:
		if int(b["id"]) == bid:
			return b
	return {}


func is_horse(b: Dictionary) -> bool:
	return String(b["cls"]) in ["heavy_cav", "light_cav", "horse_archer", "chariot"]


func can_formation(b: Dictionary, f: String) -> bool:
	var c := String(b["cls"])
	match f:
		"line":
			return true
		"deep":
			return c in ["spear", "heavy_inf", "levy", "elephant"]
		"wedge":
			return c in ["heavy_inf", "heavy_cav", "light_cav", "chariot", "elephant", "levy"]
		"testudo":
			return c in ["heavy_inf", "spear"]
		"skirmish":
			return c in ["missile", "light_cav", "horse_archer"]
	return false


func can_order(b: Dictionary, o: String) -> bool:
	if bool(b["routed"]):
		return o == "rally" and _gen_alive(String(b["side"]))
	match o:
		"flank":
			return is_horse(b) and int(b["sector"]) < 3
		"shoot":
			return float(b["ranged"]) > 0.0
		"rally":
			return bool(b["gen"])
		"charge":
			return String(b["cls"]) != "siege"
	return true


func strength_of(side: String) -> float:
	var t := 0.0
	for b in active(side):
		t += float(b["str"])
	return t


func strength0(side: String) -> float:
	var t := 0.0
	for b in side_blocks(side, true):
		t += float(b["str0"])
	return t


func morale_of(side: String) -> float:
	var t := 0.0
	var w := 0.0
	for b in active(side):
		t += float(b["morale"]) * float(b["str"])
		w += float(b["str"])
	return t / w if w > 0.0 else 0.0


func _gen_alive(side: String) -> bool:
	return not (gen[side] as Dictionary).is_empty() and gen_fate[side] == ""


func _gen_block(side: String) -> Dictionary:
	for b in active(side):
		if bool(b["gen"]):
			return b
	return {}


func _other(side: String) -> String:
	return "d" if side == "a" else "a"


# ------------------------------------------------------------------ deployment

## Doctrines: hammer and anvil (horse strong), hold the hill (high ground
## and bows), envelop (many more men), or plain line.
func _pick_doctrine(side: String) -> String:
	var horse := 0
	var missile := 0
	var n := 0
	for b in side_blocks(side):
		n += 1
		if is_horse(b):
			horse += 1
		if float(b["ranged"]) > 0.0:
			missile += 1
	var mine := float(n)
	var theirs := float(side_blocks(_other(side)).size())
	if side == "d" and ("hill" in field or "town" in field or "river" in field):
		return "hill"
	if mine >= theirs * 1.4 and n >= 5:
		return "envelop"
	if horse >= 2 or float(horse) >= mine * 0.3:
		return "hammer"
	if side == "d" and missile >= 2:
		return "hill"
	return "line"


func doctrine_name(side: String) -> String:
	return {"hammer": "망치와 모루", "hill": "높은 곳 지키기", "envelop": "포위", "line": "정면 대결"}.get(doctrine[side], "")


func auto_deploy(side: String) -> void:
	var list := side_blocks(side)
	var cap := front_cap()
	var counts := [0, 0, 0]
	list.sort_custom(func(x, y): return float(x["att"]) + float(x["def"]) > float(y["att"]) + float(y["def"]))
	var horse := []
	var foot := []
	var bows := []
	for b in list:
		if is_horse(b):
			horse.append(b)
		elif String(b["cls"]) == "missile":
			bows.append(b)
		else:
			foot.append(b)
	# best ground for the centre of gravity
	var strong := 1
	if doctrine[side] == "hill":
		for s in 3:
			if field[s] == "hill":
				strong = s
	elif side == "a":
		# the attacker weights the easiest ground: open land, or the ford
		var best := -99.0
		for s in [1, 0, 2]:
			var sc: float = {"": 0.0, "forest": -1.0, "marsh": -2.0, "river": -2.0, "hill": -2.5, "town": -3.0}.get(String(field[s]), 0.0)
			if s == ford:
				sc = -0.3
			if sc > best:
				best = sc
				strong = s
	# infantry: centre first, then the wings
	var order_s := [strong, 0, 2] if strong == 1 else [strong, 1, 0 if strong == 2 else 2]
	var i := 0
	for b in foot:
		var placed := false
		for k in 3:
			var s: int = order_s[(i + k) % 3] if doctrine[side] == "envelop" else order_s[mini(k, 2)]
			if counts[s] < cap:
				b["sector"] = s
				b["row"] = 0
				counts[s] += 1
				placed = true
				break
		if not placed:
			b["sector"] = strong
			b["row"] = 1
		i += 1
	# horse on the wings (forest and marsh are bad for them)
	var wings := [0, 2]
	if field[0] in ["forest", "marsh"] and not (field[2] in ["forest", "marsh"]):
		wings = [2, 0]
	var wi := 0
	for b in horse:
		var s: int = wings[wi % 2]
		b["sector"] = s
		b["row"] = 0 if counts[s] < cap else 1
		counts[s] += 1
		wi += 1
	# bows behind the strongest line, or in front when nothing else is there
	for b in bows:
		var s := strong
		if counts[s] == 0:
			b["row"] = 0
			counts[s] += 1
		else:
			b["row"] = 1
		b["sector"] = s
	# siege engines and leftovers in reserve
	for b in list:
		if String(b["cls"]) == "siege":
			b["sector"] = 3
			b["row"] = 1
	_formations(side)
	for b in list:
		b["order"] = "shoot" if float(b["ranged"]) > 0.0 else "hold"


func _formations(side: String) -> void:
	var foe_horse := 0
	var foe_bows := 0.0
	for b in active(_other(side)):
		if is_horse(b):
			foe_horse += 1
		foe_bows += float(b["ranged"])
	for b in active(side):
		var c := String(b["cls"])
		if c == "spear" and foe_horse >= 2:
			b["formation"] = "deep"
		elif c == "heavy_inf" and foe_bows >= 10.0 and int(gaps[mini(int(b["sector"]), 2)]) > 0:
			b["formation"] = "testudo"
		elif c in ["heavy_cav", "chariot", "elephant"]:
			b["formation"] = "wedge"
		elif c == "missile":
			b["formation"] = "skirmish" if foe_bows >= 8.0 else "line"
		else:
			b["formation"] = "line"


## Move a block in deployment (or as an order to a reserve block later).
func place(b: Dictionary, sector: int) -> void:
	b["sector"] = sector
	b["row"] = 1 if sector == 3 else (0 if in_sector(String(b["side"]), sector).size() < front_cap() else 1)


## Attach the general to another block (deployment only).
func move_general(b: Dictionary) -> void:
	var side := String(b["side"])
	if not _gen_alive(side):
		return
	for o in side_blocks(side):
		o["gen"] = false
	b["gen"] = true


func start() -> void:
	phase = "fight"
	_log(0, "%s 군이 %s 군에 맞섭니다. %s" % [_name("a"), _name("d"), field_sentence()], "")


func _name(side: String) -> String:
	var n := sim.nation(a_nid if side == "a" else d_nid)
	return n.name if n else "?"


func side_name(side: String) -> String:
	return _name(side)


func _log(r: int, text: String, side: String) -> void:
	log_lines.append({"round": r, "text": text, "side": side})


# ------------------------------------------------------------------ the computer's orders

func ai_orders(side: String) -> void:
	var doc := String(doctrine[side])
	var foe := _other(side)
	for b in active(side):
		b["flank_to"] = -1
		var s := int(b["sector"])
		var c := String(b["cls"])
		var gap: int = int(gaps[s]) if s < 3 else 2
		var my_m := float(b["morale"])
		# tired and shaken blocks step back if there is someone to take their place
		if my_m < 38.0 and s < 3 and in_sector(side, s, false).size() > 1:
			b["order"] = "fall_back"
			continue
		if s == 3:
			# reserves go where the line is thinnest
			var weakest := 1
			var low := 1e9
			for k in 3:
				var st := 0.0
				for o in in_sector(side, k, false):
					st += float(o["str"]) * float(o["morale"]) / 100.0
				var enemy := 0.0
				for o in in_sector(foe, k, false):
					enemy += float(o["str"])
				var need := st - enemy
				if need < low:
					low = need
					weakest = k
			if c != "siege" and (round_no >= 1 or my_m > 60.0):
				place(b, weakest)
				b["order"] = "advance"
			else:
				b["order"] = "hold"
			continue
		if bool(b["gen"]):
			var weak := 0
			for o in in_sector(side, s, false):
				if float(o["morale"]) < 50.0:
					weak += 1
			if weak >= 2:
				b["order"] = "rally"
				continue
		# a flanker already on the enemy's side keeps at it
		if int(b["row"]) == 2:
			b["order"] = "charge" if is_horse(b) and not bool(b["charged"]) else "advance"
			continue
		# with nobody in front, close up on the fight: foot always, horse when there is no flank to ride for
		if s < 3 and c != "siege" and in_sector(foe, s, false).is_empty() and round_no >= 1 \
				and (not is_horse(b) or _flank_target(side, s) < 0):
			var t := _flank_target(side, s)
			if t < 0:
				t = _busiest(foe)
			if t >= 0 and t != s:
				place(b, t)
				b["order"] = "advance"
				_log(round_no + 1, "%s %s 부대가 %s 구역으로 옮겨 갑니다." % [_name(side), b["name"], SECTOR_NAME[t]], side)
				continue
		if float(b["ranged"]) > 0.0 and (c == "missile" or gap <= 1):
			b["order"] = "shoot" if gap <= 1 else ("hold" if doc == "hill" else "advance")
			if c == "horse_archer" and gap > 1:
				b["order"] = "advance"
			continue
		match doc:
			"hammer":
				if is_horse(b):
					var target := _flank_target(side, s)
					if round_no >= 1 and target >= 0 and int(gaps[target]) == 0:
						b["order"] = "flank"
						b["flank_to"] = target
					elif in_sector(foe, s).is_empty() and target >= 0:
						b["order"] = "flank"
						b["flank_to"] = target
					else:
						b["order"] = "charge" if gap <= 1 and not bool(b["charged"]) else "advance"
				else:
					b["order"] = "hold" if s == 1 and gap > 0 and round_no < 2 else "advance"
			"hill":
				var waited := round_no >= 4 or strength_of(foe) < strength_of(side) * 0.7
				if field[s] in ["hill", "town", "river"] and not waited:
					b["order"] = "hold"
				else:
					b["order"] = "advance" if waited or gap == 0 else "hold"
			"envelop":
				if s != 1:
					b["order"] = "charge" if gap <= 1 and not bool(b["charged"]) and c in ["heavy_cav", "chariot", "elephant", "heavy_inf"] else "advance"
				else:
					b["order"] = "hold" if round_no < 2 else "advance"
			_:
				b["order"] = "charge" if gap <= 1 and not bool(b["charged"]) and c in ["heavy_cav", "chariot", "elephant"] else "advance"
	_formations_in_fight(side)


func _formations_in_fight(side: String) -> void:
	for b in active(side):
		var s := int(b["sector"])
		if s >= 3:
			continue
		if String(b["formation"]) == "testudo" and int(gaps[s]) == 0:
			b["formation"] = "line"


## An adjacent sector where the enemy line is engaged and our horse can hit its side.
## The sector where the enemy stands thickest, or -1 if they hold none.
func _busiest(side: String) -> int:
	var best := -1
	var best_v := 0.0
	for k in 3:
		var v := 0.0
		for o in in_sector(side, k, false):
			v += float(o["str"])
		if v > best_v:
			best_v = v
			best = k
	return best


func _flank_target(side: String, s: int) -> int:
	var foe := _other(side)
	var best := -1
	var best_v := 0.0
	for k in [s - 1, s + 1]:
		if k < 0 or k > 2:
			continue
		var v := 0.0
		for o in in_sector(foe, k):
			v += float(o["str"])
		if v > best_v:
			best_v = v
			best = k
	return best


# ------------------------------------------------------------------ a round

## Resolve one round with the orders both sides hold now.
func step() -> void:
	if phase == "deploy":
		start()
	if phase == "done":
		return
	round_no += 1
	events.clear()
	if player_side != "a":
		ai_orders("a")
	if player_side != "d":
		ai_orders("d")
	var before := {"a": strength_of("a"), "d": strength_of("d")}
	_move()
	_missiles()
	_melee()
	_narrate()
	_morale_and_routs()
	_general_risk()
	for b in blocks:
		if bool(b["routed"]) and not bool(b["gone"]):
			b["gone_next"] = int(b.get("gone_next", 0)) + 1
			if int(b["gone_next"]) >= 2:
				b["gone"] = true
	var la := maxf(0.0, float(before["a"]) - strength_of("a"))
	var ld := maxf(0.0, float(before["d"]) - strength_of("d"))
	var note := ""
	for e in events:
		if String(e.get("note", "")) != "":
			note = String(e["note"])
	round_losses.append({"a": la, "d": ld, "note": note})
	var said := false
	for l in log_lines:
		if int(l["round"]) == round_no:
			said = true
			break
	if not said:
		var close := []
		for s in 3:
			close.append(int(gaps[s]))
		var calm := ["양쪽 전열이 거리를 재며 천천히 다가섭니다.", "먼지 속에서 두 군대가 서로를 살핍니다.",
			"북소리만 울릴 뿐, 아직 누구도 먼저 나서지 않습니다.", "양쪽 장교들이 대열을 다듬으며 때를 기다립니다."]
		var grind := ["맞붙은 전열이 숨을 고르며 밀고 밀립니다.", "지친 병사들이 방패를 맞댄 채 버팁니다.",
			"쓰러진 자리를 뒷줄이 메우며 싸움이 이어집니다.", "창끝이 엉키고, 한 걸음씩 땅을 주고받습니다.",
			"고함과 쇠 부딪는 소리가 들판을 덮습니다.", "백부장들이 무너지려는 줄을 다시 세웁니다."]
		var pool: Array = calm if close.min() > 0 else grind
		var text := _pick("calm" if close.min() > 0 else "grind", pool)
		if close.min() == 0 and (la >= 1.0 or ld >= 1.0):
			var na := mil.sim.nation(a_nid)
			var nd := mil.sim.nation(d_nid)
			text = text.trim_suffix(".") + " (%s −%d, %s −%d)" % [na.name if na else "공격", int(la), nd.name if nd else "방어", int(ld)]
		_log(round_no, text, "")
	_check_end()


# ------------------------------------------------------------------ telling the round

## One or two lines on the round's main fighting, with the units' names: the
## heaviest volley, a charge, and the hardest clash, and the general when he is in it.
func _narrate() -> void:
	var clash := {}
	var volley := {}
	var charge := {}
	for e in events:
		match String(e["kind"]):
			"clash":
				if clash.is_empty() or float(e["to_a"]) + float(e["to_d"]) > float(clash["to_a"]) + float(clash["to_d"]):
					clash = e
			"volley":
				if volley.is_empty() or float(e["dmg"]) > float(volley["dmg"]):
					volley = e
			"charge":
				if charge.is_empty():
					charge = e
	if not volley.is_empty() and float(volley["dmg"]) >= 3.0 and (clash.is_empty() or rng.randf() < 0.45):
		var sh := block_by_id(int(volley["block"]))
		var tg := block_by_id(int(volley["target"]))
		if not sh.is_empty() and not tg.is_empty():
			var what := "화살"
			if String(sh["type"]) == "slinger":
				what = "돌팔매"
			var who := _unit(sh)
			var tg_n := _unit(tg)
			var lines := ["%s의 %s %s 위로 쏟아집니다." % [who, Simulation.jo(what, "가"), tg_n],
				"%s의 %s 세례에 %s 대열이 흔들립니다." % [who, what, tg_n],
				"%s 쏜 %s %s의 방패에 박힙니다." % [Simulation.jo(who, "가"), Simulation.jo(what, "가"), tg_n]]
			var t := _pick("volley", lines)
			_log(round_no, t, String(sh["side"]))
	if not charge.is_empty():
		var cb := block_by_id(int(charge["block"]))
		if not cb.is_empty():
			var cl := ["%s 함성과 함께 돌격합니다!", "%s 땅을 울리며 적 전열로 뛰어듭니다!", "%s 창을 낮추고 내달립니다!"]
			_log(round_no, _pick("charge", cl) % Simulation.jo(_unit(cb), "가"), String(cb["side"]))
	if clash.is_empty():
		return
	var s := int(clash["sector"])
	var la := _lead(in_sector("a", s))
	var ld := _lead(in_sector("d", s))
	if la.is_empty() or ld.is_empty():
		return
	var to_a := float(clash["to_a"])
	var to_d := float(clash["to_d"])
	var where := "%s에서 " % SECTOR_NAME[s] if rng.randf() < 0.5 else ""
	var t := ""
	var side := ""
	if to_d > to_a * 1.4 or to_a > to_d * 1.4:
		var win: Dictionary = la if to_d > to_a else ld
		var lose: Dictionary = ld if to_d > to_a else la
		var w := _unit(win)
		var l := _unit(lose)
		var opts := [where + "%s %s 밀어붙입니다." % [Simulation.jo(w, "가"), Simulation.jo(l, "를")],
			where + "%s의 기세에 %s 한 걸음씩 물러섭니다." % [w, Simulation.jo(l, "가")],
			where + "%s %s의 전열을 찢어 놓기 시작합니다." % [Simulation.jo(w, "가"), l]]
		t = _pick("push", opts)
		side = String(win["side"])
	else:
		var a := _unit(la)
		var d := _unit(ld)
		var opts := [where + "%s %s 방패를 맞대고 밀고 밀립니다." % [Simulation.jo(a, "와"), Simulation.jo(d, "가")],
			where + "%s %s의 창끝이 엇갈립니다." % [Simulation.jo(a, "와"), d],
			where + "%s %s 모두 한 발도 물러서지 않습니다." % [Simulation.jo(a, "와"), d]]
		t = _pick("even", opts)
	_log(round_no, t, side)
	# the general, when he fights in this clash
	for gs in ["a", "d"]:
		var gb := _gen_block(gs)
		if gb.is_empty() or not _gen_alive(gs) or int(gb["sector"]) != s or int(gb["row"]) == 1:
			continue
		if rng.randf() < 0.35:
			var gn := String(gen[gs]["name"])
			var gl := ["%s 장군이 맨 앞에서 %s 부대를 이끕니다.", "%s 장군의 깃발 아래 %s 부대가 다시 힘을 냅니다.", "%s 장군이 칼을 들고 %s 부대 사이를 누빕니다."]
			_log(round_no, _pick("gen", gl) % [gn, gb["name"]], gs)
			break


var _last_pick := {}


## A line from a set, never the one this set gave last time.
func _pick(key: String, lines: Array) -> String:
	var k := rng.randi() % lines.size()
	if lines.size() > 1 and int(_last_pick.get(key, -1)) == k:
		k = (k + 1 + rng.randi() % (lines.size() - 1)) % lines.size()
	_last_pick[key] = k
	return String(lines[k])


## "로마 창병" for a block.
func _unit(b: Dictionary) -> String:
	return "%s %s" % [_name(String(b["side"])), b["name"]]


## The block that leads a fight: the strongest one in the front row.
func _lead(list: Array) -> Dictionary:
	var best := {}
	for b in list:
		if int(b["row"]) == 1:
			continue
		if best.is_empty() or float(b["str"]) > float(best["str"]):
			best = b
	return best


func _move() -> void:
	# flanking horse arrive in the chosen sector; reserves come forward
	for b in active("a") + active("d"):
		var side := String(b["side"])
		match String(b["order"]):
			"flank":
				var t := int(b["flank_to"])
				if t >= 0 and t != int(b["sector"]):
					events.append({"kind": "move", "block": int(b["id"]), "from": int(b["sector"]), "to": t})
					b["sector"] = t
					b["row"] = 2          # on the enemy's side: a flanker
					b["fatigue"] = float(b["fatigue"]) + 10.0
					_log(round_no, "%s %s 부대가 %s 측면으로 돌아갑니다." % [_name(side), b["name"], SECTOR_NAME[t]], side)
			"fall_back":
				if int(b["sector"]) < 3:
					events.append({"kind": "move", "block": int(b["id"]), "from": int(b["sector"]), "to": 3})
					if int(b["row"]) == 0 and int(gaps[int(b["sector"])]) == 0:
						b["str"] = float(b["str"]) * 0.94          # turning your back costs
					b["sector"] = 3
					b["row"] = 1
					b["order"] = "hold"
			"advance", "charge":
				if int(b["row"]) == 1 and int(b["sector"]) < 3 and in_sector(side, int(b["sector"])).size() < front_cap():
					b["row"] = 0
	# fill holes in the front from the second row
	for side in ["a", "d"]:
		for s in 3:
			var front := in_sector(side, s)
			for b in in_sector(side, s, false):
				if front.size() >= front_cap():
					break
				if int(b["row"]) == 1:
					b["row"] = 0
					front.append(b)
	# the lines close in
	for s in 3:
		if int(gaps[s]) == 0:
			continue
		var step_a := _closing(in_sector("a", s), s, "a")
		var step_d := _closing(in_sector("d", s), s, "d")
		var closing := maxi(step_a, step_d)
		if closing > 0:
			gaps[s] = maxi(0, int(gaps[s]) - closing)
			if int(gaps[s]) == 0 and not in_sector("a", s).is_empty() and not in_sector("d", s).is_empty():
				events.append({"kind": "contact", "sector": s, "note": "%s 구역에서 두 군대가 맞붙었습니다" % SECTOR_NAME[s]})
				_log(round_no, "%s 구역에서 전열이 맞붙었습니다." % SECTOR_NAME[s], "")


func _closing(front: Array, s: int, side: String) -> int:
	var best := 0
	for b in front:
		var o := String(b["order"])
		if o in ["advance", "charge"]:
			var sp := 2 if is_horse(b) and o == "charge" else 1
			if String(b["formation"]) == "testudo":
				sp = 1 if round_no % 2 == 0 else 0
			if side == "a" and field[s] == "river" and s != ford and round_no % 2 == 1:
				sp = maxi(0, sp - 1)
			if field[s] == "marsh":
				sp = mini(sp, 1)
			best = maxi(best, sp)
	return best


func _feature_mult(b: Dictionary, s: int, defending: bool) -> float:
	if s > 2:
		return 1.0
	var f: String = field[s]
	var side := String(b["side"])
	var m := 1.0
	match f:
		"hill":
			if side == "d":
				m *= 1.18
		"forest":
			if String(b["cls"]) in ["heavy_cav", "light_cav", "horse_archer", "chariot", "elephant"]:
				m *= 0.6
		"river":
			if side == "a" and not defending:
				m *= 0.93 if s == ford else 0.8
		"marsh":
			m *= 0.85
			if is_horse(b):
				m *= 0.7
		"town":
			if side == "d":
				m *= 1.2
	if String(b["cls"]) == "chariot" and terr in ["hills", "mountains", "marsh"]:
		m *= 0.6
	return m


func _side_mult(side: String) -> float:
	var n := sim.nation(a_nid if side == "a" else d_nid)
	var m := 1.0
	if n != null:
		m *= 1.0 + sim.stat(n, "combat")
		if float(n.last.get("food_ratio", 1.0)) < 0.95:
			m *= 0.85
	var g: Dictionary = gen[side]
	if _gen_alive(side):
		m *= 1.0 + 0.04 * int(g["skill"])
		if side == "a" and sim.officers.has_trait(g, "aggressive"):
			m *= 1.1
		if side == "d" and sim.officers.has_trait(g, "cautious"):
			m *= 1.1
	if side == "a" and _landed:
		m *= 0.82
	# the attacker chose the day and the place (the automatic battle gives the same edge
	# by setting its attack against the defence)
	if side == "a":
		m *= 1.15
	if side == "d" and sim.controller[pid] == d_nid:
		m *= 1.0 + sim.building_stat(pid, "defense") * 0.5
	return m


func _morale_factor(b: Dictionary) -> float:
	return clampf(0.55 + 0.45 * float(b["morale"]) / 100.0, 0.4, 1.1) * clampf(1.0 - float(b["fatigue"]) / 250.0, 0.6, 1.0)


func _missiles() -> void:
	for b in active("a") + active("d"):
		if String(b["order"]) != "shoot" or float(b["ranged"]) <= 0.0:
			continue
		var side := String(b["side"])
		var s := int(b["sector"])
		if s > 2:
			continue
		var reach := 1
		if int(gaps[s]) > reach:
			continue
		var targets := in_sector(_other(side), s)
		if targets.is_empty():
			targets = in_sector(_other(side), s, false)
		if targets.is_empty():
			continue
		var t: Dictionary = targets[rng.randi() % targets.size()]
		var power := float(b["ranged"]) * float(b["str"]) / 100.0 * _morale_factor(b) * _side_mult(side)
		if String(b["formation"]) == "skirmish":
			power *= 1.2
		if int(b["row"]) == 1:
			power *= 0.8               # shooting over our own line
		if field[s] == "hill" and side == "d":
			power *= 1.2
		if field[s] == "forest":
			power *= 0.6
		var dmg := power * 1.15 * float(FORMATIONS[String(t["formation"])]["missile"]) * rng.randf_range(0.85, 1.15)
		dmg = minf(dmg, float(t["str"]))
		t["str"] = float(t["str"]) - dmg
		t["morale"] = float(t["morale"]) - dmg * 0.9
		losses[String(t["side"])] = float(losses[String(t["side"])]) + dmg
		events.append({"kind": "volley", "block": int(b["id"]), "target": int(t["id"]), "dmg": dmg})
		# elephants may panic under arrows
		if String(t["cls"]) == "elephant" and dmg > 4.0 and rng.randf() < 0.18:
			t["morale"] = float(t["morale"]) - 30.0
			for o in in_sector(String(t["side"]), s, false):
				if o != t:
					o["str"] = float(o["str"]) - 6.0
					o["morale"] = float(o["morale"]) - 8.0
			events.append({"kind": "panic", "block": int(t["id"]), "note": "화살에 놀란 코끼리가 아군을 짓밟았습니다"})
			_log(round_no, "%s 코끼리가 화살에 놀라 날뜁니다!" % _name(String(t["side"])), String(t["side"]))


func _melee() -> void:
	for s in 3:
		if int(gaps[s]) > 0:
			continue
		var A := in_sector("a", s)
		var D := in_sector("d", s)
		var Af := []
		var Df := []
		for b in A:
			if int(b["row"]) == 2:
				Af.append(b)
		for b in D:
			if int(b["row"]) == 2:
				Df.append(b)
		# flankers with nobody in front to fight hit the side of the enemy line
		if (A.size() - Af.size()) == 0 and Af.is_empty() or (D.size() - Df.size()) == 0 and Df.is_empty():
			if A.is_empty() or D.is_empty():
				continue
		var pa := _power(A, D, s, "a")
		var pd := _power(D, A, s, "d")
		var r := pa / maxf(pd, 0.05)
		var to_d := clampf(12.0 * pow(r, 0.8), 2.5, 34.0) * rng.randf_range(0.9, 1.1)
		var to_a := clampf(12.0 / pow(r, 0.8), 2.5, 34.0) * rng.randf_range(0.9, 1.1)
		_deal(D, to_d, Af.size() > 0)
		_deal(A, to_a, Df.size() > 0)
		# the side being pushed back feels it
		var loser: Array = D if to_d > to_a * 1.15 else (A if to_a > to_d * 1.15 else [])
		for b in loser:
			b["morale"] = float(b["morale"]) - 6.0
		events.append({"kind": "clash", "sector": s, "to_a": to_a, "to_d": to_d})
		for b in A + D:
			b["contact"] = true
			if String(b["order"]) == "charge":
				if not bool(b["charged"]):
					events.append({"kind": "charge", "block": int(b["id"]), "sector": s})
				b["charged"] = true
				b["fatigue"] = float(b["fatigue"]) + 18.0
				b["order"] = "advance"
			else:
				b["fatigue"] = float(b["fatigue"]) + 6.0
		if not Af.is_empty():
			events.append({"kind": "flank", "sector": s, "side": "a", "note": "%s 군이 %s 측면을 쳤습니다" % [_name("a"), SECTOR_NAME[s]]})
		if not Df.is_empty():
			events.append({"kind": "flank", "sector": s, "side": "d", "note": "%s 군이 %s 측면을 쳤습니다" % [_name("d"), SECTOR_NAME[s]]})
	# flankers who arrive where the enemy stands alone still strike its rear
	for side in ["a", "d"]:
		for s in 3:
			var fl := []
			for b in in_sector(side, s):
				if int(b["row"]) == 2:
					fl.append(b)
			if fl.is_empty() or int(gaps[s]) == 0:
				continue
			gaps[s] = 0


func _power(mine: Array, theirs: Array, s: int, side: String) -> float:
	var p := 0.0
	var spears := 0.0
	for o in theirs:
		if String(o["cls"]) == "spear" and String(o["formation"]) == "deep":
			spears += 1.0
	for b in mine:
		var f: Dictionary = FORMATIONS[String(b["formation"])]
		var base := float(b["att"]) * float(f["att"])
		# defenders who hold fight with their shields up
		if String(b["order"]) == "hold":
			base = base * 0.35 + float(b["def"]) * float(f["def"]) * 0.65 * 1.03
		else:
			base = base * 0.65 + float(b["def"]) * float(f["def"]) * 0.35
		var m := float(b["str"]) / 100.0 * _morale_factor(b) * _feature_mult(b, s, String(b["order"]) == "hold")
		if String(b["order"]) == "charge" and not bool(b["charged"]):
			var res := 1.0
			for o in theirs:
				res = maxf(res, float(FORMATIONS[String(o["formation"])]["charge_res"]))
			base += float(b["shock"]) * 2.2 / res
			if String(b["formation"]) == "wedge":
				base *= 1.15
		if int(b["row"]) == 2:
			var vuln := 1.0
			for o in theirs:
				vuln = maxf(vuln, float(FORMATIONS[String(o["formation"])]["flank_vuln"]))
			base *= (1.4 + float(b["flankp"]) * 0.1) * vuln / (1.0 + spears * 0.3)
		if bool(b["gen"]) and _gen_alive(side):
			base *= 1.1
		p += base * m
	# second-row support pushes the front
	for b in in_sector(side, s, false):
		if int(b["row"]) == 1 and String(b["cls"]) != "missile":
			p += float(b["att"]) * 0.15 * float(b["str"]) / 100.0
	return p * _side_mult(side)


func _deal(targets: Array, dmg: float, flanked: bool) -> void:
	if targets.is_empty():
		return
	var front := []
	for t in targets:
		if int(t["row"]) != 2:
			front.append(t)
	if front.is_empty():
		front = targets
	var each := dmg / maxf(1.0, sqrt(float(front.size())))
	for t in front:
		var d := minf(each * float(FORMATIONS[String(t["formation"])]["def"]) ** -1.0, float(t["str"]))
		t["str"] = float(t["str"]) - d
		t["morale"] = float(t["morale"]) - d * 1.5 - (12.0 if flanked else 0.0)
		losses[String(t["side"])] = float(losses[String(t["side"])]) + d


func _morale_and_routs() -> void:
	var newly := []
	for b in active("a") + active("d"):
		var side := String(b["side"])
		var s := int(b["sector"])
		# a general nearby steadies men; rest in reserve heals morale
		if _gen_alive(side) and s < 3 and not _gen_block(side).is_empty() and int(_gen_block(side)["sector"]) == s:
			b["morale"] = float(b["morale"]) + (8.0 if sim.officers.has_trait(gen[side], "beloved") else 4.0)
		if s == 3:
			b["morale"] = minf(100.0 * float(b["mbase"]) + 10.0, float(b["morale"]) + 12.0)
			b["fatigue"] = maxf(0.0, float(b["fatigue"]) - 15.0)
		b["morale"] = minf(float(b["morale"]), 120.0)
		if float(b["str"]) <= 3.0:
			b["gone"] = true
			newly.append(b)
			continue
		# men break sooner once their ranks are thinned
		var thinned := 1.0 - float(b["str"]) / maxf(float(b["str0"]), 1.0)
		if float(b["morale"]) + float(FORMATIONS[String(b["formation"])]["morale"]) < ROUT_AT + thinned * 45.0:
			b["routed"] = true
			b["order"] = "fall_back"
			newly.append(b)
	for b in newly:
		var side := String(b["side"])
		var s := int(b["sector"])
		events.append({"kind": "rout", "block": int(b["id"]), "note": "%s %s 부대가 무너졌습니다" % [_name(side), b["name"]]})
		_log(round_no, "%s %s 부대가 무너져 달아납니다." % [_name(side), b["name"]], side)
		for o in active(side):
			if int(o["sector"]) == s:
				o["morale"] = float(o["morale"]) - 12.0
			elif absi(int(o["sector"]) - s) == 1 and int(o["sector"]) < 3:
				o["morale"] = float(o["morale"]) - 5.0
		# horse of the other side cut down the fleeing
		var chase := 0.0
		for o in in_sector(_other(side), s, false):
			chase += float(o["pursuit"]) * float(o["str"]) / 100.0
		if chase > 0.0:
			var d := minf(float(b["str"]), 4.0 + chase * 2.5)
			b["str"] = float(b["str"]) - d
			losses[side] = float(losses[side]) + d
			if float(b["str"]) < 15.0 and rng.randf() < 0.5:
				b["gone"] = true
				b["captured"] = true
				captured[side] = int(captured[side]) + 1
				_log(round_no, "%s 부대가 포로로 잡혔습니다." % b["name"], side)
	# rally: a general gathers his routed men
	for side in ["a", "d"]:
		var gb := _gen_block(side)
		if gb.is_empty() or String(gb["order"]) != "rally":
			continue
		for b in side_blocks(side):
			if bool(b["routed"]) and not bool(b["gone"]) and rng.randf() < 0.6:
				b["routed"] = false
				b["gone_next"] = 0
				b["morale"] = 45.0
				b["sector"] = 3
				b["row"] = 1
				b["order"] = "hold"
				_log(round_no, "%s 장군이 %s 부대를 다시 모았습니다." % [gen[side]["name"], b["name"]], side)
		for b in active(side):
			if int(b["sector"]) == int(gb["sector"]):
				b["morale"] = float(b["morale"]) + 10.0


func _general_risk() -> void:
	for side in ["a", "d"]:
		if not _gen_alive(side):
			continue
		var gb: Dictionary = {}
		for b in side_blocks(side, true):
			if bool(b["gen"]):
				gb = b
		if gb.is_empty():
			continue
		var risk := 0.0
		if bool(gb["contact"]) and int(gb["sector"]) < 3 and int(gaps[int(gb["sector"])]) == 0:
			risk = 0.03
		if bool(gb["routed"]) or bool(gb["gone"]):
			risk = 0.2
		if risk > 0.0 and rng.randf() < risk:
			var fate := "captured" if bool(gb.get("captured", false)) or rng.randf() < 0.3 else "killed"
			gen_fate[side] = fate
			gb["gen"] = false
			var gname := String(gen[side]["name"])
			_log(round_no, ("%s 장군이 전사했습니다!" if fate == "killed" else "%s 장군이 사로잡혔습니다!") % gname, side)
			events.append({"kind": "general", "side": side, "note": "%s 장군이 %s" % [gname, "쓰러졌습니다" if fate == "killed" else "사로잡혔습니다"]})
			for b in active(side):
				b["morale"] = float(b["morale"]) - 15.0


func _check_end() -> void:
	for side in ["a", "d"]:
		var act := active(side)
		var fighting := 0
		for b in act:
			if String(b["cls"]) != "siege":
				fighting += 1
		if fighting == 0 or strength_of(side) < strength0(side) * 0.15:
			_finish(_other(side))
			return
	# a broken army does not stand about waiting for the sun to set
	for side in ["a", "d"]:
		var mine := strength_of(side)
		var theirs := strength_of(_other(side))
		if mine < strength0(side) * 0.45 and morale_of(side) < 62.0 and theirs > mine * 1.8:
			_log(round_no, "%s 군이 더 버티지 못하고 물러납니다." % _name(side), side)
			_finish(_other(side))
			return
	if round_no >= MAX_ROUNDS:
		var sa := strength_of("a") * morale_of("a")
		var sd := strength_of("d") * morale_of("d")
		# like the automatic battle: the attacker needs a clear edge to take the field,
		# either in men left or in how much less of its army it has lost
		var ka := sa / maxf(strength0("a") * 100.0, 1.0)
		var kd := sd / maxf(strength0("d") * 100.0, 1.0)
		_finish("a" if sa > sd * 1.1 or (ka > kd * 1.1 and sa > sd * 0.75) else "d")


func _finish(w: String) -> void:
	winner = w
	phase = "done"
	_pursuit(w)
	_log(round_no, "%s 군이 전장을 차지했습니다." % _name(w), w)


## The winner rides down the beaten army, as in the automatic battle. An army
## that withdrew in good order loses less.
func _pursuit(w: String) -> void:
	var l := _other(w)
	var losers := side_blocks(l, true).filter(func(b): return float(b["str"]) > 0.0 and not bool(b.get("captured", false)))
	if losers.is_empty():
		return
	var push := 0.0
	for b in active(w):
		push += float(b["pursuit"])
	var chase := clampf(3.0 + push / maxf(losers.size(), 1.0) * 3.0, 2.0, 30.0)
	var g: Dictionary = gen[l]
	if not g.is_empty() and sim.officers.has_trait(g, "cautious"):
		chase *= 0.5
	var gw: Dictionary = gen[w]
	if not gw.is_empty() and sim.officers.has_trait(gw, "aggressive"):
		chase *= 1.3
	if retreated == l:
		chase *= 0.4
	var total := 0.0
	for b in losers:
		var d := minf(chase * (1.5 if bool(b["routed"]) else 1.0), float(b["str"]))
		b["str"] = float(b["str"]) - d
		total += d
	losses[l] = float(losses[l]) + total
	round_losses.append({"a": total if l == "a" else 0.0, "d": total if l == "d" else 0.0,
		"note": "%s 군이 물러나는 적을 뒤쫓았습니다" % _name(w), "name": "추격"})
	_log(round_no, "%s 군이 달아나는 적을 뒤쫓아 %d명 남짓을 더 쓰러뜨렸습니다." % [_name(w), int(round(total))], w)


## The player gives up the field: the army withdraws in order.
func withdraw(side: String) -> void:
	retreated = side
	for b in active(side):
		if int(b["sector"]) < 3 and int(gaps[int(b["sector"])]) == 0:
			var d := minf(float(b["str"]), 5.0)
			b["str"] = float(b["str"]) - d
			losses[side] = float(losses[side]) + d
	_log(round_no, "%s 군이 질서 있게 물러납니다." % _name(side), side)
	_finish(_other(side))


## Let the computer play the rest of the battle for both sides.
func play_out() -> void:
	player_side = ""
	while phase != "done":
		step()


# ------------------------------------------------------------------ back to the world

## Write the outcome onto the real units and the chronicle. Returns true if the
## attacker won. The attacking units are not moved; the caller does that.
func apply() -> bool:
	var won := winner == "a"
	var an := sim.nation(a_nid)
	var dn := sim.nation(d_nid)
	for b in blocks:
		var u := mil.find_unit(int(b["uid"]))
		if u.is_empty():
			continue
		var lost := maxf(0.0, float(b["str0"]) - float(b["str"]))
		u["hp"] = maxf(0.0, float(b["str"]))
		if bool(b.get("captured", false)):
			u["hp"] = 0.0
			lost = float(b["str0"])
		mil._casualties(u, lost)
		u["mv"] = 0.0
	# generals
	var notes := []
	var big := blocks.size() >= 6
	for side in ["a", "d"]:
		var g: Dictionary = gen[side]
		if g.is_empty():
			continue
		if gen_fate[side] != "":
			var line := "%s 장군이 전투에서 %s" % [g["name"], "전사했습니다" if gen_fate[side] == "killed" else "사로잡혔습니다"]
			sim.officers._remove(g)
			notes.append(line)
		else:
			var m := sim.officers.after_battle(g, (side == "a") == won, big)
			if m != "":
				notes.append(m)
	for side in ["a", "d"]:
		if int(captured[side]) > 0:
			notes.append("%s 부대 %d개가 포로로 잡혔습니다" % [_name(side), int(captured[side])])
			sim.diplomacy.add_battle_score(a_nid if side == "d" else d_nid, a_nid if side == "a" else d_nid, 1.5 * int(captured[side]))
	mil._battle_result(an, dn, won)
	if won:
		for b in side_blocks("d", true):
			var u := mil.find_unit(int(b["uid"]))
			if not u.is_empty() and float(u["hp"]) > 5.0:
				mil._retreat(u)
	mil._remove_dead()
	var phases := []
	for i in round_losses.size():
		var rl: Dictionary = round_losses[i]
		phases.append({"name": String(rl.get("name", "%d라운드" % (i + 1))), "a": float(rl["a"]) / maxf(side_blocks("a", true).size(), 1.0),
			"d": float(rl["d"]) / maxf(side_blocks("d", true).size(), 1.0), "note": rl["note"]})
	var rep := {
		"id": sim.next_battle_id, "turn": sim.turn, "year": sim.years_label(), "pid": pid,
		"place": String(sim.place_name(pid)), "terrain": terrain_name(),
		"width": front_cap() * 3, "winner": winner, "tactical": true,
		"a": _report_side("a"), "d": _report_side("d"), "phases": phases, "notes": notes,
	}
	sim.next_battle_id += 1
	sim.battles.append(rep)
	while sim.battles.size() > Military.MAX_BATTLES:
		sim.battles.pop_front()
	sim.notify("%s 전투: %s 승리 (직접 지휘)" % [rep["place"], _name(winner)], "battle", [a_nid, d_nid], pid, "battle")
	for m in notes:
		sim.notify(m, "battle", [a_nid, d_nid], pid)
	sim.units_changed.emit()
	return won


func _report_side(side: String) -> Dictionary:
	var types := {}
	for b in side_blocks(side, true):
		types[String(b["name"])] = int(types.get(String(b["name"]), 0)) + 1
	var mods := []
	var g: Dictionary = gen[side]
	if not g.is_empty():
		mods.append(["장군 %s, 지휘 %d" % [g["name"], int(g["skill"])], 4 * int(g["skill"])])
	else:
		mods.append(["이끄는 장군이 없음", 0])
	mods.append(["작전: %s" % doctrine_name(side) if side != player_side else "작전: 직접 지휘", 0])
	for s in 3:
		if field[s] != "" and (field[s] in ["hill", "town"] and side == "d" or field[s] == "river" and side == "a"):
			mods.append(["%s의 %s" % [SECTOR_NAME[s], feature_name(field[s])], 25 if side == "d" else -25])
	if side == "a" and _landed:
		mods.append(["바다에서 상륙하며 싸움", -18])
	var n := side_blocks(side, true).size()
	return {"nid": a_nid if side == "a" else d_nid, "name": _name(side), "gen": "" if g.is_empty() else String(g["name"]),
		"types": types, "count": n, "loss": snappedf(float(losses[side]) / maxf(n, 1.0), 0.1),
		"morale": snappedf(morale_of(side), 0.1), "mods": mods}
