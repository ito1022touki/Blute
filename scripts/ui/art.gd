class_name Art
extends RefCounted
## Painted art made by tools/import_art.py from the sheets in
## assets/art/ART_PROMPTS.md. Every lookup returns null when the picture is not
## there yet, and the caller keeps its code-drawn version, so the game works
## with any part of the art set.

const ROOT := "res://assets/art/"
const ICON_SIZES := [32, 64, 128]

## UiIcons kinds whose painted icon has another name in the sheets
const ICON_ALIAS := {
	"research": "research", "horse": "light_cav", "fort": "fortification", "revolution": "revolt",
	"diplomacy": "envoy", "assault": "ram", "siege": "catapult", "tech": "tech_science",
	"helmet": "general", "army": "march", "division": "army_trained", "walls": "walls",
	"harbor": "harbor", "seal": "tech_statecraft", "crown": "legitimacy",
	"laurel": "prestige", "scales": "stability", "wagon": "wagon", "supply": "supply",
}

## nation culture -> the culture suffix of faces_* and towns_* sheets
const CULTURE := {
	"mediterranean": "med", "middle_east": "mideast", "european_tribal": "north", "steppe": "steppe",
	"south_asia": "south", "east_asia": "east", "african": "africa", "american": "americas",
}
## towns sheets exist for fewer cultures; the nearest look stands in
const TOWN_CULTURE := {
	"med": "med", "mideast": "med", "africa": "med", "north": "north", "steppe": "steppe",
	"south": "south", "east": "east", "americas": "south",
}

static var _cache := {}


static func _load(path: String) -> Texture2D:
	if _cache.has(path):
		return _cache[path]
	var t: Texture2D = null
	if ResourceLoader.exists(path):
		t = load(path) as Texture2D
	_cache[path] = t
	return t


## The painted icon for a UiIcons kind, at the smallest stored size that is at
## least `px`, or null.
static func icon(kind: String, px: int) -> Texture2D:
	if px < 14:
		return null       # a painted medallion turns to mush below this
	var name: String = ICON_ALIAS.get(kind, kind)
	for s in ICON_SIZES:
		if s >= px or s == ICON_SIZES[-1]:
			var t := _load("%sicons/%s_%d.png" % [ROOT, name, s])
			if t != null:
				return _sized(t, px, "%s|%d" % [name, s])
	return null


## The painted icon keeps its finer pixels for a scaled-up screen, but tells
## buttons and boxes it is px across: a 64-pixel sheet cell asked for at 16
## must not make its button four times as large.
static func _sized(t: Texture2D, px: int, tag: String) -> Texture2D:
	if t.get_width() == px and t.get_height() == px:
		return t
	var key := "sized|%s|%d" % [tag, px]
	if _cache.has(key):
		return _cache[key]
	var img := t.get_image()
	if img == null:
		return t
	var it := ImageTexture.create_from_image(img)
	it.set_size_override(Vector2i(px, px))
	_cache[key] = it
	return it


static func ui(part: String) -> Texture2D:
	return _load("%sui/%s.png" % [ROOT, part])


## A painted ruler for a nation culture, cropped to the code portrait's 94:110
## frame, or null.
static func face(culture: String, age: int, px_w: int) -> Texture2D:
	var c: String = CULTURE.get(culture, "")
	if c == "":
		return null
	var slot := "king_old" if age >= 52 else "king_young"
	var size := 128 if px_w <= 110 else 256
	var key := "face|%s|%s|%d" % [c, slot, size]
	if _cache.has(key):
		return _cache[key]
	var src := _load("%sfaces/%s/%s_%d.png" % [ROOT, c, slot, size])
	var t: Texture2D = null
	if src != null:
		var at := AtlasTexture.new()
		at.atlas = src
		var w := size * 94.0 / 110.0
		at.region = Rect2((size - w) * 0.5, 0, w, size)
		t = at
	_cache[key] = t
	return t


## A painted town model, tier 0 hamlet .. 3 great city, or null.
static func town(culture: String, tier: int, px: float) -> Texture2D:
	var c: String = TOWN_CULTURE.get(culture, "")
	if c == "":
		return null
	var s := 64 if px <= 40.0 else (128 if px <= 96.0 else 256)
	return _load("%stowns/%s/%s_%d.png" % [ROOT, c, ["hamlet", "village", "town", "city"][clampi(tier, 0, 3)], s])


static func fx(part: String, px: float) -> Texture2D:
	return _load("%sfx/%s_%d.png" % [ROOT, part, 64 if px <= 48.0 else 128])


static func terrain(kind: String) -> Texture2D:
	return _load("%sterrain/%s.png" % [ROOT, kind])


## A nine-slice box from a painted frame, keeping the caller's content margins
## so layouts do not move when the art arrives.
static func box(part: String, content: Vector4, border := 0.2) -> StyleBoxTexture:
	var t := ui(part)
	if t == null:
		return null
	var sb := StyleBoxTexture.new()
	sb.texture = t
	var m := minf(t.get_width(), t.get_height()) * border
	sb.texture_margin_left = m
	sb.texture_margin_right = m
	sb.texture_margin_top = m
	sb.texture_margin_bottom = m
	sb.content_margin_left = content.x
	sb.content_margin_top = content.y
	sb.content_margin_right = content.z
	sb.content_margin_bottom = content.w
	return sb
