class_name EventArt
extends RefCounted
## Ink silhouettes laid over the painted sky of an event scroll, one scene per kind of
## happening, so a famine looks like a famine and a wedding like a wedding.
## Built from a few figures (people, soldiers, riders, columns, houses, trees) placed
## by a seeded hand, so the same event always draws the same way and no two scenes
## of a kind are quite alike. Everything is drawn here: no outside pictures.

const W := 520
const H := 210
const GROUND := 168.0

## event id -> scene
const SCENE := {
	"famine": "drought", "bumper": "harvest", "plague": "plague", "sage": "scholar", "philosophers": "scholar",
	"border_clash": "army", "merchants": "market", "census": "market", "barbarians": "riders",
	"omen": "comet", "prophecy": "temple", "succession": "court", "senate_feud": "senate",
	"chieftains": "camp", "generals_feud": "camp", "war_weariness": "army_tired", "victory_parade": "triumph",
	"rome_crisis": "senate", "han_xiongnu": "riders", "gjs_wiman": "court", "parthia_rise": "riders",
	"foreign_agitators": "crowd", "officer_plot": "camp", "new_ruler": "court", "ruler_ill": "sickbed",
	"heir_quarrel": "court", "assassins": "night", "games": "arena", "caravan": "caravan", "flood": "flood",
	"pirates": "ship", "slave_revolt": "crowd", "earthquake": "ruins", "envoys": "procession",
	"royal_wedding": "procession", "aqueduct_plan": "aqueduct",
	"silver_mine": "market", "bandits": "camp", "temple_treasure": "temple", "horse_traders": "riders",
	"poet": "crowd", "deserters": "army_tired", "spy_caught": "night", "locusts": "drought",
	"roads": "army", "colonists": "ship", "grove_rite": "temple", "late_monsoon": "drought",
	"burn_books": "scholar", "veterans": "crowd", "eclipse": "comet", "harbor_fire": "ship",
}

static var _cache := {}


## A real painting for a scene, when one has been added: a file named after the
## scene (drought.png, court.jpg ...) in assets/art/events. It replaces the ink
## silhouette, cropped to the scroll's 520 x 210 frame. None ship yet.
const PAINT_DIR := "res://assets/art/events/"
static var _paint_cache := {}


static func painting(scene: String) -> Texture2D:
	if _paint_cache.has(scene):
		return _paint_cache[scene]
	var t: Texture2D = null
	for ext in ["png", "jpg", "webp"]:
		var path := "%s%s.%s" % [PAINT_DIR, scene, ext]
		if ResourceLoader.exists(path):
			t = load(path) as Texture2D
			break
	_paint_cache[scene] = t
	return t


static func scene_for(event_id: String) -> String:
	return SCENE.get(event_id, "city")


static func tex(scene: String, seed: int) -> Texture2D:
	var key := "%s|%d" % [scene, seed]
	if _cache.has(key):
		return _cache[key]
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var body := _scene(scene, rng)
	var svg := "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"%d\" height=\"%d\" viewBox=\"0 0 %d %d\">%s</svg>" % [W * 2, H * 2, W, H, body]
	var img := Image.new()
	var t: Texture2D = null
	# drawn at the size it is shown and then worked over like the portraits,
	# so the ink scene reads as a painted sketch rather than clip art
	if img.load_svg_from_string(svg, 0.5) == OK:
		t = ImageTexture.create_from_image(UiFrames._paint(img, seed))
	_cache[key] = t
	return t


# ------------------------------------------------------------------ ink

const INK := "#24150b"


static func _g(op: float, inner: String) -> String:
	return "<g fill=\"%s\" stroke=\"%s\" opacity=\"%.2f\">%s</g>" % [INK, INK, op, inner]


## Rolling land: a far ridge and the near ground the figures stand on.
static func _land(rng: RandomNumberGenerator, far := true) -> String:
	var s := ""
	if far:
		var d := "M0 %d" % int(GROUND - 30)
		var x := 0.0
		while x < W:
			x += rng.randf_range(40, 90)
			d += " Q%d %d %d %d" % [int(x - 25), int(GROUND - 30 - rng.randf_range(4, 26)), int(x), int(GROUND - 26 - rng.randf_range(0, 10))]
		d += " L%d %d L0 %d Z" % [W, H, H]
		s += _g(0.22, "<path d=\"%s\" stroke=\"none\"/>" % d)
	var g := "M0 %d" % int(GROUND)
	var x2 := 0.0
	while x2 < W:
		x2 += rng.randf_range(60, 120)
		g += " Q%d %d %d %d" % [int(x2 - 30), int(GROUND - rng.randf_range(0, 8)), int(x2), int(GROUND + rng.randf_range(-2, 4))]
	g += " L%d %d L0 %d Z" % [W, H, H]
	s += _g(0.92, "<path d=\"%s\" stroke=\"none\"/>" % g)
	return s


## A standing person: head, robe; `pose` 0 plain, 1 arm raised, 2 carrying, 3 bowed.
static func _person(x: float, y: float, h: float, pose := 0, robe_w := 1.0) -> String:
	var r := h * 0.09
	var s := "<circle cx=\"%.1f\" cy=\"%.1f\" r=\"%.1f\" stroke=\"none\"/>" % [x, y - h + r, r]
	var top := y - h + r * 2.1
	var w := h * 0.16 * robe_w
	if pose == 3:
		s = "<circle cx=\"%.1f\" cy=\"%.1f\" r=\"%.1f\" stroke=\"none\"/>" % [x + h * 0.12, y - h * 0.8 + r, r]
		top = y - h * 0.8 + r * 2.0
	s += "<path d=\"M%.1f %.1f L%.1f %.1f L%.1f %.1f L%.1f %.1f Z\" stroke=\"none\"/>" % [x - w * 0.55, top, x + w * 0.55, top, x + w, y, x - w, y]
	match pose:
		1:
			s += "<path d=\"M%.1f %.1f L%.1f %.1f\" stroke-width=\"%.1f\" stroke-linecap=\"round\" fill=\"none\"/>" % [x + w * 0.4, top + h * 0.05, x + w * 1.6, top - h * 0.25, h * 0.06]
		2:
			s += "<rect x=\"%.1f\" y=\"%.1f\" width=\"%.1f\" height=\"%.1f\" stroke=\"none\"/>" % [x - w * 0.9, top - h * 0.22, w * 1.8, h * 0.2]
	return s


## A soldier with spear and round shield.
static func _soldier(x: float, y: float, h: float, lean := 0.0) -> String:
	var s := _person(x, y, h, 0, 0.9)
	s += "<path d=\"M%.1f %.1f L%.1f %.1f\" stroke-width=\"%.1f\" fill=\"none\"/>" % [x + h * 0.2, y, x + h * 0.2 + lean, y - h * 1.45, h * 0.035]
	s += "<path d=\"M%.1f %.1f l%.1f %.1f l%.1f %.1f z\" stroke=\"none\"/>" % [x + h * 0.2 + lean - h * 0.04, y - h * 1.4, h * 0.04, -h * 0.14, h * 0.04, h * 0.14]
	s += "<circle cx=\"%.1f\" cy=\"%.1f\" r=\"%.1f\" stroke=\"none\"/>" % [x - h * 0.08, y - h * 0.45, h * 0.2]
	return s


## A rider: horse body, legs, rider with spear or bow.
static func _rider(x: float, y: float, h: float, facing := 1.0, gallop := 0.0) -> String:
	var f := facing
	var bx := x
	var by := y - h * 0.55
	var s := "<ellipse cx=\"%.1f\" cy=\"%.1f\" rx=\"%.1f\" ry=\"%.1f\" stroke=\"none\"/>" % [bx, by, h * 0.42, h * 0.16]
	# neck and head
	s += "<path d=\"M%.1f %.1f L%.1f %.1f L%.1f %.1f L%.1f %.1f Z\" stroke=\"none\"/>" % [bx + f * h * 0.25, by - h * 0.08, bx + f * h * 0.5, by - h * 0.42, bx + f * h * 0.62, by - h * 0.34, bx + f * h * 0.38, by + h * 0.02]
	# legs
	var lw := h * 0.06
	var spread := h * (0.12 + gallop * 0.18)
	for lx in [bx - f * h * 0.3, bx + f * h * 0.28]:
		s += "<path d=\"M%.1f %.1f L%.1f %.1f M%.1f %.1f L%.1f %.1f\" stroke-width=\"%.1f\" fill=\"none\" stroke-linecap=\"round\"/>" % [
			lx, by, lx - spread, y, lx, by, lx + spread, y, lw]
	# tail
	s += "<path d=\"M%.1f %.1f q%.1f %.1f %.1f %.1f\" stroke-width=\"%.1f\" fill=\"none\" stroke-linecap=\"round\"/>" % [bx - f * h * 0.4, by - h * 0.05, -f * h * 0.15, h * 0.05, -f * h * 0.12, h * 0.35, h * 0.05]
	# rider
	s += _person(bx - f * h * 0.02, by - h * 0.05, h * 0.62, 0, 0.8)
	s += "<path d=\"M%.1f %.1f L%.1f %.1f\" stroke-width=\"%.1f\" fill=\"none\"/>" % [bx - f * h * 0.3, by + h * 0.1, bx + f * h * 0.55, by - h * 0.75, h * 0.03]
	return s


static func _column(x: float, y: float, h: float, w: float) -> String:
	return "<rect x=\"%.1f\" y=\"%.1f\" width=\"%.1f\" height=\"%.1f\" stroke=\"none\"/><rect x=\"%.1f\" y=\"%.1f\" width=\"%.1f\" height=\"%.1f\" stroke=\"none\"/><rect x=\"%.1f\" y=\"%.1f\" width=\"%.1f\" height=\"%.1f\" stroke=\"none\"/>" % [
		x - w * 0.5, y - h, w, h, x - w * 0.8, y - h, w * 1.6, h * 0.05, x - w * 0.8, y - h * 0.05, w * 1.6, h * 0.05]


static func _temple(x: float, y: float, w: float, cols := 6) -> String:
	var h := w * 0.42
	var s := "<rect x=\"%.1f\" y=\"%.1f\" width=\"%.1f\" height=\"%.1f\" stroke=\"none\"/>" % [x - w * 0.55, y - h * 0.12, w * 1.1, h * 0.12]
	for i in cols:
		var cx := x - w * 0.45 + w * 0.9 * float(i) / float(cols - 1)
		s += "<rect x=\"%.1f\" y=\"%.1f\" width=\"%.1f\" height=\"%.1f\" stroke=\"none\"/>" % [cx - w * 0.025, y - h * 0.82, w * 0.05, h * 0.7]
	s += "<rect x=\"%.1f\" y=\"%.1f\" width=\"%.1f\" height=\"%.1f\" stroke=\"none\"/>" % [x - w * 0.52, y - h * 0.94, w * 1.04, h * 0.12]
	s += "<path d=\"M%.1f %.1f L%.1f %.1f L%.1f %.1f Z\" stroke=\"none\"/>" % [x - w * 0.55, y - h * 0.94, x, y - h * 1.3, x + w * 0.55, y - h * 0.94]
	return s


static func _house(x: float, y: float, w: float, h: float, roof := 0) -> String:
	var s := "<rect x=\"%.1f\" y=\"%.1f\" width=\"%.1f\" height=\"%.1f\" stroke=\"none\"/>" % [x, y - h, w, h]
	if roof == 0:
		s += "<path d=\"M%.1f %.1f L%.1f %.1f L%.1f %.1f Z\" stroke=\"none\"/>" % [x - 3, y - h, x + w * 0.5, y - h - w * 0.35, x + w + 3, y - h]
	elif roof == 1:
		# eastern curved roof
		s += "<path d=\"M%.1f %.1f Q%.1f %.1f %.1f %.1f Q%.1f %.1f %.1f %.1f Z\" stroke=\"none\"/>" % [x - 8, y - h + 2, x + w * 0.2, y - h - 4, x + w * 0.5, y - h - w * 0.3, x + w * 0.8, y - h - 4, x + w + 8, y - h + 2]
	return s


static func _tree(x: float, y: float, h: float, dead := false) -> String:
	var s := "<path d=\"M%.1f %.1f L%.1f %.1f\" stroke-width=\"%.1f\" fill=\"none\"/>" % [x, y, x, y - h * 0.6, h * 0.08]
	if dead:
		s += "<path d=\"M%.1f %.1f l%.1f %.1f M%.1f %.1f l%.1f %.1f M%.1f %.1f l%.1f %.1f\" stroke-width=\"%.1f\" fill=\"none\" stroke-linecap=\"round\"/>" % [
			x, y - h * 0.5, -h * 0.3, -h * 0.35, x, y - h * 0.45, h * 0.32, -h * 0.4, x, y - h * 0.6, h * 0.05, -h * 0.4, h * 0.04]
	else:
		s += "<ellipse cx=\"%.1f\" cy=\"%.1f\" rx=\"%.1f\" ry=\"%.1f\" stroke=\"none\"/>" % [x, y - h * 0.72, h * 0.32, h * 0.3]
	return s


static func _crow(x: float, y: float, s: float) -> String:
	return "<path d=\"M%.1f %.1f q%.1f %.1f %.1f %.1f q%.1f %.1f %.1f %.1f\" stroke-width=\"1.6\" fill=\"none\"/>" % [x - s, y, s * 0.5, -s * 0.6, s, 0, s * 0.5, -s * 0.6, s, 0]


static func _banner(x: float, y: float, h: float) -> String:
	return "<path d=\"M%.1f %.1f L%.1f %.1f\" stroke-width=\"2.2\" fill=\"none\"/><path d=\"M%.1f %.1f h%.1f l%.1f %.1f l%.1f %.1f h%.1f z\" stroke=\"none\"/>" % [
		x, y, x, y - h, x, y - h, h * 0.32, -h * 0.08, h * 0.12, h * 0.08, h * 0.12, -h * 0.32]


static func _waves(y: float, op: float, rng: RandomNumberGenerator) -> String:
	var d := "M0 %.1f" % y
	var x := 0.0
	while x < W:
		var step := rng.randf_range(18, 30)
		d += " q%.1f %.1f %.1f 0" % [step * 0.5, -rng.randf_range(4, 9), step]
		x += step
	d += " L%d %d L0 %d Z" % [W, H, H]
	return _g(op, "<path d=\"%s\" stroke=\"none\"/>" % d)


# ------------------------------------------------------------------ scenes

static func _scene(scene: String, rng: RandomNumberGenerator) -> String:
	var s := ""
	match scene:
		"drought":
			s += _g(0.5, "<circle cx=\"%d\" cy=\"52\" r=\"26\" stroke=\"none\"/>" % int(rng.randf_range(300, 440)))
			s += _land(rng)
			var cracks := ""
			for i in 9:
				var cx := rng.randf_range(20, 500)
				cracks += "<path d=\"M%.1f %.1f l%.1f %.1f l%.1f %.1f\" stroke-width=\"1.2\" fill=\"none\" stroke=\"#c9a878\"/>" % [cx, GROUND + 12 + rng.randf_range(0, 25), rng.randf_range(-14, 14), 6, rng.randf_range(-10, 10), 7]
			s += "<g opacity=\".45\">%s</g>" % cracks
			s += _g(0.95, _tree(120, GROUND + 2, 70, true) + _person(330, GROUND + 6, 44, 3) + _person(355, GROUND + 6, 30, 0))
			s += _g(0.8, _crow(150, 60, 7) + _crow(175, 50, 6) + _crow(200, 66, 5))
		"harvest":
			s += _g(0.35, "<circle cx=\"110\" cy=\"50\" r=\"24\" stroke=\"none\"/>")
			s += _land(rng)
			var wheat := ""
			for i in 14:
				var x := 30.0 + i * 34.0 + rng.randf_range(-6, 6)
				wheat += "<path d=\"M%.1f %.1f l-6 -26 M%.1f %.1f l0 -30 M%.1f %.1f l6 -26\" stroke-width=\"2\" fill=\"none\"/>" % [x, GROUND + 4, x, GROUND + 4, x, GROUND + 4]
				wheat += "<ellipse cx=\"%.1f\" cy=\"%.1f\" rx=\"4\" ry=\"8\" stroke=\"none\"/>" % [x, GROUND - 28]
			s += _g(0.9, wheat + _person(250, GROUND + 4, 46, 2) + _person(290, GROUND + 4, 42, 1))
		"plague":
			s += _land(rng, false)
			var town := ""
			var x := 10.0
			while x < W:
				var w := rng.randf_range(38, 70)
				town += _house(x, GROUND, w, rng.randf_range(34, 60))
				x += w + rng.randf_range(4, 14)
			s += _g(0.7, town)
			s += _g(0.95, "<rect x=\"230\" y=\"%.1f\" width=\"46\" height=\"14\" stroke=\"none\"/><circle cx=\"240\" cy=\"%.1f\" r=\"9\" stroke=\"none\" fill=\"none\" stroke-width=\"3\"/><circle cx=\"268\" cy=\"%.1f\" r=\"9\" fill=\"none\" stroke-width=\"3\"/>" % [GROUND - 6, GROUND + 8, GROUND + 8])
			s += _g(0.95, _person(300, GROUND + 6, 40, 3))
			s += _g(0.75, _crow(100, 40, 7) + _crow(380, 52, 6) + _crow(410, 38, 5) + _crow(140, 58, 5))
			s += "<rect width=\"%d\" height=\"%d\" fill=\"#d8cbb0\" opacity=\".18\"/>" % [W, H]
		"scholar", "senate":
			s += _land(rng, false)
			var cols := ""
			for i in 7:
				cols += _column(40.0 + i * 74.0, GROUND, 120, 16)
			s += _g(0.55, cols + "<rect x=\"20\" y=\"%.1f\" width=\"480\" height=\"10\" stroke=\"none\"/>" % (GROUND - 128))
			if scene == "scholar":
				s += _g(0.95, _person(240, GROUND + 4, 56, 1, 1.2) + _person(300, GROUND + 4, 40, 3) + _person(330, GROUND + 4, 42, 0) + _person(190, GROUND + 4, 38, 2))
				s += _g(0.5, "<path d=\"M420 40 l3 8 l8 0 l-6 5 l2 8 l-7 -5 l-7 5 l2 -8 l-6 -5 l8 0 z\" stroke=\"none\"/>")
			else:
				for i in 8:
					s += _g(0.95, _person(110.0 + i * 42.0 + rng.randf_range(-6, 6), GROUND + 4, rng.randf_range(38, 48), 1 if i % 3 == 0 else 0, 1.2))
		"army", "army_tired", "triumph":
			s += _land(rng)
			var far := ""
			for i in 22:
				far += _soldier(10.0 + i * 24.0, GROUND - 18, 24, rng.randf_range(-2, 2))
			s += _g(0.4, far)
			var near := ""
			for i in 9:
				var lean := rng.randf_range(-3, 3) if scene != "army_tired" else rng.randf_range(-24, -10)
				near += _soldier(30.0 + i * 56.0 + rng.randf_range(-8, 8), GROUND + 8, rng.randf_range(44, 52), lean)
			s += _g(0.95, near)
			if scene != "army_tired":
				s += _g(0.9, _banner(120, GROUND - 40, 70) + _banner(380, GROUND - 40, 70))
			if scene == "triumph":
				# a triumphal arch behind the ranks: piers, one round opening, an attic on top
				s = _g(0.55, "<path d=\"M200 %.1f v-112 h120 v112 h-38 v-52 a22 22 0 0 0 -44 0 v52 z\" stroke=\"none\"/><rect x=\"194\" y=\"%.1f\" width=\"132\" height=\"8\" stroke=\"none\"/><rect x=\"206\" y=\"%.1f\" width=\"108\" height=\"22\" stroke=\"none\"/><path d=\"M236 %.1f l24 -16 l24 16 z\" stroke=\"none\"/>" % [GROUND - 14, GROUND - 130, GROUND - 152, GROUND - 152]) + s
		"riders":
			s += _land(rng)
			var r := ""
			for i in 7:
				r += _rider(60.0 + i * 64.0 + rng.randf_range(-10, 10), GROUND + 4 - rng.randf_range(0, 10), rng.randf_range(50, 64), -1.0, rng.randf())
			s += _g(0.95, r)
			s += _g(0.3, "<path d=\"M0 %.1f q260 -30 520 0 l0 30 l-520 0 z\" stroke=\"none\"/>" % (GROUND - 10))
		"comet", "temple":
			s += _g(0.55, "<path d=\"M380 30 L250 90\" stroke-width=\"5\" stroke-linecap=\"round\" fill=\"none\" opacity=\".45\"/><circle cx=\"382\" cy=\"29\" r=\"7\" stroke=\"none\"/>") if scene == "comet" else ""
			s += _land(rng)
			s += _g(0.9, _temple(260, GROUND - 6, 190))
			s += _g(0.95, _person(120, GROUND + 6, 42, 1) + _person(150, GROUND + 6, 38, 3) + _person(390, GROUND + 6, 40, 3) + _person(420, GROUND + 6, 44, 0))
		"court", "sickbed":
			s += _land(rng, false)
			var cl := ""
			for i in 6:
				cl += _column(30.0 + i * 92.0, GROUND, 140, 18)
			s += _g(0.45, cl)
			if scene == "court":
				# a throne on steps, a figure seated, courtiers bowing
				s += _g(0.95, "<rect x=\"220\" y=\"%.1f\" width=\"80\" height=\"10\" stroke=\"none\"/><rect x=\"230\" y=\"%.1f\" width=\"60\" height=\"10\" stroke=\"none\"/>" % [GROUND - 10, GROUND - 20])
				s += _g(0.95, "<path d=\"M240 %.1f v-58 h40 v58 z\" stroke=\"none\"/>" % (GROUND - 20))
				s += "<g fill=\"#c9a24a\" opacity=\".9\"><path d=\"M250 %.1f l4 -9 l6 6 l6 -6 l4 9 z\" stroke=\"none\"/></g>" % (GROUND - 82)
				s += _g(1.0, "<circle cx=\"260\" cy=\"%.1f\" r=\"7\" stroke=\"none\"/>" % (GROUND - 68))
				for i in 3:
					s += _g(0.95, _person(120.0 + i * 30.0, GROUND + 4, 40, 3) + _person(340.0 + i * 34.0, GROUND + 4, 40, 3))
			else:
				s += _g(0.95, "<rect x=\"170\" y=\"%.1f\" width=\"180\" height=\"16\" stroke=\"none\"/><rect x=\"176\" y=\"%.1f\" width=\"8\" height=\"16\" stroke=\"none\"/><rect x=\"336\" y=\"%.1f\" width=\"8\" height=\"16\" stroke=\"none\"/><ellipse cx=\"200\" cy=\"%.1f\" rx=\"16\" ry=\"8\" stroke=\"none\"/><path d=\"M205 %.1f q70 -14 140 0 z\" stroke=\"none\"/>" % [GROUND - 34, GROUND - 18, GROUND - 18, GROUND - 40, GROUND - 34])
				s += _g(0.95, _person(390, GROUND + 4, 46, 3) + _person(130, GROUND + 4, 44, 0))
				s += _g(0.4, "<path d=\"M440 %.1f v-30 M436 %.1f h8\" stroke-width=\"3\" fill=\"none\"/><ellipse cx=\"440\" cy=\"%.1f\" rx=\"5\" ry=\"8\" stroke=\"none\"/>" % [GROUND - 10, GROUND - 38, GROUND - 48])
		"night":
			s += "<rect width=\"%d\" height=\"%d\" fill=\"#0b0a16\" opacity=\".55\"/>" % [W, H]
			s += "<circle cx=\"420\" cy=\"46\" r=\"18\" fill=\"#efe3c0\" opacity=\".85\"/><circle cx=\"428\" cy=\"40\" r=\"16\" fill=\"#1a1424\" opacity=\".9\"/>"
			s += _land(rng, false)
			var town := ""
			var x := 0.0
			while x < W:
				var w := rng.randf_range(40, 80)
				town += _house(x, GROUND, w, rng.randf_range(40, 70))
				x += w + rng.randf_range(2, 10)
			s += _g(0.85, town)
			s += _g(1.0, _person(200, GROUND + 6, 50, 1) + _person(250, GROUND + 6, 46, 0) + _person(320, GROUND + 6, 52, 0, 1.3))
			s += "<path d=\"M213 %.1f l14 -18\" stroke=\"#d9d4c4\" stroke-width=\"2\" opacity=\".8\"/>" % (GROUND - 40)
		"market":
			s += _land(rng, false)
			var stalls := ""
			for i in 4:
				var x := 30.0 + i * 128.0
				stalls += "<path d=\"M%.1f %.1f h96 l-10 -18 h-76 z\" stroke=\"none\"/><rect x=\"%.1f\" y=\"%.1f\" width=\"4\" height=\"40\" stroke=\"none\"/><rect x=\"%.1f\" y=\"%.1f\" width=\"4\" height=\"40\" stroke=\"none\"/><rect x=\"%.1f\" y=\"%.1f\" width=\"84\" height=\"10\" stroke=\"none\"/>" % [x, GROUND - 52, x + 4, GROUND - 52, x + 88, GROUND - 52, x + 6, GROUND - 22]
				for k in 3:
					stalls += "<ellipse cx=\"%.1f\" cy=\"%.1f\" rx=\"6\" ry=\"9\" stroke=\"none\"/>" % [x + 20 + k * 22, GROUND - 32]
			s += _g(0.6, stalls)
			for i in 9:
				s += _g(0.95, _person(20.0 + i * 58.0 + rng.randf_range(-12, 12), GROUND + 6, rng.randf_range(36, 48), [0, 2, 1, 0][i % 4]))
		"caravan":
			s += _g(0.35, "<circle cx=\"420\" cy=\"58\" r=\"28\" stroke=\"none\"/>")
			s += _g(0.3, "<path d=\"M0 150 q120 -40 260 -10 q140 30 260 -20 l0 80 l-520 0 z\" stroke=\"none\"/>")
			s += _g(0.92, "<path d=\"M0 172 q140 -22 300 -4 q120 12 220 -6 l0 50 l-520 0 z\" stroke=\"none\"/>")
			var cam := ""
			for i in 5:
				var x := 70.0 + i * 82.0
				var y := 170.0 - float(i) * 1.5
				cam += "<ellipse cx=\"%.1f\" cy=\"%.1f\" rx=\"24\" ry=\"10\" stroke=\"none\"/><ellipse cx=\"%.1f\" cy=\"%.1f\" rx=\"10\" ry=\"10\" stroke=\"none\"/>" % [x, y - 30, x - 4, y - 38]
				cam += "<path d=\"M%.1f %.1f q12 -6 14 -26 l8 2 q-2 18 -12 30 z\" stroke=\"none\"/>" % [x + 18, y - 30]
				cam += "<path d=\"M%.1f %.1f v28 M%.1f %.1f v28 M%.1f %.1f v28 M%.1f %.1f v28\" stroke-width=\"3.5\" fill=\"none\"/>" % [x - 16, y - 28, x - 8, y - 28, x + 8, y - 28, x + 16, y - 28]
				cam += "<rect x=\"%.1f\" y=\"%.1f\" width=\"20\" height=\"10\" stroke=\"none\"/>" % [x - 14, y - 50]
			s += _g(0.95, cam + _person(30, 172, 42, 1))
		"ship":
			s += _waves(150, 0.3, rng)
			s += _g(0.95, "<path d=\"M140 140 h220 q-20 26 -60 30 h-110 q-36 -6 -50 -30 z\" stroke=\"none\"/><path d=\"M250 140 v-104\" stroke-width=\"4\" fill=\"none\"/><path d=\"M205 46 h90 q8 36 0 74 h-90 q-8 -38 0 -74 z\" stroke=\"none\" opacity=\".85\"/><path d=\"M350 142 q24 -20 30 -40\" stroke-width=\"4\" fill=\"none\"/>")
			var oars := ""
			for i in 8:
				oars += "<path d=\"M%.1f 152 l-10 26\" stroke-width=\"2.5\" fill=\"none\"/>" % (170.0 + i * 22.0)
			s += _g(0.9, oars)
			s += _waves(168, 0.85, rng)
		"flood":
			s += _land(rng)
			var roofs := ""
			for i in 5:
				var x := 40.0 + i * 100.0 + rng.randf_range(-12, 12)
				roofs += "<path d=\"M%.1f %.1f l26 -22 l26 22 z\" stroke=\"none\"/>" % [x, GROUND - 4]
			s += _g(0.9, roofs + _tree(470, GROUND, 60) + _tree(20, GROUND, 50))
			s += _waves(GROUND - 8, 0.5, rng)
			s += _g(0.95, _person(250, GROUND - 14, 34, 1))
		"arena":
			s += _land(rng, false)
			s += _g(0.75, "<path d=\"M40 %.1f v-90 q220 -40 440 0 v90 z\" stroke=\"none\"/>" % GROUND)
			var arches := ""
			for row in 3:
				for i in 13:
					arches += "<path d=\"M%.1f %.1f v-14 a7 7 0 0 1 14 0 v14 z\" fill=\"#d8c497\" stroke=\"none\"/>" % [56.0 + i * 32.0, GROUND - 8 - row * 28]
			s += "<g opacity=\".35\">%s</g>" % arches
			s += _g(0.95, _person(180, GROUND + 8, 46, 1) + _person(240, GROUND + 8, 44, 0) + _person(300, GROUND + 8, 48, 1) + _person(350, GROUND + 8, 40, 0))
		"crowd":
			s += _land(rng, false)
			var town := ""
			var x := 0.0
			while x < W:
				var w := rng.randf_range(50, 90)
				town += _house(x, GROUND - 20, w, rng.randf_range(30, 60))
				x += w + rng.randf_range(10, 20)
			s += _g(0.45, town)
			var c := ""
			for i in 16:
				c += _person(14.0 + i * 32.0 + rng.randf_range(-8, 8), GROUND + 8, rng.randf_range(34, 50), 1 if rng.randf() < 0.45 else 0)
			s += _g(0.95, c)
			s += _g(0.9, _banner(140, GROUND - 30, 60) + _banner(390, GROUND - 30, 60))
		"ruins":
			s += _land(rng)
			s += _g(0.9, _column(140, GROUND, 110, 18) + _column(200, GROUND, 74, 18) + _column(380, GROUND, 96, 18))
			s += _g(0.9, "<path d=\"M250 %.1f l60 -6 l4 10 l-60 6 z\" stroke=\"none\"/><rect x=\"300\" y=\"%.1f\" width=\"30\" height=\"14\" stroke=\"none\" transform=\"rotate(18 315 %.1f)\"/>" % [GROUND - 6, GROUND - 16, GROUND - 9])
			s += "<path d=\"M140 %.1f l-6 20 l8 16 l-4 22\" stroke=\"#d8c497\" stroke-width=\"1.5\" fill=\"none\" opacity=\".7\"/>" % (GROUND - 104)
			s += _g(0.95, _person(450, GROUND + 6, 40, 3))
		"procession":
			s += _land(rng)
			s += _g(0.55, _house(380, GROUND - 6, 110, 64) + _house(420, GROUND - 70, 30, 30))
			var p := ""
			for i in 9:
				var x := 20.0 + i * 40.0
				p += _person(x, GROUND + 6, rng.randf_range(36, 46), 2 if i % 3 == 1 else 0)
			s += _g(0.95, p + _banner(60, GROUND - 40, 66) + _banner(260, GROUND - 40, 66))
			s += _g(0.95, "<rect x=\"140\" y=\"%.1f\" width=\"56\" height=\"26\" stroke=\"none\"/><path d=\"M136 %.1f h64 l-8 -12 h-48 z\" stroke=\"none\"/><path d=\"M140 %.1f h56\" stroke-width=\"5\"/>" % [GROUND - 46, GROUND - 46, GROUND - 14])
		"aqueduct":
			s += _land(rng)
			var arc := ""
			for i in 9:
				var x := 10.0 + i * 58.0
				arc += "<path d=\"M%.1f %.1f v-70 h58 v70 h-10 v-40 a19 19 0 0 0 -38 0 v40 z\" stroke=\"none\"/>" % [x, GROUND]
			s += _g(0.85, arc + "<rect x=\"0\" y=\"%.1f\" width=\"%d\" height=\"12\" stroke=\"none\"/>" % [GROUND - 82, W])
			s += _g(0.7, "<path d=\"M380 %.1f v-60 M410 %.1f v-60 M375 %.1f h40 M375 %.1f h40\" stroke-width=\"3\" fill=\"none\"/>" % [GROUND - 82, GROUND - 82, GROUND - 110, GROUND - 130])
			s += _g(0.95, _person(120, GROUND + 6, 40, 2) + _person(160, GROUND + 6, 42, 1))
		"camp":
			s += _land(rng)
			var tents := ""
			for i in 5:
				var x := 30.0 + i * 100.0 + rng.randf_range(-12, 12)
				tents += "<path d=\"M%.1f %.1f l34 -46 l34 46 z\" stroke=\"none\"/>" % [x, GROUND + 2]
			s += _g(0.6, tents)
			s += _g(0.95, "<path d=\"M250 %.1f l-10 -10 l10 -18 l10 18 z\" fill=\"#c97a3a\" stroke=\"none\" opacity=\".8\"/>" % (GROUND + 4))
			s += _g(0.95, _person(200, GROUND + 8, 46, 1) + _soldier(300, GROUND + 8, 48, 4) + _person(330, GROUND + 8, 42, 0) + _banner(120, GROUND - 30, 64))
		_:
			s += _land(rng)
			var town := ""
			var x := 20.0
			while x < W - 40:
				var w := rng.randf_range(30, 60)
				town += _house(x, GROUND, w, rng.randf_range(24, 54))
				x += w + rng.randf_range(4, 18)
			s += _g(0.85, town + _temple(260, GROUND - 40, 110, 5))
	return s
