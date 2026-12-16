class_name History
extends RefCounted
## Historical mode: the world leans toward what really happened without being
## forced. AI realms prefer the wars they fought in history, in the years they
## fought them, and the great realms change their names and rulers when history
## did (Republic to Empire, Han to Wei...). The player meets the same turning
## points as a choice, with a way to keep their course at a cost. Nothing here
## moves a border by itself or destroys anyone: it only tilts choices.

var sim: Simulation
var on := true
var done := {}        ## transform id -> true once it happened or was refused

## Who each realm historically went to war with, and when (years, BC negative).
const GOALS := {
	"ROM": [["MAC", -200, -146], ["SEL", -192, -188], ["INS", -200, -190], ["BOI", -200, -190], ["ILL", -180, -167],
		["CLT", -197, -133], ["LUS", -155, -138], ["CAR", -149, -146], ["ACH", -147, -146], ["NUM", -112, -105],
		["PON", -89, -63], ["ARV", -58, -50], ["BLG", -57, -50], ["HLV", -58, -55], ["PTO", -31, -30], ["NAB", 100, 110],
		["DAC", 85, 106], ["PAR", -54, 220], ["ARM", -69, 66], ["BRI", 43, 84], ["THR", 40, 50]],
	"CAR": [["NUM", -200, -149], ["CLT", -200, -150], ["ROM", -150, -146]],
	"MAC": [["AET", -200, -190], ["RHO", -200, -197], ["PRG", -200, -197], ["ROM", -171, -168], ["ACH", -200, -190]],
	"SEL": [["PTO", -202, -168], ["PRG", -192, -188], ["PAR", -170, -129], ["ARM", -190, -160], ["BAC", -200, -170]],
	"PTO": [["SEL", -202, -168], ["NAB", -100, -30]],
	"PAR": [["SEL", -170, -63], ["BAC", -170, -120], ["ARM", -100, 60], ["ROM", -55, 220], ["SCY", -130, -120]],
	"HAN": [["XIO", -133, 90], ["GJS", -109, -108], ["NYU", -112, -111], ["MYU", -111, -110], ["DIA", -109, -105],
		["YEL", -112, -100], ["DAY", -104, -101], ["AUL", -111, 43]],
	"XIO": [["YUE", -200, -162], ["HAN", -200, -133], ["WUS", -170, -100], ["BUY", -200, -100]],
	"GJS": [["JIN", -200, -150]],
	"MRY": [["KAL", -200, -185]],
	"PON": [["CAP", -120, -88], ["BIT", -120, -88], ["ROM", -89, -63]],
	"ARM": [["SEL", -100, -83], ["PAR", -95, -60]],
	"NUM": [["CAR", -200, -149]],
	"DAC": [["THR", -80, -44], ["ROM", 85, 106]],
	"YUE": [["BAC", -140, -125], ["WUS", -170, -160]],
}

## Turning points. "tag" is who meets it; "year" the earliest year; "cond" more
## that must hold. The first option becomes the new realm; the last keeps course.
const TRANSFORMS := [
	{"id": "hist_rome_empire", "tag": "ROM", "succession": "regime", "year": -40, "cond": {"min_provinces": 25},
	 "title": "공화정의 끝",
	 "desc": "내전이 끝나고 한 사람이 군대와 원로원을 함께 쥐었습니다. 그를 '첫째 시민'으로 세우면 공화정은 이름만 남고 로마는 제국이 됩니다.",
	 "name": "로마 제국", "name_en": "Roman Empire", "ruler": "아우구스투스", "age": 36, "trait": "",
	 "keep": "공화정을 지킨다",
	 "bonus": {"id": "hist_empire", "name": "제국의 질서", "turns": 0, "stats": {"tax": 0.12, "manpower": 0.15, "combat": 0.05}}},
	{"id": "hist_han_wei", "tag": "HAN", "year": 190, "cond": {},
	 "title": "한 왕조의 황혼",
	 "desc": "황건의 난 뒤로 황제는 이름뿐이고, 승상이 조정과 군을 모두 쥐었습니다. 그에게 선양하면 새 왕조 위가 열립니다.",
	 "name": "위", "name_en": "Cao Wei", "ruler": "조비", "age": 33, "trait": "",
	 "keep": "한 황실을 지킨다",
	 "bonus": {"id": "hist_wei", "name": "새 왕조의 기세", "turns": 0, "stats": {"manpower": 0.2, "combat": 0.08, "production": 0.05}}},
	{"id": "hist_goguryeo", "tag": "GJS", "year": -110, "cond": {},
	 "title": "고조선의 계승자",
	 "desc": "한의 군대가 요동을 넘보고, 옛 조선의 유민들이 압록강 북쪽의 젊은 세력에게 모여듭니다. 그들과 함께 새 나라로 다시 일어설 수 있습니다.",
	 "name": "고구려", "name_en": "Goguryeo", "ruler": "주몽", "age": 22, "trait": "",
	 "keep": "고조선의 이름을 지킨다",
	 "bonus": {"id": "hist_goguryeo", "name": "기마 전사의 나라", "turns": 0, "stats": {"manpower": 0.2, "combat": 0.1}}},
	{"id": "hist_yamato", "tag": "WAA", "succession": "regime", "year": 250, "cond": {"min_provinces": 24},
	 "title": "야마토의 대왕",
	 "desc": "기나이의 왕이 열도의 여러 나라 위에 섰습니다. 그를 대왕으로 받들면 작은 나라들의 왜는 하나의 왕권, 야마토가 됩니다.",
	 "name": "야마토", "name_en": "Yamato", "ruler": "스진", "age": 40, "trait": "",
	 "keep": "작은 나라들의 연합으로 남는다",
	 "bonus": {"id": "hist_yamato", "name": "야마토 왕권", "turns": 0, "stats": {"tax": 0.1, "manpower": 0.15, "stability": 1}}},
	{"id": "hist_sasanian", "tag": "PAR", "year": 200, "cond": {},
	 "title": "페르시아의 부활",
	 "desc": "파르스의 한 가문이 아르사케스 왕실에 맞섰습니다. 옛 페르시아의 이름을 다시 내건 그들을 따르면 새 제국이 열립니다.",
	 "name": "사산 제국", "name_en": "Sasanian Empire", "ruler": "아르다시르", "age": 40, "trait": "",
	 "keep": "아르사케스 왕실을 지킨다",
	 "bonus": {"id": "hist_sasanian", "name": "왕중왕의 귀환", "turns": 0, "stats": {"tax": 0.1, "combat": 0.08, "manpower": 0.1}}},
]

const GOAL_BONUS := 2.4     ## score multiplier for a war history fought
const OFF_SCRIPT := 0.6     ## for a war history did not fight, when the realm has a goal now


func _init(s: Simulation) -> void:
	sim = s


func reset() -> void:
	done.clear()


## Register the turning points as events the player can answer.
func register_events() -> void:
	for t in TRANSFORMS:
		if not sim.politics.event_by_id(t["id"]).is_empty():
			continue
		sim.rules.events.append({
			"id": t["id"], "era": [], "conditions": {"never": true}, "mtth": 1,
			"title": t["title"], "desc": t["desc"], "historical": true,
			"options": [
				{"text": "%s%s 된다" % [t["name"], "가" if _no_jong(t["name"]) else "이"], "ai": 1.0,
				 "effects": {"transform": t["id"]}},
				{"text": t["keep"], "ai": 0.0, "effects": {"keep_course": t["id"]}},
			]})


func _no_jong(w: String) -> bool:
	var c := w.unicode_at(w.length() - 1)
	return c < 0xAC00 or c > 0xD7A3 or (c - 0xAC00) % 28 == 0


func active_goals(n: NationRegistry.Nation) -> Array:
	var out := []
	for g in GOALS.get(n.tag, []):
		if sim.year >= float(g[1]) and sim.year <= float(g[2]):
			out.append(g[0])
	return out


## How much more (or less) n wants a war with o because history had one.
func war_weight(n: NationRegistry.Nation, o: int) -> float:
	if not on or n.id == sim.player:
		return 1.0
	var goals := active_goals(n)
	if goals.is_empty():
		return 1.0
	var on_ := sim.nation(o)
	if on_ != null and on_.tag in goals:
		# the player is a target like any other, but history leans less on them
		return 1.6 if o == sim.player else GOAL_BONUS
	return OFF_SCRIPT


## Once a month: a realm whose year has come meets its turning point.
func monthly() -> void:
	if not on:
		return
	for t in TRANSFORMS:
		if done.has(t["id"]) or sim.year < float(t["year"]):
			continue
		var n := sim.nation_by_tag(String(t["tag"]))
		if n == null or not n.is_alive() or n.exiled:
			continue
		if not sim.check_conditions(n, t.get("cond", {})):
			continue
		done[t["id"]] = true
		if n.id == sim.player:
			sim.politics.fire_event(n, sim.politics.event_by_id(t["id"]))
		else:
			transform(n, t["id"])


func _def(tid: String) -> Dictionary:
	for t in TRANSFORMS:
		if t["id"] == tid:
			return t
	return {}


## The realm takes its new name, ruler and strengths. Borders stay as they are.
func transform(n: NationRegistry.Nation, tid: String) -> void:
	var t := _def(tid)
	if t.is_empty() or n.name == String(t["name"]):
		return
	done[tid] = true       # a 노선 step can bring it early: then the turning point does not come again
	var old := n.name
	n.name = String(t["name"])
	sim.ethnicity.record_rename(n.id, old, String(t.get("succession", "dynasty")))
	n.name_en = String(t.get("name_en", n.name_en))
	sim.rulers._crown(n, int(t.get("age", 35)), String(t["ruler"]))
	sim.add_modifier(n, t["bonus"])
	n.stability = clampf(n.stability + 5.0, 0.0, 100.0)
	n.history.append({"turn": sim.turn, "year": sim.years_label(), "text": "%s에서 %s로" % [old, n.name]})
	sim.notify("%s, 이제 %s입니다. %s 즉위했습니다." % [old, n.name, Simulation.jo(String(t["ruler"]), "가")], "politics", [], n.capital, "transform")
	sim.map_changed.emit()


## Keeping the old course: the realm stays itself, but the old order creaks.
func keep_course(n: NationRegistry.Nation, tid: String) -> void:
	var t := _def(tid)
	sim.add_modifier(n, {"id": "hist_kept_" + tid, "name": "옛 질서를 지킴", "turns": 3,
		"stats": {"tax": -0.08}})
	n.stability = clampf(n.stability - 8.0, 0.0, 100.0)
	n.history.append({"turn": sim.turn, "year": sim.years_label(), "text": "%s: %s" % [t.get("title", ""), t.get("keep", "")]})


func to_dict() -> Dictionary:
	return {"on": on, "done": done.keys()}


func load_dict(d: Dictionary) -> void:
	on = bool(d.get("on", true))
	done.clear()
	for k in d.get("done", []):
		done[String(k)] = true
