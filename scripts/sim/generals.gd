class_name Generals
extends RefCounted
## Named commanders of ancient armies. A general rides with one unit and
## commands every unit of his nation standing in the same province.
## Victories make him famous; a famous general with little loyalty is the
## likeliest man to seize the throne. Generals can fall in battle, be taken
## prisoner, or grow old and leave the field.
##
## A general is a Dictionary:
##   {id, n, name, traits: Array[String], skill 1..5, loyalty 0..100,
##    fame 0..100, age (turns served), at (unit id or -1)}

const TRAITS := {
	"aggressive": {"name": "맹장", "desc": "공격할 때 +15%, 지면 피해도 큽니다"},
	"cautious": {"name": "신중함", "desc": "방어할 때 +15%, 추격 피해 절반"},
	"siege": {"name": "공성 전문가", "desc": "포위가 한 단계 빨라지고 강습 +25%"},
	"beloved": {"name": "병사들의 사랑", "desc": "사기 +20%, 명성이 빨리 올라 쿠데타 위험도 커집니다"},
	"horse": {"name": "기병 지휘", "desc": "측면 공격 +30%"},
	"logistics": {"name": "보급의 달인", "desc": "소모 피해 절반"},
	"loyal": {"name": "충직함", "desc": "충성이 쉽게 떨어지지 않습니다"},
	"ambitious": {"name": "야심가", "desc": "명성이 오를수록 충성이 빨리 떨어집니다"},
}

const GIVEN := {
	"mediterranean": ["필리포스", "데메트리오스", "안티고노스", "프톨레마이오스", "니카노르", "리시마코스", "피로스", "클레오메네스", "카산드로스", "안티파트로스", "아라토스", "필로포이멘", "스코파스", "아게실라오스", "나비스"],
	"european_tribal": ["베르킹게토릭스", "브렌누스", "코마리우스", "카투볼쿠스", "암비오릭스", "보이오릭스", "아리오비스투스", "부레비스타", "카시벨라누스", "두노릭스"],
	"middle_east": ["아르사케스", "미트리다테스", "수레나", "티그라네스", "안티오코스", "셀레우코스", "아르타바누스", "바하람", "파르나바조스", "오론테스"],
	"steppe": ["모돈", "계육", "좌현왕", "우곡려", "아틸라흐", "스킬루루스", "아마게", "타르기타오스", "곤막", "오손미"],
	"east_asia": ["한신", "위청", "곽거병", "이광", "주아부", "조충국", "주발", "관영", "번쾌", "이광리", "정불식", "감연수", "진탕", "마원", "반초"],
	"south_asia": ["찬드라", "푸샤미트라", "카라벨라", "아쇼카", "비크라마", "사타카르니", "엘라라", "두타가마니"],
	"african": ["마시니사", "시팍스", "유구르타", "아르카마니", "나스타센", "보쿠스", "타하르카"],
	"american": ["착 톡 이칙", "야슈 누운", "코반", "이츠암", "키니치"],
	"generic": ["아르케", "보로스", "카이", "도르난", "에반"],
}

## Some nations name their own; everyone else draws from the culture's pool.
const GIVEN_TAG := {
	"ROM": ["푸블리우스", "가이우스", "마르쿠스", "퀸투스", "루키우스", "그나이우스", "티투스", "아울루스", "섹스투스", "마니우스"],
	"CAR": ["하밀카르", "한노", "보밀카르", "하스드루발", "마고", "히밀코", "한니발", "기스코", "아데르바르"],
	# Gojoseon's ministers, and the men who rode out of Buyeo with Jumong
	"GJS": ["성기", "노인", "한음", "왕겹", "역계경", "위만", "참"],
	"BUY": ["협보", "오이", "마리", "재사", "무골", "묵거", "부위염"],
	"JIN": ["성기", "노인", "한음", "협보", "오이", "마리", "역계경"],
	# the Wa envoys of the Wei records and the Yamato chronicles' warriors
	"WAA": ["난쇼마이", "쓰시고리", "다케우치노스쿠네", "야마토타케루", "기비쓰히코", "오토모노타케히", "모노노베노토치네"],
	# Nanyue, Minyue and Au Lac
	"NYU": ["여가", "조건덕", "조광", "까오로", "추여선", "추영"],
	"AUL": ["까오로", "여가", "조광", "추영", "조건덕", "추여선"],
	"MYU": ["추여선", "추영", "여가", "조광", "까오로", "조건덕"],
}

var _recent := {}     ## nid -> names that just left service, so a new one is not the same man

var sim: Simulation


func _init(s: Simulation) -> void:
	sim = s


# ------------------------------------------------------------------ lookup

func of(nid: int) -> Array:
	var out := []
	for g in sim.generals:
		if int(g["n"]) == nid:
			out.append(g)
	return out


func find(gid: int) -> Dictionary:
	for g in sim.generals:
		if int(g["id"]) == gid:
			return g
	return {}


func unit_of(g: Dictionary) -> Dictionary:
	if int(g["at"]) < 0:
		return {}
	return sim.military.find_unit(int(g["at"]))


## The best general of a nation present in a province, or {}.
func commander(nid: int, pid: int) -> Dictionary:
	var best := {}
	for g in sim.generals:
		if int(g["n"]) != nid or int(g["at"]) < 0:
			continue
		var u := sim.military.find_unit(int(g["at"]))
		if u.is_empty() or int(u["p"]) != pid:
			continue
		if best.is_empty() or int(g["skill"]) > int(best["skill"]):
			best = g
	return best


func has_trait(g: Dictionary, t: String) -> bool:
	return not g.is_empty() and (g["traits"] as Array).has(t)


func trait_names(g: Dictionary) -> String:
	var out := []
	for t in g["traits"]:
		out.append(TRAITS.get(t, {}).get("name", t))
	return ", ".join(out)


func title(g: Dictionary) -> String:
	return "%s (지휘 %d)" % [g["name"], int(g["skill"])]


# ------------------------------------------------------------------ creating

func _new(n: NationRegistry.Nation, skill := -1) -> Dictionary:
	var pool: Array = GIVEN_TAG.get(n.tag, GIVEN.get(n.culture, GIVEN["generic"]))
	var used := {}
	for g in of(n.id):
		used[g["name"]] = true
	for nm in _recent.get(n.id, []):
		used[nm] = true
	used[String(n.ruler.get("name", ""))] = true    # not the king's own name
	var name: String = pool[sim.rng.randi() % pool.size()]
	var tries := 0
	while used.has(name) and tries < 8:
		name = pool[sim.rng.randi() % pool.size()]
		tries += 1
	if used.has(name):
		name += " " + ["2세", "소(小)", "대(大)"][sim.rng.randi() % 3]
	var keys := TRAITS.keys()
	var traits := []
	var nt := 1 + (1 if sim.rng.randf() < 0.45 else 0)
	while traits.size() < nt:
		var t: String = keys[sim.rng.randi() % keys.size()]
		if traits.has(t) or (t == "loyal" and traits.has("ambitious")) or (t == "ambitious" and traits.has("loyal")) \
				or (t == "aggressive" and traits.has("cautious")) or (t == "cautious" and traits.has("aggressive")):
			continue
		traits.append(t)
	if skill < 0:
		skill = clampi(1 + int(sim.rng.randf() * 3.2) + (1 if sim.rng.randf() < 0.15 else 0), 1, 5)
	var g := {"id": sim.next_general_id, "n": n.id, "name": name, "traits": traits, "skill": skill,
		"loyalty": 60.0 + sim.rng.randf() * 25.0, "fame": 5.0 + skill * 4.0, "age": 0, "at": -1}
	sim.next_general_id += 1
	sim.generals.append(g)
	return g


func init_all() -> void:
	sim.generals = []
	for n in sim.alive_nations():
		var want := clampi(1 + n.province_count / 30, 1, 4)
		var units := sim.military.land_units_of(n.id)
		for i in want:
			var g := _new(n)
			if i < units.size():
				g["at"] = int(units[i]["id"])


func hire_cost(n: NationRegistry.Nation) -> float:
	return 30.0 + 20.0 * of(n.id).size()


func can_hire(n: NationRegistry.Nation) -> String:
	if of(n.id).size() >= 6:
		return "장군은 여섯 명까지 둘 수 있습니다"
	if n.gold < hire_cost(n):
		return "금 %d이 필요합니다" % int(hire_cost(n))
	return ""


func hire(n: NationRegistry.Nation, uid := -1) -> Dictionary:
	if can_hire(n) != "":
		return {}
	n.gold -= hire_cost(n)
	var g := _new(n)
	if uid >= 0:
		attach(int(g["id"]), uid)
	else:
		_auto_attach(g)
	sim.units_changed.emit()
	return g


func attach(gid: int, uid: int) -> bool:
	var g := find(gid)
	var u := sim.military.find_unit(uid)
	if g.is_empty() or u.is_empty() or int(u["n"]) != int(g["n"]):
		return false
	g["at"] = uid
	return true


func _auto_attach(g: Dictionary) -> void:
	# lead the largest stack that has no general yet
	var taken := {}
	for o in of(int(g["n"])):
		if o != g and int(o["at"]) >= 0:
			var u := sim.military.find_unit(int(o["at"]))
			if not u.is_empty():
				taken[int(u["p"])] = true
	var best := {}
	var best_n := 0
	var stacks := {}
	for u in sim.military.land_units_of(int(g["n"])):
		var p := int(u["p"])
		stacks[p] = int(stacks.get(p, 0)) + 1
		if not taken.has(p) and int(stacks[p]) > best_n:
			best_n = int(stacks[p])
			best = u
	if not best.is_empty():
		g["at"] = int(best["id"])


# ------------------------------------------------------------------ battle hooks

## Called after a battle for each side's commander.
func after_battle(g: Dictionary, won: bool, big: bool) -> String:
	if g.is_empty():
		return ""
	if won:
		var gain := (8.0 if big else 4.0) * (1.6 if has_trait(g, "beloved") else 1.0)
		g["fame"] = minf(100.0, float(g["fame"]) + gain)
		if sim.rng.randf() < 0.08 and int(g["skill"]) < 5:
			g["skill"] = int(g["skill"]) + 1
		return ""
	g["fame"] = maxf(0.0, float(g["fame"]) - 3.0)
	var r := sim.rng.randf()
	var n := sim.nation(int(g["n"]))
	if r < 0.07:
		_remove(g)
		return "%s 장군 %s 전사했습니다" % [n.name if n else "", Simulation.jo(g["name"], "이")]
	if r < 0.13:
		_remove(g)
		return "%s 장군 %s 포로로 잡혔습니다" % [n.name if n else "", Simulation.jo(g["name"], "이")]
	return ""


func _remove(g: Dictionary) -> void:
	sim.generals.erase(g)
	var r: Array = _recent.get(int(g["n"]), [])
	r.append(String(g["name"]))
	if r.size() > 4:
		r.pop_front()
	_recent[int(g["n"])] = r


func remove_nation(nid: int) -> void:
	var keep := []
	for g in sim.generals:
		if int(g["n"]) != nid:
			keep.append(g)
	sim.generals = keep


# ------------------------------------------------------------------ politics

## How much famous, disloyal generals push toward a coup (0..40).
func coup_pressure(n: NationRegistry.Nation) -> float:
	var worst := 0.0
	for g in of(n.id):
		worst = maxf(worst, (float(g["fame"]) - float(g["loyalty"])) * 0.5)
	return clampf(worst, 0.0, 40.0)


func loyalty_target(g: Dictionary, n: NationRegistry.Nation) -> float:
	var t := 72.0 - float(g["fame"]) * (0.55 if has_trait(g, "ambitious") else 0.35)
	t += (n.stability - 50.0) * 0.35 - n.war_exhaustion * 0.15 - maxf(0.0, n.discontent - 40.0) * 0.3
	if n.gold < 0.0:
		t -= 10.0
	if has_trait(g, "loyal"):
		t = maxf(t, 55.0) + 10.0
	return clampf(t, 0.0, 100.0)


func process_turn() -> void:
	for g in sim.generals.duplicate():
		var n := sim.nation(int(g["n"]))
		if n == null or not n.is_alive():
			_remove(g)
			continue
		g["age"] = int(g["age"]) + 1
		# a decade per turn: careers last two to five turns
		if int(g["age"]) >= 2 and sim.rng.randf() < (int(g["age"]) - 1) * 0.16:
			_remove(g)
			if n.id == sim.player:
				sim.notify("%s 장군이 늙어 물러났습니다" % g["name"], "info", [n.id])
			continue
		var tgt := loyalty_target(g, n)
		g["loyalty"] = clampf(float(g["loyalty"]) + (tgt - float(g["loyalty"])) * 0.35, 0.0, 100.0)
		g["fame"] = maxf(0.0, float(g["fame"]) - 2.0)
		var u := unit_of(g)
		if u.is_empty() or int(u["n"]) != n.id:
			g["at"] = -1
			_auto_attach(g)
		# a famous general who no longer trusts the throne marches on the capital
		if float(g["loyalty"]) < 22.0 and float(g["fame"]) > 50.0 and n.big_event_cooldown <= 0 \
				and sim.rng.randf() < 0.3:
			sim.notify("%s 장군 %s 군대를 이끌고 수도로 진군했습니다" % [n.name, Simulation.jo(g["name"], "이")], "world", [n.id], n.capital, "coup")
			sim.politics.general_coup(n, g)
	# every nation keeps at least one commander; AI hires more for big armies
	for n in sim.alive_nations():
		var have := of(n.id).size()
		var land := sim.military.land_units_of(n.id).size()
		if have == 0 and land > 0:
			var g := _new(n, 1 + sim.rng.randi() % 3)
			_auto_attach(g)
			if n.id == sim.player:
				sim.notify("새 장군 %s 군을 맡았습니다" % Simulation.jo(g["name"], "이"), "info", [n.id])
		elif n.id != sim.player and have < clampi(land / 4, 1, 4) and can_hire(n) == "" and n.gold > 120.0:
			hire(n)
