extends SceneTree
## Renders every icon and a few coats of arms into one sheet: --out=path.png
func _init() -> void:
	var out := "/tmp/icons.png"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.substr(6)
	var kinds: Array = UiIcons.SVG.keys()
	var cols := 10
	var cell := 72
	var rows := int(ceil((kinds.size() + 10) / float(cols)))
	var img := Image.create(cols * cell, rows * cell, false, Image.FORMAT_RGBA8)
	img.fill(Color("1d2129"))
	var palette := [Color("ffd24a"), Color("f0934c"), Color("f08a8a"), Color("6fb1ff"), Color("8bd46a"), Color("e8c87a"), Color("46c2b0")]
	var i := 0
	for k in kinds:
		var t: Texture2D = UiIcons.tex(k, 56, palette[i % palette.size()])
		if t:
			img.blend_rect(t.get_image(), Rect2i(0, 0, 56, 56), Vector2i((i % cols) * cell + 8, (i / cols) * cell + 8))
		else:
			print("FAILED ", k)
		i += 1
	for tag in ["ROM", "CAR", "HAN", "SEL", "KOR", "USA", "MAC", "PTO", "QIN", "EGY"]:
		var t: Texture2D = UiIcons.arms(tag, Color.from_hsv(randf(), 0.6, 0.6), 56)
		if t:
			img.blend_rect(t.get_image(), Rect2i(0, 0, 56, 56), Vector2i((i % cols) * cell + 8, (i / cols) * cell + 8))
		i += 1
	img.save_png(out)
	print("icons: ", kinds.size())
	quit()
