extends SceneTree
## Generates the pack's image assets (run once, headless):
##   addons/chomu_ultra/luts/neutral.png          identity 16^3 LUT strip (256x16)
##   addons/chomu_ultra/luts/chomu_warm_teal.png  warm highlights / teal shadows / gentle S-curve
##   demo/textures/grass_blades.png               alpha-masked grass card (128x128)
## godot --headless --path . -s tools/gen_assets.gd

func _init() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://addons/chomu_ultra/luts"))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://demo/textures"))
	_lut("res://addons/chomu_ultra/luts/neutral.png", false)
	_lut("res://addons/chomu_ultra/luts/chomu_warm_teal.png", true)
	_grass("res://demo/textures/grass_blades.png")
	print("gen_assets: done")
	quit()

func _lut(path: String, graded: bool) -> void:
	var n := 16
	var img := Image.create(n * n, n, false, Image.FORMAT_RGB8)
	for b in n:
		for g in n:
			for r in n:
				var c := Color(r / float(n - 1), g / float(n - 1), b / float(n - 1))
				if graded:
					c = _grade(c)
				img.set_pixel(b * n + r, g, c)
	img.save_png(path)

func _grade(c: Color) -> Color:
	var l := 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b
	var sh := clampf(1.0 - l * 2.0, 0.0, 1.0)      # shadow weight
	var hi := clampf(l * 2.0 - 1.0, 0.0, 1.0)      # highlight weight
	var v := Vector3(c.r, c.g, c.b)
	v += Vector3(-0.02, 0.015, 0.035) * sh         # teal shadows
	v += Vector3(0.035, 0.012, -0.03) * hi         # warm highlights
	# gentle S-curve
	for i in 3:
		var x: float = clampf(v[i], 0.0, 1.0)
		v[i] = lerpf(x, x * x * (3.0 - 2.0 * x), 0.35)
	# saturation +8%
	var l2 := 0.2126 * v.x + 0.7152 * v.y + 0.0722 * v.z
	v = Vector3(l2, l2, l2).lerp(v, 1.08)
	return Color(clampf(v.x, 0.0, 1.0), clampf(v.y, 0.0, 1.0), clampf(v.z, 0.0, 1.0))

func _grass(path: String) -> void:
	var s := 128
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	img.fill(Color(1, 1, 1, 0))
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	for blade in 14:
		var base_x := rng.randf_range(10.0, s - 10.0)
		var height := rng.randf_range(0.55, 0.98) * s
		var width := rng.randf_range(3.0, 6.0)
		var lean := rng.randf_range(-18.0, 18.0)
		var shade := rng.randf_range(0.8, 1.0)
		for y in s:
			var t := float(s - 1 - y) / height   # 0 at root, 1 at tip
			if t > 1.0:
				continue
			var cx := base_x + lean * t * t
			var w := width * (1.0 - t) + 0.4
			for x in range(int(cx - w - 1), int(cx + w + 2)):
				if x < 0 or x >= s:
					continue
				var a := clampf(w - absf(x - cx) + 0.5, 0.0, 1.0)
				if a <= 0.0:
					continue
				var old := img.get_pixel(x, y)
				var v := shade * lerpf(0.75, 1.0, t)
				img.set_pixel(x, y, Color(v, v, v, maxf(old.a, a)))
	img.save_png(path)
