class_name Sfx
extends Node
## Sound for the whole game: short effects, and two music tracks (peace, war)
## that cross-fade when the player's nation goes to war or makes peace.
## Every sound is made by tools/make_sounds.py, so none has an outside licence.
##
## Use from anywhere: Sfx.play("click"), Sfx.music("war").
## Volumes are kept in user://settings.cfg.

const SETTINGS := "user://settings.cfg"
const FX := ["click", "scroll", "turn", "alert", "event", "war", "peace", "fame", "build", "recruit",
	"clash1", "clash2", "clash3", "arrows", "charge", "win", "loss", "thud", "hooves", "crash", "fall", "march",
	"sting_war", "sting_glory", "sting_doom"]
## Levels measured from the files (mean loudness) and evened out: interface ticks sit
## lowest, the every-turn and event sounds near the music, war, victory and defeat a
## little above it, so nothing that comes often shouts.
const GAIN := {"click": -9.0, "scroll": -6.0, "alert": -3.0, "arrows": -2.0, "turn": -5.0, "event": -9.0,
	"war": -6.0, "loss": -7.0, "win": -4.0, "charge": -2.0, "build": 4.0, "recruit": -3.0,
	"thud": -2.0, "hooves": -7.0, "crash": -7.0, "fall": -6.0, "march": -6.0,
	"sting_war": -3.0, "sting_glory": -4.0, "sting_doom": -3.0}
const FADE := 2.5

static var inst: Sfx = null

var vol := {"master": 0.8, "music": 0.55, "sfx": 0.8}
var muted := false
var _streams := {}
var _pool: Array[AudioStreamPlayer] = []
var _next := 0
var _music: Array[AudioStreamPlayer] = []
var _track := ""
var _front := 0
var _last := {}


static func play(name: String, db := 0.0) -> void:
	if inst != null:
		inst._play(name, db)


static func music(track: String) -> void:
	if inst != null:
		inst._music_to(track)


func _ready() -> void:
	inst = self
	process_mode = Node.PROCESS_MODE_ALWAYS
	for bus in ["Music", "Sfx"]:
		if AudioServer.get_bus_index(bus) < 0:
			AudioServer.add_bus()
			var i := AudioServer.bus_count - 1
			AudioServer.set_bus_name(i, bus)
			AudioServer.set_bus_send(i, "Master")
	for n in FX:
		var s = load("res://assets/audio/%s.ogg" % n)
		if s != null:
			_streams[n] = s
	for i in 10:
		var p := AudioStreamPlayer.new()
		p.bus = "Sfx"
		add_child(p)
		_pool.append(p)
	for t in ["music_peace", "music_war"]:
		var s = load("res://assets/audio/%s.ogg" % t)
		if s is AudioStreamOggVorbis:
			s.loop = true
		_streams[t] = s
	for i in 2:
		var p := AudioStreamPlayer.new()
		p.bus = "Music"
		p.volume_db = -80.0
		add_child(p)
		_music.append(p)
	_load_settings()
	_apply()
	# Every button in the game clicks, wherever it is made.
	get_tree().node_added.connect(_on_node_added)


func _on_node_added(n: Node) -> void:
	if n is BaseButton and not n.has_meta("silent"):
		(n as BaseButton).pressed.connect(func(): _play("click"), CONNECT_DEFERRED)


func _play(name: String, db := 0.0) -> void:
	if muted or not _streams.has(name):
		return
	# The same sound twice inside 80 ms is one sound.
	var now := Time.get_ticks_msec()
	if now - int(_last.get(name, -1000)) < 80:
		return
	_last[name] = now
	var p := _pool[_next]
	_next = (_next + 1) % _pool.size()
	p.stream = _streams[name]
	p.volume_db = float(GAIN.get(name, 0.0)) + db
	p.pitch_scale = randf_range(0.94, 1.06) if name.begins_with("clash") or name in ["click", "thud", "fall", "hooves", "march"] else 1.0
	p.play()


func _music_to(track: String) -> void:
	if track == _track or not _streams.has("music_" + track) or _streams["music_" + track] == null:
		return
	_track = track
	var old := _music[_front]
	_front = 1 - _front
	var cur := _music[_front]
	cur.stream = _streams["music_" + track]
	cur.volume_db = -40.0
	cur.play()
	var tw := create_tween().set_parallel(true)
	tw.tween_property(cur, "volume_db", 0.0, FADE)
	if old.playing:
		tw.tween_property(old, "volume_db", -60.0, FADE)
		tw.chain().tween_callback(old.stop)


func set_volume(which: String, v: float) -> void:
	vol[which] = clampf(v, 0.0, 1.0)
	_apply()
	_save_settings()


func set_muted(m: bool) -> void:
	muted = m
	_apply()
	_save_settings()


func _apply() -> void:
	var lin := {"Master": vol["master"], "Music": vol["music"], "Sfx": vol["sfx"]}
	for bus in lin:
		var i := AudioServer.get_bus_index(bus)
		if i >= 0:
			var v: float = lin[bus]
			AudioServer.set_bus_volume_db(i, linear_to_db(maxf(v, 0.0001)))
			AudioServer.set_bus_mute(i, v <= 0.001 or (bus == "Master" and muted))


func _load_settings() -> void:
	var c := ConfigFile.new()
	if c.load(SETTINGS) != OK:
		return
	for k in vol:
		vol[k] = float(c.get_value("sound", k, vol[k]))
	muted = bool(c.get_value("sound", "muted", false))


func _save_settings() -> void:
	var c := ConfigFile.new()
	c.load(SETTINGS)
	for k in vol:
		c.set_value("sound", k, vol[k])
	c.set_value("sound", "muted", muted)
	c.save(SETTINGS)
