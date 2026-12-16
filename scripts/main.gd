extends Node2D
## Game controller: loads the map once, runs the simulation and connects it to
## the map view, the unit banners and the UI.
##
## Command line (after `--`):
##   --benchmark                      camera fly-through, prints FPS, quits
##   --screenshot=out.png             saves one frame and quits, with optional
##     --screen=menu|pick|game  --scen=ancient|modern  --nation=TAG  --turns=N  --people=ID (pick)
##     --mode=N  --view=x,y,zoom  --zoom=Z  --select=pid  --tab=N  --focus=TAG  --dialog=event|era|battle|wargoal|chronicle|nation (with --focus)  --war=TAG  --hover=pid  --exile=TAG

const PROVINCES_JSON := "res://data/map/provinces.json"
const PROVINCE_IDS := "res://data/map/province_ids.png"
const QUICKSAVE := "user://saves/quick.json"
const AUTOSAVE := "user://saves/auto.json"
const AUTOSAVE_EVERY := 3      ## turns
const BENCH_SECONDS := 20.0
const AUTOPLAY_DELAY := 0.6

@onready var map_view: MapView = $MapView
@onready var unit_layer: UnitLayer = $UnitLayer
@onready var labels: NationLabels = $NationLabels
@onready var city_layer: CityLayer = $CityLayer
@onready var camera: MapCamera = $MapCamera
var sea_layer: Node2D   ## scripts/map/sea_zone_layer.gd
var _shot_hover := 0  # screenshots only: keep the hover card on this province
@onready var ui: GameUI = $GameUI

var map_data := MapData.new()
var sim := Simulation.new()
var in_game := false
var picking := false
var scenario_path := ""
var _auto_timer := 0.0
var _right_press := Vector2.ZERO
var _pick_seen_ms := -100000     ## last time something of ours was picked (see _nation_card_ok)
const NATION_CARD_GRACE_MS := 400
var _busy := false

# benchmark state
var _bench_active := false
var _bench_time := 0.0
var _bench_frames: PackedFloat32Array = []
var _bench_quit := false
var _bench_path: Array[Vector3] = []


## Builds before 0.3 kept saves under Godot's own folder; bring them over once.
## "로마, 서기 120년 (2시간 전)" for the title screen's continue button.
func _save_summary(path: String) -> String:
	if path == "" or not FileAccess.file_exists(path):
		return ""
	var d = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(d) != TYPE_DICTIONARY:
		return ""
	var who := ""
	var nd = d.get("nations", {})
	if typeof(nd) == TYPE_DICTIONARY:
		for n in nd.get("nations", []):
			if int(n.get("id", -1)) == int(d.get("player", 0)):
				who = String(n.get("name", ""))
	var y := int(round(float(d.get("year", 0))))
	var when := ("기원전 %d년" % -y) if y < 0 else ("서기 %d년" % y)
	var ago := int(Time.get_unix_time_from_system()) - int(FileAccess.get_modified_time(path))
	var ago_s := "방금" if ago < 120 else ("%d분 전" % (ago / 60) if ago < 3600 else ("%d시간 전" % (ago / 3600) if ago < 86400 else "%d일 전" % (ago / 86400)))
	return "%s%s (%s 저장)" % [(who + ", ") if who != "" else "", when, ago_s]


func _carry_old_saves() -> void:
	if FileAccess.file_exists("user://settings.cfg") or DirAccess.dir_exists_absolute("user://saves"):
		return
	for nm in ["Blüte", "Blute"]:
		for top in ["Godot", "godot"]:
			var old := OS.get_data_dir().path_join(top).path_join("app_userdata").path_join(nm)
			if not DirAccess.dir_exists_absolute(old):
				continue
			if FileAccess.file_exists(old.path_join("settings.cfg")):
				DirAccess.copy_absolute(old.path_join("settings.cfg"), "user://settings.cfg")
			var sd := old.path_join("saves")
			if DirAccess.dir_exists_absolute(sd):
				DirAccess.make_dir_recursive_absolute("user://saves")
				for f in DirAccess.get_files_at(sd):
					DirAccess.copy_absolute(sd.path_join(f), "user://saves".path_join(f))
			return


func _ready() -> void:
	var t0 := Time.get_ticks_msec()
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_title(Edition.window_title())
	_carry_old_saves()
	if not Array(OS.get_cmdline_user_args()).any(func(a): return String(a).begins_with("--screenshot")):
		DisplayPrefs.apply_saved()
		if DisplayPrefs.show_fps():
			ui.set_fps_visible(true)
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("--scale="):
			get_tree().root.content_scale_factor = clampf(String(a).get_slice("=", 1).to_float(), 0.8, 1.5)
	add_child(Sfx.new())
	if map_data.load_from(PROVINCES_JSON, PROVINCE_IDS) != OK:
		push_error("지도 데이터를 읽지 못했습니다.")
		return
	if sim.setup(map_data) != OK:
		push_error("규칙 데이터를 읽지 못했습니다.")
		return
	# The menu sits on the ancient world, nobody playing.
	sim.realtime = true
	sim.new_game("res://data/scenarios/ancient.json", "", 1)
	map_view.sim = sim
	map_view.setup(map_data, sim.nations)
	map_view.set_quality(DisplayPrefs.effects())
	unit_layer.setup(sim, map_data)
	unit_layer.visible = false
	drag_layer = DragLayer.new()
	drag_layer.map_data = map_data
	drag_layer.font = UiTheme.bold if UiTheme.bold != null else ThemeDB.fallback_font
	add_child(drag_layer)
	labels.setup(sim, map_data)
	city_layer.setup(sim, labels, map_data)
	var river_layer := RiverLayer.new()     # great rivers: over the ground, under towns and armies
	river_layer.name = "RiverLayer"
	add_child(river_layer)
	move_child(river_layer, map_view.get_index() + 1)
	river_layer.setup(map_data)
	sea_layer = preload("res://scripts/map/sea_zone_layer.gd").new()          # big named seas: faint lines, names on the water, a card on hover
	sea_layer.name = "SeaZoneLayer"
	add_child(sea_layer)
	move_child(sea_layer, river_layer.get_index() + 1)
	sea_layer.setup(sim, map_view, map_data)
	camera.setup(Vector2(map_data.width, map_data.height))
	ui.bind(sim)
	ui.attach_map(map_data, camera)
	ui.moment_wait = func(): return unit_layer.busy_for() if unit_layer.visible else 0.0
	event_cam = preload("res://scripts/ui/event_camera.gd").new()     # 사건 장면: big events glide the map there and back
	add_child(event_cam)
	event_cam.setup(camera, sim, map_data, self)
	event_cam.busy_check = _event_cam_busy
	ui.province_requested.connect(func(pid: int):
		camera.position = map_data.get_province(pid)["center"]
		camera.clamp_view()
		_click(pid))
	ui.mode_requested.connect(_set_mode)
	ui.graphics_changed.connect(func():
		map_view.set_quality(DisplayPrefs.effects())
		city_layer.queue_redraw())
	ui.start_requested.connect(_on_start)
	ui.nation_chosen.connect(_on_nation_chosen)
	ui.look_requested.connect(func(pid: int):
		if pid > 0:
			camera.position = map_data.get_province(pid)["center"]
			camera.clamp_view())
	ui.pick_reset.connect(func():
		map_view.set_selected(0)
		map_view.set_player(0)
		map_view.focus_nation = 0
		ui.selected_pid = 0
		ui.pick_nation = 0
		ui.refresh_pick())
	ui.load_requested.connect(_quick_load)
	ui.quickload_requested.connect(_quick_load.bind(true))
	ui.save_requested.connect(_quick_save)
	ui.menu_requested.connect(_to_menu)
	ui.end_turn_requested.connect(_end_turn_pressed)
	ui.select_units_requested.connect(_select_units_at)
	ui.next_unit_requested.connect(_select_next_unit)
	ui.player_switch_requested.connect(_switch_player)
	ui.people_continue_requested.connect(_continue_as)
	ui.world_changed.connect(_after_world_change)
	ui.army_command.connect(_army_command)
	ui.picked_units = unit_layer.selected_ids
	sim.civil_war_started.connect(_on_civil_war)
	_set_mode(MapView.Mode.POLITICAL)
	ui.show_menu(_latest_save() != "", _save_summary(_latest_save()))
	_menu_view()
	Sfx.music("peace")
	print("Blüte: %d provinces, map %dx%d, loaded in %d ms" % [
		map_data.province_count(), map_data.width, map_data.height, Time.get_ticks_msec() - t0])

	var args := OS.get_cmdline_user_args()
	if "--benchmark" in args:
		_bench_quit = true
		_start_benchmark()
	for a in args:
		if a.begins_with("--screenshot="):
			_save_screenshot(a.trim_prefix("--screenshot="))


# ================================================================== flow

func _on_start(path: String) -> void:
	scenario_path = path
	sim.realtime = true
	sim.new_game(path, "", 0)
	picking = true
	in_game = false
	ui.pick_nation = 0
	ui.pick_eth = ""
	ui.selected_pid = 0
	map_view.set_selected(0)
	map_view.set_player(0)
	unit_layer.selected_ids.clear()
	unit_layer.fog_nation = 0
	unit_layer.forget_moves()
	labels.focus = 0
	unit_layer.visible = false      # a clean map to choose from; armies appear once a side is taken
	ui.show_pick()
	_set_mode(MapView.Mode.POLITICAL)
	_after_world_change()
	if Tutorial.on(sim):
		_on_nation_chosen(Tutorial.player_id(sim))   # the tutorial has its own realm: no choosing


func _on_nation_chosen(nid: int) -> void:
	sim.player = nid
	sim.ethnicity.set_player(ui.chosen_people(nid))   # the people (민족) they lead; the tutorial gets its realm's
	sim.ethnicity.chron_begin(nid)
	_rt_reset()
	picking = false
	in_game = true
	ui.autoplay = false
	ui.focus_nation = nid
	ui.selected_pid = 0
	map_view.focus_nation = nid
	map_view.set_player(nid)
	unit_layer.fog_nation = nid
	unit_layer.forget_moves()
	labels.focus = nid
	labels.rebuild()
	unit_layer.visible = sim.era_rule("war_mode") == "units"
	map_view.set_selected(0)
	var n := sim.nation(nid)
	if n != null:
		sim.apply_difficulty(nid, ui.difficulty_level())
		sim.player_auto_build = DisplayPrefs.auto_build()
		sim.player_auto_army = DisplayPrefs.simple() and not WarStacks.on()
		sim.player_auto_pick = DisplayPrefs.auto_pick()
		if WarStacks.on():
			WarStacks.drop_player_armies(sim)
		if n.research_tech == "":
			var opts := sim.economy.available_techs(n)
			if not opts.is_empty():
				n.research_tech = sim.ai.pick_tech(n, opts)
		sim.notify("%s 이끌게 되었습니다." % Simulation.jo(n.name, "를"), "world")
		_center_on(n.capital, true)
	else:
		sim.notify("세계를 지켜봅니다. 스페이스를 누르면 시간이 흐릅니다." if sim.realtime else "세계를 지켜봅니다. 자동 진행을 누르면 턴이 저절로 넘어갑니다.", "world")
	ui.show_hud()
	_set_mode(MapView.Mode.POLITICAL)
	if n != null and Tutorial.on(sim):
		Tutorial.prepare(sim)
		_after_world_change()
		ui.start_tutorial()
		return
	if n != null and not OS.get_cmdline_user_args().has("--no-guide"):
		ui.start_hints()
	if n != null and not OS.get_cmdline_user_args().has("--no-guide") and (Guide.should_offer() or OS.get_cmdline_user_args().has("--guide")):
		ui.start_guide()
		for a in OS.get_cmdline_user_args():
			if a.begins_with("--guide-step="):
				ui.guide._begin(int(a.get_slice("=", 1)))


## Leaving a game, by the menu or by closing the window, keeps it in the autosave,
## so "이어 하기" always starts where the player stopped.
func _save_on_leave() -> void:
	if not in_game or _busy or sim == null or sim.player == 0 or Tutorial.on(sim):
		return
	DirAccess.make_dir_recursive_absolute("user://saves")
	sim.save_to(AUTOSAVE)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_save_on_leave()


func _to_menu() -> void:
	_save_on_leave()
	in_game = false
	picking = false
	ui.autoplay = false
	unit_layer.selected_ids.clear()
	ui.show_menu(_latest_save() != "", _save_summary(_latest_save()))
	_menu_view()


func _switch_player(nid: int) -> void:
	sim.player = nid
	ui.focus_nation = nid
	map_view.focus_nation = nid
	unit_layer.fog_nation = nid
	unit_layer.forget_moves()
	labels.focus = nid
	unit_layer.selected_ids.clear()
	_refresh_map()
	ui.refresh()


## The player's nation has fallen; their people's story goes on as `nid`, with
## that nation's own land and armies (nothing is moved over). The game's
## difficulty goes with the player.
func _continue_as(nid: int) -> void:
	var old := sim.player
	var n := sim.nation(nid)
	if n == null or not n.is_alive():
		return
	sim.ethnicity.record(old, nid, "continue")
	var on := sim.nation(old)
	var level := ui.difficulty_level()
	for i in range(n.modifiers.size() - 1, -1, -1):
		if n.modifiers[i].get("id") == "difficulty":
			n.modifiers.remove_at(i)       # the hard level's AI bonus is not the player's
	sim.invalidate_stats(n)
	if level == 0:
		sim.apply_difficulty(nid, 0)
	sim.legacy.ended = false
	_switch_player(nid)
	_rt_exiled = false
	sim.notify("%s의 이야기가 %s(으)로 이어집니다.%s" % [sim.ethnicity.eth_name(sim.ethnicity.player_people()), n.name,
		(" %s 망명 정부는 그대로 남습니다." % on.name) if on != null and on.exiled else ""], "world", [nid], n.capital, "people_continue")
	if n.research_tech == "":
		var opts := sim.economy.available_techs(n)
		if not opts.is_empty():
			n.research_tech = sim.ai.pick_tech(n, opts)
	_center_on(n.capital, true)


var _orders_warned_turn := -1


## The player's own press of "next turn": with units still free to move, the
## first press shows one of them (as a reminder), the second ends the turn.
func _end_turn_pressed() -> void:
	if not in_game or _busy or ui.has_dialog():
		return
	if sim.civ.on() and sim.player != 0 and _orders_warned_turn != sim.turn:
		var free := 0
		for u in sim.units:
			if int(u["n"]) == sim.player and float(u.get("mv", 0.0)) > 0.0 and not bool(u.get("skip", false)) \
					and (u["path"] as Array).is_empty() and String(u.get("st", "")) == "":
				free += 1
		if free > 0:
			_orders_warned_turn = sim.turn
			_select_next_unit()
			ui.toast("명령을 기다리는 부대 %d. 한 번 더 누르면 턴을 넘깁니다 (F: 주둔)" % free)
			return
	_end_turn()


func _end_turn(show_wait := true) -> void:
	if not in_game or _busy or ui.has_dialog() or ui.moment_showing():
		return
	_busy = true
	if show_wait and not ui.autoplay and DisplayServer.get_name() != "headless":
		# let the plaque reach the screen before the world turns over
		ui.thinking(true)
		await get_tree().process_frame
		await get_tree().process_frame
	var me := sim.player_nation()
	var was_exiled := me != null and me.exiled
	var era_before := sim.era
	sim.military.interactive = sim.player != 0 and ui.battle_mode == "ask"
	var my_cities := {}
	if sim.civ.on() and me != null:
		for pid in sim.provinces_of(me.id):
			if sim.civ.is_city(pid) and sim.controller[pid] == me.id:
				my_cities[pid] = true
	var _pt := Prof.t()
	sim.end_turn()
	Prof.add("turn: simulation", _pt)
	ui.thinking(false)
	for pid in my_cities:
		if sim.controller[pid] != me.id:
			if ui.moment_pending("capital"):
				break             # the fallen capital takes the whole screen instead
			var taker := sim.nation(sim.controller[pid])
			Sfx.play("loss")
			ui.triumph("%s 함락당함" % sim.place_name(pid),
				"%s에게 빼앗겼습니다. 되찾으려면 성벽을 부수고 근접 부대로 들어가세요" % (taker.name if taker else "적"), false)
			break
	_busy = false
	Sfx.play("turn")
	_pt = Prof.t()
	if sim.turn % AUTOSAVE_EVERY == 0:
		DirAccess.make_dir_recursive_absolute("user://saves")
		sim.save_to(AUTOSAVE)
	Prof.add("turn: autosave", _pt)
	for uid in unit_layer.selected_ids.keys():
		if sim.military.find_unit(uid).is_empty():
			unit_layer.selected_ids.erase(uid)
	_after_world_change()
	if sim.era != era_before:
		unit_layer.visible = sim.era_rule("war_mode") == "units"
		unit_layer.selected_ids.clear()
		ui.show_era_change()
	me = sim.player_nation()
	if me != null and me.exiled and not was_exiled:
		ui.show_exiled()
	for offer in sim.pending_peace.duplicate():
		ui.show_peace_offer(offer)
	ui.show_next_event()
	# battles last, so the first thing the player sees is the fight
	ui.offer_next_battle()


## For screenshots: our unit next to an enemy unit ("unit") or three of ours
## around an enemy city with its walls half down ("city"); returns the target.
func _civ_stage(kind: String) -> int:
	var me := sim.player_nation()
	if me == null or not sim.civ.on():
		return 0
	var foes := sim.diplomacy.at_war_with_list(me.id)
	if foes.is_empty():
		return 0
	var foe := sim.nation(int(foes[0]))
	var mine := sim.military.land_units_of(me.id)
	if mine.is_empty():
		return 0
	# an enemy place next to our land
	var target := 0
	var from := 0
	for pid in sim.provinces_of(foe.id):
		if kind == "city" and not sim.civ.is_city(pid):
			continue
		for q in sim.neighbors_of(pid):
			if sim.controller[q] == me.id:
				target = pid
				from = q
				break
		if target > 0:
			break
	if target == 0 and kind == "city":
		# screenshot only: no enemy city on our border, so stand round the nearest one
		for pid in sim.provinces_of(foe.id):
			if sim.civ.is_city(pid):
				target = pid
				from = int(sim.neighbors_of(pid)[0])
				break
	if target == 0:
		return 0
	var ring := [from]
	for q in sim.neighbors_of(target):
		if q != from and sim.military.passable(me.id, q) and ring.size() < (3 if kind == "city" else 2):
			ring.append(q)
	for q in ring:
		var other := sim.civ.land_unit_at(q)
		if not other.is_empty() and int(other["n"]) != me.id:
			other["hp"] = 0.0
	sim.military._remove_dead()
	var picks := []
	for u in mine:
		if not sim.civ.is_naval(u) and picks.size() < ring.size():
			picks.append(u)
	for i in picks.size():
		picks[i]["p"] = ring[i]
		picks[i]["mv"] = sim.civ.max_mp(picks[i])
		picks[i]["path"] = []
	var types := sim.military.best_unit_types(me)
	if kind == "city":
		sim.civ._set_city_hp(target, sim.civ.city_max_hp(target) * 0.45)
		sim.civ.city_hit[target] = sim.turn
		# a battering train helps the picture
		for t in types:
			if String(sim.rules.units[t]["id"]) == "siege" and picks.size() > 1:
				picks[1]["t"] = t
	else:
		var fu := sim.military.land_units_of(foe.id)
		var v: Dictionary = fu[0] if not fu.is_empty() else {}
		if v.is_empty():
			return 0
		v["p"] = target
		v["hp"] = 70.0
	sim.military.mark_dirty()
	unit_layer.selected_ids.clear()
	unit_layer.selected_ids[int(picks[0]["id"])] = true
	unit_layer.refresh_reach()
	_center_on(target)
	print("civstage target %d at %s" % [target, str(map_data.get_province(target)["center"])])
	_after_world_change()
	return target


## For screenshots: put the player's biggest army next to an enemy and have it attack.
func _stage_battle() -> void:
	var me := sim.player_nation()
	if me == null:
		return
	var foe_id := 0
	for w in sim.diplomacy.wars_of(me.id):
		var side := sim.diplomacy.side_of(w, me.id)
		foe_id = int((w["defenders"] if side == "a" else w["attackers"])[0])
		break
	if foe_id == 0:
		return
	var foe_units := sim.military.land_units_of(foe_id)
	var mine := sim.military.land_units_of(me.id)
	if foe_units.is_empty() or mine.is_empty():
		return
	var target := int(foe_units[0]["p"])
	var from := 0
	for q in sim.neighbors_of(target):
		if sim.military.passable(me.id, q) and sim.military.enemy_units_at(me.id, q).is_empty():
			from = q
			break
	if from == 0:
		return
	var group := []
	for u in mine.slice(0, 6):
		u["p"] = from
		u["path"] = [target]
		u["mv"] = 2.0
		group.append(u)
	# a second enemy unit makes a better fight
	for v in foe_units.slice(1, 3):
		v["p"] = target
	sim.military.mark_dirty()
	sim.military.interactive = true
	sim.military._defer_battle(group, target, sim.military.enemy_units_at(me.id, target))


func _after_world_change() -> void:
	var _pt := Prof.t()
	_refresh_map()
	Prof.add("turn: map refresh", _pt)
	unit_layer.queue_redraw()
	_pt = Prof.t()
	ui.refresh()
	Prof.add("turn: ui refresh", _pt)
	_sync_music()


## War drums while the player's nation fights, the lyre in peace.
func _sync_music() -> void:
	var at_war := in_game and sim.player != 0 and sim.diplomacy.is_at_war(sim.player)
	Sfx.music("war" if at_war else "peace")


func _on_civil_war(old_id: int, new_id: int) -> void:
	if in_game and old_id == sim.player:
		ui.show_civil_war.call_deferred(old_id, new_id)


func _quick_save() -> void:
	DirAccess.make_dir_recursive_absolute("user://saves")
	if sim.save_to(Tutorial.SAVE if Tutorial.on(sim) else QUICKSAVE) == OK:   # the tutorial keeps its own file
		ui.toast("저장했습니다")
	else:
		ui.toast("저장하지 못했습니다")


## The newest of the quick save and the autosave, or "" when there is none.
func _latest_save() -> String:
	var best := ""
	var when := -1
	for p in [QUICKSAVE, AUTOSAVE]:
		if FileAccess.file_exists(p):
			var t := FileAccess.get_modified_time(p)
			if t > when:
				when = t
				best = p
	return best


## F9 opens the quick save (F5) when there is one; the title's 이어 하기 opens
## whichever save is newest.
func _quick_load(prefer_quick := false) -> void:
	var path := QUICKSAVE if prefer_quick and FileAccess.file_exists(QUICKSAVE) else _latest_save()
	if path == "":
		ui.toast("저장한 게임이 없습니다")
		return
	var err := sim.load_from(path)
	if err != OK and FileAccess.file_exists(path + ".bak"):
		err = sim.load_from(path + ".bak")
		if err == OK:
			ui.toast("마지막 저장 파일이 망가져 그 전 저장으로 열었습니다")
	if err != OK:
		ui.toast("저장 파일을 읽지 못했습니다")
		return
	if not sim.realtime and sim.era == "ancient":
		# a save from the turn-based game goes on in real time from its year
		sim.realtime = true
		sim.year0 = sim.year
		sim.day = 0
		sim.day_frac = 0.0
	_rt_reset()
	sim.player_auto_build = DisplayPrefs.auto_build()
	sim.player_auto_army = DisplayPrefs.simple() and not WarStacks.on()
	sim.player_auto_pick = DisplayPrefs.auto_pick()
	if WarStacks.on():
		WarStacks.drop_player_armies(sim)
	picking = false
	in_game = true
	ui.autoplay = false
	ui.focus_nation = sim.player
	map_view.focus_nation = sim.player
	labels.focus = sim.player
	unit_layer.fog_nation = sim.player
	unit_layer.forget_moves()
	unit_layer.selected_ids.clear()
	unit_layer.visible = sim.era_rule("war_mode") == "units"
	ui.show_hud()
	if sim.player != 0 and not OS.get_cmdline_user_args().has("--no-guide"):
		ui.start_hints()
	_after_world_change()
	ui.toast("불러왔습니다")


# ================================================================== input

func _set_mode(mode: int) -> void:
	map_view.set_mode(mode)
	ui.set_mode(mode)
	labels.visible = mode in [MapView.Mode.POLITICAL, MapView.Mode.DIPLOMACY, MapView.Mode.IDEOLOGY, MapView.Mode.MILITARY, MapView.Mode.TERRAIN, MapView.Mode.PEOPLE]


## Colours and the engraved names both follow who owns what.
func _refresh_map() -> void:
	var _pt := Prof.t()
	map_view.refresh_all()
	Prof.add("  map: provinces", _pt)
	_pt = Prof.t()
	labels.rebuild()
	Prof.add("  map: nation names", _pt)
	city_layer.queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			if _drag_ok():
				_drag_press(mb)
				return
			if _army_pick != "":
				_army_pick_at(map_view.province_at_world(get_global_mouse_position()))
				return
			_click(map_view.province_at_world(get_global_mouse_position()))
		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			# the right button also pans the camera; a click without a drag is a move order
			if mb.pressed:
				_right_press = mb.position
			elif mb.position.distance_to(_right_press) < 6.0:
				var rp := map_view.province_at_world(get_global_mouse_position())
				if _nation_card_ok(rp):
					NationCard.open(ui, sim.nations.owner_of[rp])
					return
				if sim.realtime:     # warships: a click on open water or a ship there goes to the nearest harbor
					rp = preload("res://scripts/sim/fleets.gd").sea_click(sim, map_view.to_local(get_global_mouse_position()), rp, unit_layer.selected_ids)
				_order_move(rp)
	elif event is InputEventKey and event.pressed and not event.echo:
		var key := (event as InputEventKey).keycode
		if ui.has_dialog():
			if key >= KEY_1 and key <= KEY_6 and ui.pick_dialog_choice(key - KEY_1):
				return
			if (key == KEY_ENTER or key == KEY_KP_ENTER) and ui.pick_dialog_choice(-1):
				return
		if key >= KEY_1 and key <= KEY_9 and (event as InputEventKey).ctrl_pressed and in_game and sim.realtime:
			_army_hotkey(key - KEY_1)
			return
		if key >= KEY_1 and key < KEY_1 + GameUI.MODES.size():
			_set_mode(GameUI.MODES[key - KEY_1][0])
			return
		if sim.realtime and in_game:
			match key:
				KEY_SPACE:
					ui.toggle_clock()
					return
				KEY_DELETE, KEY_BACKSPACE:
					if ui.army_bar != null and int(ui.army_bar.sel) > 0:
						_army_command("clear", int(ui.army_bar.sel))
						return
				KEY_Z:
					if (event as InputEventKey).ctrl_pressed:
						_undo_order()
						return
				KEY_EQUAL, KEY_PLUS, KEY_KP_ADD:
					ui.change_speed(1)
					return
				KEY_MINUS, KEY_KP_SUBTRACT:
					ui.change_speed(-1)
					return
				KEY_ENTER:
					return
		match key:
			KEY_SPACE, KEY_ENTER:
				_end_turn_pressed()
			KEY_ESCAPE:
				if _drag_cancel():
					return
				if _army_pick != "":
					_army_pick = ""
					ui.toast("취소했습니다")
					return
				if ui.build_picker != null and ui.build_picker.open:
					ui.build_picker.close()
					return
				if in_game and ui.esc_close_or_menu(not unit_layer.selected_ids.is_empty()):
					return
				unit_layer.selected_ids.clear()
				unit_layer.queue_redraw()
				_click(0)
			KEY_N, KEY_PERIOD:
				if in_game:
					_select_next_unit()
			KEY_F:
				if in_game and sim.civ.on():
					var fu := unit_layer.selected_unit()
					if not fu.is_empty() and int(fu["n"]) == sim.player:
						fu["skip"] = true
						fu["path"] = []
						ui.toast("이 부대는 이번 턴 자리를 지킵니다")
						_select_next_unit()
			KEY_U:
				if in_game and not ui.has_dialog():
					ui.show_unit_guide()
			KEY_F5:
				if in_game:
					_quick_save()
			KEY_F9:
				_quick_load(true)
			KEY_TAB:
				if in_game:
					ui.toggle_ledger()
			KEY_F2:
				ui.set_fps_visible(not DisplayPrefs.show_fps())
			KEY_F3:
				if OS.is_debug_build():    # a developer's speed test: not in the released demo
					_start_benchmark()
			KEY_F11:
				DisplayPrefs.set_fullscreen(not DisplayPrefs.is_fullscreen())
			KEY_B:
				if in_game and sim.player_nation() != null:
					ui.build_pick().toggle_open()
			KEY_M:
				if Sfx.inst != null:
					Sfx.inst.set_muted(not Sfx.inst.muted)
					ui.toast("소리를 껐습니다" if Sfx.inst.muted else "소리를 켰습니다")


func _click(pid: int) -> void:
	map_view.set_selected(pid)
	ui.selected_pid = pid
	var owner := sim.nations.owner_of[pid] if pid > 0 else 0
	if picking:
		ui.pick_nation = owner
		map_view.focus_nation = owner
		map_view.set_player(owner)      # the gilt band shows the whole realm being considered
		ui.refresh_pick()
		return
	if not in_game:
		return
	# 건설: a building is picked, each click orders it in that province (build_picker.gd)
	if pid > 0 and ui.build_picker != null and ui.build_picker.active() and ui.build_picker.click(pid):
		ui.refresh()
		return
	# Shift+click on unclaimed land marks it for settling several at once (settle_picker.gd)
	if pid > 0 and owner == 0 and SettlePicker.ON and Input.is_key_pressed(KEY_SHIFT) and sim.era == "ancient" \
			and sim.player_nation() != null and ui.settle_pick().toggle(pid):
		ui.refresh()
		return
	var me := sim.player_nation()
	# Clicking one's own army selects it; clicking elsewhere keeps the selection
	# so the next right click can send it there.
	if me != null and pid > 0:
		var mine := _my_units_at(pid)
		if not mine.is_empty() and sim.civ.on():
			# one unit to a province (a ship may lie beside it): a second click picks the other
			var pick: Dictionary = mine[0]
			if mine.size() > 1 and unit_layer.selected_ids.has(int(mine[0]["id"])):
				pick = mine[1]
			unit_layer.selected_ids.clear()
			unit_layer.selected_ids[int(pick["id"])] = true
			unit_layer.refresh_reach()
		elif not mine.is_empty():
			unit_layer.selected_ids.clear()
			for u in mine:
				unit_layer.selected_ids[int(u["id"])] = true
			unit_layer.queue_redraw()
	if owner != 0 and (me == null or owner != me.id):
		ui.focus_nation = owner
		if me == null:
			map_view.focus_nation = owner
			if map_view.mode == MapView.Mode.DIPLOMACY:
				_refresh_map()
	ui.refresh()


func _my_units_at(pid: int) -> Array:
	var me := sim.player_nation()
	if me == null or sim.era_rule("war_mode") != "units":
		return []
	var out := []
	for u in sim.military.units_at(pid):
		if int(u["n"]) == me.id:
			out.append(u)
	return out


func _select_units_at(pid: int) -> void:
	unit_layer.selected_ids.clear()
	for u in _my_units_at(pid):
		unit_layer.selected_ids[int(u["id"])] = true
	unit_layer.queue_redraw()


## Something of ours is picked (units, ships or an army): a right-click is an order.
func _has_pick() -> bool:
	return not unit_layer.selected_ids.is_empty() or (ui.army_bar != null and int(ui.army_bar.sel) > 0)


## A right-click on land with nothing picked opens the nation card (나라 정보), as in
## HoI and Civ. Not within a moment of a pick being let go, so a right-click
## meant as an order right after a stray deselect does not pop a scroll.
func _nation_card_ok(pid: int) -> bool:
	if not in_game or picking or pid <= 0 or _army_pick != "" or ui.has_dialog():
		return false
	if _has_pick() or Time.get_ticks_msec() - _pick_seen_ms < NATION_CARD_GRACE_MS:
		return false
	return sim.nations.owner_of[pid] > 0


func _order_move(pid: int) -> void:
	if not in_game or pid == 0 or unit_layer.selected_ids.is_empty():
		return
	if sim.civ.on():
		_civ_order(pid)
		return
	var left_army := 0
	for uid in unit_layer.selected_ids:
		var mu := sim.military.find_unit(int(uid))
		if not mu.is_empty() and int(mu.get("ar", 0)) > 0 and sim.realtime:
			# a division given its own order leaves its army: the army would call it back
			if ui.army_bar == null or ui.army_bar.sel != int(mu["ar"]):
				sim.fronts.leave(mu)
				left_army += 1
	# sent together, they march together at the slowest one's pace
	var ok := sim.military.order_group(unit_layer.selected_ids.keys(), pid)
	if left_army > 0:
		ui.toast("직접 명령을 받은 사단 %d개는 군에서 빠집니다" % left_army)
	unit_layer.queue_redraw()
	if ok > 0:
		ui.toast("%s 향해 출발합니다 (부대 %d)" % [Simulation.jo(sim.place_name(pid), "로"), ok])
	else:
		ui.toast(_no_path_text(pid))


## Why no selected unit can go to pid: across the sea without 항해술 says so plainly.
func _no_path_text(pid: int) -> String:
	var me := sim.player_nation()
	if me != null and not me.techs.has("sailing") and not unit_layer.selected_ids.is_empty():
		var mu := sim.military.find_unit(int(unit_layer.selected_ids[0]))
		if not mu.is_empty() and not sim.civ.is_naval(mu):
			me.techs["sailing"] = true
			var p: Array = sim.military.find_path(me.id, int(mu["p"]), pid, 2500, false)
			me.techs.erase("sailing")
			if not p.is_empty():
				return "바다 건너라서 지금은 갈 수 없습니다. '항해술'을 연구하면 군대가 배로 건널 수 있습니다"
	return "그곳으로 가는 길이 없습니다"


## Unit-per-province war: right click attacks what is there, or walks there.
func _civ_order(pid: int) -> void:
	var u := unit_layer.selected_unit()
	if u.is_empty() or int(u["n"]) != sim.player:
		return
	var pv: Dictionary = sim.civ.preview(u, pid) if (unit_layer.reach.get("attack", {}) as Dictionary).has(pid) else {}
	var held_by := sim.controller[pid]
	var why := sim.civ.command(u, pid)
	if why == "" and sim.civ.is_city(pid) and held_by != sim.player and sim.controller[pid] == sim.player:
		var lost := sim.nation(held_by)
		if not ui.moment_pending("capital"):
			Sfx.play("win")
			ui.triumph("%s 함락" % sim.place_name(pid), "%s의 도시가 우리 것이 되었습니다" % (lost.name if lost else "적"), true)
	if why != "":
		ui.toast(why)
	# the blow sounds as the map plays it out (unit_layer), in time with the strike
	unit_layer.refresh_reach()
	ui.hide_combat_preview()
	if sim.military.find_unit(int(u["id"])).is_empty():
		unit_layer.selected_ids.clear()
		unit_layer.refresh_reach()
	_after_world_change()
	ui.refresh()
	if sim.military.find_unit(int(u["id"])).is_empty() or float(u.get("mv", 0.0)) <= 0.0:
		_select_next_unit(false)


## Pick the next unit of ours that can still move (N key, or after one is spent).
func _select_next_unit(wrap := true) -> void:
	if not sim.civ.on() or sim.player == 0:
		return
	var cur := unit_layer.selected_unit()
	var list := []
	for u in sim.units:
		if int(u["n"]) == sim.player and float(u.get("mv", 0.0)) > 0.0 and not bool(u.get("skip", false)) \
				and (u["path"] as Array).is_empty() and String(u.get("st", "")) == "":
			list.append(u)
	if list.is_empty():
		if wrap:
			ui.toast("움직일 부대가 없습니다. 턴을 넘기세요 (Space)")
		return
	var i := list.find(cur)
	var nxt: Dictionary = list[(i + 1) % list.size()]
	unit_layer.selected_ids.clear()
	unit_layer.selected_ids[int(nxt["id"])] = true
	unit_layer.refresh_reach()
	if wrap:
		_center_on(int(nxt["p"]), false, true)
	ui.refresh()


## close: at the start of a game in the unit war, come down near enough to see
## the soldiers rather than their round chips. keep: leave the zoom as the
## player set it (only pull in if the units would be chips).
func _center_on(pid: int, close := false, keep := false) -> void:
	if pid <= 0:
		return
	camera.position = map_data.get_province(pid)["center"]
	var z := camera.min_zoom() * 3.0
	if sim.civ != null and (sim.civ.on() or sim.realtime):
		if close:
			z = maxf(z, 2.2)
		elif keep:
			z = maxf(camera.zoom.x, 1.0)
	camera.zoom = Vector2.ONE * minf(z, camera.max_zoom)
	camera.clamp_view()


## The title page looks down on the Mediterranean and drifts slowly round it.
const MENU_CENTER := Vector2(4650, 1080)
var _menu_t := 0.0


func _menu_view() -> void:
	_menu_t = 0.0
	camera.zoom = Vector2.ONE * camera.min_zoom() * 2.4
	camera.position = MENU_CENTER
	camera.clamp_view()


func _process(delta: float) -> void:
	var _pt := Prof.t()
	if _has_pick():
		_pick_seen_ms = Time.get_ticks_msec()
	_process_drag()
	_process_body(delta)
	Prof.add("main process", _pt)


func _process_body(delta: float) -> void:
	if map_data.id_image == null:
		return
	var on_title: bool = not in_game and not picking and ui._menu != null and is_instance_valid(ui._menu)
	if city_layer.visible == on_title:
		city_layer.visible = not on_title     # a clean atlas behind the title page
		unit_layer.visible = not on_title
	if on_title and not _bench_active:
		_menu_t += delta
		camera.position = MENU_CENTER + Vector2(cos(_menu_t * 0.04) * 320.0 - 320.0, sin(_menu_t * 0.04) * 110.0)
		camera.clamp_view()
	map_view.set_hovered(map_view.province_at_world(get_global_mouse_position()))
	if in_game or picking:
		# over a panel the card stays away; over the map it follows the cursor
		if _shot_hover < 0:
			ui.hover_province(0, delta)   # a screenshot without --hover: the parked cursor shows nothing
		elif _shot_hover > 0:
			var sp: Vector2 = get_viewport().get_canvas_transform() * Vector2(map_data.get_province(_shot_hover)["center"])
			map_view.set_hovered(_shot_hover)
			if _civ_hover(_shot_hover, sp):
				ui.hover_province(0, delta)
			else:
				ui.hover_province(_shot_hover, maxf(delta, 0.3), sp)    # screenshots: no wait for the card
			_rt_preview(_shot_hover)
		else:
			var over_ui := get_viewport().gui_get_hovered_control() != null
			if in_game and unit_layer.visible:
				unit_layer.hover_at(get_global_mouse_position(), over_ui)
			var hp_id: int = 0 if over_ui else map_view.hovered_id
			if _civ_hover(hp_id):
				ui.hover_province(0, delta)
			else:
				ui.hover_province(_card_pid(hp_id), delta)
			_rt_preview(hp_id)
	if in_game and sim.realtime:
		_rt_process(delta)
	elif in_game and ui.autoplay and not ui.has_dialog():
		_auto_timer += delta
		var wait := AUTOPLAY_DELAY if sim.player == 0 else (1.0 if ui.auto_fast else 2.4)
		if _auto_timer >= wait:
			_auto_timer = 0.0
			_end_turn()
	if _bench_active:
		_step_benchmark(delta)


# ================================================================== real time

## Days of the world per second of play, by the speed the player has picked.
const RT_DAYS_PER_SEC := GameUI.SPEED_DAYS
const RT_BUDGET_USEC := 10000      ## the most a frame spends on the world; the rest waits for the next
const Transport := preload("res://scripts/sim/transport.gd")
const AUTOSAVE_MONTHS := 12
var _rt_acc := 0.0
var _rt_month := -1
var _rt_map_dirty := false
var _rt_map_t := 0.0
var _rt_labels_t := 0.0
var _rt_ui_t := 0.0
var _rt_fights := {}            ## fights the player was told about
var _rt_cities := {}            ## the player's cities as last seen


## First use of a picture costs a lot (the SVG reader starts, a texture
## loads from disk): pay it once here, while the game is being set up,
## not in the middle of a war at full speed.
static var _warm := false


func _warm_caches() -> void:
	if _warm:
		return
	_warm = true
	var _p := Prof.t()
	for k in UiIcons.SVG.keys():
		for px in [16, 22, 26]:
			UiIcons.tex(String(k), px, UiTheme.IVORY)
	for sev in GameUI.SEV_COL.size():
		for k in ["gold", "war", "army", "capital", "food", "stability", "revolt", "siege", "laurel"]:
			UiIcons.tex(k, 22, GameUI.SEV_COL[sev].lightened(0.15))
	for d in sim.rules.units:
		var uid := String(d.get("id", ""))
		if uid != "":
			UnitArt.tex(uid)
			UnitArt.silhouette(uid)
	Prof.add("warm caches", _p)


func _rt_reset() -> void:
	_warm_caches()
	_rt_acc = 0.0
	_rt_month = sim.month_index()
	_rt_fights.clear()
	_rt_cities = _my_cities()
	if not sim.map_changed.is_connected(_rt_on_map):
		sim.map_changed.connect(_rt_on_map)
	ui.autoplay = false
	ui.refresh_clock()


func _rt_on_map() -> void:
	_rt_map_dirty = true


func _my_cities() -> Dictionary:
	var out := {}
	var me := sim.player_nation()
	if me == null:
		return out
	for pid in sim.provinces_of(me.id):
		if sim.controller[pid] == me.id and (sim.has_building(pid, "walls") or pid == me.capital):
			out[pid] = true
	return out


## The days run while the clock is on and nothing is waiting on the player: an
## open scroll, a big moment or a battle being shown holds time still.
func _rt_process(delta: float) -> void:
	var held: bool = ui.has_dialog() or ui.moment_showing() or _busy
	if ui.autoplay and not held:
		var per_sec: float = RT_DAYS_PER_SEC[ui.rt_speed]
		# a slow frame may catch up a little, never by a long burst
		_rt_acc = minf(_rt_acc + delta * per_sec, maxf(4.0, per_sec / 15.0))
		var t0 := Time.get_ticks_usec()
		var stepped := false
		while _rt_acc >= 1.0:
			_rt_acc -= 1.0
			_rt_days_done += 1
			var _pd := Prof.t()
			_rt_day()
			Prof.add("rt: day", _pd)
			stepped = true
			if not ui.autoplay or ui.has_dialog() or ui.moment_showing() or Time.get_ticks_usec() - t0 > RT_BUDGET_USEC:
				break
		sim.day_frac = clampf(_rt_acc, 0.0, 0.999)
		# how fast time really runs here, over the last second or so
		_rt_rate_t += delta
		if _rt_rate_t >= 1.0:
			ui.rt_actual = float(_rt_days_done) / _rt_rate_t
			_rt_days_done = 0
			_rt_rate_t = 0.0
			ui._sync_clock()
		if stepped:
			ui.refresh_clock()
		unit_layer.queue_redraw()
	# the map's colours and names follow conquest, a few times a second at most
	_rt_map_t += delta
	_rt_labels_t += delta
	if _rt_map_dirty and _rt_map_t > 0.3:
		_rt_map_t = 0.0
		_rt_map_dirty = false
		var _p := Prof.t()
		map_view.refresh_all()
		city_layer.queue_redraw()
		Prof.add("rt: map refresh", _p)
		_rt_labels_dirty = true
	if _rt_labels_dirty and _rt_labels_t > 2.0:
		_rt_labels_t = 0.0
		_rt_labels_dirty = false
		var _p2 := Prof.t()
		labels.rebuild()
		Prof.add("rt: labels rebuild", _p2)
	# the panels, part by part so no frame carries all of them
	_rt_ui_t += delta
	if _rt_ui_due and _rt_ui_parts.is_empty() and Time.get_ticks_msec() - _rt_ui_last >= RT_UI_GAP_MSEC:
		_rt_ui_due = false
		_rt_ui_last = Time.get_ticks_msec()
		_rt_ui_parts = ["top", "province", "nation", "alerts", "wars", "tips"]
	elif _rt_ui_parts.is_empty() and not ui._held_parts.is_empty() and Time.get_ticks_msec() - _rt_ui_last >= RT_UI_GAP_MSEC:
		_rt_ui_last = Time.get_ticks_msec()
		_rt_ui_parts = ui.held_parts()    # panels skipped while hovered: try them again
	if _rt_ui_parts.size() > 0 and _rt_ui_t > 0.05:
		_rt_ui_t = 0.0
		var part: String = _rt_ui_parts.pop_front()
		var _p3 := Prof.t()
		ui.refresh_part(part)
		Prof.add("rt: ui " + part, _p3)

var _rt_labels_dirty := false
var _rt_days_done := 0
var _rt_rate_t := 0.0
var _rt_ui_parts := []
var _rt_ui_due := false
var _rt_ui_last := -100000
const RT_UI_GAP_MSEC := 500


func _rt_day() -> void:
	var nb := sim.next_battle_id
	sim.advance_day()
	# the player's month of taxes lands on its own day of the month (each
	# nation has one): show the new purse then, not at the next month's start
	if sim.player != 0 and sim.day % Simulation.DAYS_PER_MONTH == sim.player % Simulation.DAYS_PER_MONTH:
		_rt_ui_due = true
	if sim.day % Simulation.DAYS_PER_MONTH == 0 and map_view.mode == MapView.Mode.PEOPLE:
		_rt_map_dirty = true      # peoples shift a little every month
	if sim.next_battle_id > nb:
		_rt_battle_cards(nb)
	# a battle of ours begins: say so once, and stop the clock if the player wants that
	for f in sim.campaign.fights:
		var fid := int(f["id"])
		if _rt_fights.has(fid):
			continue
		_rt_fights[fid] = true
		if sim.player != 0 and (int(f["an"]) == sim.player or int(f["dn"]) == sim.player):
			Sfx.play("war")
			_rt_tactic_card(f)
			if DisplayPrefs.get_int("pause_battle", 0, 0, 1) == 1:
				ui.autoplay = false
				ui.toast("%s에서 전투가 시작되어 멈췄습니다" % sim.place_name(int(f["pid"])))
	if _rt_fights.size() > 200:
		var live := {}
		for f in sim.campaign.fights:
			live[int(f["id"])] = true
		for k in _rt_fights.keys():
			if not live.has(k):
				_rt_fights.erase(k)
	var mi := sim.month_index()
	if mi != _rt_month:
		_rt_month = mi
		_rt_new_month()


var _rt_card_ms := -999999
var _tactic_ms := -999999
var _tactic_card: BattleCard = null
const TACTIC_GAP_MS := 90000


## A big battle of ours begins: a small card offers 2-3 tactics (setting "결전 선택").
## At most one every TACTIC_GAP_MS of real time; it picks the default by itself after 10 s.
func _rt_tactic_card(f: Dictionary, force := false) -> void:
	if not force:
		if not BattleTactics.ENABLED or DisplayPrefs.get_int("tactic_card", 1, 0, 1) == 0 or ui.no_moments:
			return
		if Time.get_ticks_msec() - _tactic_ms < TACTIC_GAP_MS:
			return
		var c := sim.campaign
		if c.attackers_of(f).size() + c.defenders_of(f).size() < 3:
			return
	if _tactic_card != null and is_instance_valid(_tactic_card):
		return
	_tactic_ms = Time.get_ticks_msec()
	var card := BattleCard.new()
	card.theme = ui.root.theme
	ui.add_child(card)
	card.setup(sim, ui, f, int(f["an"]) == sim.player)
	card.size = card.get_combined_minimum_size()
	card.position = Vector2((get_viewport().get_visible_rect().size.x - card.size.x) * 0.5, 104)
	card.call_deferred("reset_size")
	_tactic_card = card


## Screenshot only (--tactic=1): our picked army gets a general and strikes the
## nearest enemy, so the tactic card and the general's orders show.
func _tactic_shot(n: NationRegistry.Nation) -> void:
	var a := sim.fronts.army(ui.army_bar.sel)
	if a.is_empty() and not sim.fronts.armies_of(n.id).is_empty():
		a = sim.fronts.armies_of(n.id)[0]
		ui.army_bar.sel = int(a["id"])
	if a.is_empty():
		return
	if sim.fronts.general_of(a).is_empty():
		var us := sim.fronts.units_in(a)
		var g := sim.officers.hire(n, int(us[0]["id"])) if not us.is_empty() else {}
		if not g.is_empty():
			a["gen"] = int(g["id"])
	var f := {}
	for ff in sim.campaign.fights:
		if int(ff["an"]) == n.id or int(ff["dn"]) == n.id:
			f = ff
	if f.is_empty():
		var units := sim.fronts.units_in(a)
		var home: Vector2 = sim.map.get_province(n.capital)["center"]
		var best := -1.0
		var from := 0
		var target := 0
		for fu in sim.units:
			if not sim.diplomacy.at_war_with(n.id, int(fu["n"])) or sim.military.is_naval(fu):
				continue
			for q in sim.neighbors_of(int(fu["p"])):
				if sim.military.passable(n.id, q) and sim.military.enemy_units_at(n.id, q).is_empty():
					var dd := (sim.map.get_province(q)["center"] as Vector2).distance_to(home)
					if best < 0.0 or dd < best:
						best = dd
						from = q
						target = int(fu["p"])
		if target != 0:
			for v in units.slice(0, 5):
				v["p"] = from
				v["path"] = [target]
			sim.military.mark_dirty()
			for v in units.slice(0, 5):
				sim.campaign._attack(v, target)
			f = sim.campaign.fight_at(target)
	if f.is_empty():
		print("tactic shot: no fight")
		return
	sim.campaign._fight_day(f)
	var abl := BattleTactics.abilities_of(sim, a)
	if not abl.is_empty():
		BattleTactics.use(sim, a, String(abl[0]))
		ui.army_bar._sig = ""
	_center_on(int(f["pid"]), true)
	_rt_tactic_card(f, true)



## A battle of ours just ended. By default a short notice says who won and
## time keeps going; the full card (setting "창으로 보기") comes at most once a
## minute of real time, so a long war does not bury the map in windows.
func _rt_battle_cards(first_id: int) -> void:
	var mode := DisplayPrefs.get_int("battle_card", 1, 0, 2)
	if mode == 0 or sim.player == 0 or ui.no_moments:
		return
	var now := Time.get_ticks_msec()
	var gap := 60000 if mode == 2 else 8000
	if now - _rt_card_ms < gap:
		return
	for i in range(sim.battles.size() - 1, -1, -1):
		var r: Dictionary = sim.battles[i]
		if int(r.get("id", -1)) < first_id:
			break
		if not bool(r.get("realtime", false)):
			continue
		if int(r["a"]["nid"]) != sim.player and int(r["d"]["nid"]) != sim.player:
			continue
		if mode == 1 and int(r["a"]["count"]) + int(r["d"]["count"]) < 4 and not bool(r.get("naval", false)):
			continue
		_rt_card_ms = now
		if mode == 2:
			ui.show_battle(r)
		else:
			var won: String = r["winner"]
			var mine := int(r[won]["nid"]) == sim.player
			ui.toast("%s %s: %s" % [r["place"], "해전" if bool(r.get("naval", false)) else "전투", "우리가 이겼습니다" if mine else "우리가 졌습니다"])
		return


## What the old end of a turn did, once a month: lost cities, peace offers,
## events, a new era, exile, and the autosave.
func _rt_new_month() -> void:
	var me := sim.player_nation()
	var now := _my_cities()
	for pid in _rt_cities:
		if not now.has(pid) and me != null:
			if ui.moment_pending("capital"):
				break
			var taker := sim.nation(sim.controller[pid])
			Sfx.play("loss")
			ui.triumph("%s 함락당함" % sim.place_name(pid),
				"%s에게 빼앗겼습니다. 군대를 모아 포위하면 되찾을 수 있습니다" % (taker.name if taker else "적"), false)
			break
	_rt_cities = now
	if sim.month_index() % AUTOSAVE_MONTHS == 0 and sim.player != 0:
		DirAccess.make_dir_recursive_absolute("user://saves")
		sim.save_to(AUTOSAVE)
	for uid in unit_layer.selected_ids.keys():
		if sim.military.find_unit(uid).is_empty():
			unit_layer.selected_ids.erase(uid)
	# at high speed months pass several times a second: the panels (30-40 ms
	# for the top bar alone) are rebuilt at most about twice a second
	_rt_ui_due = true
	_sync_music()
	if me != null and me.exiled and not _rt_exiled:
		ui.show_exiled()
	_rt_exiled = me != null and me.exiled
	for offer in sim.pending_peace.duplicate():
		ui.show_peace_offer(offer)
	ui.show_next_event()

var _rt_exiled := false
var _pv_key := ""


## With divisions picked, the way they would march to the land under the mouse
## is drawn ahead of the click: a dashed road, red where it ends in a fight.
func _rt_preview(pid: int) -> void:
	if not in_game or not sim.realtime or sim.player == 0 or unit_layer.selected_ids.is_empty() or pid <= 0:
		if not unit_layer.preview_path.is_empty():
			unit_layer.preview_path = []
			_pv_key = ""
			unit_layer.queue_redraw()
		return
	var lead := {}
	for uid in unit_layer.selected_ids:
		lead = sim.military.find_unit(int(uid))
		if not lead.is_empty():
			break
	if lead.is_empty():
		return
	var key := "%d:%d:%d" % [int(lead["id"]), int(lead["p"]), pid]
	if key == _pv_key:
		return
	_pv_key = key
	var path := sim.military.find_path(sim.player, int(lead["p"]), pid, 1500, sim.military.is_naval(lead))
	unit_layer.preview_path = [] if path.is_empty() else [int(lead["p"])] + path
	unit_layer.preview_sea.clear()
	if not path.is_empty() and not sim.military.is_naval(lead):
		for leg in Transport.sea_legs(sim, sim.player, int(lead["p"]), path):
			var li := int(leg[0])
			var lf := int(lead["p"]) if li == 0 else int(path[li - 1])
			unit_layer.preview_sea[li + 1] = [float(leg[1]), bool(leg[2]), Transport.lane_points(sim, lf, int(path[li])),
					Transport.unsafe_crossing(sim, lead, lf, int(path[li]))]
	unit_layer.preview_fight = not sim.military.enemy_units_at(sim.player, pid).is_empty() \
			or sim.diplomacy.at_war_with(sim.player, sim.controller[pid])
	unit_layer.queue_redraw()


## Over something the selected unit can strike: the attack preview instead of the place card.
var _card_cam_pos := Vector2.INF
var _card_cam_zoom := Vector2.ONE


## The place card is for a resting mouse: while the view glides (an event
## scene, a pan) it stays hidden instead of flicking from place to place, and a
## battle's shake of the view does not change the place under the mouse.
func _card_pid(pid: int) -> int:
	var moving: bool = camera.position != _card_cam_pos or camera.zoom != _card_cam_zoom
	_card_cam_pos = camera.position
	_card_cam_zoom = camera.zoom
	if pid <= 0 or moving:
		return 0
	if camera.offset != Vector2.ZERO:
		var still: int = map_view.province_at_world(get_global_mouse_position() - camera.offset)
		if still > 0:
			return still
	return pid


func _civ_hover(pid: int, at_screen := Vector2(-1, -1)) -> bool:
	if not in_game or not sim.civ.on():
		return false
	if unit_layer.hover_pid != pid:
		unit_layer.hover_pid = pid
		unit_layer.queue_redraw()
	var u := unit_layer.selected_unit()
	if u.is_empty() or pid <= 0 or int(u["n"]) != sim.player or not (unit_layer.reach.get("attack", {}) as Dictionary).has(pid):
		ui.hide_combat_preview()
		return false
	var p: Dictionary = sim.civ.preview(u, pid)
	if p.is_empty():
		ui.hide_combat_preview()
		return false
	ui.show_combat_preview(u, p, at_screen)
	return true


# ================================================================== screenshots

## Screenshot only: every land army of ours sets out for the nearest enemy army.
func _shot_attack(nid: int) -> void:
	var targets := []
	for u in sim.units:
		if sim.diplomacy.at_war_with(nid, int(u["n"])) and not sim.military.is_naval(u):
			targets.append(int(u["p"]))
	if targets.is_empty():
		return
	for u in sim.military.land_units_of(nid):
		var best := 0
		var bd := INF
		var here: Vector2 = sim.map.get_province(int(u["p"]))["center"]
		for t in targets:
			var dd := here.distance_to(sim.map.get_province(int(t))["center"])
			if dd < bd:
				bd = dd
				best = t
		if best > 0:
			sim.military.order_move(int(u["id"]), best)

## Screenshots with --census: how busy the screen is for a new player.
## Counts the numbers and words in visible labels and the buttons one can press.
func _census() -> void:
	var nums := 0
	var labels := 0
	var buttons := 0
	var rx := RegEx.create_from_string("[0-9][0-9,.]*")
	var view := get_viewport().get_visible_rect()
	var stack: Array[Node] = [get_tree().root]
	var found := []
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		if not (n is Control) or not (n as Control).is_visible_in_tree():
			continue
		var c := n as Control
		if not view.intersects(c.get_global_rect()):
			continue
		var t := ""
		if c is Label:
			t = (c as Label).text
		elif c is RichTextLabel:
			t = (c as RichTextLabel).get_parsed_text()
		elif c is Button:
			buttons += 1
			t = (c as Button).text
		if t.strip_edges() != "":
			labels += 1
			var k := rx.search_all(t).size()
			nums += k
			if k > 0:
				found.append(t.replace("\n", " ").left(40))
	print("CENSUS numbers=%d texts=%d buttons=%d" % [nums, labels, buttons])
	for f in found:
		print("  NUM ", f)


func _save_screenshot(path: String) -> void:
	var opts := {}
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--") and "=" in a:
			var kv := a.trim_prefix("--").split("=", true, 1)
			opts[kv[0]] = kv[1]
	var screen: String = opts.get("screen", "game")
	if screen != "menu":
		_on_start("res://data/scenarios/%s.json" % opts.get("scen", "ancient"))
		var n := sim.nation_by_tag(opts.get("nation", ""))
		if screen == "pick":
			if opts.has("people"):
				ui.pick_eth = String(opts["people"])
				ui._pick_make_pins()
				ui.refresh_pick()
				var pl := sim.ethnicity.playable(ui.pick_eth)
				if not pl.is_empty():
					camera.position = map_data.get_province(sim.nation(int(pl[0])).capital)["center"]
					camera.clamp_view()
			if n != null:
				_click(n.capital)
		else:
			_on_nation_chosen(n.id if n != null else 0)
			if opts.has("war") and n != null:
				var foe := sim.nation_by_tag(String(opts["war"]))
				if foe != null and opts.get("dialog", "") != "wargoal":
					sim.diplomacy.declare_war(n.id, foe.id)
				if foe != null and opts.has("occupy"):
					# screenshot only: our armies hold the foe's provinces nearest our capital
					var home: Vector2 = sim.map.get_province(n.capital)["center"]
					var theirs := Array(sim.provinces_of(foe.id))
					theirs.sort_custom(func(a, b): return (sim.map.get_province(a)["center"] as Vector2).distance_to(home) < (sim.map.get_province(b)["center"] as Vector2).distance_to(home))
					for pid in theirs.slice(0, int(opts["occupy"])):
						sim.controller[pid] = n.id
					map_view.refresh_controllers()
			if opts.has("techs") and n != null:
				# screenshot only: open these techs (and re-arm the old units with --rearm)
				for tid in String(opts["techs"]).split(","):
					n.techs[tid] = true
				if opts.has("rearm"):
					n.gold += 3000.0
					UnitLines.upgrade_units(sim, n, sim.military.units_of(n.id))
			if opts.has("stance") and n != null:
				for u in sim.military.land_units_of(n.id):
					u["st"] = String(opts["stance"])
			for i in int(opts.get("turns", "0")):
				_end_turn(false)
				ui._clear(ui._dialog_layer)
			if opts.has("navaldemo") and n != null:
				preload("res://scripts/sim/naval_demo.gd").setup(sim, n)
			if sim.realtime and opts.has("days"):
				ui.no_moments = true
				if opts.has("attack") and n != null:
					# screenshot only: our armies march on the enemy's nearest held province
					_shot_attack(n.id)
				if opts.has("nopeace"):
					sim.ai.no_peace = true
				if opts.has("army") and n != null and opts.has("war"):
					# screenshot only: all our land units as one army on the front against the foe
					var foe3 := sim.nation_by_tag(String(opts["war"]))
					var ids3 := []
					for u in sim.military.land_units_of(n.id):
						ids3.append(int(u["id"]))
					var a3 := sim.fronts.create(n.id, ids3)
					sim.fronts.set_front(a3, foe3.id)
					if opts.has("arrow"):
						var tg := foe3.capital
						if String(opts["arrow"]) != "cap":
							tg = int(opts["arrow"])
						sim.fronts.set_arrow(a3, tg)
					ui.army_bar.sel = int(a3["id"])
				if opts.has("allfronts"):
					unit_layer.show_all_fronts = true
				for i in int(opts["days"]):
					if opts.has("autoplayer") and n != null and (sim.day % 7) == (n.id % 7):
						sim.fronts.ai_run(n)     # screenshot only: our armies fight as the computer would
					_rt_day()
					if opts.get("focus", "") == "battle" and i >= 6:
						var mine_fight := false
						for f in sim.campaign.fights:
							if int(f["an"]) == n.id or int(f["dn"]) == n.id:
								mine_fight = int(f["days"]) >= 2
						if mine_fight:
							break
				print("shot day ", sim.day, " fights ", sim.campaign.fights.size())
				if opts.has("army") and ui.army_bar.sel > 0:
					if opts.get("launch", "") == "1":
						sim.fronts.launch(sim.fronts.army(ui.army_bar.sel))
						for k in 6:
							_rt_day()
					_army_command("select", ui.army_bar.sel)
				ui._clear(ui._dialog_layer)
				ui._moment_pick = {}
				if ui._moment_view != null and is_instance_valid(ui._moment_view):
					ui._moment_view.free()
				ui._moment_view = null
				if opts.get("designer", "") == "1":
					ui.army_bar._designer(ui.army_bar.sel)
				if opts.has("hist"):
					sim.politics.fire_event(n, sim.politics.event_by_id(String(opts["hist"])))
					ui.show_next_event()
				sim.day_frac = float(opts.get("frac", "0.5"))
				if opts.get("tactic", "") == "1":
					_tactic_shot(n)
				if opts.get("focus", "") == "battle" and not sim.campaign.fights.is_empty():
					var bf: Dictionary = sim.campaign.fights[0]
					for f in sim.campaign.fights:
						if int(f["an"]) == n.id or int(f["dn"]) == n.id:
							bf = f
							break
					_center_on(int(bf["pid"]), true)
					_click(int(bf["pid"]))
					print("shot battle at ", bf["pid"], " day ", bf["days"])
				_refresh_map()
				ui.refresh()
			if opts.has("clock"):
				ui.autoplay = String(opts["clock"]) == "run"
				ui.rt_speed = int(opts.get("speed", "3"))
				ui._sync_speed()
				ui.refresh_clock()
			if opts.has("fleetdemo") and sim.player_nation() != null:      # screenshot only: a fleet picked, its card shown
				var fdf := int(preload("res://scripts/sim/fleets.gd").demo(sim, sim.player_nation()))
				if fdf > 0 and ui.fleet_bar != null:
					ui.fleet_bar._pick_fleet(fdf)
					var fds: Array = preload("res://scripts/sim/fleets.gd").ships_of(sim, sim.player, fdf)
					if not fds.is_empty():
						_center_on.call_deferred(int(fds[0]["p"]), true)
			if opts.has("seademo") and sim.player_nation() != null:      # screenshot only: an army at sea as a boat, a warship beside it
				var sdm: Array = preload("res://scripts/sim/fleets.gd").boat_demo(sim, sim.player_nation())
				if not sdm.is_empty():
					ui.picked_units.clear()
					ui.picked_units[int(sdm[1] if String(opts["seademo"]) == "2" else sdm[0])] = true
					_center_on.call_deferred(int(sdm[2]), true)
					if ui.fleet_bar != null:
						ui.fleet_bar._changed()
			if opts.has("busy") and sim.player_nation() != null:
				_shot_busy()      # screenshot only: work under way in our towns (progress chips, cranes)
			if opts.has("eventscene") and event_cam != null:
				_shot_event_scene()
			if opts.has("select"):
				var sp := String(opts["select"])
				var spid := int(sp) if sp.is_valid_int() else 0
				if sp == "capital" and sim.player_nation():
					spid = sim.player_nation().capital
				elif sp == "army" and sim.player_nation():
					var best := 0
					var counts := {}
					for u in sim.military.land_units_of(sim.player_nation().id):
						var up := int(u["p"])
						counts[up] = int(counts.get(up, 0)) + 1
						if best == 0 or int(counts[up]) > int(counts[best]):
							best = up
					spid = best
				_click(spid)
			if opts.has("settlemulti") and sim.player_nation() != null:
				var smp := ui.settle_pick().shot_demo()      # screenshot only: several lands picked to settle
				if smp > 0:
					_center_on(smp, true)
					_click(smp)
			if opts.has("dragdemo"):
				_shot_drag(String(opts["dragdemo"]))
			if opts.has("builddemo"):
				var bdp := ui.build_pick().shot_demo()      # screenshot only: the build screen, market picked
				if bdp > 0:
					_center_on(bdp, true)
			if opts.has("fbdemo"):
				# screenshot only: the first army falls back; a few days on, its line and the walk back show
				var fba: Array = sim.fronts.armies_of(sim.player)
				if not fba.is_empty():
					sim.fronts.set_fallback(fba[0], true)
					for _i in int(opts["fbdemo"]):
						sim.advance_day()
					var fbl: Array = sim.fronts.army_fallback(fba[0])
					if not fbl.is_empty():
						_center_on(int(fbl[fbl.size() / 2]), true)
			_shot_hover = -1
			if opts.has("exile") and sim.player_nation() != null:
				# screenshot only: the player's land passes to a neighbour and the court goes abroad
				var me := sim.player_nation()
				var taker := sim.nation_by_tag(String(opts["exile"]))
				if taker != null:
					sim.nations.transfer(sim.provinces_of(me.id), taker.id)
					for pid in sim.provinces_of(taker.id):
						sim.controller[pid] = taker.id
					sim.politics.go_into_exile(me)
					me.gold = 600.0
					_refresh_map()
					ui.refresh()
			if sea_layer != null:
				sea_layer.set("no_mouse", true)     # screenshots: the parked cursor shows no sea card
				if opts.has("seatip"):               # ...unless asked for one at x,y on the map
					var st := String(opts["seatip"]).split(",")
					if st.size() == 2:
						sea_layer.set("pin_tip", Vector2(float(st[0]), float(st[1])))
			if opts.has("hover"):
				var hv := String(opts["hover"])
				_shot_hover = int(hv) if hv.is_valid_int() else (sim.player_nation().capital if sim.player_nation() else 0)
			if opts.has("seacross") and sim.player_nation() != null:
				_shot_sea_cross(sim.player_nation())     # screenshot only: an army's march over the sea
			if opts.has("civparade") and sim.player_nation() != null:
				# screenshot only: one of every kind, standing in our provinces
				var pm := sim.player_nation()
				for u in sim.military.units_of(pm.id):
					u["hp"] = 0.0
				sim.military._remove_dead()
				# provinces near the capital, far enough apart that no two tokens touch
				var home: Vector2 = sim.map.get_province(pm.capital)["center"]
				var cand := []
				for q in range(1, sim.map.provinces.size()):
					var pv: Dictionary = sim.map.get_province(q)
					if pv.is_empty() or pv.get("water", false):
						continue
					var dd: float = (pv["center"] as Vector2).distance_to(home)
					if dd < 260.0:
						cand.append([dd, q])
				cand.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
				var spots := []
				for e in cand:
					var cq: Vector2 = sim.map.get_province(int(e[1]))["center"]
					var ok := true
					for s in spots:
						if cq.distance_to(sim.map.get_province(int(s))["center"]) < 36.0:
							ok = false
							break
					if ok:
						spots.append(int(e[1]))
				var hp_steps := [100.0, 85.0, 60.0, 35.0]
				var i := 0
				for t in sim.rules.units.size():
					var d: Dictionary = sim.rules.units[t]
					if d.get("era") != "ancient":
						continue
					var at := 0
					while i < spots.size():
						var q: int = spots[i]
						i += 1
						if d.get("naval", false) == bool(sim.map.get_province(q).get("coastal", false)) or not d.get("naval", false):
							at = q
							break
					if at == 0:
						continue
					var nu := sim.military._new_unit(pm.id, t, at)
					nu["p"] = at
					nu["hp"] = hp_steps[t % hp_steps.size()]
					nu["lvl"] = t % 3
					var pc: Vector2 = sim.map.get_province(at)["center"]
					print("PARADE %s %d %d" % [String(d.get("id", "")), int(pc.x), int(pc.y)])
				sim.military.mark_dirty()
				_after_world_change()
			if opts.has("civstage"):
				_shot_hover = _civ_stage(String(opts["civstage"]))
				if opts.has("civpromo"):
					var pu := unit_layer.selected_unit()
					if not pu.is_empty():
						pu["lvl"] = 2
						pu["xp"] = 50
						pu["perks"] = ["shieldwall"]
						pu["promo"] = 1
				if opts.has("civhit") and _shot_hover > 0:
					var hu := unit_layer.selected_unit()
					if not hu.is_empty():
						if opts.has("civatk"):
							# screenshots: strike with another kind of unit (archer, cavalry...)
							for ti in sim.rules.units.size():
								if String(sim.rules.units[ti]["id"]) == String(opts["civatk"]):
									hu["t"] = ti
						if opts.has("civfoehp"):
							var fv := sim.civ.land_unit_at(_shot_hover)
							if not fv.is_empty():
								fv["hp"] = float(String(opts["civfoehp"]))
						unit_layer.forget_moves()
						unit_layer.pull_hits()
						unit_layer._fx.clear()
						sim.civ.attack(hu, _shot_hover)
						unit_layer.fx_freeze = float(String(opts["civhit"]))
						unit_layer.refresh_reach()
						_shot_hover = -1
				if opts.has("civwalk"):
					# a unit half way along its walk to the next free province
					var wu := unit_layer.selected_unit()
					if not wu.is_empty():
						var r := sim.civ.reachable(wu)
						var far := 0
						var fd := 0.0
						var w0: Vector2 = map_data.get_province(int(wu["p"]))["center"]
						for q in r["ends"]:
							var dq: float = (map_data.get_province(int(q))["center"] as Vector2).distance_to(w0)
							if dq > fd and dq < unit_layer.SLIDE_MAX:
								fd = dq
								far = int(q)
						if far > 0:
							sim.civ.move_to(wu, far, r)
							unit_layer.slide_freeze = float(String(opts["civwalk"]))
							sim.units_changed.emit()
							_shot_hover = -1
				if opts.has("civpath"):
					# screenshots: the road to the farthest province the picked unit can reach
					var pu2 := unit_layer.selected_unit()
					if not pu2.is_empty():
						var r2 := sim.civ.reachable(pu2)
						var far2 := 0
						var fd2 := 0.0
						var w2: Vector2 = map_data.get_province(int(pu2["p"]))["center"]
						for q in r2["ends"]:
							var dq2: float = (map_data.get_province(int(q))["center"] as Vector2).distance_to(w2)
							if dq2 > fd2:
								fd2 = dq2
								far2 = int(q)
						unit_layer.hover_pid = far2
						unit_layer.refresh_reach()
						_shot_hover = -1
				if opts.get("civselect", "") == "1":
					var su := unit_layer.selected_unit()
					if not su.is_empty():
						_click(int(su["p"]))
						_shot_hover = -1
			if opts.has("focus"):
				var fn := sim.nation_by_tag(String(opts["focus"]))
				if fn != null:
					ui.focus_nation = fn.id
			if opts.has("tab"):
				ui._tab_index = int(opts["tab"])
				ui.refresh()
				ui.open_drawer(ui._tabs.get_tab_title(ui._tabs.current_tab))
			if opts.has("open"):
				var ow := String(opts["open"])
				var pn := sim.player_nation()
				if ow == "route_demo" and pn != null:
					# screenshot only: one 노선 step done, the next under way
					for k in 2:
						var av: Array = sim.politics.available_nodes(pn)
						if av.is_empty() or not sim.politics.start_node(pn, String(av[0]["id"])):
							break
						if k == 0:
							pn.route_done.append(pn.route_node)
							pn.route_node = ""
					pn.route_progress = 1
					ow = "route"
				ui.open_tree(ow)
			if opts.has("stress"):
				# a nation in trouble, to show the alerts: low stability, debt, an enemy at the gates
				var me := sim.player_nation()
				me.stability = 18.0
				me.discontent = 62.0
				me.gold = -40.0
				var foes := sim.neighbor_nations(me.id, false).keys()
				if not foes.is_empty():
					sim.diplomacy.declare_war(int(foes[0]), me.id)
					for u in sim.military.units_of(int(foes[0])).slice(0, 2):
						u["p"] = sim.neighbors_of(me.capital)[0]
					sim.military.mark_dirty()
				_end_turn(false)
				if opts.get("stress", "") != "big":
					ui._clear(ui._dialog_layer)
				ui.refresh()
			if opts.has("tip"):
				# open the coloured tooltip of a control, as hovering would
				var target: Control = null
				var which := String(opts["tip"])
				if which.begins_with("stat"):
					target = ui._top_stats.get_child(int(which.substr(4)))
				elif which.begins_with("alert"):
					target = ui._alert_row.get_child(int(which.substr(5)))
				if target != null:
					await get_tree().process_frame
					var tip := RichTip.make(target.tooltip_text)
					var pc := PanelContainer.new()
					pc.theme = ui.root.theme
					pc.theme_type_variation = "TooltipPanel"
					pc.add_child(tip)
					pc.position = target.global_position + Vector2(0, target.size.y + 6)
					ui._dialog_layer.add_child(pc)
			if opts.get("dialog", "") == "battle":
				var me2 := sim.player_nation()
				for bi in range(sim.battles.size() - 1, -1, -1):
					var r: Dictionary = sim.battles[bi]
					if me2 != null and (int(r["a"]["nid"]) == me2.id or int(r["d"]["nid"]) == me2.id):
						ui.show_battle(r)
						break
			elif opts.get("dialog", "") == "chronicle":
				ui._show_chronicle()
			elif opts.get("dialog", "") == "nation" and sim.nation_by_tag(String(opts.get("focus", ""))) != null:
				NationCard.open(ui, sim.nation_by_tag(String(opts["focus"])).id)
			elif opts.get("dialog", "") in ["people_chronicle", "epilogue"]:
				# screenshot only: a people's story so far, written the way play writes it
				var me3 := sim.player_nation()
				var eth := sim.ethnicity
				if me3 != null and eth.chronicle.size() <= 1:
					eth.set_player(eth.of_nation(me3.id))
					eth.chron_begin(me3.id)
					var foe3 := sim.nation_by_tag("HAN")
					eth.on_notify("%s %s에 선전포고했습니다" % [Simulation.jo(foe3.name, "가"), me3.name], "war", [foe3.id, me3.id], "war_declared")
					for i in 5:
						sim.end_turn()
					eth.on_notify("%s %s 강화: 땅 2곳을 내줌" % [Simulation.jo(me3.name, "와"), foe3.name], "peace", [me3.id, foe3.id], "")
					var old3 := me3.name
					me3.name = "고구려"
					eth.record_rename(me3.id, old3, "dynasty")       # screenshot only: no banner
				if opts.get("dialog", "") == "epilogue":
					ui.show_epilogue("time")
				else:
					ui.show_people_chronicle()
			elif opts.get("dialog", "") == "unitguide":
				ui.show_unit_guide()
			elif opts.get("dialog", "") == "wargoal":
				var foe2 := sim.nation_by_tag(String(opts.get("war", "")))
				if foe2 != null:
					ui._confirm_war(sim.player_nation(), foe2)
			elif opts.get("dialog", "") in ["offer", "tactical"]:
				# make sure a battle is waiting: march the biggest army into an enemy neighbour
				if sim.military.pending.is_empty():
					_stage_battle()
				if opts.get("dialog", "") == "offer":
					ui.offer_next_battle()
				elif not sim.military.pending.is_empty():
					ui._command_battle(sim.military.pending[0])
					var view: TacticalView = ui._dialog_layer.get_child(ui._dialog_layer.get_child_count() - 1)
					if opts.has("field"):
						# screenshot only: try other ground, e.g. --field=hill,forest,town
						view.tb.field = Array(String(opts["field"]).split(","))
						view.tb.ford = -1
						view._setup_field(view.field_rect.material)
					for r in int(opts.get("rounds", "0")):
						view._play_round()
						view.anim = float(opts.get("anim", "1.0"))
					view.hold_frame = opts.has("anim")
					if opts.has("pick"):
						for b in view.tb.side_blocks(view.me):
							view.sel = int(b["id"])
							break
					view._refresh()
			elif opts.get("dialog", "") == "menu":
				ui._show_game_menu()
			elif opts.get("dialog", "") == "credits":
				ui.show_credits()
			elif String(opts.get("dialog", "")).begins_with("hint-"):
				ui.start_hints()
				ui.hints.show_hint(String(opts["dialog"]).substr(5))
			elif opts.get("dialog", "") == "epilogue":
				sim.year = Legacy.END_YEAR
				ui.show_epilogue("time")
			elif opts.get("dialog", "") == "era":
				ui.show_era_change()
			elif opts.get("dialog", "") == "event":
				sim.politics.fire_event(sim.player_nation(), sim.rules.events[clampi(int(opts.get("event", "0")), 0, sim.rules.events.size() - 1)])
				ui.show_next_event()
	if opts.has("mode"):
		_set_mode(int(opts["mode"]))
	if opts.has("view"):
		var v: PackedFloat64Array = opts["view"].split_floats(",")
		camera.position = Vector2(v[0], v[1])
		camera.zoom = Vector2.ONE * v[2]
		camera.clamp_view()
	elif opts.has("zoom"):
		camera.zoom = Vector2.ONE * float(opts["zoom"])
		camera.clamp_view()
	for i in 8:
		await get_tree().process_frame
	# nation names are placed a few per frame while the zoom settles
	for i in 200:
		if labels._queue.is_empty():
			break
		await get_tree().process_frame
	if opts.has("guide_units"):
		ui.show_unit_guide()
	if opts.get("menu", "") == "1":
		ui._show_game_menu()
		for i in 4:
			await get_tree().process_frame
	if opts.has("hint"):
		ui.start_hints()
		ui.hints.show_hint(String(opts["hint"]))
		for i in 4:
			await get_tree().process_frame
	if opts.has("thinking"):
		ui.thinking(true)
	if opts.has("triumph"):
		ui.triumph("비잔티온 함락", "오드리사이 트라키아의 도시가 우리 것이 되었습니다", opts["triumph"] == "1")
		var t_end := Time.get_ticks_msec() + 700
		while Time.get_ticks_msec() < t_end:
			await get_tree().process_frame
	if opts.has("bench"):
		await _game_bench(String(opts["bench"]))
		get_tree().quit()
		return
	if opts.has("moment"):
		var foe := sim.nation(int(sim.diplomacy.at_war_with_list(sim.player)[0])) if not sim.diplomacy.at_war_with_list(sim.player).is_empty() else sim.player_nation()
		var me := sim.player_nation()
		var pid := foe.capital
		var place := sim.place_name(pid)
		var samples := {
			"war": {"title": "%s의 선전포고" % foe.name, "sub": "%s 우리에게 선전포고했습니다 (목표: 영토 정복)" % Simulation.jo(foe.name, "가")},
			"capital_taken": {"title": "%s 함락" % place, "sub": "%s의 수도가 우리 손에 들어왔습니다" % foe.name},
			"capital_lost": {"title": "수도 %s 함락" % sim.place_name(me.capital), "sub": "%s에게 빼앗겼습니다. 되찾을 때까지 나라가 흔들립니다" % foe.name},
			"collapse_ours": {"title": "%s 멸망" % foe.name, "sub": "%s 무너졌습니다. 땅은 %s에게 넘어갔습니다" % [Simulation.jo(foe.name, "가"), me.name]},
			"wonder": {"title": "대등대 완성", "sub": "%s %s에 대등대를 완성했습니다. 명성 +12" % [Simulation.jo(me.name, "가"), sim.place_name(me.capital)]},
		}
		var k := String(opts["moment"])
		var mo: Dictionary = samples.get(k, samples["war"]).duplicate()
		mo["kind"] = k
		mo["pri"] = 90
		mo["pid"] = me.capital if k in ["capital_lost", "wonder"] else pid
		ui.show_moment(mo, float(opts.get("momentage", "1.6")))
		for i in 4:
			await get_tree().process_frame
	await RenderingServer.frame_post_draw
	if opts.has("uicheck"):
		var vs := get_viewport().get_visible_rect().size
		print("UICHECK size %dx%d scale %.2f" % [int(vs.x), int(vs.y), get_tree().root.content_scale_factor])
		for line in UiAudit.run(ui._hud):
			print("UICHECK ", line)
		print("UICHECK end")
		if opts.has("uidump"):
			for nm in String(opts["uidump"]).split(","):
				UiAudit.dump(ui._hud, nm)
	get_viewport().get_texture().get_image().save_png(path)
	print("screenshot saved: ", path)
	if "--census" in OS.get_cmdline_user_args():
		_census()
	get_tree().quit()


# ================================================================== benchmark

func _start_benchmark() -> void:
	if _bench_active:
		return
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	_bench_active = true
	_bench_time = 0.0
	_bench_frames = PackedFloat32Array()
	var w := float(map_data.width)
	var h := float(map_data.height)
	_bench_path = [
		Vector3(w * 0.5, h * 0.5, 0.0), Vector3(w * 0.52, h * 0.22, 1.5),
		Vector3(w * 0.85, h * 0.33, 4.0), Vector3(w * 0.99, h * 0.20, 2.0),
		Vector3(w * 1.25, h * 0.55, 1.0), Vector3(w * 1.5, h * 0.5, 0.0),
	]
	ui.toast("성능 측정 중 (%d초)" % int(BENCH_SECONDS))


func _step_benchmark(delta: float) -> void:
	_bench_frames.append(delta)
	_bench_time += delta
	var t := clampf(_bench_time / BENCH_SECONDS, 0.0, 1.0) * (_bench_path.size() - 1)
	var i := mini(int(t), _bench_path.size() - 2)
	var a := _bench_path[i]
	var b := _bench_path[i + 1]
	var f := smoothstep(0.0, 1.0, t - i)
	var p := a.lerp(b, f)
	camera.position = Vector2(p.x, p.y)
	camera.zoom = Vector2.ONE * camera.min_zoom() * pow(2.0, p.z)
	camera.clamp_view()
	if _bench_time >= BENCH_SECONDS:
		_finish_benchmark()


func _finish_benchmark() -> void:
	_bench_active = false
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED)
	var frames := _bench_frames.duplicate()
	frames.sort()
	var total := 0.0
	for d in frames:
		total += d
	var avg_fps := frames.size() / total
	var worst := frames.slice(int(frames.size() * 0.99))
	var worst_avg := 0.0
	for d in worst:
		worst_avg += d
	worst_avg /= maxf(worst.size(), 1)
	var msg := "성능 측정 결과: 평균 %.0f FPS, 최저 1%% %.0f FPS, 최장 프레임 %.1f ms (%d프레임)" % [
		avg_fps, 1.0 / maxf(worst_avg, 0.0001), frames[-1] * 1000.0, frames.size()]
	print(msg)
	print("renderer: %s / %s" % [RenderingServer.get_video_adapter_name(), RenderingServer.get_current_rendering_method()])
	ui.toast(msg)
	if _bench_quit:
		get_tree().quit()



# ================================================================== in-game benchmark

## Frames over a stretch of play, with where the time went:
##   --bench=pan   the camera flies over the Mediterranean at three zooms
##   --bench=turn  three turns ended with the map watching, then their replay
## Real time under load: wars between the bigger neighbours, then a few
## seconds at each speed. Prints the frame times and, for the worst frames,
## what they spent their time on.
func _rt_bench() -> void:
	var nwars := 15
	var secs := 8.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--wars="):
			nwars = int(a.trim_prefix("--wars="))
		if a.begins_with("--secs="):
			secs = float(a.trim_prefix("--secs="))
	var ns := sim.alive_nations()
	ns.sort_custom(func(x, y): return sim.provinces_of(x.id).size() > sim.provinces_of(y.id).size())
	var made := 0
	for n in ns:
		if made >= nwars:
			break
		if not sim.diplomacy.at_war_with_list(n.id).is_empty():
			continue
		for p in sim.provinces_of(n.id):
			var hit := false
			for q in sim.neighbors_of(p):
				var o: int = sim.controller[q]
				if o > 0 and o != n.id and sim.diplomacy.at_war_with_list(o).is_empty():
					sim.diplomacy.declare_war(n.id, o)
					made += 1
					hit = true
					break
			if hit:
				break
	var at_war := 0
	for n in sim.alive_nations():
		if not sim.diplomacy.at_war_with_list(n.id).is_empty():
			at_war += 1
	print("RTBENCH wars declared %d, nations at war %d, units %d" % [made, at_war, sim.units.size()])
	ui.no_moments = true
	var speeds := [1, 2, 3, 4, 5]
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--speeds="):
			speeds = Array(a.trim_prefix("--speeds=").split(",")).map(func(x): return int(x))
	for sp in speeds:
		ui.rt_speed = sp
		ui.autoplay = true
		ui._sync_speed()
		var frames := PackedFloat32Array()
		var tot := {}
		var worst := []      # [ms, day, {key: us}]
		Prof.on = true
		var d0 := sim.day
		var t := 0.0
		while t < secs:
			Prof.reset()
			var f0 := Time.get_ticks_usec()
			await get_tree().process_frame
			var ms := float(Time.get_ticks_usec() - f0) / 1000.0
			t += ms / 1000.0
			frames.append(ms)
			for k in Prof.acc:
				tot[k] = int(tot.get(k, 0)) + int(Prof.acc[k])
			ui._clear(ui._dialog_layer)
			ui.autoplay = true
			if worst.size() < 4 or ms > float(worst[-1][0]):
				worst.append([ms, sim.day, Prof.acc.duplicate()])
				worst.sort_custom(func(x, y): return float(x[0]) > float(y[0]))
				if worst.size() > 4:
					worst.pop_back()
		Prof.on = false
		var sorted := frames.duplicate()
		sorted.sort()
		var n := sorted.size()
		var over := 0
		for m in frames:
			if m > 33.3:
				over += 1
		print("RTBENCH speed %d: %d frames, %d days, avg %.1f ms, p95 %.1f, p99 %.1f, worst %.1f, over 33ms %d" % [sp, n, sim.day - d0,
			float(Array(frames).reduce(func(a, b): return a + b, 0.0)) / maxf(n, 1), sorted[int(n * 0.95)], sorted[int(n * 0.99)], sorted[n - 1], over])
		var tk := tot.keys()
		tk.sort_custom(func(x, y): return int(tot[x]) > int(tot[y]))
		var tparts := []
		for k in tk.slice(0, 14):
			tparts.append("%s %.0f" % [k, float(tot[k]) / 1000.0])
		print("RTBENCH   total ms: ", ", ".join(tparts))
		for w in worst:
			var acc: Dictionary = w[2]
			var keys := acc.keys()
			keys.sort_custom(func(x, y): return int(acc[x]) > int(acc[y]))
			var parts := []
			for k in keys.slice(0, 7):
				parts.append("%s %.1f" % [k, float(acc[k]) / 1000.0])
			print("RTBENCH   worst %.1f ms (day %d): %s" % [float(w[0]), int(w[1]), ", ".join(parts)])
	get_tree().quit()


func _game_bench(kind: String) -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	var vp_rid := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp_rid, true)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--fx="):
			DisplayPrefs._ints["effects"] = int(a.trim_prefix("--fx="))
			map_view.set_quality(DisplayPrefs.effects())
		if a.begins_with("--hide="):
			for w in a.trim_prefix("--hide=").split(","):
				match w:
					"map": map_view.visible = false
					"cities": city_layer.visible = false
					"labels": labels.visible = false
					"units": unit_layer.visible = false
					"hud": ui.visible = false
	for i in 30:
		await get_tree().process_frame
	if kind == "rt":
		await _rt_bench()
		return
	if kind == "turn":
		var ms := []
		for i in 3:
			var t0 := Time.get_ticks_msec()
			Prof.on = true
			Prof.reset()
			_end_turn(false)
			print(Prof.report(1))
			ms.append(Time.get_ticks_msec() - t0)
			ui._clear(ui._dialog_layer)
			await _bench_frames_for(3.0, vp_rid, "after turn %d (%d ms to compute)" % [i + 1, ms[-1]])
		return
	var home: Vector2 = map_data.get_province(sim.player_nation().capital)["center"]
	var legs := [[home + Vector2(-900, 200), 1.0], [home + Vector2(700, -150), 1.0],
		[home + Vector2(-300, 120), 2.5], [home + Vector2(400, -60), 2.5],
		[home + Vector2(-120, 40), 4.5], [home + Vector2(160, -30), 4.5]]
	for z in [1.0, 2.5, 4.5]:
		var path := legs.filter(func(l): return float(l[1]) == z)
		var a: Vector2 = path[0][0]
		var b: Vector2 = path[1][0]
		camera.zoom = Vector2.ONE * z
		var frames := PackedFloat32Array()
		var cpu := 0.0
		var gpu := 0.0
		Prof.on = true
		Prof.reset()
		var t := 0.0
		while t < 4.0:
			var f := 0.5 - 0.5 * cos(t / 4.0 * TAU)
			camera.position = a.lerp(b, f)
			camera.clamp_view()
			await get_tree().process_frame
			var d := get_process_delta_time()
			t += d
			frames.append(d)
			cpu += RenderingServer.viewport_get_measured_render_time_cpu(vp_rid) + RenderingServer.get_frame_setup_time_cpu()
			gpu += RenderingServer.viewport_get_measured_render_time_gpu(vp_rid)
		_bench_print("pan at zoom %.1f" % z, frames, cpu, gpu)
		Prof.on = false
	# zooming in and out over the capital
	var frames2 := PackedFloat32Array()
	Prof.on = true
	Prof.reset()
	var t2 := 0.0
	var cpu2 := 0.0
	var gpu2 := 0.0
	camera.position = home
	while t2 < 4.0:
		camera.zoom = Vector2.ONE * (1.0 + 3.5 * (0.5 - 0.5 * cos(t2 / 4.0 * TAU)))
		camera.clamp_view()
		await get_tree().process_frame
		var d := get_process_delta_time()
		t2 += d
		frames2.append(d)
		cpu2 += RenderingServer.viewport_get_measured_render_time_cpu(vp_rid) + RenderingServer.get_frame_setup_time_cpu()
		gpu2 += RenderingServer.viewport_get_measured_render_time_gpu(vp_rid)
	_bench_print("zoom in and out", frames2, cpu2, gpu2)
	Prof.on = false


func _bench_frames_for(secs: float, vp_rid: RID, what: String) -> void:
	var frames := PackedFloat32Array()
	Prof.on = true
	Prof.reset()
	var t := 0.0
	var cpu := 0.0
	var gpu := 0.0
	while t < secs:
		await get_tree().process_frame
		var d := get_process_delta_time()
		t += d
		frames.append(d)
		cpu += RenderingServer.viewport_get_measured_render_time_cpu(vp_rid) + RenderingServer.get_frame_setup_time_cpu()
		gpu += RenderingServer.viewport_get_measured_render_time_gpu(vp_rid)
	_bench_print(what, frames, cpu, gpu)
	Prof.on = false


func _bench_print(what: String, frames: PackedFloat32Array, cpu: float, gpu: float) -> void:
	var n := frames.size()
	var total := 0.0
	for d in frames:
		total += d
	var sorted := frames.duplicate()
	sorted.sort()
	print("BENCH %s: %d frames, avg %.1f ms (%.0f fps), worst %.1f ms, render cpu %.2f ms, gpu %.2f ms" % [
		what, n, total / maxf(n, 1) * 1000.0, n / maxf(total, 0.0001), sorted[-1] * 1000.0, cpu / maxf(n, 1), gpu / maxf(n, 1)])
	print("BENCH   draw calls %d, objects %d, primitives %d, video memory %.0f MB (textures %.0f MB)" % [
		int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
		int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)),
		int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)),
		Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0,
		Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / 1048576.0])
	print(Prof.report(n))



# ================================================================== mouse drags
#
# A left press on the map waits to see whether it is a click or a drag. A click
# does what it always did (pick a province, answer an army tool). A drag:
#   from empty map         a box that picks our divisions (Shift adds)
#   from a division in an army   an offensive arrow, dropped on enemy land
#   from a division in no army   a move order, dropped on any province
#   with '전선 긋기' armed      paints the stretch of border the army holds
#   with '후퇴선' armed         paints the line it falls back to
# Esc while the button is held cancels.

const DRAG_START := 8.0      ## screen pixels the mouse moves before a press is a drag
const UNIT_GRAB := 26.0      ## screen pixels from a division that count as grabbing it

var drag_layer: DragLayer
var _l_down := false
var _l_drag := false
var _l_press := Vector2.ZERO     ## screen
var _l_world := Vector2.ZERO     ## map
var _l_kind := ""
var _l_army := 0
var _l_stroke: Array = []        ## provinces passed, in order
var _l_last_world := Vector2.ZERO
var _l_double := false
var _l_shift := false


func _drag_ok() -> bool:
	return in_game and not picking and sim.realtime and sim.player != 0 and not sim.civ.on() \
			and sim.era_rule("war_mode") == "units" and not ui.has_dialog()


func _to_screen(world: Vector2) -> Vector2:
	return get_viewport().get_canvas_transform() * world


## The division of ours under the mouse, if any (the nearest within reach).
func _my_unit_near(screen: Vector2) -> Dictionary:
	# the mark drawn under the mouse first, as it is seen (stacks, spread armies)
	for uid in unit_layer.hit_ids(get_canvas_transform().affine_inverse() * screen, sim.player):
		var hu := sim.military.find_unit(int(uid))
		if not hu.is_empty():
			return hu
	var best := {}
	var bd := UNIT_GRAB
	var w := float(map_data.width)
	for u in sim.units:
		if int(u["n"]) != sim.player:
			continue
		var at := sim.campaign.visual_pos(u, sim.day_frac)
		for dx in [-w, 0.0, w]:
			var d := _to_screen(at + Vector2(dx, 0)).distance_to(screen)
			if d < bd:
				bd = d
				best = u
	return best


## A left click in a war picks units by their marks, not by the land under them:
## a mark picks what it stands for, a second click on a stack picks one division
## after another, Shift adds, a double click takes the whole army, and a click on
## empty land lets the pick go. Returns false when the click is for the land.
func _click_units(screen: Vector2) -> bool:
	var world := get_canvas_transform().affine_inverse() * screen
	var ids := []
	for uid in unit_layer.hit_ids(world, sim.player):
		if not sim.military.find_unit(int(uid)).is_empty():
			ids.append(int(uid))
	if ids.is_empty():
		var near := _my_unit_near(screen)
		if not near.is_empty():
			ids = [int(near["id"])]
	var sel := unit_layer.selected_ids
	if ids.is_empty():
		if sel.is_empty() or _l_shift:
			return false
		sel.clear()
		unit_layer.queue_redraw()
		ui.army_bar._sig = ""
		ui.army_bar.refresh()
		return true
	if WarStacks.on():
		# stack war: a click on any of our figures picks the whole stack of that province
		var pids := {}
		for i in ids:
			pids[int(sim.military.find_unit(i)["p"])] = true
		ids = []
		for p in pids:
			for u in _my_units_at(int(p)):
				if not sim.military.is_naval(u):
					ids.append(int(u["id"]))
		if ids.is_empty():
			return false
	elif _l_double:
		# the whole army of the division clicked
		var ar := int(sim.military.find_unit(ids[0]).get("ar", 0))
		if ar > 0 and not sim.fronts.army(ar).is_empty():
			ids = []
			for u in sim.fronts.units_in(sim.fronts.army(ar)):
				ids.append(int(u["id"]))
	elif not _l_shift and ids.size() > 1:
		# clicking the stack that is already picked: one division at a time
		var same := sel.size() == ids.size()
		for i in ids:
			if not sel.has(i):
				same = false
				break
		if same:
			ids = [ids[0]]
		elif sel.size() == 1 and ids.has(int(sel.keys()[0])):
			ids = [ids[(ids.find(int(sel.keys()[0])) + 1) % ids.size()]]
	if not _l_shift:
		sel.clear()
	var armies := {}
	for i in ids:
		sel[i] = true
		armies[int(sim.military.find_unit(i).get("ar", 0))] = true
	if armies.size() == 1 and int(armies.keys()[0]) > 0:
		ui.army_bar.sel = int(armies.keys()[0])
	if WarStacks.on():
		ui.toast("부대 %d개를 골랐습니다. 지도를 오른쪽 클릭하면 그리로 갑니다 (적의 땅이면 공격)" % sel.size())
	elif sel.size() == 1:
		var one := sim.military.find_unit(int(sel.keys()[0]))
		ui.toast("%s 하나를 골랐습니다. 오른쪽 클릭으로 보냅니다" % String(sim.military.unit_def(one).get("name", "사단")))
	else:
		ui.toast("사단 %d개를 골랐습니다. 다시 누르면 하나씩, 두 번 누르면 군 전체" % sel.size())
	unit_layer.queue_redraw()
	ui.army_bar._sig = ""
	ui.army_bar.refresh()
	return true


func _drag_press(mb: InputEventMouseButton) -> void:
	_l_down = true
	_l_drag = false
	_l_press = mb.position
	_l_world = get_canvas_transform().affine_inverse() * mb.position    # where the button went down, not a stale pointer
	_l_last_world = _l_world
	_l_stroke = []
	_l_army = 0
	_l_double = mb.double_click
	_l_shift = mb.shift_pressed or Input.is_key_pressed(KEY_SHIFT)
	if _army_pick in ["front", "fallback", "arrow"]:
		_l_kind = _army_pick
		_l_army = _army_pick_id
		return
	_l_kind = "box"
	var u := _my_unit_near(mb.position)
	if not u.is_empty() and not sim.military.is_naval(u):
		var ar := int(u.get("ar", 0))
		if ar > 0 and not sim.fronts.army(ar).is_empty():
			_l_kind = "arrow"
			_l_army = ar
			_l_world = sim.campaign.visual_pos(u, sim.day_frac)
		else:
			_l_kind = "move"
			if not unit_layer.selected_ids.has(int(u["id"])):
				_select_units_at(int(u["p"]))
			_l_world = sim.campaign.visual_pos(u, sim.day_frac)


var event_cam: Node


## 사건 장면 waits: not while the player is mid-drag, giving an order, or has a
## window, tree page or tactic card open.
func _event_cam_busy() -> bool:
	if not in_game or picking or ui.no_moments or _l_down or _army_pick != "":
		return true
	if ui._moment_view != null and is_instance_valid(ui._moment_view):
		return true    # a moment window holds the camera; it returns it itself
	if ui._hover_tip != null and is_instance_valid(ui._hover_tip) and ui._hover_tip.visible:
		return true    # the player is reading a place card: don't pull the map from under it
	if not unit_layer.selected_ids.is_empty():
		return true
	if _tactic_card != null and is_instance_valid(_tactic_card):
		return true
	if ui._tree != null and is_instance_valid(ui._tree) and ui._tree.visible:
		return true
	if ui._nation_panel != null and ui._nation_panel.visible:
		return true
	if ui._dialog_layer != null:
		for c in ui._dialog_layer.get_children():
			if c is CanvasItem and (c as CanvasItem).visible:
				return true
	return false


func _input(event: InputEvent) -> void:
	if not _l_down:
		return
	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if not _l_drag and mm.position.distance_to(_l_press) >= DRAG_START:
			_l_drag = true
			_drag_begin()
		if _l_drag:
			_drag_update(mm.position)
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed:
			_l_down = false
			get_viewport().set_input_as_handled()
			if _l_drag:
				_drag_finish(mb)
			else:
				drag_layer.clear()
				var pid := map_view.province_at_world(get_canvas_transform().affine_inverse() * _l_press)
				if _army_pick != "":
					_army_pick_at(pid)
				elif not _click_units(_l_press):
					_click(pid)


func _process_drag() -> void:
	# a release that never reached us (over a panel, outside the window) ends the drag
	if _l_down and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		_l_down = false
		if _l_drag:
			var fake := InputEventMouseButton.new()
			fake.position = get_viewport().get_mouse_position()
			_drag_finish(fake)
		else:
			drag_layer.clear()


func _drag_begin() -> void:
	drag_layer.kind = _l_kind
	drag_layer.from = _l_world
	drag_layer.trail = PackedVector2Array([_l_world])
	if _l_kind == "arrow":
		# the arrow leaves from the division that was grabbed (or the press point)
		ui.army_bar.sel = _l_army
		ui.army_bar._sig = ""
		ui.army_bar.refresh()
	if _l_kind in ["front", "fallback"]:
		_stroke_add(map_view.province_at_world(_l_world))


func _stroke_add(pid: int) -> void:
	if pid > 0 and (_l_stroke.is_empty() or int(_l_stroke[-1]) != pid) and not _l_stroke.has(pid):
		_l_stroke.append(pid)


func _drag_update(screen: Vector2) -> void:
	var world := get_canvas_transform().affine_inverse() * screen
	drag_layer.to = world
	match _l_kind:
		"box":
			drag_layer.box = Rect2(_l_press, screen - _l_press).abs()
			drag_layer.label = "사단 %d개" % _box_units(drag_layer.box).size()
		"front", "fallback":
			# fill the gap of a fast stroke so no province is skipped
			var step := 6.0 / maxf(get_canvas_transform().get_scale().x, 0.0001)
			var n := int(ceil(_l_last_world.distance_to(world) / step))
			for i in range(1, n + 1):
				_stroke_add(map_view.province_at_world(_l_last_world.lerp(world, float(i) / n)))
			_l_last_world = world
			drag_layer.trail.append(world)
			if _l_kind == "front":
				var r: Array = sim.fronts.paint_front(sim.player, _l_stroke)
				drag_layer.marked = r[1]
				drag_layer.label = "전선 %d곳" % (r[1] as Array).size() if int(r[0]) != 0 else "전쟁 중인 적과 맞닿은 국경 위로 끄세요"
			else:
				drag_layer.marked = sim.fronts.paint_fallback(sim.player, _l_stroke)
				drag_layer.label = "후퇴선 %d곳" % drag_layer.marked.size() if not drag_layer.marked.is_empty() else "내 땅 위로 끄세요"
		"arrow", "move":
			var pid := map_view.province_at_world(world)
			drag_layer.target = pid
			if _l_kind == "arrow":
				drag_layer.ok = pid > 0 and sim.diplomacy.at_war_with(sim.player, sim.controller[pid])
				drag_layer.label = ("공세 목표: " + sim.place_name(pid)) if drag_layer.ok else "전쟁 중인 적의 땅에 놓으세요"
			else:
				drag_layer.ok = pid > 0
				drag_layer.label = ("보내기: " + sim.place_name(pid)) if pid > 0 else ""
	drag_layer.queue_redraw()


## Screenshot only: an army at one of our harbors, picked, with the mouse over
## the coast across the water (the march preview shows the sea leg).
func _shot_sea_cross(n: NationRegistry.Nation) -> void:
	sim.nation(n.id).techs["sailing"] = true
	var port := 0
	var over := 0
	var bd := 0.0
	for p in sim.provinces_of(n.id):
		for q in sim.sea_links.get(p, []):
			var d: float = (map_data.get_province(p)["center"] as Vector2).distance_to(map_data.get_province(int(q))["center"])
			var lp := Transport.lane_points(sim, p, int(q))
			var ll := 0.0
			for j in range(1, lp.size()):
				ll += lp[j - 1].distance_to(lp[j])
			if sim.nations.owner_of[int(q)] != n.id and d > bd and d < 260.0 and ll < d * 1.5 and sim.military.passable(n.id, int(q)):
				bd = d
				port = p
				over = int(q)
	if port == 0:
		return
	var u := sim.military._new_unit(n.id, 0, port)
	u["p"] = port
	sim.military.mark_dirty()
	unit_layer.selected_ids.clear()
	unit_layer.selected_ids[int(u["id"])] = true
	camera.position = (Vector2(map_data.get_province(port)["center"]) + Vector2(map_data.get_province(over)["center"])) * 0.5
	camera.zoom = Vector2.ONE * 2.4
	camera.clamp_view()
	_shot_hover = over


## Screenshot only: freeze one drag halfway so its preview can be seen.
func _shot_drag(kind: String) -> void:
	var arms: Array = sim.fronts.armies_of(sim.player)
	if arms.is_empty():
		return
	var a: Dictionary = arms[0]
	var line: Array = sim.fronts.army_line(a)
	if line.is_empty():
		return
	var cen := func(pid: int) -> Vector2: return map_data.get_province(pid)["center"]
	camera.position = cen.call(int(line[line.size() / 2]))
	camera.force_update_scroll()
	_l_stroke = []
	_l_army = int(a["id"])
	match kind:
		"box":
			var us: Array = sim.fronts.units_in(a)
			var r := Rect2(_to_screen(sim.campaign.visual_pos(us[0], sim.day_frac)), Vector2.ZERO)
			for i in range(us.size()):
				r = r.expand(_to_screen(sim.campaign.visual_pos(us[i], sim.day_frac)))
			_l_kind = "box"
			_l_press = r.position - Vector2(30, 30)
			_drag_begin()
			_drag_update(r.end + Vector2(30, 30))
		"arrow":
			var us: Array = sim.fronts.units_in(a)
			_l_kind = "arrow"
			_l_world = sim.campaign.visual_pos(us[0], sim.day_frac)
			_drag_begin()
			var tg := 0
			var info: Dictionary = sim.fronts.army_line_info(a)
			for q in info["across"]:
				for q2 in sim.neighbors_of(int(q)):
					if sim.diplomacy.at_war_with(sim.player, sim.controller[q2]) and not (info["across"] as Array).has(q2):
						tg = int(q2)
			if tg == 0:
				tg = int(info["across"][0])
			_drag_update(_to_screen(cen.call(tg)))
		"front", "fallback":
			var path: Array = line if kind == "front" else sim.fronts.army_fallback(a)
			var half := maxi(2, path.size() * 2 / 3)
			_l_kind = kind
			_l_world = cen.call(int(path[0]))
			_l_last_world = _l_world
			_drag_begin()
			for i in range(1, mini(half, path.size())):
				_drag_update(_to_screen(cen.call(int(path[i]))))
			if path.size() < 2:
				_drag_update(_to_screen(_l_world + Vector2(40, 10)))


## Our divisions whose marks lie inside a box of screen pixels.
func _box_units(r: Rect2) -> Array:
	var out := []
	var w := float(map_data.width)
	var rr := r.grow(4.0)
	for u in sim.units:
		if int(u["n"]) != sim.player:
			continue
		var at := sim.campaign.visual_pos(u, sim.day_frac)
		for dx in [-w, 0.0, w]:
			if rr.has_point(_to_screen(at + Vector2(dx, 0))):
				out.append(u)
				break
	return out


func _drag_finish(mb: InputEventMouseButton) -> void:
	var kind := _l_kind
	var screen := mb.position
	var world := get_canvas_transform().affine_inverse() * screen
	var pid := map_view.province_at_world(world)
	drag_layer.clear()
	var a := sim.fronts.army(_l_army)
	match kind:
		"box":
			var got := _box_units(Rect2(_l_press, screen - _l_press).abs())
			if not (mb.shift_pressed or Input.is_key_pressed(KEY_SHIFT)):
				unit_layer.selected_ids.clear()
			var armies := {}
			for u in got:
				unit_layer.selected_ids[int(u["id"])] = true
				armies[int(u.get("ar", 0))] = true
			unit_layer.queue_redraw()
			if got.is_empty():
				return
			if armies.size() == 1 and int(armies.keys()[0]) > 0:
				ui.army_bar.sel = int(armies.keys()[0])
				ui.toast("%s 사단 %d개를 골랐습니다" % [sim.fronts.army(int(armies.keys()[0]))["name"], unit_layer.selected_ids.size()])
			elif WarStacks.on():
				ui.toast("부대 %d개를 골랐습니다. 오른쪽 클릭으로 함께 보냅니다" % unit_layer.selected_ids.size())
			else:
				ui.toast("사단 %d개를 골랐습니다. Ctrl+1~9로 군에 넣고, 오른쪽 클릭으로 보냅니다" % unit_layer.selected_ids.size())
			ui.army_bar._sig = ""
			ui.army_bar.refresh()
		"move":
			_order_move(pid)
		"arrow":
			_army_pick = "arrow"
			_army_pick_id = _l_army
			_army_pick_at(pid)
		"front":
			_army_pick = ""
			if a.is_empty():
				return
			var r: Array = sim.fronts.paint_front(sim.player, _l_stroke)
			if int(r[0]) == 0 or (r[1] as Array).is_empty():
				ui.toast("전쟁 중인 적과 맞닿은 국경 위로 끌어야 합니다. 다시 '전선 긋기'를 누르세요")
				return
			_push_undo(a)
			sim.fronts.set_segment(a, int(r[0]), r[1])
			ui.toast("%s: %s 국경 중 %d곳을 맡습니다" % [a["name"], sim.nation(int(r[0])).name, (r[1] as Array).size()])
		"fallback":
			_army_pick = ""
			if a.is_empty():
				return
			var line := sim.fronts.paint_fallback(sim.player, _l_stroke)
			if line.is_empty():
				ui.toast("내 땅 위로 끌어야 합니다. 다시 '후퇴선'을 누르세요")
				return
			_push_undo(a)
			sim.fronts.set_fallback_line(a, line)
			ui.toast("%s: 그린 후퇴선 %d곳으로 물러납니다" % [a["name"], line.size()])
	ui.army_bar._sig = ""
	ui.army_bar.refresh()
	unit_layer.queue_redraw()


func _drag_cancel() -> bool:
	if not _l_down:
		return false
	_l_down = false
	_l_drag = false
	_army_pick = ""
	drag_layer.clear()
	ui.toast("취소했습니다")
	return true


# ================================================================== armies and fronts

var _army_pick := ""       ## "front", "arrow" or "fallback": the next map click or drag answers it
var _army_pick_id := 0


var _order_undo := []


## Remember an army's orders before they change, so Ctrl+Z can put them back.
func _push_undo(a: Dictionary) -> void:
	if a.is_empty():
		return
	_order_undo.append({"id": int(a["id"]), "vs": int(a["vs"]), "arrow": int(a["arrow"]), "go": bool(a["go"]),
		"fb": bool(a["fb"]), "seg": (a.get("seg", []) as Array).duplicate(), "fbl": (a.get("fbl", []) as Array).duplicate(),
		"has_seg": a.has("seg"), "has_fbl": a.has("fbl")})
	if _order_undo.size() > 20:
		_order_undo.pop_front()


func _undo_order() -> void:
	while not _order_undo.is_empty():
		var u: Dictionary = _order_undo.pop_back()
		var a := sim.fronts.army(int(u["id"]))
		if a.is_empty():
			continue
		sim.fronts.clear_orders(a)
		a["vs"] = u["vs"]
		a["arrow"] = u["arrow"]
		if bool(u["has_seg"]):
			a["seg"] = u["seg"]
		if bool(u["has_fbl"]):
			a["fbl"] = u["fbl"]
		if bool(u["fb"]):
			sim.fronts.set_fallback(a, true)
		elif bool(u["go"]):
			sim.fronts.launch(a)
		ui.toast("%s: 바로 전 명령을 되돌렸습니다" % a["name"])
		ui.army_bar._sig = ""
		ui.army_bar.refresh()
		unit_layer.queue_redraw()
		return
	ui.toast("되돌릴 명령이 없습니다")


func _army_command(kind: String, aid: int) -> void:
	var me := sim.player_nation()
	if me == null:
		return
	var a := sim.fronts.army(aid)
	if a.is_empty() and kind in ["go", "stop", "disband", "add", "front", "arrow", "fallback", "clear"]:
		# the army is gone (wiped out or disbanded): drop the order and its buttons
		ui.army_bar.sel = 0
		ui.army_bar._sig = ""
		ui.army_bar.refresh()
		return
	match kind:
		"stack":
			# stack war: aid is the province; pick every land unit of ours there and look at it
			unit_layer.selected_ids.clear()
			for u in _my_units_at(aid):
				if not sim.military.is_naval(u):
					unit_layer.selected_ids[int(u["id"])] = true
			unit_layer.queue_redraw()
			_center_on(aid, false, true)
			ui.army_bar._sig = ""
			ui.army_bar.refresh()
			return
		"select":
			unit_layer.selected_ids.clear()
			if not a.is_empty():
				for u in sim.fronts.units_in(a):
					unit_layer.selected_ids[int(u["id"])] = true
			unit_layer.queue_redraw()
		"new":
			var ids := []
			for uid in unit_layer.selected_ids:
				var u := sim.military.find_unit(int(uid))
				if not u.is_empty() and not sim.military.is_naval(u):
					ids.append(int(uid))
			if ids.is_empty():
				return
			var na := sim.fronts.create(me.id, ids)
			ui.army_bar.sel = int(na["id"])
			ui.toast("%s 편성했습니다. 이제 '전선 긋기'로 지킬 곳을 정하세요" % Simulation.jo(String(na["name"]), "를"))
		"add":
			if a.is_empty():
				return
			sim.fronts.add_units(a, unit_layer.selected_ids.keys())
		"front", "arrow":
			if a.is_empty():
				return
			_army_pick = kind
			_army_pick_id = aid
			ui.toast("국경을 따라 끌면 그 구간만, 적의 땅을 한 번 누르면 국경 전체가 전선입니다 (Esc 취소)" if kind == "front" else "공세 목표가 될 적의 땅을 누르거나, 그곳까지 끄세요 (Esc 취소)")
		"go":
			sim.fronts.launch(a)
			ui.toast("%s 공격 개시! 계획 보너스 +%d%%" % [a["name"], int(float(a["plan"]) / Fronts.PLAN_MAX * Fronts.PLAN_BONUS)])
			Sfx.play("war")
		"stop":
			sim.fronts.stop_attack(a)
			ui.toast("%s: 공세를 멈추고 선을 지킵니다" % a["name"])
		"fallback":
			if a.is_empty():
				return
			if bool(a["fb"]):
				_push_undo(a)
				a.erase("fbl")
				sim.fronts.set_fallback(a, false)
				ui.toast("%s: 다시 전선으로 나갑니다" % a["name"])
			else:
				_army_pick = "fallback"
				_army_pick_id = aid
				ui.toast("내 땅 위로 끌어 후퇴선을 그리거나, 지도를 한 번 누르면 전선 한 칸 뒤로 물러납니다 (Esc 취소)")
		"clear":
			if a.is_empty():
				return
			_push_undo(a)
			sim.fronts.clear_orders(a)
			ui.toast("%s: 전선, 화살표, 후퇴선을 지웠습니다 (Ctrl+Z로 되돌리기)" % a["name"])
		"disband":
			sim.fronts.disband_army(a)
			ui.army_bar.sel = 0
		_:
			if kind.begins_with("pick:") or kind.begins_with("pick+:"):
				# one division from the army's list: it alone, or added to / taken from the pick
				var puid := int(kind.get_slice(":", 1))
				if kind.begins_with("pick+:"):
					if unit_layer.selected_ids.has(puid):
						unit_layer.selected_ids.erase(puid)
					else:
						unit_layer.selected_ids[puid] = true
				else:
					unit_layer.selected_ids.clear()
					unit_layer.selected_ids[puid] = true
				var pu := sim.military.find_unit(puid)
				if not pu.is_empty() and unit_layer.selected_ids.size() == 1:
					ui.toast("%s 하나만 골랐습니다. 오른쪽 클릭으로 보냅니다" % String(sim.military.unit_def(pu).get("name", "사단")))
			if kind.begins_with("tmpl:") and not a.is_empty():
				var ti := int(kind.get_slice(":", 1))
				var r := sim.fronts.fill_template(a, ti)
				if int(r[0]) > 0:
					ui.toast("%s: %s 훈련 %d개를 시작했습니다%s" % [a["name"], sim.fronts.templates()[ti][0], int(r[0]),
						("" if int(r[1]) == 0 else " (%d개는 아직 못 함: %s)" % [int(r[1]), r[2]])])
				elif int(r[1]) > 0:
					ui.toast("훈련할 수 없습니다: %s" % r[2])
				else:
					ui.toast("이미 %s 편성을 다 갖췄습니다" % sim.fronts.templates()[ti][0])
	ui.army_bar._sig = ""
	ui.army_bar.refresh()
	unit_layer.queue_redraw()


func _army_pick_at(pid: int) -> void:
	var kind := _army_pick
	_army_pick = ""
	var a := sim.fronts.army(_army_pick_id)
	if a.is_empty():
		return
	if kind == "fallback":
		if int(a["vs"]) == 0:
			ui.toast("%s에는 전선이 없어 '한 칸 뒤'를 알 수 없습니다. 후퇴선을 내 땅 위로 끌어서 그려 주세요" % a["name"])
			_army_pick = "fallback"
			return
		_push_undo(a)
		a.erase("fbl")
		sim.fronts.set_fallback(a, true)
		ui.toast("%s: 전선 한 칸 뒤로 물러납니다" % a["name"])
		ui.army_bar._sig = ""
		ui.army_bar.refresh()
		unit_layer.queue_redraw()
		return
	if pid <= 0:
		return
	var c := sim.controller[pid]
	if not sim.diplomacy.at_war_with(sim.player, c):
		ui.toast("전쟁 중인 나라의 땅을 골라야 합니다")
		return
	_push_undo(a)
	if kind == "front":
		sim.fronts.set_front(a, c)
		var line := sim.fronts.front_line(sim.player, c)
		if line.is_empty():
			ui.toast("%s 맞닿은 국경이 없습니다. 바다를 건너려면 공세 화살표를 쓰세요" % Simulation.jo(sim.nation(c).name, "와"))
		else:
			ui.toast("%s: %s 국경 %d곳을 지킵니다. 선이 초록이면 충분, 금색이면 얇음, 빨강이면 위험합니다" % [a["name"], sim.nation(c).name, line.size()])
	else:
		sim.fronts.set_arrow(a, pid)
		ui.toast("%s: 목표 %s. 준비가 되면 '공격 개시'" % [a["name"], sim.place_name(pid)])
	ui.army_bar._sig = ""
	ui.army_bar.refresh()
	unit_layer.queue_redraw()


## Ctrl+number: the picked units become that army (or join it); with nothing
## picked, the army is picked.
func _army_hotkey(i: int) -> void:
	var me := sim.player_nation()
	if me == null:
		return
	if WarStacks.on():
		var st := WarStacks.stacks(sim, me.id)
		if i < st.size():
			_army_command("stack", int(st[i]["pid"]))
		return
	var mine := sim.fronts.armies_of(me.id)
	var ids := []
	for uid in unit_layer.selected_ids:
		var u := sim.military.find_unit(int(uid))
		if not u.is_empty() and not sim.military.is_naval(u):
			ids.append(int(uid))
	if i < mine.size():
		var a: Dictionary = mine[i]
		var all_in := true
		for uid in ids:
			if int(sim.military.find_unit(uid).get("ar", 0)) != int(a["id"]):
				all_in = false
		if ids.is_empty() or all_in:
			ui.army_bar.sel = int(a["id"])
			_army_command("select", int(a["id"]))
			return
		sim.fronts.add_units(a, ids)
		ui.army_bar.sel = int(a["id"])
		ui.toast("%s에 사단 %d개를 넣었습니다" % [a["name"], ids.size()])
	elif not ids.is_empty():
		ui.army_bar.sel = 0
		_army_command("new", 0)
		return
	ui.army_bar._sig = ""
	ui.army_bar.refresh()


## Screenshot only (--busy=1): a building, a settling and recruits under way in
## the player's towns, half done, and one "완성" card, so the status marks show.
## Screenshot only: a neighbour's capital falls and the 사건 장면 holds there.
func _shot_event_scene() -> void:
	var me := sim.player_nation()
	var cap := 0
	var who := ""
	if me != null:
		for pid in sim.provinces_of(me.id):
			for q in sim.neighbors_of(int(pid)):
				var o := sim.nation(int(sim.nations.owner_of[int(q)]))
				if o != null and o.id != me.id and o.capital > 0:
					cap = o.capital
					who = o.name
					break
			if cap != 0:
				break
	if cap == 0:
		return
	var keep: Callable = event_cam.busy_check
	event_cam.busy_check = Callable()
	event_cam.show_scene(cap, "%s 수도 %s 함락되었습니다" % [who, Simulation.jo(sim.place_name(cap), "가")])
	event_cam.busy_check = keep
	event_cam.step(event_cam.GO_TIME + 0.4)
	event_cam.set_process(false)      # stay in the hold for the picture


func _shot_busy() -> void:
	var me := sim.player_nation()
	me.gold += 5000.0
	me.production += 5000.0
	me.manpower += 5000.0
	var provs := Array(sim.provinces_of(me.id))
	provs.sort_custom(func(a, b): return a == me.capital or (b != me.capital and sim.pop[a] > sim.pop[b]))
	var built := 0
	for pid in provs.slice(0, 4):
		for b in sim.rules.buildings:
			if sim.economy.can_build(me, pid, String(b["id"])) == "" and sim.economy.build(me, pid, String(b["id"])):
				sim.build_left[pid] = maxi(1, sim.build_left[pid] / 2)
				built += 1
				break
	for t in sim.rules.units.size():
		if not sim.rules.units[t].get("naval", false):
			for k in 2:
				sim.recruit_queue.append({"n": me.id, "p": provs[mini(provs.size() - 1, 4 + k)], "t": t, "left": maxi(1, sim.campaign.train_weeks(t) / 2 + k * 3)})
			break
	if ui.done_cards != null:
		ui.done_cards.hold = true
		ui.done_cards.add_card("temple", "완성", "신전", me.capital)
		ui.done_cards.add_card("army", "훈련 끝", "창병", me.capital)
	_refresh_map()
	ui.refresh()
