class_name DisplayPrefs
extends RefCounted
## Full screen or a window, and how large the interface is drawn,
## remembered in user://settings.cfg.

const SETTINGS := "user://settings.cfg"


static func is_fullscreen() -> bool:
	var m := DisplayServer.window_get_mode()
	return m == DisplayServer.WINDOW_MODE_FULLSCREEN or m == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN


static func set_fullscreen(on: bool) -> void:
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if on else DisplayServer.WINDOW_MODE_MAXIMIZED)
	var c := ConfigFile.new()
	c.load(SETTINGS)
	c.set_value("display", "fullscreen", on)
	c.save(SETTINGS)


## 0 means "자동": worked out from the screen, see auto_scale().
const SCALES := [[0.0, "자동"], [0.8, "80%"], [0.9, "90%"], [1.0, "100%"], [1.1, "110%"], [1.25, "125%"], [1.5, "150%"]]
const SCALE_MIN := 0.8
const SCALE_MAX := 1.5


## The saved choice: 0 for automatic, else the scale itself.
static func ui_scale() -> float:
	var c := ConfigFile.new()
	if c.load(SETTINGS) != OK:
		return 0.0
	return float(c.get_value("display", "ui_scale", 0.0))


## The window already scales the interface with its height (the layout is
## drawn for 900 lines). Windows' own display scaling (125%, 150% on a laptop)
## says how large the player wants things on that screen, so the automatic
## choice is that scaling divided by what the height already gives, kept
## between 90% (smaller gets hard to read) and 150%.
static func auto_scale(tree: SceneTree = null) -> float:
	if tree == null:
		tree = Engine.get_main_loop() as SceneTree
	if DisplayServer.get_name() == "headless" or tree == null or tree.root == null:
		return 1.0
	var dpi := float(DisplayServer.screen_get_dpi(DisplayServer.window_get_current_screen()))
	var os_scale := clampf(dpi / 96.0, 1.0, 3.0) if dpi > 0.0 else 1.0
	var h := float(tree.root.size.y)
	if h < 100.0:
		return 1.0
	return clampf(snappedf(os_scale * 900.0 / h, 0.05), 0.9, SCALE_MAX)


static func effective_scale(tree: SceneTree = null) -> float:
	var s := ui_scale()
	return auto_scale(tree) if s <= 0.0 else clampf(s, SCALE_MIN, SCALE_MAX)


## Draws everything larger or smaller: on a small laptop screen the captions
## get hard to read at the default size, on a big one there is room to spare.
## 0 chooses the automatic size.
static func set_ui_scale(s: float, tree: SceneTree = null) -> void:
	if s > 0.0:
		s = clampf(s, SCALE_MIN, SCALE_MAX)
	if tree == null:
		tree = Engine.get_main_loop() as SceneTree
	var c := ConfigFile.new()
	c.load(SETTINGS)
	c.set_value("display", "ui_scale", s)
	c.save(SETTINGS)
	reapply(tree)


## Puts the chosen (or automatic) size on the window; called at start and
## whenever the window changes size, since the automatic size follows it.
static func reapply(tree: SceneTree = null) -> void:
	if tree == null:
		tree = Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return
	var f := effective_scale(tree)
	if absf(tree.root.content_scale_factor - f) > 0.001:
		tree.root.content_scale_factor = f


## At start: put the window back the way the player left it.
static func apply_saved() -> void:
	apply_fps_cap()
	var tree := Engine.get_main_loop() as SceneTree
	reapply(tree)
	if tree != null and tree.root != null and not tree.root.size_changed.is_connected(_on_resize):
		tree.root.size_changed.connect(_on_resize)
	var c := ConfigFile.new()
	if c.load(SETTINGS) != OK:
		return
	if bool(c.get_value("display", "fullscreen", false)) and DisplayServer.get_name() != "headless":
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)


static func _on_resize() -> void:
	if ui_scale() <= 0.0:
		reapply()


## How the computer's blows and marches play on the map: 0 in full, 1 quicker
## (the default), 2 not at all unless they strike the player. The player's own
## always play in full.
const BATTLE_FX := [[0, "모두 보기"], [1, "AI 빠르게"], [2, "AI 생략"]]
static var _battle_fx := -1


static func battle_fx() -> int:
	if _battle_fx < 0:
		var c := ConfigFile.new()
		c.load(SETTINGS)
		_battle_fx = clampi(int(c.get_value("display", "battle_fx", 1)), 0, 2)
	return _battle_fx


static func set_battle_fx(v: int) -> void:
	_battle_fx = clampi(v, 0, 2)
	var c := ConfigFile.new()
	c.load(SETTINGS)
	c.set_value("display", "battle_fx", _battle_fx)
	c.save(SETTINGS)


## Big moments (a war declared, a capital fallen, a wonder raised) take the
## screen for a few seconds: 1 on (the default), 0 off.
const MOMENTS := [[1, "켜기"], [0, "끄기"]]
## Close-up of a clash: 0 every fight of ours, 1 important ones (the default), 2 never.
const CLOSEUP := [[0, "항상"], [1, "중요할 때만"], [2, "끄기"]]
static var _ints := {}


static func get_int(key: String, def: int, lo: int, hi: int) -> int:
	if not _ints.has(key):
		var c := ConfigFile.new()
		c.load(SETTINGS)
		_ints[key] = clampi(int(c.get_value("display", key, def)), lo, hi)
	return int(_ints[key])


static func set_int(key: String, v: int) -> void:
	_ints[key] = v
	var c := ConfigFile.new()
	c.load(SETTINGS)
	c.set_value("display", key, v)
	c.save(SETTINGS)


## The plain screen for someone new to strategy games: fewer figures, the
## rest in tooltips. On by default; "자세히" in the settings shows everything.
static func simple() -> bool:
	return get_int("simple_view", 1, 0, 1) == 1


## The player's cities choose their own buildings each year, as the computer's do.
static func auto_build() -> bool:
	return get_int("auto_build", 1, 0, 1) == 1


## Units on the map as painted figures (0) or as war-map counters (1).
static func counters() -> bool:
	if OS.get_cmdline_user_args().has("--counters=1"):
		return true
	if OS.get_cmdline_user_args().has("--counters=0"):
		return false
	return get_int("unit_look", 1, 0, 1) == 1


static func moments() -> bool:
	if OS.get_cmdline_user_args().has("--nomoment=1"):
		return false   # screenshots of a long run
	return get_int("moments", 1, 0, 1) == 1


static func closeup() -> int:
	return get_int("closeup", 1, 0, 2)


## Map effects: low skips the costly parts of the map painting (sea ripple,
## gilt edges, cloud shadows, pennant wind) for older graphics cards.
const EFFECTS := [[0, "낮음"], [1, "보통"], [2, "높음"]]
## How many town names the map shows at once.
const LABELS := [[0, "적게"], [1, "보통"], [2, "많이"]]


static func effects() -> int:
	# no choice saved yet: a laptop's built-in graphics starts on low
	return get_int("effects", 0 if integrated_gpu() else 1, 0, 2)


## Built-in graphics (AMD Radeon Graphics in a Ryzen laptop, Intel UHD or Iris)
## share the computer's memory and are several times slower than a graphics card.
static func integrated_gpu() -> bool:
	if DisplayServer.get_name() == "headless":
		return false
	var n := RenderingServer.get_video_adapter_name().to_lower()
	if n.contains("intel") or n.contains("uhd") or n.contains("iris") or n.contains("vega"):
		return true
	# AMD's built-in chips report no model number: "AMD Radeon(TM) Graphics"
	if n.contains("radeon") and (n.contains("radeon(tm) graphics") or n.contains("radeon graphics") or n.ends_with("m")):
		return true
	return false


## Frame limit: 30 saves battery and heat, 60 is smooth, unlimited turns VSync off.
const FPS_CAP := [[0, "30"], [1, "60"], [2, "제한 없음"]]


static func fps_cap() -> int:
	# no choice saved yet: on low effects (a laptop's built-in graphics) start at
	# 30, which halves the work and keeps the laptop cool enough not to slow down
	return get_int("fps_cap", 0 if effects() == 0 else 1, 0, 2)


static func apply_fps_cap() -> void:
	if DisplayServer.get_name() == "headless":
		return
	match fps_cap():
		0:
			Engine.max_fps = 30
			DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED)
		1:
			Engine.max_fps = 60
			DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED)
		_:
			Engine.max_fps = 0
			DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)


static func show_fps() -> bool:
	return get_int("show_fps", 0, 0, 1) == 1


static func label_density() -> int:
	# no choice saved yet: fewer town names on low effects (each name is drawn text)
	return get_int("labels", 0 if effects() == 0 else 1, 0, 2)


## "연구·노선 자동 선택": off by default, so a finished research or 노선 leaves an empty slot.
static func auto_pick() -> bool:
	return get_int("auto_pick", 0, 0, 1) == 1
