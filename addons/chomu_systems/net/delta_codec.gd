extends RefCounted
class_name ChomuDeltaCodec
## Ordered fields define the wire schema (at most 32). Baseline values supply
## field types, so both peers must start with the same complete baseline/schema.
## Wire order is little endian: u32 mask, then changed values in field order.

const POS_MAX: int = 65535
const QUAT_LIMIT: float = 0.7071067811865476


class BaselineTracker:
	var _states: Dictionary = {}
	var _baseline: Dictionary = {}
	var _acked_tick: int = -1

	func record(tick: int, state: Dictionary) -> void:
		_states[tick] = state.duplicate(true)

	## Unknown or stale acknowledgements never advance or rewind the baseline.
	func ack(tick: int) -> Dictionary:
		if tick > _acked_tick and _states.has(tick):
			_baseline = _states[tick].duplicate(true)
			_acked_tick = tick
			for stored_tick: int in _states.keys():
				if stored_tick <= tick:
					_states.erase(stored_tick)
		return get_baseline()

	func get_baseline() -> Dictionary:
		return _baseline.duplicate(true)

	func get_acked_tick() -> int:
		return _acked_tick


static func quantize_pos(v: Vector3, bounds: AABB) -> Vector3i:
	var result := Vector3i.ZERO
	for axis: int in 3:
		if bounds.size[axis] > 0.0:
			var unit: float = (v[axis] - bounds.position[axis]) / bounds.size[axis]
			result[axis] = int(round(clampf(unit, 0.0, 1.0) * POS_MAX))
	return result


static func dequantize_pos(v: Vector3i, bounds: AABB) -> Vector3:
	var result: Vector3 = bounds.position
	for axis: int in 3:
		result[axis] += float(clampi(v[axis], 0, POS_MAX)) / POS_MAX * bounds.size[axis]
	return result


static func encode_quat_smallest3(q: Quaternion) -> int:
	var unit: Quaternion = q.normalized() if q.length_squared() > 0.0 else Quaternion.IDENTITY
	var components := Vector4(unit.x, unit.y, unit.z, unit.w)
	var largest: int = 0
	for component: int in range(1, 4):
		if absf(components[component]) > absf(components[largest]):
			largest = component
	# q and -q represent the same rotation. Always reconstruct a positive largest.
	var sign_multiplier: float = -1.0 if components[largest] < 0.0 else 1.0
	var packed: int = largest << 30
	var shift: int = 0
	for component: int in 4:
		if component == largest:
			continue
		var unit_value: float = (components[component] * sign_multiplier + QUAT_LIMIT) / (2.0 * QUAT_LIMIT)
		var code: int = int(round(clampf(unit_value, 0.0, 1.0) * 1023.0))
		packed |= code << shift
		shift += 10
	return packed & 0xFFFFFFFF


static func decode_quat_smallest3(packed: int) -> Quaternion:
	var bits: int = packed & 0xFFFFFFFF
	var largest: int = (bits >> 30) & 3
	var result := Vector4.ZERO
	var sum_squares: float = 0.0
	var shift: int = 0
	for component: int in 4:
		if component == largest:
			continue
		var value: float = float((bits >> shift) & 1023) / 1023.0 * (2.0 * QUAT_LIMIT) - QUAT_LIMIT
		result[component] = value
		sum_squares += value * value
		shift += 10
	result[largest] = sqrt(maxf(0.0, 1.0 - sum_squares))
	return Quaternion(result.x, result.y, result.z, result.w).normalized()


static func encode_entity(fields: Array[String], baseline: Dictionary, current: Dictionary, bounds: AABB) -> PackedByteArray:
	assert(fields.size() <= 32, "Dirty masks support at most 32 fields.")
	var dirty: int = 0
	for index: int in fields.size():
		var key: String = fields[index]
		assert(baseline.has(key) and current.has(key), "Every schema field needs a baseline and current value.")
		assert(typeof(baseline[key]) == typeof(current[key]), "Field types must match the baseline schema.")
		if baseline[key] != current[key]:
			dirty |= 1 << index
	var stream := StreamPeerBuffer.new()
	stream.big_endian = false
	stream.put_u32(dirty & 0xFFFFFFFF)
	for index: int in fields.size():
		if (dirty & (1 << index)) == 0:
			continue
		var value: Variant = current[fields[index]]
		match typeof(value):
			TYPE_VECTOR3:
				var position: Vector3i = quantize_pos(value, bounds)
				stream.put_u16(position.x)
				stream.put_u16(position.y)
				stream.put_u16(position.z)
			TYPE_QUATERNION:
				stream.put_u32(encode_quat_smallest3(value))
			TYPE_FLOAT:
				stream.put_float(value)
			TYPE_INT:
				stream.put_32(value)
			TYPE_BOOL:
				stream.put_u8(1 if value else 0)
			_:
				assert(false, "Unsupported replication field type.")
	return stream.data_array


static func decode_entity(fields: Array[String], baseline: Dictionary, bytes: PackedByteArray, bounds: AABB) -> Dictionary:
	assert(fields.size() <= 32, "Dirty masks support at most 32 fields.")
	assert(bytes.size() >= 4, "Missing dirty mask.")
	var result: Dictionary = baseline.duplicate(true)
	var stream := StreamPeerBuffer.new()
	stream.big_endian = false
	stream.data_array = bytes
	var dirty: int = stream.get_u32() & 0xFFFFFFFF
	for index: int in fields.size():
		if (dirty & (1 << index)) == 0:
			continue
		var key: String = fields[index]
		assert(baseline.has(key), "Changed fields need a baseline type.")
		var field_type: int = typeof(baseline[key])
		var byte_count: int = 0
		match field_type:
			TYPE_VECTOR3:
				byte_count = 6
			TYPE_QUATERNION, TYPE_FLOAT, TYPE_INT:
				byte_count = 4
			TYPE_BOOL:
				byte_count = 1
			_:
				assert(false, "Unsupported replication field type.")
		assert(stream.get_available_bytes() >= byte_count, "Truncated field payload.")
		match field_type:
			TYPE_VECTOR3:
				var position := Vector3i(stream.get_u16(), stream.get_u16(), stream.get_u16())
				result[key] = dequantize_pos(position, bounds)
			TYPE_QUATERNION:
				result[key] = decode_quat_smallest3(stream.get_u32())
			TYPE_FLOAT:
				result[key] = stream.get_float()
			TYPE_INT:
				result[key] = stream.get_32()
			TYPE_BOOL:
				result[key] = stream.get_u8() != 0
	return result
