class_name CityScreen
extends RefCounted
## The city screen (도시 화면, 1.1), as in Civ: one scroll with everything about
## one city. What it yields (food, production, gold, men), how it grows and how
## far it is from being a great city, what is being built and how long it
## takes, buying it with gold, the queue, what stands, and what can be built
## next. Every button acts at once and the scroll redraws itself.
## Opened from the province panel ("도시 화면") or a double-click on a town.

const INK := Color("2b1d10")
const INK_DIM := Color("5b4a36")
const INK_GOOD := Color("1d6b2c")
const INK_BAD := Color("a3231a")
const MAX_OFFERS := 12


static func open(ui, pid: int) -> bool:
	var sim: Simulation = ui.sim
	if pid <= 0 or sim.nations.owner_of[pid] == 0:
		return false
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 8)
	root.custom_minimum_size = Vector2(528, 0)
	root.set_meta("ui_name", "도시 화면")
	fill(ui, pid, root)
	ui.dialog(sim.cities.town_name(pid), "", [["닫기", func(): ui.refresh()]], -1.0, UiTheme.cat("city"), root)
	return true


static func _ink(text: String, size := 15, col := INK, bold := false) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_color_override("font_color", col)
	l.add_theme_font_size_override("font_size", size)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if bold and UiTheme.bold != null:
		l.add_theme_font_override("font", UiTheme.bold)
	return l


static func _head(text: String) -> Label:
	var l := _ink(text, 16, INK, true)
	return l


static func _bar(frac: float, text: String, col: Color) -> Control:
	var p := ProgressBar.new()
	p.max_value = 100.0
	p.value = clampf(frac, 0.0, 1.0) * 100.0
	p.show_percentage = false
	p.custom_minimum_size = Vector2(0, 20)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.17, 0.11, 0.06, 0.25)
	p.add_theme_stylebox_override("background", bg)
	var fs := StyleBoxFlat.new()
	fs.bg_color = col
	p.add_theme_stylebox_override("fill", fs)
	var l := Label.new()
	l.text = text
	l.set_anchors_preset(Control.PRESET_FULL_RECT)
	l.offset_left = 6
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.add_theme_color_override("font_color", Color("f6ecd2"))
	l.add_theme_color_override("font_outline_color", Color(0.1, 0.06, 0.03))
	l.add_theme_constant_override("outline_size", 4)
	l.add_theme_font_size_override("font_size", 13)
	p.add_child(l)
	return p


static func _btn(text: String, tip: String, enabled: bool, cb: Callable) -> Button:
	var b := UiTheme.button(text)
	b.tooltip_text = tip
	b.disabled = not enabled
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(cb)
	return b


## Builds (or rebuilds) the screen's contents into `root`.
static func fill(ui, pid: int, root: VBoxContainer) -> void:
	for c in root.get_children():
		root.remove_child(c)
		c.queue_free()
	var sim: Simulation = ui.sim
	var owner := sim.nation(sim.nations.owner_of[pid])
	var me := sim.player_nation()
	var ours := me != null and owner == me
	var redo := func(): fill(ui, pid, root)
	var c := sim.cities.main_city(pid)
	# --- who and how big
	var great := not c.is_empty() and bool(c.get("great", false))
	var line := [sim.cities.size_name(pid)]
	if great:
		line.append("위대한 도시")
	if not c.is_empty() and bool(c.get("founded", false)):
		line.append("새로 세운 도시")
	line.append("%s의 땅" % (owner.name if owner else "?"))
	root.add_child(_ink(" · ".join(line), 15, INK_DIM))
	var u: float = sim.urban[pid]
	root.add_child(_ink("도시 인구 %s, 고을 전체 %s" % [UiText.pop(u), UiText.pop(sim.pop[pid])], 15))
	# --- what it yields, as four figures
	if owner != null:
		var y := sim.economy.province_yield(pid, owner)
		var g := GridContainer.new()
		g.columns = 4
		g.add_theme_constant_override("h_separation", 18)
		root.add_child(g)
		var fsur := (float(y["food"]) - float(y["need"])) / 10.0
		for f in [["식량", fsur, "%+.1f"], ["생산", float(y["production"]), "%.1f"], ["금", float(y["tax"]), "%.1f"], ["인력", float(y["manpower"]), "%.2f"]]:
			var v := VBoxContainer.new()
			v.custom_minimum_size = Vector2(112, 0)
			var k := _ink(String(f[0]), 13, INK_DIM)
			k.autowrap_mode = TextServer.AUTOWRAP_OFF
			v.add_child(k)
			var val := float(f[1])
			var vl := _ink(String(f[2]) % val, 22, INK_BAD if (f[0] == "식량" and val < 0.0) else INK, true)
			vl.autowrap_mode = TextServer.AUTOWRAP_OFF
			v.add_child(vl)
			g.add_child(v)
		root.add_child(_ink("(%s, 생산·금은 나라 곳간으로 갑니다)" % sim.each_word(), 12, INK_DIM))
	# --- growth: where the towns are heading, and the great-city mark
	if owner != null:
		root.add_child(_head("성장"))
		var ts: Array = sim.cities.target_share(pid, owner)
		var now := u / maxf(sim.pop[pid], 0.001)
		var tgt := float(ts[0])
		root.add_child(_bar(now / maxf(tgt, 0.01), "도시화 %d%% → %d%% %s" % [int(now * 100.0), int(tgt * 100.0), "▲" if tgt > now + 0.005 else ("▼" if tgt < now - 0.005 else "")], Color("4f8a3a") if tgt >= now else Color("a3442a")))
		var parts: Array = (ts[1] as Array).duplicate()
		parts.sort_custom(func(a, b): return absf(float(a[1])) > absf(float(b[1])))
		var why := []
		for i in mini(4, parts.size()):
			why.append("%s %s%d%%" % [parts[i][0], "+" if float(parts[i][1]) >= 0.0 else "", int(round(float(parts[i][1]) * 100.0))])
		root.add_child(_ink("왜: " + ", ".join(why), 13, INK_DIM))
		if not c.is_empty():
			var limit: float = Cities.GREAT_POP.get(sim.era, 40.0)
			var cp := sim.cities.city_pop(c)
			if great:
				root.add_child(_ink("위대한 도시입니다. 빼앗기면 나라가 흔들립니다.", 14, INK_GOOD))
			else:
				root.add_child(_bar(cp / limit, "위대한 도시까지: %s / %s" % [UiText.pop(cp), UiText.pop(limit)], Color("b08a2a")))
		elif ours:
			var fwhy := CityFounding.can_found(sim, me, pid)
			var fname := CityFounding.name_for(sim, me.id, pid)
			root.add_child(_btn("새 도시 세우기: %s (금 %d, 생산 %d)" % [fname, int(CityFounding.GOLD), int(CityFounding.PROD)],
				"이름은 땅과 우리 민족에 따라 정해집니다.%s" % (("\n\n" + fwhy) if fwhy != "" else ""), fwhy == "", func():
					CityFounding.found(sim, sim.player_nation(), pid)
					redo.call()))
	# --- the national project can grow this city (NationProjects "grow")
	if ours:
		var growing := NationProjects.of(sim, me.id) == "grow" and NationProjects.grow_city(sim, me.id) == pid
		var gsh := NationProjects.growth_for(sim, pid)
		if growing:
			root.add_child(_ink("나라 사업으로 키우는 중: 사업에 쓰는 생산이 이 도시로 사람을 모읍니다 (도시화 +%d%%, 최대 +%d%%)" % [int(round(gsh * 100.0)), int(NationProjects.GROW_SHARE_MAX * 100.0)], 14, INK_GOOD))
		else:
			if gsh > 0.0:
				root.add_child(_ink("예전 나라 사업으로 도시화 +%d%%" % int(round(gsh * 100.0)), 13, INK_DIM))
			root.add_child(_btn("이 도시를 나라 사업으로 키우기", "나라 사업을 '도시 키우기'로 바꾸고 이 도시를 고릅니다.\n생산이 가득 차서 남는 만큼(그리고 나라 화면에서 정한 매달 몫)이 이 도시로 사람을 모읍니다.\n도시를 빼앗기면 키운 효과는 잠들고, 되찾으면 돌아옵니다.", true, func():
				NationProjects.choose_city(sim, sim.player_nation().id, pid)
				redo.call()))
	# --- what is being built, buying, the queue
	root.add_child(_head("공사"))
	var item := sim.build_item[pid]
	if item >= 0 and item < sim.rules.buildings.size():
		var bd: Dictionary = sim.rules.buildings[item]
		var nm := PeopleTraits.building_name(sim, int(owner.id) if owner else 0, String(bd["id"]), String(bd["name"]))
		var total: float = maxf(CityWorks.work_of(bd), 1.0)
		var owed: float = sim.build_owed[pid] if pid < sim.build_owed.size() else 0.0
		var stalled := CityWorks.stalled(sim, pid)
		root.add_child(_bar(1.0 - owed / total, "%s: %d달 남음%s" % [nm, sim.build_left[pid], " (생산 기다리는 중)" if stalled else ""], Color("a3442a") if stalled else Color("4f7a9a")))
		if ours:
			var cost := CityWorks.buy_cost(sim, pid)
			var bwhy := CityWorks.can_buy(sim, me, pid)
			root.add_child(_btn("금 %d로 지금 완공" % cost, "남은 공사를 금으로 사서 바로 끝냅니다.%s" % (("\n\n" + bwhy) if bwhy != "" else ""), bwhy == "", func():
				CityWorks.buy(sim, sim.player_nation(), pid)
				redo.call()))
	elif item == -2:
		root.add_child(_ink("개척 중", 14))
	else:
		root.add_child(_ink("짓는 것이 없습니다.", 14, INK_DIM))
	var q: Array = CityWorks.queue_of(sim, pid)
	if not q.is_empty():
		var qh := HFlowContainer.new()
		qh.add_theme_constant_override("h_separation", 6)
		qh.add_child(_ink("대기열:", 14, INK_DIM))
		for i in q.size():
			var qb: Dictionary = sim.rules.buildings[int(q[i])]
			var qi := i
			qh.add_child(_btn("%d. %s ✕" % [i + 1, qb["name"]], "누르면 대기열에서 뺍니다.", ours, func():
				CityWorks.dequeue(sim, pid, qi)
				redo.call()))
		root.add_child(qh)
	# --- what stands
	var have := []
	for bi in sim.rules.buildings.size():
		if (sim.buildings[pid] >> bi) & 1 == 1:
			var b: Dictionary = sim.rules.buildings[bi]
			have.append(PeopleTraits.building_name(sim, int(owner.id) if owner else 0, String(b["id"]), String(b["name"])))
	root.add_child(_head("지어진 건물 %d" % have.size()))
	root.add_child(_ink(", ".join(have) if not have.is_empty() else "아직 없습니다.", 14, INK if not have.is_empty() else INK_DIM))
	# --- what can be built next
	if ours:
		var offers := HFlowContainer.new()
		offers.add_theme_constant_override("h_separation", 6)
		offers.add_theme_constant_override("v_separation", 6)
		var shown := 0
		for b in sim.rules.buildings:
			if shown >= MAX_OFFERS or b.get("wonder", false) or not sim.economy.fits_land(pid, b):
				continue
			var bid := String(b["id"])
			var why := sim.economy.can_build(me, pid, bid)
			var busy := why == "다른 공사 중입니다"
			if busy:
				why = CityWorks.can_queue(sim, me, pid, bid)
			if why != "" and (why.ends_with("연구가 필요합니다") or why.contains("이미") or why.contains("시대")):
				continue
			var nm := PeopleTraits.building_name(sim, me.id, bid, String(b["name"]))
			var tip := "%s, 공사량 %d\n%s%s" % [nm, int(CityWorks.work_of(b)), UiText.stats(b.get("stats", {}), sim), ("\n\n" + why) if why != "" else ""]
			offers.add_child(_btn("%s %s" % ["+" if busy else "짓기", nm], tip, why == "", func():
				if busy:
					CityWorks.enqueue(sim, sim.player_nation(), pid, bid)
				else:
					sim.economy.build(sim.player_nation(), pid, bid)
				redo.call()))
			shown += 1
		if shown > 0:
			root.add_child(_head("지을 수 있는 것"))
			root.add_child(offers)
