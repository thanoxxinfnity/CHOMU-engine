extends RefCounted
const Impl := preload("res://addons/chomu_systems/tools/texture_budget.gd")

func run(t: Node) -> void:
	var noise: Image = Image.create(32, 32, false, Image.FORMAT_RGBA8)
	var gradient: Image = Image.create(32, 32, false, Image.FORMAT_RGBA8)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 29
	for y in range(32):
		for x in range(32):
			var value: float = rng.randf()
			noise.set_pixel(x, y, Color(value, value, value))
			value = float(x + y) / 62.0
			gradient.set_pixel(x, y, Color(value, value, value))
	t.check("F-29 identical detailed image", is_equal_approx(Impl.ssim(noise, noise), 1.0), "Identical noise has SSIM 1")

	var black: Image = Image.create(9, 9, false, Image.FORMAT_RGBA8)
	black.fill(Color.BLACK)
	var white: Image = black.duplicate()
	white.fill(Color.WHITE)
	var expected: float = 0.0001 / 1.0001
	t.check("F-29 normalized SSIM constants", absf(Impl.ssim(black, white) - expected) < 0.000001, "Black/white SSIM follows standard C1 = 0.01^2")
	var edge: Image = black.duplicate()
	edge.set_pixel(8, 8, Color.WHITE)
	var tiny: Image = Image.create(1, 1, false, Image.FORMAT_RGBA8)
	tiny.fill(Color.WHITE)
	var tiny_black: Image = tiny.duplicate()
	tiny_black.fill(Color.BLACK)
	t.check("F-29 edge and tiny windows", Impl.ssim(black, edge) < 0.99 and Impl.ssim(tiny_black, tiny) < 0.001, "Partial windows include trailing pixels and 1x1 images")

	var noise_score: float = Impl.ssim(noise, Impl.degrade(noise, 1))
	var smooth_score: float = Impl.ssim(gradient, Impl.degrade(gradient, 1))
	t.check("F-29 noise loses more structure", noise_score < smooth_score and noise_score < 0.8 and smooth_score > 0.95, "Noise %.4f; gradient %.4f" % [noise_score, smooth_score])
	var copy: Image = Impl.degrade(noise, 0)
	var copied_pixels: bool = copy.get_data() == noise.get_data()
	copy.fill(Color.RED)
	var reduced: Image = Impl.degrade(noise, 1)
	t.check("F-29 degradation copies and restores dimensions", copied_pixels and copy != noise and noise.get_pixel(0, 0) != Color.RED and reduced.get_size() == noise.get_size() and reduced.get_data() != noise.get_data(), "Source remains intact; reduced image retains original dimensions")
	var saturated: Image = Impl.degrade(gradient, 1000)
	t.check("F-29 extreme levels saturate at one pixel", saturated.get_size() == gradient.get_size() and saturated.get_pixel(0, 0) == saturated.get_pixel(31, 31) and Impl.degrade(gradient, -1).get_data() == gradient.get_data(), "Large levels cannot overflow shifts; negative levels copy")

	var textures: Array = [
		{"id": "noise", "image": noise, "importance": 1.0},
		{"id": "smooth", "image": gradient, "importance": 0.5},
	]
	# Two 4096-byte textures; one step saves 3072 bytes, satisfying this budget.
	var first: Dictionary = Impl.optimize(textures, 5120)
	t.check("F-29 smooth low importance degrades first", first["smooth"] == 1 and first["noise"] == 0, "One greedy step selects the smooth texture")
	var allocation: Dictionary = Impl.optimize(textures, 640)
	var final_bytes: float = 0.0
	for texture: Dictionary in textures:
		var img: Image = texture["image"]
		var level: int = allocation[texture["id"]]
		final_bytes += float(img.get_width() * img.get_height() * 4) / pow(4.0, float(level))
	t.check("F-29 allocation fits tight budget", allocation.size() == 2 and final_bytes <= 640.0, "RGBA8 estimated bytes: %.1f" % final_bytes)
	var weighted: Dictionary = Impl.optimize([
		{"id": "valuable", "image": noise, "importance": 10.0},
		{"id": "cheap", "image": noise, "importance": 0.1},
	], 5120)
	t.check("F-29 importance affects equal content", weighted["cheap"] == 1 and weighted["valuable"] == 0, "Equal images favor lower importance")
	var unchanged: Dictionary = Impl.optimize(textures, 8192)
	var impossible: Dictionary = Impl.optimize(textures, 0)
	t.check("F-29 budget boundaries terminate", unchanged["smooth"] == 0 and unchanged["noise"] == 0 and impossible["smooth"] == 5 and impossible["noise"] == 5 and Impl.optimize([], 0).is_empty() and Impl.ssim(black, noise) == 0.0, "Full budget keeps originals; impossible budget stops at 1x1; empty and mismatched inputs handled")
