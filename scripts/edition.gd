class_name Edition
extends RefCounted
## Which edition this build is. The free demo shows its name on the title
## screen, in the window title and in the credits; there is no price anywhere.

const NAME := "무료 데모"
const FREE := true


## "판 0.7.2 무료 데모": the build line for the title screen and problem reports.
static func build_line() -> String:
	return "판 %s %s" % [String(ProjectSettings.get_setting("application/config/version", "")), NAME]


static func window_title() -> String:
	return "Blüte (블뤼테) %s" % NAME
