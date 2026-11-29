extends RefCounted
class_name ChomuMotionMatching
## Feature-vector motion matching and analytic IK; no ozz/ACL integration.
## Features may encode poses, velocities and trajectory samples in a fixed order.

var _clips: Dictionary = {}
var _clip_names: Array[String] = []
var _frame_counts: Array[int] = []
var _feature_mean := PackedFloat32Array()
var _feature_std := PackedFloat32Array()
var _normalized: bool = false
var _feature_count: int = 0
var _transition_cost: float = 0.1
var _current_clip_idx: int = -1
var _current_frame_idx: int = -1

## Amount subtracted from distances in the current clip. Costs can be negative.
var transition_cost: float:
	get:
		return _transition_cost
	set(value):
		set_transition_cost(value)

## Copy a nonempty clip. All clips must use the same nonempty feature layout.
## Accepts ordinary Arrays as well as Array[Dictionary]. Invalid clips are rejected.
func add_clip(name: String, frames: Array) -> void:
	if _clips.has(name) or frames.is_empty():
		push_error("Motion matching requires a unique clip with nonempty frames.")
		return
	var dimension: int = _feature_count
	for frame in frames:
		if not frame is Dictionary or not frame.get("features") is PackedFloat32Array:
			push_error("Motion matching frames require PackedFloat32Array features.")
			return
		var features: PackedFloat32Array = frame["features"]
		if dimension == 0:
			dimension = features.size()
		if dimension == 0 or features.size() != dimension or not _finite_features(features):
			push_error("Motion matching features must be finite and have a fixed nonzero length.")
			return
	_clips[name] = frames.duplicate(true)
	_clip_names.append(name)
	_frame_counts.append(frames.size())
	_feature_count = dimension
	_normalized = false

## Population mean/std across every frame. Constant dimensions use std = 1.
## Query also calls this lazily after adding a clip.
func normalize() -> void:
	if _feature_count == 0:
		return
	var total_frames: int = 0
	for count in _frame_counts:
		total_frames += count
	_feature_mean.resize(_feature_count)
	_feature_std.resize(_feature_count)
	for dimension in range(_feature_count):
		var total: float = 0.0
		for clip_name in _clip_names:
			for frame in _clips[clip_name]:
				total += frame["features"][dimension]
		var mean_value: float = total / float(total_frames)
		var variance_sum: float = 0.0
		for clip_name in _clip_names:
			for frame in _clips[clip_name]:
				var difference: float = frame["features"][dimension] - mean_value
				variance_sum += difference * difference
		_feature_mean[dimension] = mean_value
		var deviation: float = sqrt(variance_sum / float(total_frames))
		_feature_std[dimension] = deviation if deviation > 0.0 else 1.0
	_normalized = true

## Weighted squared Euclidean distance after normalization, minus continuation bias.
## Empty weights mean uniform weights; otherwise supply one nonnegative weight per
## dimension. Invalid/empty queries return {clip: "", frame: -1, cost: INF}.
## Equal costs resolve by insertion order. A successful query updates current state.
func query(features: PackedFloat32Array, weights: PackedFloat32Array = PackedFloat32Array()) -> Dictionary:
	var missing: Dictionary = {"clip": "", "frame": -1, "cost": INF}
	if _feature_count == 0 or features.size() != _feature_count or not _finite_features(features):
		return missing
	if not weights.is_empty():
		if weights.size() != _feature_count or not _finite_features(weights):
			return missing
		for weight in weights:
			if weight < 0.0:
				return missing
	if not _normalized:
		normalize()
	var best_cost: float = INF
	var best_clip: int = -1
	var best_frame: int = -1
	for clip_idx in range(_clip_names.size()):
		var frames: Array = _clips[_clip_names[clip_idx]]
		for frame_idx in range(frames.size()):
			var stored: PackedFloat32Array = frames[frame_idx]["features"]
			var cost: float = 0.0
			for dimension in range(_feature_count):
				# The means cancel when subtracting the two normalized vectors.
				var difference: float = (float(stored[dimension]) - float(features[dimension])) / _feature_std[dimension]
				var weight: float = 1.0 if weights.is_empty() else weights[dimension]
				cost += weight * difference * difference
			if clip_idx == _current_clip_idx:
				cost -= _transition_cost
			if cost < best_cost:
				best_cost = cost
				best_clip = clip_idx
				best_frame = frame_idx
	if best_clip < 0:
		return missing
	_current_clip_idx = best_clip
	_current_frame_idx = best_frame
	return {"clip": _clip_names[best_clip], "frame": best_frame, "cost": best_cost}

func set_transition_cost(cost: float) -> void:
	if is_finite(cost):
		_transition_cost = maxf(0.0, cost)

func get_current_clip_idx() -> int:
	return _current_clip_idx

func get_current_frame_idx() -> int:
	return _current_frame_idx

static func _finite_features(features: PackedFloat32Array) -> bool:
	for value in features:
		if not is_finite(value):
			return false
	return true

## Pole is a world-space point selecting the elbow side. Returns [mid, end].
## Outer unreachable targets fully extend; targets inside |L1-L2| fold to the
## nearest reachable radius. Collinear poles and zero-length bones are supported.
static func two_bone_ik(root: Vector3, mid: Vector3, end: Vector3, target: Vector3, pole: Vector3) -> Array[Vector3]:
	var first_length: float = root.distance_to(mid)
	var second_length: float = mid.distance_to(end)
	var offset: Vector3 = target - root
	var distance: float = offset.length()
	var forward: Vector3 = offset / distance if distance > 0.0 else (end - root).normalized()
	if forward.is_zero_approx():
		forward = Vector3.RIGHT
	if distance >= first_length + second_length:
		return [root + forward * first_length, root + forward * (first_length + second_length)]
	if first_length == 0.0:
		return [root, root + forward * second_length]
	if second_length == 0.0:
		var straight_mid: Vector3 = root + forward * first_length
		return [straight_mid, straight_mid]
	var bend: Vector3 = pole - root
	bend -= forward * bend.dot(forward)
	if bend.is_zero_approx():
		bend = mid - root
		bend -= forward * bend.dot(forward)
	if bend.is_zero_approx():
		var axis: Vector3 = Vector3.UP if absf(forward.y) < 0.9 else Vector3.RIGHT
		bend = axis - forward * axis.dot(forward)
	bend = bend.normalized()
	var reach: float = clampf(distance, absf(first_length - second_length), first_length + second_length)
	if reach == 0.0:
		return [root + bend * first_length, root]
	var along: float = (first_length * first_length - second_length * second_length + reach * reach) / (2.0 * reach)
	var height: float = sqrt(maxf(0.0, first_length * first_length - along * along))
	return [root + forward * along + bend * height, root + forward * reach]
