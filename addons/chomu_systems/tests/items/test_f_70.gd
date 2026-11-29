extends RefCounted
const Impl := preload("res://addons/chomu_systems/debug/golden_image.gd")

func run(t: Node) -> void:
	var base := Image.create(32, 32, false, Image.FORMAT_RGB8)
	base.fill(Color(0.5, 0.5, 0.5))
	var identical := Impl.perceptual_diff(base, base)
	var identical_map: Image = identical["diff_image"]
	t.check("F-70 identical images", identical["mean"] == 0.0 and identical["max"] == 0.0 and identical_map.get_pixel(0, 0).r == 0.0, "Identical inputs produce a zero error map")

	var changed := Image.create(32, 32, false, Image.FORMAT_RGB8)
	changed.copy_from(base)
	changed.set_pixel(16, 16, Color.WHITE)
	var local := Impl.perceptual_diff(base, changed)
	var local_map: Image = local["diff_image"]
	t.check("F-70 single pixel and blur", local["mean"] > 0.0 and local["mean"] < 0.01 and local["max"] > local["mean"] and local_map.get_pixel(15, 16).r > 0.0 and local_map.get_pixel(0, 0).r == 0.0, "A local change spreads nearby but keeps a small mean")

	# Equal linear luminance, distinct opponent colours: luminance alone misses this.
	var red := Image.create(8, 8, false, Image.FORMAT_RGBF)
	red.fill(Color(1.0, 0.0, 0.0))
	var green := Image.create(8, 8, false, Image.FORMAT_RGBF)
	var equal_y_green := Color(0.0, 0.2126 / 0.7152, 0.0).linear_to_srgb()
	green.fill(equal_y_green)
	var chroma := Impl.perceptual_diff(red, green)
	t.check("F-70 opponent colour sensitivity", chroma["mean"] > 0.02 and chroma["max"] <= 1.0, "Equal luminance colours still differ")

	var white := Image.create(32, 32, false, Image.FORMAT_RGB8)
	white.fill(Color.WHITE)
	var shifted := Impl.perceptual_diff(base, white)
	var reverse := Impl.perceptual_diff(white, base)
	t.check("F-70 large shift normalized and symmetric", shifted["mean"] > 0.02 and shifted["max"] <= 1.0 and shifted["mean"] == reverse["mean"], "Large brightness shift exceeds the default threshold")

	var tiny := Image.create(1, 1, false, Image.FORMAT_RGB8)
	tiny.fill(Color.BLACK)
	var invalid := Impl.perceptual_diff(base, tiny)
	var invalid_map: Image = invalid["diff_image"]
	var tiny_diff := Impl.perceptual_diff(tiny, tiny)
	t.check("F-70 invalid dimensions and tiny images", invalid["mean"] == 1.0 and invalid["max"] == 1.0 and invalid_map.get_pixel(0, 0).r == 1.0 and tiny_diff["mean"] == 0.0, "Mismatch returns a visible failure map; 1x1 inputs work")

	var test_root := "user://golden_test_f70_%d" % Time.get_ticks_usec()
	var test_dir := test_root.path_join("nested")
	var first := Impl.compare_to_golden(base, "low", "scene", test_dir)
	var baseline_path := test_dir.path_join("low_scene.png")
	t.check("F-70 creates PNG baseline", first["pass"] and first["created"] and first["mean"] == 0.0 and FileAccess.file_exists(baseline_path), "Missing nested directory and golden are created")
	var second := Impl.compare_to_golden(base, "low", "scene", test_dir)
	t.check("F-70 existing baseline passes", second["pass"] and not second["created"] and second["mean"] == 0.0, "PNG round trip compares identically")
	var failed := Impl.compare_to_golden(white, "low", "scene", test_dir)
	var relaxed := Impl.compare_to_golden(white, "low", "scene", test_dir, 1.0)
	var preserved := Impl.compare_to_golden(base, "low", "scene", test_dir)
	t.check("F-70 threshold and baseline preservation", not failed["pass"] and failed["mean"] > 0.02 and not failed["created"] and relaxed["pass"] and preserved["mean"] == 0.0, "Threshold controls acceptance without replacing the golden")
	var other_tier := Impl.compare_to_golden(white, "high", "scene", test_dir)
	var repeat_tier := Impl.compare_to_golden(white, "high", "scene", test_dir)
	t.check("F-70 independent tier baselines", other_tier["created"] and repeat_tier["pass"] and not repeat_tier["created"], "Same scene can have different tier goldens")

	var viewport := SubViewport.new()
	t.check("F-70 unavailable capture", Impl.capture(null) == null and Impl.capture(viewport) == null, "Headless capture safely returns null; GPU capture remains untested")
	viewport.free()
	for filename in ["low_scene.png", "high_scene.png"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(test_dir.path_join(filename)))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(test_dir))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(test_root))
