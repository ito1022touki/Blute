extends SceneTree
## Writes LICENSES.txt for the Windows zip: fonts, data, and the engine's own notices.
##   godot --headless --path . -s res://tools/make_licenses.gd -- --out=/tmp/LICENSES.txt
func _init() -> void:
	var out := "/tmp/LICENSES.txt"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="): out = a.substr(6)
	var t := "Blüte (블뤼테) - 사용 허가 / Licences\n\n"
	t += "== 지도와 자료 / Map and data ==\nNatural Earth (public domain), naturalearthdata.com\nPleiades (pleiades.stoa.org), CC BY 3.0: ancient settlement names and places, selected and edited.\n\n"
	for f in ["OFL-Hahmlet.txt", "OFL-Cinzel.txt", "OFL-Pretendard.txt"]:
		t += "== 글꼴 / Font: %s ==\n" % f + FileAccess.get_file_as_string("res://assets/fonts/" + f) + "\n\n"
	t += "== Godot Engine ==\n" + Engine.get_license_text() + "\n\n"
	t += "== Godot Engine third-party components ==\n"
	for c in Engine.get_copyright_info():
		t += "- %s\n" % c["name"]
		for p in c["parts"]:
			t += "    files: %s\n" % ", ".join(p["files"])
			for cr in p["copyright"]:
				t += "    (c) %s\n" % cr
			t += "    licence: %s\n" % p["license"]
	t += "\n== Licence texts ==\n"
	var li := Engine.get_license_info()
	for k in li:
		t += "\n-- %s --\n%s\n" % [k, li[k]]
	var fa := FileAccess.open(out, FileAccess.WRITE)
	fa.store_string(t)
	fa.close()
	print("wrote ", out, " ", t.length())
	quit()
