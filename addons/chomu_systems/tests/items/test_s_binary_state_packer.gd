extends RefCounted

const Impl := preload("res://addons/chomu_systems/sheet/binary_state_packer.gd")

func _resign(packet: PackedByteArray) -> PackedByteArray:
	var body: PackedByteArray = packet.slice(0, packet.size() - 32)
	var hasher: HashingContext = HashingContext.new()
	hasher.start(HashingContext.HASH_SHA256)
	hasher.update(body)
	body.append_array(hasher.finish())
	return body

func run(t: Node) -> void:
	var packer = Impl.new()
	var schema: Array = []
	var types: Array[String] = ["bool", "u8", "u16", "u32", "i32", "i64", "f32", "f64", "vector2", "vector3", "string", "bytes"]
	for field_type in types:
		schema.append({"key": field_type, "type": field_type})
	var configured: bool = packer.configure(schema, 37)
	var values: Dictionary = {
		"bool": true, "u8": 255, "u16": 0x1234, "u32": 0xFFFFFFFF,
		"i32": -2147483648, "i64": -9223372036854775807 - 1,
		"f32": 1.25, "f64": -1.23456789012345, "vector2": Vector2(1.5, -2.5),
		"vector3": Vector3(3.25, 4.5, -5.75), "string": "Save नमस्ते 🎮 end",
		"bytes": PackedByteArray([0, 255, 128, 42]),
	}
	var packet: PackedByteArray = packer.pack(values)
	var restored: Dictionary = packer.unpack(packet)
	t.check("S-37 all field types round trip", configured and restored == values, packer.get_last_error())
	var layout_ok: bool = packet.size() > 82 and packet.slice(0, 4) == PackedByteArray([66, 83, 80, 49])
	layout_ok = layout_ok and packet.decode_u16(4) == 1 and packet.decode_u16(6) == 37
	layout_ok = layout_ok and packet.decode_u32(8) == packet.size() - 76
	layout_ok = layout_ok and packet.slice(44, 48) == PackedByteArray([1, 255, 0x34, 0x12])
	t.check("S-37 documented little endian frame", layout_ok)
	var reversed: Dictionary = {}
	for index in range(types.size() - 1, -1, -1):
		reversed[types[index]] = values[types[index]]
	t.check("S-37 schema controls deterministic bytes", packer.pack(reversed) == packet and packer.pack(values) == packet)
	var saved: Dictionary = packer.save_state()
	var second = Impl.new()
	var state_ok: bool = second.load_state(saved) and second.unpack(packet) == values
	saved["schema"][0]["key"] = "mutated"
	schema[0]["type"] = "bytes"
	state_ok = state_ok and second.pack(values) == packet and packer.pack(values) == packet
	state_ok = state_ok and not second.load_state({"schema": []}) and second.pack(values) == packet
	state_ok = state_ok and not second.configure([{"key": "x", "type": "u8"}, {"key": "x", "type": "u16"}]) and second.pack(values) == packet
	t.check("S-37 configuration copies and atomic rollback", state_ok)
	var damaged: PackedByteArray = packet.duplicate()
	damaged[45] ^= 1
	var reject_ok: bool = packer.unpack(damaged).is_empty() and not packer.get_last_error().is_empty()
	reject_ok = reject_ok and packer.unpack(packet.slice(0, 50)).is_empty()
	damaged = packet.duplicate()
	damaged.append(0)
	reject_ok = reject_ok and packer.unpack(damaged).is_empty()
	damaged = packet.duplicate()
	damaged[0] = 0
	reject_ok = reject_ok and packer.unpack(_resign(damaged)).is_empty()
	t.check("S-37 corruption truncation and trailing bytes rejected", reject_ok)
	var alternate = Impl.new()
	alternate.configure([{"key": "different", "type": "u8"}], 37)
	var mismatch_ok: bool = alternate.unpack(packet).is_empty()
	second.configure(packer.save_state()["schema"], 38)
	mismatch_ok = mismatch_ok and second.unpack(packet).is_empty()
	t.check("S-37 schema and application version enforced", mismatch_ok)
	var invalid: Dictionary = values.duplicate(true)
	invalid["u32"] = 4294967296
	var validation_ok: bool = packer.pack(invalid).is_empty()
	invalid["u32"] = -1
	validation_ok = validation_ok and packer.pack(invalid).is_empty()
	invalid = values.duplicate(true)
	invalid["f32"] = INF
	validation_ok = validation_ok and packer.pack(invalid).is_empty()
	invalid["f32"] = 1.0e100
	validation_ok = validation_ok and packer.pack(invalid).is_empty()
	invalid = values.duplicate(true)
	invalid["bool"] = 1
	validation_ok = validation_ok and packer.pack(invalid).is_empty()
	invalid = values.duplicate(true)
	invalid.erase("bytes")
	validation_ok = validation_ok and packer.pack(invalid).is_empty()
	invalid = values.duplicate(true)
	invalid["extra"] = 0
	validation_ok = validation_ok and packer.pack(invalid).is_empty()
	t.check("S-37 strict types ranges and required fields", validation_ok)
	var bounded = Impl.new()
	bounded.configure([{"key": "blob", "type": "bytes"}], 1, 84)
	var exact: PackedByteArray = bounded.pack({"blob": PackedByteArray([1, 2, 3, 4])})
	var limits_ok: bool = exact.size() == 84 and bounded.unpack(exact)["blob"] == PackedByteArray([1, 2, 3, 4])
	limits_ok = limits_ok and bounded.pack({"blob": PackedByteArray([1, 2, 3, 4, 5])}).is_empty()
	limits_ok = limits_ok and bounded.unpack(packet).is_empty()
	var empty_packet: PackedByteArray = bounded.pack({"blob": PackedByteArray()})
	limits_ok = limits_ok and bounded.unpack(empty_packet)["blob"].is_empty()
	t.check("S-37 exact byte limits and empty variable data", limits_ok)
	var malformed_ok: bool = true
	damaged = packet.duplicate()
	damaged[44] = 2
	malformed_ok = malformed_ok and packer.unpack(_resign(damaged)).is_empty()
	var text_packer = Impl.new()
	text_packer.configure([{"key": "text", "type": "string"}])
	var text_packet: PackedByteArray = text_packer.pack({"text": "ok"})
	damaged = text_packet.duplicate()
	damaged.encode_u32(44, 0xFFFFFFFF)
	malformed_ok = malformed_ok and text_packer.unpack(_resign(damaged)).is_empty()
	damaged = text_packet.duplicate()
	damaged[48] = 0xC0
	damaged[49] = 0x80
	malformed_ok = malformed_ok and text_packer.unpack(_resign(damaged)).is_empty()
	damaged = packet.duplicate()
	damaged.encode_float(64, NAN)
	malformed_ok = malformed_ok and packer.unpack(_resign(damaged)).is_empty()
	malformed_ok = malformed_ok and packer.unpack(packet) == values and packer.get_last_error().is_empty()
	t.check("S-37 hostile signed frames and recovery", malformed_ok)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 37
	var bulk: PackedByteArray = PackedByteArray()
	bulk.resize(140000)
	for index in bulk.size():
		bulk[index] = rng.randi_range(0, 255)
	var bulk_packer = Impl.new()
	bulk_packer.configure([{"key": "blob", "type": "bytes"}])
	var bulk_packet: PackedByteArray = bulk_packer.pack({"blob": bulk})
	var bulk_ok: bool = bulk_packer.unpack(bulk_packet).get("blob") == bulk
	bulk_packet[70000] ^= 1
	bulk_ok = bulk_ok and bulk_packer.unpack(bulk_packet).is_empty()
	t.check("S-37 bulk data crosses bounded hash chunks", bulk_ok)
