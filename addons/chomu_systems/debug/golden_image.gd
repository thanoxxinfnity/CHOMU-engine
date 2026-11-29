extends RefCounted
class_name ChomuGoldenImage

## Partial FLIP-like approximation, not the reference FLIP metric.
## RGB is treated as sRGB; alpha is ignored. Inputs are never modified.
## Returns {mean: float, max: float, diff_image: Image}, with errors in [0, 1].
static func perceptual_diff(a: Image, b: Image) -> Dictionary:
	if a == null or b == null or a.is_empty() or b.is_empty():
		return _invalid_diff()
	if a.get_size() != b.get_size() or a.is_compressed() or b.is_compressed():
		return _invalid_diff()

	var a_colour := _box_blur(_image_to_opponent(a))
	var b_colour := _box_blur(_image_to_opponent(b))
	var width := a.get_width()
	var height := a.get_height()
	var diff_image := Image.create(width, height, false, Image.FORMAT_RF)
	var total_error := 0.0
	var max_error := 0.0
	for y in height:
		for x in width:
			var ac := a_colour.get_pixel(x, y)
			var bc := b_colour.get_pixel(x, y)
			var delta := Vector3(ac.r - bc.r, ac.g - bc.g, ac.b - bc.b)
			# Each opponent channel spans at most one unit.
			var colour_error := delta.length() / sqrt(3.0)
			# Sobel compares gradient vectors, including edge orientation.
			var edge_delta := _sobel_edge(a_colour, x, y) - _sobel_edge(b_colour, x, y)
			var edge_error := edge_delta.length() / (8.0 * sqrt(2.0))
			var error := clampf(0.8 * colour_error + 0.2 * edge_error, 0.0, 1.0)
			diff_image.set_pixel(x, y, Color(error, error, error, 1.0))
			total_error += error
			max_error = maxf(max_error, error)
	return {"mean": total_error / float(width * height), "max": max_error, "diff_image": diff_image}

static func _invalid_diff() -> Dictionary:
	var diff_image := Image.create(1, 1, false, Image.FORMAT_RF)
	diff_image.fill(Color.WHITE)
	return {"mean": 1.0, "max": 1.0, "diff_image": diff_image}

static func _image_to_opponent(img: Image) -> Image:
	var result := Image.create(img.get_width(), img.get_height(), false, Image.FORMAT_RGBF)
	for y in img.get_height():
		for x in img.get_width():
			var pixel := img.get_pixel(x, y)
			pixel = Color(clampf(pixel.r, 0.0, 1.0), clampf(pixel.g, 0.0, 1.0), clampf(pixel.b, 0.0, 1.0)).srgb_to_linear()
			var luminance := 0.2126 * pixel.r + 0.7152 * pixel.g + 0.0722 * pixel.b
			var cx := 0.5 * (pixel.r - pixel.g)
			var cz := 0.25 * (pixel.r + pixel.g - 2.0 * pixel.b)
			result.set_pixel(x, y, Color(luminance, cx, cz, 1.0))
	return result

static func _box_blur(img: Image) -> Image:
	var width := img.get_width()
	var height := img.get_height()
	var result := Image.create(width, height, false, Image.FORMAT_RGBF)
	for y in height:
		for x in width:
			var total := Vector3.ZERO
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					# Clamp at the boundary so flat images have no artificial edges.
					var pixel := img.get_pixel(clampi(x + dx, 0, width - 1), clampi(y + dy, 0, height - 1))
					total += Vector3(pixel.r, pixel.g, pixel.b)
			total /= 9.0
			result.set_pixel(x, y, Color(total.x, total.y, total.z, 1.0))
	return result

static func _sobel_edge(img: Image, x: int, y: int) -> Vector2:
	var gradient := Vector2.ZERO
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			var luminance := img.get_pixel(clampi(x + dx, 0, img.get_width() - 1), clampi(y + dy, 0, img.get_height() - 1)).r
			var weight_x := dx * (2 if dy == 0 else 1)
			var weight_y := dy * (2 if dx == 0 else 1)
			gradient += Vector2(weight_x, weight_y) * luminance
	return gradient

## Baselines use <dir>/<tier>_<name>.png, preserving the existing public path.
## A failed read/write or invalid input fails comparison without claiming creation.
static func compare_to_golden(img: Image, tier: String, name: String, dir: String = "user://golden", threshold: float = 0.02) -> Dictionary:
	var failure := {"pass": false, "mean": 1.0, "created": false}
	if img == null or img.is_empty() or img.is_compressed():
		return failure
	if not tier.is_valid_filename() or not name.is_valid_filename():
		return failure
	var filename := dir.path_join("%s_%s.png" % [tier, name])
	if not FileAccess.file_exists(filename):
		if DirAccess.make_dir_recursive_absolute(dir) != OK:
			return failure
		if img.save_png(filename) != OK:
			return failure
		return {"pass": true, "mean": 0.0, "created": true}
	var golden := Image.new()
	if golden.load(filename) != OK:
		return failure
	var diff := perceptual_diff(img, golden)
	var mean_error: float = diff["mean"]
	var compatible := img.get_size() == golden.get_size()
	return {"pass": compatible and mean_error <= threshold, "mean": mean_error, "created": false}

## Call after the viewport has rendered (e.g. await RenderingServer.frame_post_draw).
## GPU capture is untested here; headless/dummy rendering has no readable texture.
static func capture(viewport: Viewport) -> Image:
	if not is_instance_valid(viewport) or DisplayServer.get_name() == "headless":
		return null
	var texture := viewport.get_texture()
	if texture == null or not texture.get_rid().is_valid():
		return null
	var captured := texture.get_image()
	if captured == null or captured.is_empty():
		return null
	return captured
