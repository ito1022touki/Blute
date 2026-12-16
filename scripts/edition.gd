class_name Edition
extends RefCounted
## Which edition this build is: its name shows on the title screen, in the
## window title and in the credits. 1.0 is the full game (정식판); the free
## student demo stays on its own 0.7.2 build.

const NAME := "정식판"
const FREE := false


## "판 1.0.0 정식판": the build line for the title screen and problem reports.
static func build_line() -> String:
	return "판 %s %s" % [String(ProjectSettings.get_setting("application/config/version", "")), NAME]


static func window_title() -> String:
	return "Blüte (블뤼테) %s" % NAME
