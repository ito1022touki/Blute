extends SceneTree
## Renders a sheet of ruler portraits (every culture and government, young
## and old) to look at: godot --headless -s res://tests/portrait_sheet.gd -- --out=/tmp/p.png

func _init() -> void:
	var out := "/tmp/portraits.png"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.substr(6)
	var cultures := ["mediterranean", "middle_east", "european_tribal", "steppe", "east_asia", "south_asia", "african", "american"]
	var govs := ["monarchy", "republic", "theocracy", "tribal"]
	var cols := [Color("9e3b32"), Color("4f6fa3"), Color("6f8a3e"), Color("8a6d3b"), Color("b8443a"), Color("b5652e"), Color("7a5c2e"), Color("4a8a4a")]
	var w := 120
	var h := 140
	var sheet := Image.create(w * 8, h * 8, false, Image.FORMAT_RGBA8)
	for ci in cultures.size():
		for gi in govs.size():
			for ai in 2:
				var look := {"robe": cols[ci].darkened(0.15), "culture": cultures[ci], "gov": govs[gi],
					"age": 30 if ai == 0 else 66, "seed": ci * 31 + gi * 7 + ai * 3 + 11}
				var img: Image = UiFrames.ruler_portrait(look, w).get_image()
				img.convert(Image.FORMAT_RGBA8)
				sheet.blit_rect(img, Rect2i(0, 0, mini(w, img.get_width()), mini(h, img.get_height())), Vector2i((gi * 2 + ai) * w, ci * h))
	sheet.save_png(out)
	print("saved ", out)
	quit()
