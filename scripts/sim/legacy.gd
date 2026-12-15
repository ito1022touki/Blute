class_name Legacy
extends RefCounted
## What a reign is worth: the legacy score, each nation's ambitions, and the end
## of the ancient age in 500 AD with an epilogue.
##
## The score is worked out fresh from the world (land, people, great cities,
## buildings, stability) plus what was earned and cannot be taken back (battles
## and wars won, ambitions fulfilled). Every nation has up to three ambitions
## picked from its situation; each one has a deadline and a reward.

signal game_ended(reason: String)

const END_YEAR := 500.0
const ACTIVE := 3
const DEADLINE := 20           ## turns (200 years) to fulfil an ambition

## id -> name, how it reads in the goals tab, reward in legacy points
const AMBITIONS := {
	"expand": {"name": "땅을 넓히자", "icon": "expand", "reward": 60.0},
	"great_city": {"name": "큰 도시를 세우자", "icon": "city", "reward": 50.0},
	"rival": {"name": "숙적을 꺾자", "icon": "war", "reward": 80.0},
	"golden_age": {"name": "태평성대", "icon": "peace", "reward": 50.0},
	"warlord": {"name": "이름난 승리", "icon": "general", "reward": 40.0},
	"treasury": {"name": "가득 찬 금고", "icon": "gold", "reward": 30.0},
	"builder": {"name": "건설의 시대", "icon": "production", "reward": 40.0},
	"homeland": {"name": "옛 땅을 되찾자", "icon": "walls", "reward": 50.0},
	"league": {"name": "연맹을 이루자", "icon": "alliance", "reward": 70.0},
}

## How the score is split, in the order the goals tab shows it.
const PARTS := [["land", "땅", "land"], ["people", "백성", "population"], ["cities", "큰 도시", "city"],
	["works", "건물", "production"], ["order", "안정", "stability"], ["glory", "무훈", "war"],
	["learning", "학문", "research"], ["ambition", "이룬 야망", "laurel"]]

var sim: Simulation
var data := {}                 ## nation id -> {bank, wins, wars_won, done, active, peace, start_prov}
var ended := false
var continued := false         ## the player chose to play on after 500 AD


func _init(s: Simulation) -> void:
	sim = s


func reset() -> void:
	data.clear()
	ended = false
	continued = false
	for n in sim.alive_nations():
		_entry(n.id)
	for n in sim.alive_nations():
		_fill(n)


func _entry(nid: int) -> Dictionary:
	if not data.has(nid):
		var n := sim.nation(nid)
		data[nid] = {"bank": 0.0, "wins": 0, "wars_won": 0, "done": [], "active": [], "peace": 0,
			"start_prov": n.province_count if n else 0, "glory_names": []}
	return data[nid]


# ------------------------------------------------------------------ score

func score(nid: int) -> float:
	var total := 0.0
	for v in breakdown(nid).values():
		total += float(v)
	return total


func breakdown(nid: int) -> Dictionary:
	var n := sim.nation(nid)
	var e := _entry(nid)
	if n == null or not n.is_alive():
		return {"land": 0.0, "people": 0.0, "cities": 0.0, "works": 0.0, "order": 0.0, "learning": 0.0,
			"glory": float(e["wins"]) * 3.0 + float(e["wars_won"]) * 20.0, "ambition": float(e["bank"])}
	var great := 0
	var works := 0
	for pid in sim.provinces_of(nid):
		works += _bits(sim.buildings[pid])
		var c := sim.cities.main_city(pid)
		if not c.is_empty() and bool(c.get("great", false)):
			great += 1
	# Size counts, but with diminishing returns, and growth since the start counts
	# extra, so a small kingdom that rose well can stand beside an old empire.
	var grown := maxf(0.0, float(n.province_count - int(e["start_prov"])))
	return {
		"land": sqrt(float(n.province_count)) * 12.0 + grown * 3.0,
		"people": sqrt(sim.total_pop(nid)) * 1.0,
		"cities": float(great) * 10.0,
		"works": float(works) * 1.0 + _wonder_fame(nid),
		"order": n.stability / 4.0,
		"learning": float(n.techs.size()) * 3.0,
		"glory": float(e["wins"]) * 3.0 + float(e["wars_won"]) * 20.0,
		"ambition": float(e["bank"]),
	}


func _wonder_fame(nid: int) -> float:
	var f := 0.0
	for w in sim.wonders_of(nid):
		f += float(sim.rules.building(w[0]).get("fame", 0)) - 1.0
	return f


static func _bits(mask: int) -> int:
	var c := 0
	while mask != 0:
		c += mask & 1
		mask >>= 1
	return c


## Nations by score, best first: [[nid, score], ...]
func ranking() -> Array:
	var out := []
	for n in sim.alive_nations():
		out.append([n.id, score(n.id)])
	out.sort_custom(func(a, b): return float(a[1]) > float(b[1]))
	return out


func rank_of(nid: int) -> int:
	var r := ranking()
	for i in r.size():
		if int(r[i][0]) == nid:
			return i + 1
	return r.size() + 1


func turns_left() -> int:
	return maxi(0, int(ceil((END_YEAR - sim.year) / float(sim.rules.eras[sim.era]["years_per_turn"]))))


# ------------------------------------------------------------------ events from the world

func on_battle(winner: int, loser: int) -> void:
	_entry(winner)["wins"] = int(_entry(winner)["wins"]) + 1
	_entry(loser)
	for a in _entry(winner)["active"]:
		if a["id"] == "warlord":
			a["have"] = int(a.get("have", 0)) + 1


func on_union(nid: int) -> void:
	for a in _entry(nid)["active"]:
		if a["id"] == "league":
			a["have"] = 1


func on_peace(taker: int, losers: Array) -> void:
	if taker == 0:
		return
	_entry(taker)["wars_won"] = int(_entry(taker)["wars_won"]) + 1
	for a in _entry(taker)["active"]:
		if a["id"] == "rival" and int(a["target"]) in losers:
			a["have"] = 1


# ------------------------------------------------------------------ turn

func process_turn() -> void:
	if sim.era != "ancient":
		return
	for n in sim.alive_nations():
		var e := _entry(n.id)
		e["peace"] = int(e["peace"]) + 1 if sim.diplomacy.wars_of(n.id).is_empty() and n.stability >= 60.0 else 0
		var keep := []
		for a in e["active"]:
			var p := progress(n, a)
			if p[0] >= p[1]:
				_fulfil(n, a)
			elif sim.turn >= int(a["until"]) or _hopeless(n, a):
				if n.id == sim.player:
					sim.notify("야망 \"%s\"의 때가 지났습니다." % AMBITIONS[a["id"]]["name"], "world", [n.id], -1, "")
			else:
				keep.append(a)
				if n.id == sim.player and int(a["until"]) - sim.turn == 3:
					sim.notify("야망 \"%s\": %s 남았습니다 (%s / %s)" % [AMBITIONS[a["id"]]["name"], sim.decades_text(3), p[0], p[1]],
						"world", [n.id], -1, "ambition_due")
		e["active"] = keep
		_fill(n)
	if not ended and sim.year >= END_YEAR:
		ended = true
		game_ended.emit("time")
	var me := sim.player_nation()
	if not ended and sim.player != 0 and (me == null or not me.is_alive()):
		ended = true
		game_ended.emit("fallen")


func _fulfil(n: NationRegistry.Nation, a: Dictionary) -> void:
	var e := _entry(n.id)
	var reward := float(AMBITIONS[a["id"]]["reward"])
	e["bank"] = float(e["bank"]) + reward
	e["done"].append({"id": a["id"], "turn": sim.turn, "year": sim.years_label(), "text": describe(a)})
	n.stability = minf(100.0, n.stability + 5.0)
	if n.id == sim.player:
		sim.notify("야망을 이루었습니다: %s. 명성 +%d, 안정 +5" % [AMBITIONS[a["id"]]["name"], int(reward)],
			"peace", [n.id], -1, "ambition")


func _hopeless(n: NationRegistry.Nation, a: Dictionary) -> bool:
	if a["id"] == "rival":
		var t := sim.nation(int(a["target"]))
		return t == null or not t.is_alive()
	return false


## Up to three ambitions, each different and fitting the nation's situation.
func _fill(n: NationRegistry.Nation) -> void:
	var e := _entry(n.id)
	var have := {}
	for a in e["active"]:
		have[a["id"]] = true
	var tries := 0
	while e["active"].size() < ACTIVE and tries < 12:
		tries += 1
		var a := _pick(n, have)
		if a.is_empty():
			break
		have[a["id"]] = true
		# spread the deadlines, so three ambitions never run out on the same turn
		a["until"] = int(a["until"]) + [-6, 0, 6][e["active"].size() % 3]
		e["active"].append(a)


func _pick(n: NationRegistry.Nation, have: Dictionary) -> Dictionary:
	var options := []
	var cores := _core_missing(n.id)
	if cores > 0:
		options.append(["homeland", 3.0])
	var rival := _rival(n)
	if rival != 0:
		options.append(["rival", 2.0])
	options.append(["expand", 2.0])
	if sim.diplomacy.is_small(n):
		for o in sim.neighbor_nations(n.id):
			if sim.diplomacy.is_small(sim.nation(o)):
				options.append(["league", 2.5])
				break
	options.append(["great_city", 1.0 if n.province_count >= 4 else 0.4])
	options.append(["golden_age", 1.2])
	options.append(["warlord", 1.0])
	options.append(["treasury", 0.8])
	options.append(["builder", 1.2])
	var total := 0.0
	var pool := []
	for o in options:
		if have.has(o[0]):
			continue
		pool.append(o)
		total += float(o[1])
	if pool.is_empty():
		return {}
	var r := sim.rng.randf() * total
	var id := String(pool[0][0])
	for o in pool:
		r -= float(o[1])
		if r <= 0.0:
			id = String(o[0])
			break
	var a := {"id": id, "since": sim.turn, "until": sim.turn + DEADLINE, "have": 0}
	match id:
		"expand":
			a["target"] = n.province_count + maxi(3, int(ceil(n.province_count * 0.25)))
		"great_city":
			a["target"] = _great_count(n.id) + 1
		"rival":
			a["target"] = rival
		"golden_age":
			a["target"] = 8
		"warlord":
			a["target"] = 6
		"treasury":
			a["target"] = int(maxf(200.0, ceilf(maxf(n.gold, 0.0) * 2.0 / 50.0) * 50.0))
		"builder":
			a["target"] = _works(n.id) + 5
		"homeland":
			a["target"] = 0
		"league":
			a["target"] = 1
	return a


## [have, need] for an ambition right now.
func progress(n: NationRegistry.Nation, a: Dictionary) -> Array:
	match String(a["id"]):
		"expand":
			return [n.province_count, int(a["target"])]
		"great_city":
			return [_great_count(n.id), int(a["target"])]
		"rival":
			return [int(a.get("have", 0)), 1]
		"golden_age":
			return [mini(int(_entry(n.id)["peace"]), int(a["target"])), int(a["target"])]
		"warlord":
			return [int(a.get("have", 0)), int(a["target"])]
		"treasury":
			return [int(maxf(n.gold, 0.0)), int(a["target"])]
		"builder":
			return [_works(n.id), int(a["target"])]
		"league":
			return [int(a.get("have", 0)), 1]
		"homeland":
			var missing := _core_missing(n.id)
			var cores := _core_total(n.id)
			return [cores - missing, cores]
	return [0, 1]


## The ambition in a sentence, with its target.
func describe(a: Dictionary) -> String:
	match String(a["id"]):
		"expand":
			return "지역 %d개를 다스리기" % int(a["target"])
		"great_city":
			return "큰 도시 %d곳을 갖기" % int(a["target"])
		"rival":
			var t := sim.nation(int(a["target"]))
			return "%s의 전쟁에서 이겨 땅이나 배상을 받아 내기" % Simulation.jo(t.name if t else "숙적", "와")
		"golden_age":
			return "전쟁 없이 안정 60 이상으로 %s 이어 가기" % sim.decades_text(int(a["target"]))
		"warlord":
			return "전투에서 %d번 이기기" % int(a["target"])
		"treasury":
			return "금고에 금 %d 모으기" % int(a["target"])
		"builder":
			return "건물을 %d채까지 늘리기" % int(a["target"])
		"homeland":
			return "남에게 넘어간 옛 땅을 모두 되찾기"
		"league":
			return "작은 이웃 나라와 전쟁 없이 합쳐 한 나라 되기 (외교에서 연합 제안)"
	return ""


func _great_count(nid: int) -> int:
	var c := 0
	for pid in sim.provinces_of(nid):
		var city := sim.cities.main_city(pid)
		if not city.is_empty() and bool(city.get("great", false)):
			c += 1
	return c


func _works(nid: int) -> int:
	var c := 0
	for pid in sim.provinces_of(nid):
		c += _bits(sim.buildings[pid])
	return c


func _core_total(nid: int) -> int:
	var c := 0
	for pid in range(1, sim.core.size()):
		if sim.core[pid] == nid:
			c += 1
	return c


## Home provinces now held by someone else.
func missing_cores(n: NationRegistry.Nation) -> Array:
	var out := []
	for pid in range(1, sim.core.size()):
		if sim.core[pid] == n.id and sim.nations.owner_of[pid] != n.id and sim.nations.owner_of[pid] != 0:
			out.append(pid)
	return out


func _core_missing(nid: int) -> int:
	var c := 0
	for pid in range(1, sim.core.size()):
		if sim.core[pid] == nid and sim.nations.owner_of[pid] != nid:
			c += 1
	return c


## The strongest neighbour that is not an ally: the one worth beating.
func _rival(n: NationRegistry.Nation) -> int:
	var best := 0
	var best_s := 0.0
	for k in sim.neighbor_nations(n.id, false).keys():
		var o := sim.nation(int(k))
		if o == null or not o.is_alive() or sim.alliances.has(sim.pair_key(n.id, o.id)):
			continue
		var s := float(o.province_count) + sim.total_pop(o.id) / 200.0
		if s > best_s:
			best_s = s
			best = o.id
	return best


# ------------------------------------------------------------------ the end

## A title for how the reign went.
func title_for(nid: int) -> String:
	var n := sim.nation(nid)
	var e := _entry(nid)
	if n == null or not n.is_alive():
		return "사라진 나라"
	var rank := rank_of(nid)
	var start := maxi(1, int(e["start_prov"]))
	var grew := float(n.province_count) / float(start)
	if rank == 1:
		return "고대 세계의 패자"
	if grew >= 2.5:
		return "제국을 세운 자"
	if int(e["wars_won"]) >= 4:
		return "정복자"
	if e["done"].size() >= 5:
		return "뜻을 이룬 군주"
	if grew >= 1.3:
		return "땅을 넓힌 자"
	if n.stability >= 65.0:
		return "어진 통치자"
	if grew < 0.7:
		return "끝까지 버틴 자"
	return "시대를 견딘 나라"


## Epilogue paragraphs for the player's nation.
func epilogue(nid: int, reason: String) -> Array:
	var n := sim.nation(nid)
	var e := _entry(nid)
	var lines := []
	if n == null or not n.is_alive():
		lines.append("%s %s 사라졌습니다. 그 이름은 연대기에만 남습니다." % [sim.years_label(), Simulation.jo(n.name if n else "우리 나라", "는")])
	else:
		var start := int(e["start_prov"])
		var change := n.province_count - start
		lines.append("%s, %s 지역 %d개와 백성 %s을 다스립니다. 땅은 %s." % [sim.years_label(), Simulation.jo(n.name, "는"),
			n.province_count, UiText.pop(sim.total_pop(n.id)), "%d개 늘었습니다" % change if change > 0 else ("%d개 줄었습니다" % -change if change < 0 else "처음과 같습니다")])
		var greats := []
		for pid in sim.provinces_of(nid):
			var c := sim.cities.main_city(pid)
			if not c.is_empty() and bool(c.get("great", false)):
				if pid == n.capital:
					greats.push_front(String(c["name"]))
				else:
					greats.append(String(c["name"]))
		if not greats.is_empty():
			lines.append("큰 도시: %s." % ", ".join(greats.slice(0, 5)))
	if int(e["wins"]) + int(e["wars_won"]) == 0:
		lines.append("큰 승리 없이 시대를 보냈습니다.")
	else:
		lines.append("전투에서 %d번, 전쟁에서 %d번 이겼습니다." % [int(e["wins"]), int(e["wars_won"])])
	if not e["done"].is_empty():
		var count := {}
		for d in e["done"]:
			count[d["id"]] = int(count.get(d["id"], 0)) + 1
		var names := []
		for k in count:
			names.append(String(AMBITIONS[k]["name"]) + (" %d번" % int(count[k]) if int(count[k]) > 1 else ""))
		lines.append("이룬 야망 %d개: %s." % [e["done"].size(), ", ".join(names)])
	var best_g := {}
	for g in sim.generals:
		if int(g.get("n", 0)) == nid and (best_g.is_empty() or float(g.get("fame", 0.0)) > float(best_g.get("fame", 0.0))):
			best_g = g
	if not best_g.is_empty():
		lines.append("가장 이름난 장군은 %s입니다." % String(best_g.get("name", "")))
	if reason == "time":
		lines.append("고대가 저물고 새 시대가 옵니다.")
	return lines


# ------------------------------------------------------------------ save

func to_dict() -> Dictionary:
	return {"data": data, "ended": ended, "continued": continued}


func load_dict(d: Dictionary) -> void:
	data.clear()
	for k in d.get("data", {}):
		var e: Dictionary = d["data"][k]
		for f in ["wins", "wars_won", "peace", "start_prov"]:
			e[f] = int(e.get(f, 0))
		e["bank"] = float(e.get("bank", 0.0))
		for a in e.get("active", []):
			for f in ["since", "until", "have", "target"]:
				a[f] = int(a.get(f, 0))
		data[int(k)] = e
	ended = bool(d.get("ended", false))
	continued = bool(d.get("continued", false))
