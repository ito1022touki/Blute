extends SceneTree
## Writes res://icon.png: the blossom seal from the title page on a dark wax disc.
func _init() -> void:
	var n := 256
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var c := Vector2(n / 2.0, n / 2.0)
	for y in n:
		for x in n:
			var d := Vector2(x + 0.5, y + 0.5).distance_to(c) / (n / 2.0)
			if d <= 1.0:
				var a := clampf((1.0 - d) * 40.0, 0.0, 1.0)
				var col := Color("3a1f12").lerp(Color("1e100a"), d)
				if d > 0.9:
					col = Color("c9a24a").darkened((d - 0.9) * 4.0)
				img.set_pixel(x, y, Color(col, a))
	var bl := UiFrames.blossom(196).get_image()
	bl.convert(Image.FORMAT_RGBA8)
	img.blend_rect(bl, Rect2i(0, 0, bl.get_width(), bl.get_height()), Vector2i((n - bl.get_width()) / 2, (n - bl.get_height()) / 2))
	img.save_png("res://icon.png")
	print("icon ", bl.get_size())
	quit()
