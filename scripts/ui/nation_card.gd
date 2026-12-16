class_name NationCard
extends RefCounted
## The nation card (나라 정보): a right-click on a land with no unit picked opens
## a scroll about the nation that holds it, as in HoI and Civ: arms and name,
## the ruler (face, title, name, age, traits), the government, the people, the
## capital, five figures and how it stands with us. Diplomacy itself stays in
## the ledger's 외교 tab; the card's first choice opens it on this nation.
## Built on GameUI.dialog, so it holds the clock, closes with its choices or a
## number key, and fits a small window the way every scroll does.

const INK := Color("2b1d10")
const INK_DIM := Color("5b4a36")
const INK_GOOD := Color("1d6b2c")
const INK_BAD := Color("a3231a")


## Opens the card for nation `nid` (nothing for an empty land or a dead nation).
static func open(ui, nid: int) -> bool:
	var sim: Simulation = ui.sim
	var n := sim.nation(nid)
	if n == null or not n.is_alive():
		return false
	var me := sim.player_nation()
	var opts := []
	if me != null and n.id != me.id and not me.exiled:
		opts.append(["외교 열기", func():
			ui.focus_nation = n.id
			ui.refresh()
			ui.open_drawer("외교")])
	opts.append(["닫기", func(): pass])
	ui.dialog(n.name, "", opts, -1.0, UiTheme.GILT, build(ui, n))
	return true


static func _ink(text: String, size := 15, col := INK, bold := false) -> Label:
	var l := UiTheme.label(text, "", true)
	l.add_theme_color_override("font_color", col)
	l.add_theme_font_size_override("font_size", size)
	if bold and UiTheme.bold != null:
		l.add_theme_font_override("font", UiTheme.bold)
	return l


## How the player's nation stands with `n`: [text, colour].
static func standing(sim: Simulation, n: NationRegistry.Nation) -> Array:
	var me := sim.player_nation()
	if me == null:
		return ["", INK_DIM]
	if n.id == me.id:
		return ["우리 나라", INK]
	if sim.diplomacy.at_war_with(me.id, n.id):
		return ["우리와 전쟁 중 ▼", INK_BAD]
	if sim.diplomacy.allied(me.id, n.id):
		return ["우리의 동맹 ▲", INK_GOOD]
	var rel := sim.diplomacy.relation(me.id, n.id)
	if rel >= 5.0:
		return ["중립, 관계 %+d ▲" % int(rel), INK_GOOD]
	if rel <= -5.0:
		return ["중립, 관계 %+d ▼" % int(rel), INK_BAD]
	return ["중립, 관계 %+d" % int(rel), INK_DIM]


## The figures under the ruler: at most five, name over number.
static func figures(sim: Simulation, n: NationRegistry.Nation) -> Array:
	var out := []
	out.append(["땅", "%d곳" % n.province_count])
	out.append(["백성", UiText.pop(sim.total_pop(n.id))])
	out.append(["군대", "%d부대" % sim.military.units_of(n.id).size()])
	out.append(["안정", str(int(n.stability))])
	out.append(["명성", str(int(sim.legacy.score(n.id)))])
	return out


static func build(ui, n: NationRegistry.Nation) -> Control:
	var sim: Simulation = ui.sim
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	v.custom_minimum_size = Vector2(528, 0)
	v.set_meta("ui_name", "나라 정보")
	# arms, name line: government · people · capital
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	v.add_child(head)
	var arms := TextureRect.new()
	arms.texture = UiIcons.arms(n.tag, n.color, 56)
	arms.custom_minimum_size = Vector2(56, 56)
	arms.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	head.add_child(arms)
	var hv := VBoxContainer.new()
	hv.add_theme_constant_override("separation", 2)
	hv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(hv)
	var gov := sim.rules.ideology_name(n.gov)
	var eth := sim.ethnicity.eth_name(sim.ethnicity.of_nation(n.id)) if sim.ethnicity.has_data() else ""
	var line := [gov]
	if eth != "":
		line.append("민족 %s" % eth)
	if n.capital > 0 and not n.exiled:
		line.append("수도 %s" % sim.place_name(n.capital))
	var gl := _ink(" · ".join(line), 15, INK_DIM)
	gl.name = "Line"
	hv.add_child(gl)
	var st: Array = standing(sim, n)
	if String(st[0]) != "":
		var sl := _ink(String(st[0]), 15, st[1], true)
		sl.name = "Standing"
		hv.add_child(sl)
	if n.exiled:
		hv.add_child(_ink("나라를 잃고 망명 중입니다", 15, INK_BAD))
	# what makes this people its own: ability, building, units
	for t in PeopleTraits.summary(sim.ethnicity.of_nation(n.id), sim.rules):
		var tl := _ink(String(t), 13, INK_DIM)
		tl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		tl.name = "Trait"
		v.add_child(tl)
	# the ruler: face, title and name, age and traits
	var rr := HBoxContainer.new()
	rr.add_theme_constant_override("separation", 12)
	v.add_child(rr)
	var face := TextureRect.new()
	face.texture = ui._ruler_face(n, 96)
	face.custom_minimum_size = Vector2(64, 80)
	face.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	face.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	rr.add_child(face)
	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 2)
	rv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rr.add_child(rv)
	var title := sim.rulers.title_of(n)
	var rn := sim.rulers.display_name(n)
	var rl := _ink("%s %s" % [title, rn] if rn != "" else title, 18, INK, true)
	rl.name = "Ruler"
	rv.add_child(rl)
	var age := int(n.ruler.get("age", 0))
	var tn: Array = sim.rulers.trait_names(n)
	var sub := []
	if age > 0:
		sub.append("%d살" % age)
	if not tn.is_empty():
		sub.append(", ".join(tn))
	if not sub.is_empty():
		rv.add_child(_ink(" · ".join(sub), 14, INK_DIM))
	# five figures in a row
	var g := GridContainer.new()
	g.columns = 5
	g.add_theme_constant_override("h_separation", 6)
	g.name = "Figures"
	v.add_child(g)
	for f in figures(sim, n):
		var cell := VBoxContainer.new()
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cell.add_theme_constant_override("separation", 0)
		var a := _ink(String(f[0]), 13, INK_DIM)
		a.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cell.add_child(a)
		var b := _ink(String(f[1]), 18, INK, true)
		b.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cell.add_child(b)
		g.add_child(cell)
	# wars it fights, in one line
	var foes := []
	for w in sim.diplomacy.wars_of(n.id):
		var foe := sim.nation(sim.diplomacy.enemy_leader(w, n.id))
		if foe != null:
			foes.append(foe.name)
	if not foes.is_empty():
		v.add_child(_ink("전쟁 중: %s" % ", ".join(foes), 14, INK_BAD))
	return v
