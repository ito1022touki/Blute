class_name Rulers
extends RefCounted
## Every nation has a ruler with a name, an age and two traits. The traits are
## a permanent modifier ("ruler"), so they show in every breakdown like any
## other source. Rulers grow old (a turn is ten years), die or lose office,
## and an heir or a new man takes over: a young heir means a regency and a
## shaken realm, a change of government brings a new face at once.
##
## n.ruler: {name, age (years), traits: Array[String], since (turn), seed}

const TRAITS := {
	"wise": {"name": "현명함", "icon": "research", "stats": {"research": 0.10}},
	"just": {"name": "공정함", "icon": "stability", "stats": {"stability": 4.0}},
	"brave": {"name": "용맹함", "icon": "army", "stats": {"combat": 0.06}},
	"builder": {"name": "건축가", "icon": "production", "stats": {"production": 0.10}},
	"shrewd": {"name": "셈에 밝음", "icon": "gold", "stats": {"tax": 0.08}},
	"beloved": {"name": "백성의 사랑", "icon": "population", "stats": {"growth": 0.10, "stability": 2.0}},
	"stern": {"name": "엄격함", "icon": "manpower", "stats": {"manpower": 0.12, "stability": -2.0}},
	"lavish": {"name": "사치스러움", "icon": "gold", "stats": {"tax": -0.08, "stability": 2.0}},
	"timid": {"name": "겁이 많음", "icon": "walls", "stats": {"combat": -0.05, "defense": 0.08}},
	"sickly": {"name": "병약함", "icon": "unrest", "stats": {"stability": -2.0}},
}
const GOOD_TRAITS := ["wise", "just", "brave", "builder", "shrewd", "beloved"]

## Later rulers of these nations, once their own list is used up: plain names of
## the same people, not famous figures from elsewhere.
const KOREAN_NAMES := ["해부", "고루", "부여", "연타", "을두", "명림", "송양", "협보", "오이", "마리", "재사", "부분노"]
const PUNIC_NAMES := ["아데르바알", "아세르바알", "바알하노", "무트바알", "이토바알", "압디멜카르트", "보다슈타르트",
	"게르사크툰", "카르탈로", "부도스타르", "말쿠스", "히밀코 파메아스"]
const FALLBACK_TAG := {"GJS": KOREAN_NAMES, "BUY": KOREAN_NAMES, "JIN": KOREAN_NAMES, "CAR": PUNIC_NAMES}
## A Roman is a first name and a family name; once the famous consuls are used up,
## new ones are put together from both, so Rome never elects a Greek.
const PRAENOMINA := ["가이우스", "루키우스", "마르쿠스", "푸블리우스", "퀸투스", "티투스", "그나이우스", "아울루스",
	"섹스투스", "티베리우스", "데키무스", "만니우스"]
const NOMINA := ["코르넬리우스", "율리우스", "클라우디우스", "발레리우스", "아이밀리우스", "파비우스", "셈프로니우스",
	"리키니우스", "카이킬리우스", "도미티우스", "칼푸르니우스", "술피키우스", "포스투미우스", "만리우스", "세르빌리우스",
	"유니우스", "안토니우스", "아우렐리우스"]

## Ruler names: some nations have their own, the rest draw from their culture.
const NAMES_TAG := {
	"ROM": ["푸블리우스 코르넬리우스", "퀸투스 파비우스", "마르쿠스 클라우디우스", "티투스 퀸크티우스", "루키우스 아이밀리우스",
		"가이우스 마리우스", "그나이우스 폼페이우스", "마르쿠스 포르키우스", "티베리우스 셈프로니우스", "루키우스 코르넬리우스"],
	"CAR": ["하스드루발", "한노", "보밀카르", "하밀카르", "기스코", "마고", "히밀코"],
	"PTO": ["프톨레마이오스", "클레오파트라", "베레니케", "아르시노에"],
	"SEL": ["안티오코스", "셀레우코스", "데메트리오스", "알렉산드로스"],
	"MAC": ["필리포스", "페르세우스", "안티고노스", "데메트리오스"],
	"PAR": ["아르사케스", "미트리다테스", "프라아테스", "아르타바누스"],
	"HAN": ["유방", "유영", "유항", "유계", "유철", "유불릉", "유순", "유석", "유오", "유간", "유수", "유장", "유달", "유조", "유호", "유보", "유지", "유굉", "유협"],
	"GJS": ["준왕", "위만", "우거", "기준", "부왕"],
	"BUY": ["해부루", "금와", "대소", "해모수"],
	"MRY": ["브리하드라타", "다샤라타", "삼프라티", "샬리슈카", "데바바르만"],
	"NUM": ["마시니사", "미킵사", "유구르타", "히엠프살", "아데르발"],
	"PON": ["미트리다테스", "파르나케스"],
	"PRG": ["아탈로스", "에우메네스"],
	"BIT": ["프루시아스", "니코메데스"],
	"ARM": ["아르탁시아스", "티그라네스", "아르타바스데스"],
	"XIO": ["모돈", "계육", "군신", "이치사", "호한야"],
}

## Regnal numbers ("안티오코스 3세") are kept for monarchies.
const ORDINAL_CULTURES := ["mediterranean", "middle_east", "african", "south_asia"]

var sim: Simulation


func _init(s: Simulation) -> void:
	sim = s


func init_all() -> void:
	for n in sim.alive_nations():
		_crown(n, sim.rng.randi_range(28, 56), "")


## Each turn (ten years) a ruler ages; the old die, elected men lose office.
func process_turn() -> void:
	var years := float(sim.rules.eras[sim.era]["years_per_turn"])
	for n in sim.alive_nations():
		if n.ruler.is_empty():
			_crown(n, sim.rng.randi_range(25, 50), "")
			continue
		n.ruler["age"] = int(n.ruler["age"]) + int(years)
		var age := int(n.ruler["age"])
		var p := death_chance(n)
		if sim.rng.randf() < p:
			_succeed(n, "death")
		elif sim.rules.is_elective(n.gov) and sim.rng.randf() < 0.3:
			_succeed(n, "term")
		elif age >= 80:
			_succeed(n, "death")


func death_chance(n: NationRegistry.Nation) -> float:
	var age := int(n.ruler.get("age", 40))
	var p := 0.04
	if age >= 70:
		p = 0.6
	elif age >= 60:
		p = 0.35
	elif age >= 50:
		p = 0.18
	elif age >= 40:
		p = 0.09
	if has_trait(n, "sickly"):
		p = minf(p * 1.8 + 0.05, 0.9)
	return p


func has_trait(n: NationRegistry.Nation, t: String) -> bool:
	return t in n.ruler.get("traits", [])


## A new government always brings a new face; `from_general` crowns a named man.
func on_government_change(n: NationRegistry.Nation, from_general: Dictionary = {}) -> void:
	if not from_general.is_empty():
		var tr: Array = ["brave"]
		if "beloved" in from_general.get("traits", []):
			tr.append("beloved")
		else:
			tr.append(["stern", "shrewd", "just"][sim.rng.randi() % 3])
		_crown(n, sim.rng.randi_range(40, 55), String(from_general.get("name", "")), tr)
		return
	_crown(n, sim.rng.randi_range(32, 55), "")


## Gives the ruler a trait (keeps at most three, dropping the oldest bad one first).
func add_trait(n: NationRegistry.Nation, t: String) -> void:
	if n.ruler.is_empty() or not TRAITS.has(t):
		return
	var tr: Array = (n.ruler.get("traits", []) as Array).duplicate()
	if t in tr:
		return
	tr.append(t)
	if tr.size() > 3:
		var drop := 0
		for i in tr.size() - 1:
			if not (tr[i] in GOOD_TRAITS):
				drop = i
				break
		tr.remove_at(drop)
	n.ruler["traits"] = tr
	_apply_mod(n)


func _apply_mod(n: NationRegistry.Nation) -> void:
	var st := {}
	for t in n.ruler.get("traits", []):
		for k in TRAITS[t]["stats"]:
			st[k] = float(st.get(k, 0.0)) + float(TRAITS[t]["stats"][k])
	sim.add_modifier(n, {"id": "ruler", "name": "통치자 %s" % display_name(n), "turns": 0, "stats": st})


func _succeed(n: NationRegistry.Nation, why: String) -> void:
	var old := String(n.ruler.get("name", ""))
	var hereditary := not sim.rules.is_elective(n.gov)
	var age := sim.rng.randi_range(14, 40) if hereditary else sim.rng.randi_range(38, 58)
	_crown(n, age, "")
	var title := title_of(n)
	var line := ""
	if why == "death":
		line = "%s %s 세상을 떠나고 %s 뒤를 이었습니다" % [n.name + "의", Simulation.jo(old, "이"), Simulation.jo(display_name(n), "가")]
	else:
		line = "%s 새 %s %s" % [n.name + "의", title, Simulation.jo(display_name(n), "이") + " 뽑혔습니다"]
	if hereditary and age < 18:
		# a child on the throne: a regent rules and the great families stir
		n.stability = maxf(n.stability - 6.0, 0.0)
		line += ". 어린 %s 대신 섭정이 다스려 안정 -6" % title
	elif hereditary:
		n.stability = maxf(n.stability - 2.0, 0.0)
	sim.notify(line, "info", [n.id], n.capital)
	# a consul who dies in office every few turns is news, not a scene each time
	var recent := sim.turn - int(sim.events_seen.get("new_ruler", -99)) < 10
	if n.id == sim.player and why == "death" and (hereditary or not recent):
		# the player's own throne changing hands is a scene, not a log line
		var ev := sim.politics.event_by_id("new_ruler")
		if not ev.is_empty():
			sim.politics.fire_event(n, ev, {"old": old, "ruler": display_name(n), "title": title_of(n)})
	n.history.append({"turn": sim.turn, "year": sim.years_label(), "text": "%s 즉위" % display_name(n)})


func _crown(n: NationRegistry.Nation, age: int, name: String, traits: Array = []) -> void:
	# Nations with their own list of rulers follow it in order (준왕, 위만, 우거…),
	# so history does not run backwards; past its end the names are drawn at random.
	var pool: Array = NAMES_TAG.get(n.tag, [])
	var prev := int(n.ruler.get("pool_i", pool.find(String(n.ruler.get("name", "")))))
	var pool_i := prev
	if name == "" and not pool.is_empty():
		pool_i = prev + 1
		if pool_i < pool.size():
			name = String(pool[pool_i])
		else:
			pool_i = pool.size()
	if name == "":
		name = _pick_name(n, not pool.is_empty())
	if traits.is_empty():
		var keys := TRAITS.keys()
		var a: String = GOOD_TRAITS[sim.rng.randi() % GOOD_TRAITS.size()]
		var b: String = keys[sim.rng.randi() % keys.size()]
		var guard := 0
		while (b == a or (b == "lavish" and a == "shrewd") or (b == "timid" and a == "brave")) and guard < 20:
			b = keys[sim.rng.randi() % keys.size()]
			guard += 1
		traits = [a, b]
	var ordinal := 0
	if n.gov == "monarchy" and n.culture in ORDINAL_CULTURES:
		ordinal = int(n.regnal.get(name, 0)) + 1
		n.regnal[name] = ordinal
	n.ruler = {"name": name, "ordinal": ordinal, "age": age, "traits": traits, "since": sim.turn,
		"seed": sim.rng.randi() % 1000000, "pool_i": pool_i}
	_apply_mod(n)


## After a nation's own list runs out, later rulers take names from its culture,
## so the famous ones do not come back.
func _pick_name(n: NationRegistry.Nation, culture_only := false) -> String:
	var pool: Array = [] if culture_only else NAMES_TAG.get(n.tag, [])
	if pool.is_empty() and n.tag == "ROM":
		return "%s %s" % [PRAENOMINA[sim.rng.randi() % PRAENOMINA.size()], NOMINA[sim.rng.randi() % NOMINA.size()]]
	if pool.is_empty():
		pool = FALLBACK_TAG.get(n.tag, [])
	if pool.is_empty():
		pool = Generals.GIVEN.get(n.culture, Generals.GIVEN["generic"])
	return String(pool[sim.rng.randi() % pool.size()])


func display_name(n: NationRegistry.Nation) -> String:
	var nm := String(n.ruler.get("name", ""))
	var o := int(n.ruler.get("ordinal", 0))
	return nm if o <= 1 else "%s %d세" % [nm, o]


const TITLES := {"monarchy": "왕", "republic": "집정관", "theocracy": "대사제", "tribal": "족장",
	"democracy": "총리", "communism": "서기장", "fascism": "총통", "authoritarian": "지도자"}
const TITLE_CULTURE := {"east_asia|monarchy": "왕", "middle_east|monarchy": "왕중왕", "steppe|tribal": "선우",
	"steppe|monarchy": "칸", "south_asia|monarchy": "라자", "american|theocracy": "신성왕"}


func title_of(n: NationRegistry.Nation) -> String:
	if n.tag == "HAN" and n.gov == "monarchy":
		return "황제"
	return String(TITLE_CULTURE.get("%s|%s" % [n.culture, n.gov], TITLES.get(n.gov, "통치자")))


func trait_names(n: NationRegistry.Nation) -> Array:
	var out := []
	for t in n.ruler.get("traits", []):
		out.append(TRAITS[t]["name"])
	return out
