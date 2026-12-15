class_name ProgressChip
extends Control
## A small "something is under way" mark: the thing's icon inside a ring that
## fills as the work goes on, then the name and the days left ("신전 · 12일").
## Amber while it runs, green once it is done, red when it is stuck.
## Drawn in one _draw, no child nodes, so a list of them stays cheap.

const AMBER := Color("e0a63a")
const TRACK := Color(0.0, 0.0, 0.0, 0.45)

var icon_kind := ""
var frac := 0.0              ## 0..1 done
var title := ""              ## "신전"
var left_text := ""          ## "12일"
var tone := AMBER
var ring := 26.0             ## ring diameter in px

var _tex: Texture2D
var _font: Font
var _bold: Font
const FS := 15


static func make(kind: String, name: String, done: float, left: String, tip := "", col := AMBER, px := 26.0) -> ProgressChip:
	var c := ProgressChip.new()
	c.ring = px
	c.set_state(kind, name, done, left, col)
	c.tooltip_text = tip
	c.mouse_filter = Control.MOUSE_FILTER_STOP if tip != "" else Control.MOUSE_FILTER_IGNORE
	return c


func set_state(kind: String, name: String, done: float, left: String, col := AMBER) -> void:
	if kind != icon_kind or _tex == null:
		icon_kind = kind
		_tex = UiIcons.tex(kind, int(ring * 0.62), UiTheme.cat(kind)) if kind != "" else null
	frac = clampf(done, 0.0, 1.0)
	title = name
	left_text = left
	tone = col
	_font = UiTheme.regular if UiTheme.regular != null else ThemeDB.fallback_font
	_bold = UiTheme.bold if UiTheme.bold != null else _font
	var w := ring + 6.0
	if title != "":
		w += _font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, FS).x + 8.0
	if left_text != "":
		w += _bold.get_string_size(left_text, HORIZONTAL_ALIGNMENT_LEFT, -1, FS).x + 4.0
	custom_minimum_size = Vector2(w, ring + 4.0)
	queue_redraw()


func _draw() -> void:
	var r := ring * 0.5
	var c := Vector2(r + 1.0, size.y * 0.5)
	draw_circle(c, r, Color(0.07, 0.06, 0.05, 0.85))
	draw_arc(c, r - 2.0, 0.0, TAU, 28, TRACK, 3.0, true)
	if frac > 0.0:
		draw_arc(c, r - 2.0, -PI * 0.5, -PI * 0.5 + TAU * frac, maxi(4, int(28 * frac)), tone, 3.0, true)
	if _tex != null:
		var ts := _tex.get_size()
		draw_texture(_tex, c - ts * 0.5)
	var x := ring + 8.0
	var base := size.y * 0.5 + FS * 0.36
	if title != "":
		draw_string(_font, Vector2(x, base), title, HORIZONTAL_ALIGNMENT_LEFT, -1, FS, UiTheme.IVORY)
		x += _font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, FS).x + 8.0
	if left_text != "":
		draw_string(_bold, Vector2(x, base), left_text, HORIZONTAL_ALIGNMENT_LEFT, -1, FS, tone)


# ------------------------------------------------------------------ figures

## Days (real time) or turns until a province's building or settling is done,
## and how far along it is: {"frac", "left", "text"}.
static func build_state(sim: Simulation, pid: int) -> Dictionary:
	var item := sim.build_item[pid]
	if item == -1:
		return {}
	var total := 1
	if item == -2:
		total = 6 if sim.realtime else 2
	else:
		total = sim.economy.build_time(sim.rules.buildings[item])
	var steps := sim.build_left[pid]
	if not sim.realtime:
		var f := 1.0 - float(steps) / float(maxi(total, 1))
		return {"frac": f, "left": steps, "text": "%d턴" % steps}
	# construction moves on the first day of each month
	var to_month := Simulation.DAYS_PER_MONTH - (sim.day % Simulation.DAYS_PER_MONTH)
	var days := maxi(0, (steps - 1) * Simulation.DAYS_PER_MONTH + to_month)
	var all_days := maxi(1, total * Simulation.DAYS_PER_MONTH)
	return {"frac": 1.0 - float(days) / float(all_days), "left": days, "text": "%d일" % days}


## The same for a unit in training (queued ones wait for the one ahead).
static func train_state(sim: Simulation, r: Dictionary) -> Dictionary:
	var weeks := sim.campaign.weeks_until(r)
	var own := int(r["left"])
	var first := weeks == own
	if not sim.realtime:
		return {"frac": 0.5 if first else 0.0, "left": weeks, "text": "%d턴" % weeks}
	var total := sim.campaign.train_weeks(int(r["t"]))
	var to_week := 7 - (sim.day % 7)
	var days := maxi(0, (weeks - 1) * 7 + to_week)
	var own_days := maxi(0, (own - 1) * 7 + to_week)
	var f := (1.0 - float(own_days) / float(maxi(1, total * 7))) if first else 0.0
	return {"frac": f, "left": days, "text": "%d일" % days, "waiting": not first}


## A town under siege (real time): how far the walls have given way, and about
## how many days they hold if the siege goes on as now.
static func siege_state(sim: Simulation, pid: int) -> Dictionary:
	var need := maxf(float(sim.military.siege_need(pid)), 1.0)
	var prog := float(sim.campaign.siege_prog.get(pid, 0.0))
	var days := maxi(0, int(ceil((need - prog) * Campaign.SIEGE_WEEKS_PER_LEVEL * 7.0)))
	return {"frac": clampf(prog / need, 0.0, 1.0), "left": days, "text": "약 %d일" % days}
