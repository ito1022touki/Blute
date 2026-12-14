extends SceneTree
## Renders every interface surface and ornament to one picture for review.
##   godot --headless --path . -s res://tests/material_sheet.gd -- --out=/tmp/materials.png

func _init() -> void:
	var out := "/tmp/materials.png"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.substr(6)
	var sheet := Image.create(1000, 420, false, Image.FORMAT_RGBA8)
	sheet.fill(Color("5a5040"))
	var x := 10
	for k in ["slate", "leather", "bronze", "terracotta", "papyrus", "wax"]:
		var img := UiMaterial.image(k)
		sheet.blend_rect(img, Rect2i(0, 0, img.get_width(), img.get_height()), Vector2i(x, 10))
		x += 165
	var y := 190
	for t in [UiMaterial.meander(18, UiTheme.GILT), UiMaterial.guilloche(16, UiTheme.GILT), UiMaterial.coin(56), UiMaterial.medallion(56, true), UiMaterial.medallion(56, false)]:
		var im: Image = t.get_image()
		im.convert(Image.FORMAT_RGBA8)
		var xx := 10
		while xx < 400:
			sheet.blend_rect(im, Rect2i(0, 0, im.get_width(), im.get_height()), Vector2i(xx, y))
			xx += im.get_width()
			if im.get_width() > 40:
				break
		y += im.get_height() + 6
	sheet.save_png(out)
	print("wrote ", out)
	quit()
