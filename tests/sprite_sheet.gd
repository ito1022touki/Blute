extends SceneTree
## Renders the map pieces (towns, soldiers, galley) to /tmp/sheet/sprites.png for review.
func _init() -> void:
	var out := Image.create(96*6, 96, false, Image.FORMAT_RGBA8)
	out.fill(Color("5d7a45"))
	var texs := [MapSprites.town(0), MapSprites.town(1), MapSprites.town(2), MapSprites.town(3), MapSprites.soldiers(), MapSprites.galley()]
	for i in texs.size():
		var im: Image = texs[i].get_image()
		im.clear_mipmaps()
		out.blend_rect(im, Rect2i(0,0,96,96), Vector2i(i*96,0))
	out.save_png("/tmp/sheet/sprites.png")
	quit()
