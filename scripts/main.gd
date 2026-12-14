extends Node2D
## Stage 1 entry point: loads the map, wires view, camera and HUD,
## and runs the built-in benchmark (F3, or `-- --benchmark` on the command line).

const PROVINCES_JSON := "res://data/map/provinces.json"
const PROVINCE_IDS := "res://data/map/province_ids.png"
const SCENARIO := "res://data/scenarios/stage1_test.json"
const BENCH_SECONDS := 20.0

@onready var map_view: MapView = $MapView
@onready var camera: MapCamera = $MapCamera
@onready var hud: Hud = $Hud

var map_data := MapData.new()
var nations := NationRegistry.new()
var _split_count := 0
var _fps_timer := 0.0

# benchmark state
var _bench_active := false
var _bench_time := 0.0
var _bench_frames: PackedFloat32Array = []
var _bench_quit := false
var _bench_path: Array[Vector3] = []


func _ready() -> void:
	var t0 := Time.get_ticks_msec()
	if map_data.load_from(PROVINCES_JSON, PROVINCE_IDS) != OK:
		hud.set_status("지도 데이터를 읽지 못했습니다. 출력 창의 오류를 확인하세요.")
		return
	nations.setup(map_data.max_id)
	nations.load_scenario(SCENARIO)
	map_view.setup(map_data, nations)
	camera.setup(Vector2(map_data.width, map_data.height))
	hud.mode_requested.connect(_set_mode)
	_set_mode(MapView.Mode.POLITICAL)
	print("Blüte stage 1: %d provinces, %d nations, map %dx%d, loaded in %d ms" % [
		map_data.province_count(), nations.alive_count(), map_data.width, map_data.height,
		Time.get_ticks_msec() - t0])
	var args := OS.get_cmdline_user_args()
	if "--benchmark" in args:
		_bench_quit = true
		_start_benchmark()
	for a in args:
		if a.begins_with("--screenshot="):
			_save_screenshot(a.trim_prefix("--screenshot="))


## Debug helper: `-- --screenshot=out.png [--mode=1] [--view=x,y,zoom]` saves one frame and quits.
func _save_screenshot(path: String) -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--mode="):
			_set_mode(int(a.trim_prefix("--mode=")))
		elif a.begins_with("--view="):
			var v := a.trim_prefix("--view=").split_floats(",")
			camera.position = Vector2(v[0], v[1])
			camera.zoom = Vector2.ONE * v[2]
			camera.clamp_view()
		elif a.begins_with("--select="):
			_select(int(a.trim_prefix("--select=")))
	for i in 5:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)
	print("screenshot saved: ", path)
	get_tree().quit()


func _set_mode(mode: int) -> void:
	map_view.set_mode(mode)
	hud.set_mode(mode)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			_select(map_view.province_at_world(get_global_mouse_position()))
	elif event is InputEventKey and event.pressed and not event.echo:
		match (event as InputEventKey).keycode:
			KEY_1:
				_set_mode(MapView.Mode.POLITICAL)
			KEY_2:
				_set_mode(MapView.Mode.TERRAIN)
			KEY_3:
				_set_mode(MapView.Mode.PROVINCE)
			KEY_ESCAPE:
				_select(0)
			KEY_N:
				_split_selected()
			KEY_F3:
				_start_benchmark()


func _select(id: int) -> void:
	map_view.set_selected(id)
	_refresh_info()


func _refresh_info() -> void:
	var id := map_view.selected_id
	hud.show_province(map_data.get_province(id), map_data.terrain_of(id), nations.owner_nation(id))


## Test of runtime nation creation: the selected province becomes a new nation.
func _split_selected() -> void:
	var id := map_view.selected_id
	if id == 0:
		return
	_split_count += 1
	var color := Color.from_hsv(randf(), 0.45, 0.8)
	nations.split_off(PackedInt32Array([id]), "T%03d" % _split_count, "신생국 %d" % _split_count, color)
	_refresh_info()


func _process(delta: float) -> void:
	if map_data.id_image == null:
		return
	map_view.set_hovered(map_view.province_at_world(get_global_mouse_position()))
	_fps_timer += delta
	if _fps_timer >= 0.25:
		_fps_timer = 0.0
		hud.set_fps_text("%d FPS\n프로빈스 %d · 국가 %d" % [
			Engine.get_frames_per_second(), map_data.province_count(), nations.alive_count()])
	if _bench_active:
		_step_benchmark(delta)


# ---------------------------------------------------------------- benchmark

func _start_benchmark() -> void:
	if _bench_active:
		return
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	_bench_active = true
	_bench_time = 0.0
	_bench_frames = PackedFloat32Array()
	# (x, y, zoom) waypoints: whole world, Europe, East Asia close, across the date line
	var w := float(map_data.width)
	var h := float(map_data.height)
	_bench_path = [
		Vector3(w * 0.5, h * 0.5, 0.0), Vector3(w * 0.52, h * 0.22, 1.5),
		Vector3(w * 0.85, h * 0.33, 4.0), Vector3(w * 0.99, h * 0.20, 2.0),
		Vector3(w * 1.25, h * 0.55, 1.0), Vector3(w * 1.5, h * 0.5, 0.0),
	]
	hud.set_status("성능 측정 중… (%d초)" % int(BENCH_SECONDS))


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
	# also exercise lookup updates: flip one province owner per frame
	if _bench_frames.size() % 2 == 0 and map_data.max_id > 0:
		var pid := 1 + (_bench_frames.size() * 37) % map_data.max_id
		var owner := nations.owner_of[pid]
		if owner != 0:
			nations.transfer(PackedInt32Array([pid]), owner)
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
	hud.set_status(msg)
	if _bench_quit:
		get_tree().quit()
