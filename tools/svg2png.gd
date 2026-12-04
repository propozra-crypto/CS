extends SceneTree
# Растеризация SVG-иконки в PNG без ImageMagick/rsvg:
#   godot --headless --script tools/svg2png.gd -- icon.svg icon.png 512
func _init() -> void:
	var a := OS.get_cmdline_user_args()
	if a.size() < 2:
		print("usage: --script svg2png.gd -- <in.svg> <out.png> [size]")
		quit(1)
		return
	var size := int(a[2]) if a.size() > 2 else 512
	var img := Image.new()
	var err := img.load_svg_from_string(FileAccess.get_file_as_string(a[0]), float(size) / 256.0)
	if err != OK:
		print("[svg2png] не удалось прочитать SVG: ", err)
		quit(1)
		return
	img.convert(Image.FORMAT_RGBA8)
	err = img.save_png(a[1])
	print("[svg2png] %s -> %s (%dx%d) err=%d" % [a[0], a[1], img.get_width(), img.get_height(), err])
	quit(0 if err == OK else 1)
