extends RefCounted
const Impl := preload("res://addons/chomu_systems/net/delta_codec.gd")


func run(t: Node) -> void:
	var bounds := AABB(Vector3(-128.0, -64.0, -32.0), Vector3(256.0, 128.0, 64.0))
	var fields: Array[String] = ["pos", "rot", "speed", "health", "active"]
	var baseline: Dictionary = {"pos": Vector3.ZERO, "rot": Quaternion.IDENTITY, "speed": 1.0, "health": 100, "active": false, "meta": {"tag": 7}}
	var unchanged: PackedByteArray = Impl.encode_entity(fields, baseline, baseline, bounds)
	t.check("F-82 unchanged state", unchanged.size() == 4 and unchanged.decode_u32(0) == 0 and Impl.decode_entity(fields, baseline, unchanged, bounds) == baseline, "Unchanged state is exactly a zero u32 mask")

	var current: Dictionary = baseline.duplicate(true)
	current["speed"] = 3.25
	var single: PackedByteArray = Impl.encode_entity(fields, baseline, current, bounds)
	var sparse: Dictionary = Impl.decode_entity(fields, baseline, single, bounds)
	t.check("F-82 single dirty field", single.size() == 8 and single.decode_u32(0) == 4 and sparse == current, "Only bit 2 and one float32 are transmitted")
	sparse["meta"]["tag"] = 99
	t.check("F-82 baseline preserved", baseline["speed"] == 1.0 and baseline["meta"]["tag"] == 7, "Decoding preserves extra fields and isolates nested baseline data")

	var position_ok: bool = true
	for sample: int in 257:
		var fraction := Vector3(float(sample) / 256.0, float((sample * 73) % 257) / 256.0, float((sample * 151) % 257) / 256.0)
		var original: Vector3 = bounds.position + fraction * bounds.size
		var restored: Vector3 = Impl.dequantize_pos(Impl.quantize_pos(original, bounds), bounds)
		var error: Vector3 = (original - restored).abs()
		var tolerance: Vector3 = bounds.size / 65535.0
		position_ok = position_ok and error.x <= tolerance.x and error.y <= tolerance.y and error.z <= tolerance.z
	t.check("F-82 pos16 precision", position_ok, "257 samples stay within one quantization step per axis")
	var flat := AABB(Vector3(3.0, 4.0, 5.0), Vector3(0.0, 8.0, 12.0))
	t.check("F-82 pos16 endpoints", Impl.quantize_pos(bounds.position, bounds) == Vector3i.ZERO and Impl.quantize_pos(bounds.end, bounds) == Vector3i(65535, 65535, 65535) and Impl.quantize_pos(bounds.end + Vector3.ONE, bounds) == Vector3i(65535, 65535, 65535) and Impl.dequantize_pos(Impl.quantize_pos(flat.position, flat), flat) == flat.position, "Endpoints, clamping and a zero extent axis")

	var worst_angle: float = 0.0
	var quat_ok: bool = true
	for sample: int in 512:
		var original := Quaternion(sin(float(sample) * 1.3), cos(float(sample) * 0.7), sin(float(sample) * 0.37), cos(float(sample) * 1.91)).normalized()
		var packed: int = Impl.encode_quat_smallest3(original)
		var restored: Quaternion = Impl.decode_quat_smallest3(packed)
		var angle_error: float = 2.0 * acos(clampf(absf(original.dot(restored)), 0.0, 1.0))
		worst_angle = maxf(worst_angle, angle_error)
		quat_ok = quat_ok and packed >= 0 and packed <= 0xFFFFFFFF and absf(restored.length() - 1.0) < 0.00001 and Impl.encode_quat_smallest3(-original) == packed
	for component: int in 4:
		var components := Vector4.ZERO
		components[component] = -1.0
		var original := Quaternion(components.x, components.y, components.z, components.w)
		var packed: int = Impl.encode_quat_smallest3(original)
		var restored: Quaternion = Impl.decode_quat_smallest3(packed)
		quat_ok = quat_ok and ((packed >> 30) & 3) == component and absf(original.dot(restored)) > cos(0.005)
	t.check("F-82 quat roundtrip error", quat_ok and worst_angle < 0.01, "512 rotations, all largest indices and q/-q; max error %.6f rad" % worst_angle)

	current = {"pos": Vector3(12.3, -21.7, 8.9), "rot": Quaternion(Vector3(1.0, 2.0, 3.0).normalized(), 2.1), "speed": 2.3456789, "health": -2147483648, "active": true, "meta": {"tag": 7}}
	var encoded: PackedByteArray = Impl.encode_entity(fields, baseline, current, bounds)
	var decoded: Dictionary = Impl.decode_entity(fields, baseline, encoded, bounds)
	var pos_error: Vector3 = (Vector3(decoded["pos"]) - Vector3(current["pos"])).abs()
	var step: Vector3 = bounds.size / 65535.0
	var expected_rotation: Quaternion = current["rot"]
	var actual_rotation: Quaternion = decoded["rot"]
	t.check("F-82 mixed wire roundtrip", encoded.size() == 23 and encoded.decode_u32(0) == 31 and pos_error.x <= step.x and pos_error.y <= step.y and pos_error.z <= step.z and absf(expected_rotation.dot(actual_rotation)) > cos(0.005) and absf(float(decoded["speed"]) - float(current["speed"])) < 0.000001 and decoded["health"] == -2147483648 and decoded["active"] == true, "6-byte pos, 4-byte quat/float/int, 1-byte bool")

	var wide_fields: Array[String] = []
	var wide_base: Dictionary = {}
	for index: int in 32:
		var key: String = "field_%d" % index
		wide_fields.append(key)
		wide_base[key] = false
	var wide_current: Dictionary = wide_base.duplicate()
	wide_current["field_31"] = true
	var high_bit: PackedByteArray = Impl.encode_entity(wide_fields, wide_base, wide_current, bounds)
	t.check("F-82 unsigned bit 31", high_bit.size() == 5 and high_bit.decode_u32(0) == 0x80000000 and Impl.decode_entity(wide_fields, wide_base, high_bit, bounds) == wide_current, "The highest dirty bit survives unsigned serialization")

	var tracker := Impl.BaselineTracker.new()
	var recorded: Dictionary = baseline.duplicate(true)
	tracker.record(10, recorded)
	recorded["meta"]["tag"] = 55
	tracker.record(11, current)
	var before_ack: bool = tracker.get_baseline().is_empty()
	var selected: Dictionary = tracker.ack(10)
	var ack_packet: PackedByteArray = Impl.encode_entity(fields, selected, baseline, bounds)
	selected["meta"]["tag"] = 88
	t.check("F-82 ack selects snapshot", before_ack and tracker.get_acked_tick() == 10 and tracker.get_baseline() == baseline and ack_packet.size() == 4, "Recording does not advance baseline; ack uses an isolated snapshot")
	var advanced: Dictionary = tracker.ack(11)
	var stale: Dictionary = tracker.ack(10)
	var unknown: Dictionary = tracker.ack(999)
	t.check("F-82 ack ordering", advanced == current and stale == current and unknown == current and tracker.get_acked_tick() == 11, "New acknowledgements advance; stale and unknown ticks are ignored")
