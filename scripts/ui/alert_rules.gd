class_name AlertRules
extends RefCounted
## Standing alerts, the row of small icons under the top bar: each stays while
## its condition holds, coloured by how bad it is, with the reasons on hover
## and a place or a panel to go to on click.
##
## An alert is a Dictionary:
##   key    one per kind, for muting and for grouping
##   icon   UiIcons kind
##   sev    1 = worth a look, 2 = dangerous
##   title  short Korean line
##   tip    tooltip body; signed figures turn green or red
##   page   ledger page to open, or ""
##   pid    province to show, or -1

const WARN := 1
const DANGER := 2


static func collect(sim: Simulation) -> Array:
	var me := sim.player_nation()
	if me == null or me.exiled:
		return []
	var out := []
	var provs := sim.provinces_of(me.id)
	var mine := {}
	for pid in provs:
		mine[pid] = true

	# stability, with where it is heading and why
	if me.stability < 40.0:
		var sb: Array = sim.politics.stability_breakdown(me)
		var tip := "안정 %d (향하는 값 %d)\n" % [int(me.stability), int(sb[0])]
		tip += _parts(sb[1])
		tip += "\n안정이 낮으면 반란, 쿠데타, 내전 위험이 커집니다."
		out.append(_a("stability", "stability", DANGER if me.stability < 25.0 else WARN, "안정이 낮습니다", tip, "정치"))

	# unrest in the army
	if me.discontent >= 35.0:
		out.append(_a("discontent", "discontent", DANGER if me.discontent >= 60.0 else WARN, "군의 불만이 큽니다",
			"군 불만 %d%%\n50%%를 넘으면 안정이 깎이고 쿠데타 위험이 커집니다.\n군대에 급료를 주거나 전쟁을 끝내면 줄어듭니다." % int(me.discontent), "정치"))

	# revolt, coup, civil war
	var r: Dictionary = sim.politics.risks(me)
	var names := {Politics.REVOLUTION: ["revolution", "혁명"], Politics.COUP: ["coup", "쿠데타"], Politics.CIVIL_WAR: ["civil_war", "내전"]}
	for k in names:
		var v := float(r[k])
		if v >= 30.0:
			var nm: Array = names[k]
			var tip2 := "%s 위험 %d%%\n" % [nm[1], int(v)]
			tip2 += "안정 %d\n군 불만 %d%%\n전쟁 피로 %d%%\n" % [int(me.stability), int(me.discontent), int(me.war_exhaustion)]
			tip2 += "!%d%%를 넘으면 매 턴 터질 수 있습니다." % 55
			out.append(_a(nm[0], nm[0], DANGER if v >= 55.0 else WARN, "%s 위험 %d%%" % [nm[1], int(v)], tip2, "정치"))

	# food
	var fr := float(me.last.get("food_ratio", 1.0))
	if fr < 1.0:
		out.append(_a("food", "food", DANGER if fr < 0.85 else WARN, "식량이 모자랍니다",
			"식량 %d%%\n−%d%% 모자람\n굶주리면 인구가 줄고 안정이 떨어집니다.\n농지를 짓거나 곡창 지대를 넓히세요." % [int(fr * 100.0), int((1.0 - fr) * 100.0)], "나라"))

	# money
	var inc: Dictionary = sim.economy.income(me, true)
	var net := float(inc.get("net", 0.0))
	if me.gold < 0.0 or (net < 0.0 and me.gold + net * 3.0 < 0.0):
		var tip3 := "국고 %+d, 턴마다 %+.1f\n" % [int(me.gold), net]
		tip3 += _parts(inc.get("parts", {}).get("net", []))
		if me.gold < 0.0:
			tip3 += "\n!빚이 있으면 안정 −10, 군대가 급료를 못 받습니다."
		out.append(_a("gold", "gold", DANGER if me.gold < 0.0 else WARN, "국고가 바닥납니다" if me.gold >= 0.0 else "국고가 비었습니다", tip3, "나라"))
	if me.gold < 0.0 and not sim.military.units_of(me.id).is_empty():
		out.append(_a("unpaid", "pay_army", DANGER, "군대가 급료를 못 받습니다",
			"국고 %+d\n급료가 밀리면 군 불만이 오릅니다." % int(me.gold), "나라"))

	# war: enemies near, sieges, idle armies
	var foes := sim.diplomacy.at_war_with_list(me.id)
	if not foes.is_empty():
		var near_pid := -1
		var siege_pid := -1
		var cap_threat := false
		for u in sim.units:
			if not (int(u["n"]) in foes):
				continue
			var p := int(u["p"])
			if mine.has(p):
				siege_pid = p
				if p == me.capital:
					cap_threat = true
			else:
				for q in sim.neighbors_of(p):
					if mine.has(int(q)):
						near_pid = p
						if int(q) == me.capital:
							cap_threat = true
						break
		if cap_threat:
			out.append(_a("capital", "siege", DANGER, "수도가 위협받습니다",
				"!적군이 수도 %s 가까이 있습니다.\n수도를 잃으면 안정이 크게 떨어집니다." % sim.place_name(me.capital), "", me.capital))
		if siege_pid > 0:
			var occ := 0
			for pid in provs:
				if sim.controller[pid] != me.id:
					occ += 1
			if not sim.civ.on():   # the unit war says it unit by unit, below
				out.append(_a("siege", "walls", DANGER, "적이 우리 땅에 있습니다",
					"%s에 적군\n점령당한 땅 %d곳" % [sim.place_name(siege_pid), occ], "", siege_pid))
		elif near_pid > 0:
			out.append(_a("border", "army", WARN, "국경에 적군",
				"%s에 적군이 모였습니다." % sim.place_name(near_pid), "", near_pid))
		var idle := 0
		var idle_pid := -1
		for u in sim.military.units_of(me.id):
			if sim.civ.on():
				if float(u.get("mv", 0.0)) > 0.0 and not bool(u.get("skip", false)) and (u["path"] as Array).is_empty() \
						and String(u.get("st", "")) == "":
					idle += 1
					idle_pid = int(u["p"])
			elif (u["path"] as Array).is_empty():
				idle += 1
				idle_pid = int(u["p"])
		var promo := 0
		var promo_pid := -1
		if sim.civ.on():
			for u in sim.military.units_of(me.id):
				if sim.civ.promo_left(u) > 0:
					promo += 1
					promo_pid = int(u["p"])
		if promo > 0:
			out.append(_a("promo", "star", WARN, "승급할 부대 %d" % promo,
				"싸워서 경험을 쌓은 부대가 새 기술을 익힐 수 있습니다.\n부대를 고르면 오른쪽 지역 카드에 고를 기술이 나옵니다.", "", promo_pid))
		if idle > 0 and sim.civ.on():
			out.append(_a("idle", "helmet", WARN, "움직일 수 있는 부대 %d" % idle,
				"이번 턴 아직 움직이지 않은 부대가 %d개 있습니다.\nN 키로 차례대로 고르고, F 키로 그 자리를 지키게 할 수 있습니다." % idle, "", idle_pid))
		elif idle > 0 and sim.era_rule("war_mode") == "units":
			out.append(_a("idle", "helmet", WARN, "명령을 기다리는 부대 %d" % idle,
				"전쟁 중인데 움직이지 않는 부대가 %d개 있습니다.\n부대를 골라 적 땅을 오른쪽 클릭하세요." % idle, "", idle_pid))
	if sim.era_rule("war_mode") == "units":
		var worn := 0
		var worn_pid := -1
		var worst := 0.0
		var stacks := {}
		for u in sim.military.land_units_of(me.id):
			var att := float(u.get("att", 0.0))
			if att > 0.0:
				worn += 1
				if att > worst:
					worst = att
					worn_pid = int(u["p"])
			stacks[int(u["p"])] = int(stacks.get(int(u["p"]), 0)) + 1
		if worn > 0:
			out.append(_a("supply", "supply", DANGER if worst >= 6.0 else WARN, "소모를 겪는 부대 %d" % worn,
				"보급이 모자라거나 너무 많이 모인 부대 %d개\n가장 심한 곳 체력 %+.1f/턴\n우리 땅으로 물리거나 군대를 나누세요." % [worn, -worst], "", worn_pid))
		if sim.civ.on():
			stacks.clear()
			_civ_city_alerts(sim, me, out)
			_civ_invaders(sim, me, mine, out)
		var bare := 0
		var bare_pid := -1
		for p in stacks:
			if int(stacks[p]) >= 3 and sim.officers.commander(me.id, int(p)).is_empty():
				bare += 1
				bare_pid = int(p)
		if bare > 0:
			out.append(_a("general", "general", WARN, "장군 없는 군대 %d" % bare,
				"부대 3개 이상이 모인 곳에 장군이 없습니다.\n장군이 없으면 사기 -10%%\n그곳 카드에서 장군을 고용하세요.", "", bare_pid))
		var can_storm := -1
		for pid in range(1, sim.map.max_id + 1):
			if sim.civ.on():
				break
			if sim.siege[pid] <= 0:
				continue
			if sim.military.can_assault(me.id, pid) == "" and sim.military.assault_odds(me.id, pid) >= 1.15:
				can_storm = pid
				break
		if can_storm > 0:
			out.append(_a("assault", "assault", WARN, "강습할 수 있는 성",
				"%s 성벽이 약해졌습니다.\n+강습하면 이길 가능성이 높습니다." % sim.place_name(can_storm), "", can_storm))
	if me.war_exhaustion >= 40.0:
		out.append(_a("exhaustion", "exhaustion", DANGER if me.war_exhaustion >= 70.0 else WARN, "전쟁 피로 %d%%" % int(me.war_exhaustion),
			"전쟁 피로 %d%%\n안정 %+.1f\n강화를 맺으면 줄어듭니다." % [int(me.war_exhaustion), -me.war_exhaustion * 0.25], "외교"))

	# idle hands: nothing being built, no research chosen
	var building := false
	for pid in provs:
		if sim.build_item[pid] != -1:
			building = true
			break
	if not building and not provs.is_empty():
		out.append(_a("build", "settle", WARN, "아무것도 짓고 있지 않습니다",
			"짓는 건물이 없습니다.\n수도를 눌러 건물을 고르세요.", "", me.capital))
	if me.research_tech == "" and not sim.economy.available_techs(me).is_empty():
		out.append(_a("research", "research", WARN, "빈 연구 슬롯", "하던 연구가 끝났습니다.\n눌러서 연구 나무를 열고 다음 기술을 고르세요.\n고를 때까지 연구 점수는 모아 둡니다.", "기술"))
	if me.route_node == "" and not sim.politics.available_nodes(me).is_empty():
		out.append(_a("route", "route", WARN, "빈 노선 슬롯", "하던 노선이 끝났습니다.\n눌러서 노선 나무를 열고 다음 칸을 고르세요.", "노선"))
	# the worst first
	out.sort_custom(func(a, b): return int(a["sev"]) > int(b["sev"]))
	return out


## Happenings worth a big pause and the scroll: [title, body] or [].
static func big_pause(line: Dictionary, player: int) -> bool:
	var about: Array = line.get("about", [])
	if player == 0 or not (player in about):
		return false
	var tag := String(line.get("tag", ""))
	if tag == "war_declared" and not about.is_empty() and int(about[0]) == player:
		return false          # our own declaration needs no alarm
	return tag in ["coup", "revolution", "collapse", "war_declared"]


## One-off notifications for the stack on the right: which log lines and how long.
static func is_notice(line: Dictionary) -> bool:
	return String(line.get("tag", "")) != "" or String(line.get("kind", "")) in ["war", "battle", "politics", "diplomacy", "peace", "tech"]


static func notice_icon(line: Dictionary) -> String:
	match String(line.get("tag", "")):
		"capture", "retake", "capital_fall": return "siege"
		"war_declared": return "war"
		"coup": return "coup"
		"revolution": return "revolution"
		"civil_war": return "civil_war"
		"collapse": return "collapse"
		"election": return "politics"
		"battle": return "army"
		"opportunity": return "war"
		"wonder", "wonder_start", "wonder_lost": return "laurel"
		"union": return "alliance"
		"ambition_due": return "laurel"
		"ambition": return "laurel"
		"threat": return "walls"
	match String(line.get("kind", "")):
		"diplomacy": return "alliance"
		"peace": return "peace"
		"tech": return "research"
		"build": return "settle"
	return "chronicle"


## How bad a notice is for the player: 2 red, 1 gold, 0 plain.
static func notice_sev(line: Dictionary) -> int:
	var t := String(line.get("tag", ""))
	if t in ["coup", "revolution", "civil_war", "collapse", "war_declared", "capture", "threat"]:
		return 2
	if t in ["battle", "election", "retake", "opportunity", "wonder", "wonder_start", "wonder_lost", "union", "ambition_due"] or String(line.get("kind", "")) in ["war", "politics"]:
		return 1
	return 0


static func _a(key: String, icon: String, sev: int, title: String, tip: String, page := "", pid := -1) -> Dictionary:
	return {"key": key, "icon": icon, "sev": sev, "title": title, "tip": title + "\n" + tip, "page": page, "pid": pid}


static func _parts(parts: Array) -> String:
	var s := ""
	for p in parts:
		s += "%s %+.1f\n" % [p[0], float(p[1])]
	return s


## Unit-per-province war: our walls being battered, and enemy walls ready to take.
static func _civ_city_alerts(sim: Simulation, me: NationRegistry.Nation, out: Array) -> void:
	var low_pid := -1
	var low := 1.0
	var take_pid := -1
	for pid in range(1, sim.map.max_id + 1):
		if not sim.civ.city_hp.has(pid):
			continue
		var frac := sim.civ.city_hp_of(pid) / sim.civ.city_max_hp(pid)
		var c := sim.controller[pid]
		if c == me.id and frac < 0.6 and frac < low:
			low = frac
			low_pid = pid
		elif c != me.id and sim.diplomacy.at_war_with(me.id, c) and frac <= 0.0 and take_pid < 0:
			for q in sim.neighbors_of(pid):
				var v := sim.civ.land_unit_at(q)
				if not v.is_empty() and int(v["n"]) == me.id and not sim.civ.is_ranged(v):
					take_pid = pid
					break
	if low_pid > 0:
		out.append(_a("walls_low", "walls", DANGER if low < 0.3 else WARN, "%s 성벽 %d%%" % [sim.place_name(low_pid), int(low * 100.0)],
			"적이 성벽을 두드리고 있습니다. 0이 되면 근접 부대가 들어와 빼앗습니다.\n옆의 적을 치거나 부대를 성 안에 들이세요.", "", low_pid))
	if take_pid > 0:
		out.append(_a("walls_down", "assault", WARN, "%s 성벽이 무너졌습니다" % sim.place_name(take_pid),
			"옆의 근접 부대로 그 땅을 오른쪽 클릭하면 도시를 점령합니다.", "", take_pid))


## Foes standing on our land, the closest to a city first: the one thing a
## player at war most needs to see at a glance.
static func _civ_invaders(sim: Simulation, me: NationRegistry.Nation, mine: Dictionary, out: Array) -> void:
	var found := []
	for u in sim.units:
		var nid := int(u["n"])
		if nid == me.id or sim.civ.is_naval(u) or not sim.diplomacy.at_war_with(me.id, nid):
			continue
		var pid := int(u["p"])
		if mine.has(pid) or sim.nations.owner_of[pid] == me.id:
			found.append(u)
	if found.is_empty():
		return
	var near_city := -1
	var lines := []
	for u in found:
		var pid := int(u["p"])
		var by_city := sim.civ.is_city(pid)
		if not by_city:
			for q in sim.neighbors_of(pid):
				if sim.civ.is_city(q) and sim.controller[q] == me.id:
					by_city = true
					break
		if by_city and near_city < 0:
			near_city = pid
		if lines.size() < 5:
			var n := sim.nation(int(u["n"]))
			lines.append("%s: %s %s, 체력 %d%s" % [sim.place_name(pid), n.name if n else "", String(sim.military.unit_def(u).get("name", "")), int(u["hp"]), " (도시 곁)" if by_city else ""])
	var occ := 0
	for pid in mine:
		if sim.controller[pid] != me.id:
			occ += 1
	if occ > 0:
		lines.append("점령당한 땅 %d곳" % occ)
	var at := near_city if near_city > 0 else int(found[0]["p"])
	out.append(_a("invaders", "assault", DANGER if near_city > 0 else WARN, "우리 땅에 적 부대 %d" % found.size(),
		"\n".join(lines) + "\n누르면 그곳으로 갑니다. 성 곁의 적부터 치세요.", "", at))
