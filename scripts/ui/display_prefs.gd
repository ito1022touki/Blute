class_name DisplayPrefs
extends RefCounted
## Full screen or a window, remembered in user://settings.cfg.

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


## At start: put the window back the way the player left it.
static func apply_saved() -> void:
	var c := ConfigFile.new()
	if c.load(SETTINGS) != OK:
		return
	if bool(c.get_value("display", "fullscreen", false)) and DisplayServer.get_name() != "headless":
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
