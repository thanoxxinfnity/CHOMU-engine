extends RefCounted
class_name ChomuAdditiveAnimationLayers
## CPU-only local-space additive poses for damage, recoil and breathing.
## Pose layout: positions/scales: PackedVector3Array; rotations: PackedVector4Array
## (quaternion x,y,z,w), each with bone_count entries in Skeleton3D bone order.
## Translation deltas are parent-local; rotation deltas are reference^-1 * sample,
## postmultiplied onto the base. Scale ratios multiply the base. Layers compose
## in insertion order; masks and weights are clamped to [0,1]. Positive scales
## and finite, nonzero quaternions are required. Inputs are copied on insertion.
## Packed storage and Godot's native vector/quaternion math keep per-bone RAM low
## and use the engine/platform math implementation (including ARM builds).
## Call advance(delta) explicitly, then evaluate(base) or apply_to_skeleton().

var _bone_count: int = 0
var _layers: Array[Dictionary] = []

## Construct for a fixed skeleton size. Zero bones is a valid empty mixer.
func _init(bone_count: int = 0) -> void:
	_bone_count = maxi(0, bone_count)

## Returns the fixed number of bones.
func get_bone_count() -> int:
	return _bone_count

## Creates an identity pose in the public packed layout.
static func identity_pose(bone_count: int) -> Dictionary:
	var positions := PackedVector3Array()
	var rotations := PackedVector4Array()
	var scales := PackedVector3Array()
	for i in maxi(0, bone_count):
		positions.append(Vector3.ZERO)
		rotations.append(Vector4(0, 0, 0, 1))
		scales.append(Vector3.ONE)
	return {"positions": positions, "rotations": rotations, "scales": scales}

## Adds or replaces a layer, preserving its insertion order. Empty mask means
## all bones; otherwise one weight per bone is required. Invalid input returns
## false without changing state. Replacing a layer cancels its envelope.
func add_layer(id: StringName, reference: Dictionary, sample: Dictionary, weight: float = 1.0, mask: PackedFloat32Array = PackedFloat32Array()) -> bool:
	if id == &"" or not _valid_pose(reference, _bone_count) or not _valid_pose(sample, _bone_count) or not is_finite(weight):
		return false
	if not mask.is_empty() and mask.size() != _bone_count:
		return false
	var copied_mask := mask.duplicate()
	for i in copied_mask.size():
		if not is_finite(copied_mask[i]):
			return false
		copied_mask[i] = clampf(copied_mask[i], 0.0, 1.0)
	var delta := identity_pose(_bone_count)
	for i in _bone_count:
		delta.positions[i] = sample.positions[i] - reference.positions[i]
		var rotation: Quaternion = _quaternion(reference.rotations[i]).inverse() * _quaternion(sample.rotations[i])
		delta.rotations[i] = _vector(rotation.normalized())
		delta.scales[i] = sample.scales[i] / reference.scales[i]
	if not _valid_pose(delta, _bone_count):
		return false
	var layer: Dictionary = {"id": id, "delta": delta, "mask": copied_mask, "weight": clampf(weight, 0.0, 1.0), "envelope": PackedFloat64Array()}
	var index := _find(id)
	if index < 0:
		_layers.append(layer)
	else:
		_layers[index] = layer
	return true

## Removes a layer; returns false for an unknown id.
func remove_layer(id: StringName) -> bool:
	var index := _find(id)
	if index < 0:
		return false
	_layers.remove_at(index)
	return true

## Sets a static weight and cancels any running envelope.
func set_weight(id: StringName, weight: float) -> bool:
	var index := _find(id)
	if index < 0 or not is_finite(weight):
		return false
	_layers[index].weight = clampf(weight, 0.0, 1.0)
	_layers[index].envelope = PackedFloat64Array()
	return true

## Restarts a linear attack/hold/release envelope, in seconds. A zero attack
## starts at peak immediately; a zero total duration produces zero weight.
func trigger(id: StringName, attack: float, hold: float, release: float, peak: float = 1.0) -> bool:
	var index := _find(id)
	if index < 0 or not is_finite(attack) or not is_finite(hold) or not is_finite(release) or not is_finite(peak):
		return false
	if attack < 0.0 or hold < 0.0 or release < 0.0 or not is_finite(attack + hold + release):
		return false
	var envelope := PackedFloat64Array([0.0, attack, hold, release, clampf(peak, 0.0, 1.0)])
	_layers[index].envelope = envelope
	_layers[index].weight = _envelope_weight(envelope)
	return true

## Advances envelopes by a finite nonnegative timestep. Evaluation never
## advances time, so repeated evaluation is deterministic and side-effect free.
func advance(delta_seconds: float) -> bool:
	if not is_finite(delta_seconds) or delta_seconds < 0.0:
		return false
	for layer in _layers:
		var envelope: PackedFloat64Array = layer.envelope
		if envelope.is_empty():
			continue
		var duration: float = envelope[1] + envelope[2] + envelope[3]
		envelope[0] = minf(duration, envelope[0] + delta_seconds)
		layer.weight = _envelope_weight(envelope)
		layer.envelope = envelope if envelope[0] < duration else PackedFloat64Array()
	return true

## Returns a fresh blended pose, or {} for invalid input. Rotations use
## shortest-arc identity-to-delta slerp; scales use geometric interpolation.
func evaluate(base: Dictionary) -> Dictionary:
	if not _valid_pose(base, _bone_count):
		return {}
	var result: Dictionary = base.duplicate(true)
	for i in _bone_count:
		var position: Vector3 = base.positions[i]
		var rotation := _quaternion(base.rotations[i])
		var scale_value: Vector3 = base.scales[i]
		for layer in _layers:
			var mask: PackedFloat32Array = layer.mask
			var weight: float = layer.weight * (1.0 if mask.is_empty() else mask[i])
			if weight <= 0.0:
				continue
			var delta: Dictionary = layer.delta
			position += delta.positions[i] * weight
			rotation = rotation * Quaternion.IDENTITY.slerp(_quaternion(delta.rotations[i]), weight)
			var ratio: Vector3 = delta.scales[i]
			scale_value *= Vector3(pow(ratio.x, weight), pow(ratio.y, weight), pow(ratio.z, weight))
		result.positions[i] = position
		result.rotations[i] = _vector(rotation.normalized())
		result.scales[i] = scale_value
	return result

## Captures Skeleton3D's local animation pose, not its rest/global transforms.
## Capture the base before applying layers each frame to avoid accumulation.
static func capture_skeleton(skeleton: Skeleton3D) -> Dictionary:
	var pose := identity_pose(skeleton.get_bone_count())
	for i in skeleton.get_bone_count():
		pose.positions[i] = skeleton.get_bone_pose_position(i)
		pose.rotations[i] = _vector(skeleton.get_bone_pose_rotation(i))
		pose.scales[i] = skeleton.get_bone_pose_scale(i)
	return pose

## Blends the supplied base and writes Skeleton3D local bone poses headlessly.
func apply_to_skeleton(skeleton: Skeleton3D, base: Dictionary) -> bool:
	if skeleton == null or skeleton.get_bone_count() != _bone_count:
		return false
	var pose := evaluate(base)
	if pose.is_empty():
		return false
	for i in _bone_count:
		skeleton.set_bone_pose_position(i, pose.positions[i])
		skeleton.set_bone_pose_rotation(i, _quaternion(pose.rotations[i]))
		skeleton.set_bone_pose_scale(i, pose.scales[i])
	return true

## Returns an independent, versioned snapshot, including active envelopes.
## Native Dictionary/packed values are suitable for FileAccess.store_var().
func save_state() -> Dictionary:
	return {"version": 1, "bone_count": _bone_count, "layers": _layers.duplicate(true)}

## Restores a validated snapshot atomically. Invalid data leaves state intact.
func load_state(state: Dictionary) -> bool:
	if state.get("version") != 1 or typeof(state.get("bone_count")) != TYPE_INT or typeof(state.get("layers")) != TYPE_ARRAY:
		return false
	var count_value: int = state.bone_count
	if count_value < 0:
		return false
	var restored: Array[Dictionary] = []
	var ids: Dictionary = {}
	for value in state.layers:
		if typeof(value) != TYPE_DICTIONARY:
			return false
		var layer: Dictionary = value
		if typeof(layer.get("id")) != TYPE_STRING_NAME or layer.id == &"" or ids.has(layer.id):
			return false
		if typeof(layer.get("delta")) != TYPE_DICTIONARY or not _valid_pose(layer.delta, count_value):
			return false
		if typeof(layer.get("mask")) != TYPE_PACKED_FLOAT32_ARRAY or typeof(layer.get("envelope")) != TYPE_PACKED_FLOAT64_ARRAY:
			return false
		var mask: PackedFloat32Array = layer.mask
		if not mask.is_empty() and mask.size() != count_value:
			return false
		for weight in mask:
			if not is_finite(weight) or weight < 0.0 or weight > 1.0:
				return false
		if typeof(layer.get("weight")) != TYPE_FLOAT or not is_finite(layer.weight) or layer.weight < 0.0 or layer.weight > 1.0:
			return false
		var envelope: PackedFloat64Array = layer.envelope
		if not envelope.is_empty():
			if envelope.size() != 5:
				return false
			for component in envelope:
				if not is_finite(component) or component < 0.0:
					return false
			var duration: float = envelope[1] + envelope[2] + envelope[3]
			if not is_finite(duration) or envelope[0] > duration or envelope[4] > 1.0 or not is_equal_approx(layer.weight, _envelope_weight(envelope)):
				return false
		ids[layer.id] = true
		restored.append(layer.duplicate(true))
	_bone_count = count_value
	_layers = restored
	return true

func _find(id: StringName) -> int:
	for i in _layers.size():
		if _layers[i].id == id:
			return i
	return -1

static func _quaternion(value: Vector4) -> Quaternion:
	return Quaternion(value.x, value.y, value.z, value.w).normalized()

static func _vector(value: Quaternion) -> Vector4:
	return Vector4(value.x, value.y, value.z, value.w)

static func _valid_pose(pose: Dictionary, count_value: int) -> bool:
	if typeof(pose.get("positions")) != TYPE_PACKED_VECTOR3_ARRAY or typeof(pose.get("rotations")) != TYPE_PACKED_VECTOR4_ARRAY or typeof(pose.get("scales")) != TYPE_PACKED_VECTOR3_ARRAY:
		return false
	if pose.positions.size() != count_value or pose.rotations.size() != count_value or pose.scales.size() != count_value:
		return false
	for i in count_value:
		var position: Vector3 = pose.positions[i]
		var rotation: Vector4 = pose.rotations[i]
		var scale_value: Vector3 = pose.scales[i]
		if not position.is_finite() or not rotation.is_finite() or not scale_value.is_finite():
			return false
		var norm: float = rotation.length_squared()
		if not is_finite(norm) or norm < 0.000000000001 or scale_value.x <= 0.0 or scale_value.y <= 0.0 or scale_value.z <= 0.0:
			return false
	return true

static func _envelope_weight(envelope: PackedFloat64Array) -> float:
	var elapsed: float = envelope[0]
	if elapsed >= envelope[1] + envelope[2] + envelope[3]:
		return 0.0
	if elapsed < envelope[1]:
		return envelope[4] * elapsed / envelope[1]
	if elapsed < envelope[1] + envelope[2]:
		return envelope[4]
	return envelope[4] * (1.0 - (elapsed - envelope[1] - envelope[2]) / envelope[3])
