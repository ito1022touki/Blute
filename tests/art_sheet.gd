extends SceneTree
## Lays every event ink scene on a sky-coloured card, four to a row, for checking by eye.

func _init() -> void:
	var scenes := []
	for v in EventArt.SCENE.values():
		if not v in scenes:
			scenes.append(v)
	scenes.append("city")
	var cols := 4
	var w := EventArt.W * 2
	var h := EventArt.H * 2
	var rows := int(ceil(scenes.size() / float(cols)))
	var sheet := Image.create(w * cols, h * rows, false, Image.FORMAT_RGBA8)
	for i in scenes.size():
		var x := (i % cols) * w
		var y := (i / cols) * h
		for yy in h:
			var t := yy / float(h)
			var c := Color(0.78, 0.66, 0.46).lerp(Color(0.62, 0.50, 0.33), t)
			for xx in w:
				sheet.set_pixel(x + xx, y + yy, c)
		var tex := EventArt.tex(scenes[i], 7 + i)
		if tex == null:
			print("FAILED SVG ", scenes[i])
			continue
		var img := tex.get_image()
		img.convert(Image.FORMAT_RGBA8)
		sheet.blend_rect(img, Rect2i(0, 0, img.get_width(), img.get_height()), Vector2i(x, y))
	sheet.save_png("/tmp/art_sheet.png")
	print("scenes ", scenes.size())
	quit()
