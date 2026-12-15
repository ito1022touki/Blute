class_name UiText
extends RefCounted
## Turns numbers and effect dictionaries into short Korean phrases.

const STAT_NAMES := {
	"tax": "세금", "production": "생산", "manpower": "인력", "research": "연구", "combat": "전투력",
	"defense": "방어", "growth": "인구 증가", "food": "식량", "stability": "안정", "upkeep": "군 유지비",
	"war_exhaustion": "전쟁 피로", "revive": "부흥 가능성", "discipline": "군기", "cap": "인구 한도",
	"siege": "공성 저항", "move": "이동", "trade": "교역", "pop_growth": "인구 증가", "urban": "도시 성장",
	"support:ruling": "집권 세력 지지", "support:theocracy": "사제 세력 지지",
}


## Population is kept in thousands of people.
static func pop(k: float) -> String:
	var man := k / 10.0
	if man >= 10000.0:
		return "%.1f억 명" % (man / 10000.0)
	if man >= 100.0:
		return "%s만 명" % _thousands(int(round(man)))
	if man >= 1.0:
		return "%.1f만 명" % man
	return "%s명" % _thousands(int(round(k * 1000.0)))


static func _thousands(v: int) -> String:
	var s := str(absi(v))
	var out := ""
	while s.length() > 3:
		out = "," + s.right(3) + out
		s = s.left(s.length() - 3)
	return ("-" if v < 0 else "") + s + out


static func num(v: float) -> String:
	return _thousands(int(round(v)))


static func signed(v: float) -> String:
	return ("+" if v >= 0.0 else "") + num(v)


## Before a figure where more is worse (군 불만 +6): an invisible mark that tells
## the tooltip colouring to read + as red and - as green.
const WORSE := "\u2060"


static func stat_line(key: String, v: float, sim: Simulation) -> String:
	var name := ""
	if key.begins_with("support:"):
		var ideo := key.substr(8)
		name = "%s 지지" % (sim.rules.ideology_name(ideo) if ideo != "ruling" else "집권 세력")
		return "%s %s%.1f%s" % [name, "+" if v >= 0 else "", v, "" if sim.realtime else "/턴"]
	name = STAT_NAMES.get(key, key)
	var mark := WORSE if key in ["upkeep", "war_exhaustion"] else ""
	if key in ["stability", "siege", "move"]:
		return "%s %s%d" % [name, "+" if v >= 0 else "", int(v)]
	return "%s %s%s%d%%" % [name, mark, "+" if v >= 0 else "", int(round(v * 100.0))]


static func stats(d: Dictionary, sim: Simulation) -> String:
	var parts := []
	for k in d:
		parts.append(stat_line(k, float(d[k]), sim))
	return ", ".join(parts)


## One line per effect, for tooltips and route nodes.
static func effects(eff: Dictionary, sim: Simulation) -> String:
	var lines := []
	for k in eff:
		var v = eff[k]
		match k:
			"transform":
				var t := sim.history._def(String(v))
				if not t.is_empty():
					var st: Dictionary = t["bonus"].get("stats", {})
					var bits := []
					for sk in st:
						bits.append("%s +%d%%" % [{"tax": "세금", "manpower": "인력", "combat": "전투력", "production": "생산"}.get(sk, sk), int(round(float(st[sk]) * 100.0))])
					lines.append_array(bits)
			"keep_course":
				lines.append("안정 −8, 30년간 세금 −8%")
			"gold":
				lines.append("금 %s" % signed(float(v)))
			"stability":
				lines.append("안정 %s" % signed(float(v)))
			"discontent":
				lines.append("군 불만 %s%s" % [WORSE, signed(float(v))])
			"war_exhaustion":
				lines.append("전쟁 피로 %s%s" % [WORSE, signed(float(v))])
			"manpower":
				lines.append("인력 %s" % signed(float(v)))
			"research":
				lines.append("연구 %s" % signed(float(v)))
			"support":
				for ideo in v:
					var nm: String = {"ruling": "집권 세력", "rival": "최대 반대 세력"}.get(ideo, sim.rules.ideology_name(ideo))
					lines.append("%s 지지 %s" % [nm, signed(float(v[ideo]))])
			"modifier":
				var t := int(v.get("turns", 0))
				lines.append("%s: %s%s" % [v.get("name", ""), stats(v.get("stats", {}), sim), "" if t == 0 else " (%s)" % sim.decades_text(t)])
			"units":
				lines.append("부대 %d개" % int(v))
			"divisions":
				lines.append("사단 %d개" % int(v))
			"claims":
				lines.append("이웃 나라 땅에 대한 청구권" if v is String and v == "neighbors" else ("같은 뿌리 나라에 대한 청구권" if v is String else "청구권: %s" % ", ".join(v)))
			"pop_growth":
				lines.append("인구 %s%%" % signed(float(v) * 100.0))
			"set_gov":
				lines.append("체제가 %s 바뀜" % Simulation.jo(sim.rules.ideology_name(str(v)) if v != "previous" else "이전 체제", "로"))
			"relations_neighbors":
				lines.append("이웃 관계 %s" % signed(float(v)))
			"relations_tag":
				for tag in v:
					var o := sim.nation_by_tag(tag)
					lines.append("%s 관계 %s" % [o.name if o else tag, signed(float(v[tag]))])
			"ally_tag":
				var a := sim.nation_by_tag(v)
				lines.append("%s 동맹 (관계 20 이상일 때)" % Simulation.jo(a.name if a else str(v), "와"))
			"tech":
				lines.append("기술: %s" % sim.rules.tech(v).get("name", v))
			"ruler_trait":
				var tr: Dictionary = Rulers.TRAITS.get(String(v), {})
				lines.append("통치자에게 '%s' 특성" % String(tr.get("name", v)))
			"build":
				lines.append("수도에 %s" % sim.rules.building(v).get("name", v))
			"rival_support":
				lines.append("최대 반대 세력 지지 %s" % signed(float(v)))
			"ruling_support":
				lines.append("집권 세력 지지 %s" % signed(float(v)))
			"patron_support":
				lines.append("후원국 이념 지지 %s" % signed(float(v)))
	return "\n".join(lines)


static func cost(gold: float, prod: float, mp := 0.0) -> String:
	var parts := ["금 %d" % int(gold)]
	if prod > 0.0:
		parts.append("생산 %d" % int(prod))
	if mp > 0.0:
		parts.append("인력 %d" % int(mp))
	return ", ".join(parts)
