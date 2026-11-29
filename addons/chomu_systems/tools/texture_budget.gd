extends RefCounted
class_name ChomuTextureBudget
## Searches downscale/mip levels; ASTC block selection is unavailable in GDScript.

const K1: float = 0.01
const K2: float = 0.03
const L: float = 1.0 # Image.get_pixel() returns normalized channels.

static func ssim(a: Image, b: Image) -> float:
	## Mean grayscale SSIM over non-overlapping 8x8 windows, including edge tiles.
	if a == null or b == null or a.is_empty() or b.is_empty():
		return 0.0
	if a.get_width() != b.get_width() or a.get_height() != b.get_height():
		return 0.0
	var total: float = 0.0
	var window_count: int = 0
	for y in range(0, a.get_height(), 8):
		for x in range(0, a.get_width(), 8):
			total += _compute_window_ssim(a, b, x, y)
			window_count += 1
	return total / float(window_count)

static func _compute_window_ssim(a: Image, b: Image, x: int, y: int) -> float:
	var sum_a: float = 0.0
	var sum_b: float = 0.0
	var sum_a2: float = 0.0
	var sum_b2: float = 0.0
	var sum_ab: float = 0.0
	var tile_width: int = mini(8, a.get_width() - x)
	var tile_height: int = mini(8, a.get_height() - y)
	for dy in range(tile_height):
		for dx in range(tile_width):
			var pixel_a: Color = a.get_pixel(x + dx, y + dy)
			var pixel_b: Color = b.get_pixel(x + dx, y + dy)
			var lum_a: float = pixel_a.r * 0.299 + pixel_a.g * 0.587 + pixel_a.b * 0.114
			var lum_b: float = pixel_b.r * 0.299 + pixel_b.g * 0.587 + pixel_b.b * 0.114
			sum_a += lum_a
			sum_b += lum_b
			sum_a2 += lum_a * lum_a
			sum_b2 += lum_b * lum_b
			sum_ab += lum_a * lum_b
	var count: float = float(tile_width * tile_height)
	var mean_a: float = sum_a / count
	var mean_b: float = sum_b / count
	var variance_a: float = maxf(0.0, sum_a2 / count - mean_a * mean_a)
	var variance_b: float = maxf(0.0, sum_b2 / count - mean_b * mean_b)
	var covariance: float = sum_ab / count - mean_a * mean_b
	var c1: float = (K1 * L) * (K1 * L)
	var c2: float = (K2 * L) * (K2 * L)
	return clampf(((2.0 * mean_a * mean_b + c1) * (2.0 * covariance + c2)) / ((mean_a * mean_a + mean_b * mean_b + c1) * (variance_a + variance_b + c2)), -1.0, 1.0)

static func degrade(img: Image, level: int) -> Image:
	## Independent copy, reduced by 2^level and restored to the original dimensions.
	if img == null:
		return Image.new()
	var result: Image = img.duplicate()
	if img.is_empty() or level <= 0:
		return result
	var factor: float = pow(2.0, float(mini(level, _max_level(img))))
	var reduced_width: int = maxi(1, int(float(img.get_width()) / factor))
	var reduced_height: int = maxi(1, int(float(img.get_height()) / factor))
	result.clear_mipmaps()
	result.resize(reduced_width, reduced_height, Image.INTERPOLATE_BILINEAR)
	result.resize(img.get_width(), img.get_height(), Image.INTERPOLATE_BILINEAR)
	return result

static func _max_level(img: Image) -> int:
	var extent: int = maxi(img.get_width(), img.get_height())
	var level: int = 0
	while extent > 1:
		extent = int(float(extent) / 2.0)
		level += 1
	return level

static func optimize(textures: Array, budget_bytes: int) -> Dictionary:
	## Unique ids map to levels. Uses the specified RGBA8 model: w*h*4 / 4^level.
	## Stops at 1x1; an infeasible budget returns the maximally reduced allocation.
	var result: Dictionary = {}
	var candidates: Array[Dictionary] = []
	var total_bytes: float = 0.0
	for texture: Dictionary in textures:
		var img: Image = texture["image"]
		var texture_id: Variant = texture["id"]
		result[texture_id] = 0
		if img == null or img.is_empty():
			continue
		var base_bytes: float = float(img.get_width()) * float(img.get_height()) * 4.0
		total_bytes += base_bytes
		candidates.append({
			"id": texture_id, "image": img,
			"importance": maxf(0.0, float(texture.get("importance", 1.0))),
			"level": 0, "max_level": _max_level(img),
			"bytes": base_bytes, "score": 1.0, "next_score": -INF,
		})
	while total_bytes > float(budget_bytes):
		var best_index: int = -1
		var best_ratio: float = INF
		for index in range(candidates.size()):
			var candidate: Dictionary = candidates[index]
			var level: int = candidate["level"]
			if level >= int(candidate["max_level"]):
				continue
			var img: Image = candidate["image"]
			if float(candidate["next_score"]) == -INF:
				candidate["next_score"] = ssim(img, degrade(img, level + 1))
			var saved_bytes: float = float(candidate["bytes"]) * 0.75
			var loss: float = maxf(0.0, float(candidate["score"]) - float(candidate["next_score"]))
			var ratio: float = float(candidate["importance"]) * loss / saved_bytes
			if ratio < best_ratio:
				best_ratio = ratio
				best_index = index
		if best_index < 0:
			break
		var chosen: Dictionary = candidates[best_index]
		total_bytes -= float(chosen["bytes"]) * 0.75
		chosen["bytes"] = float(chosen["bytes"]) * 0.25
		chosen["level"] = int(chosen["level"]) + 1
		chosen["score"] = chosen["next_score"]
		chosen["next_score"] = -INF
		result[chosen["id"]] = chosen["level"]
	return result
