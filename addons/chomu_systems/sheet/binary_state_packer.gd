extends RefCounted
class_name ChomuBinaryStatePacker
## Schema-driven, little-endian binary saves, independent of nodes and rendering.
## Schema: ordered [{"key": String, "type": String}]. All keys are required.
## Types: bool, u8/u16/u32, i32/i64, f32/f64, vector2/vector3 (f32), string, bytes.
## Wire: "BSP1" (4), format u16 (1), schema version u16, payload length u32,
## schema SHA-256 (32), payload, frame SHA-256 (32). Header is 44 bytes.
## Strings are NUL-free UTF-8 and bytes are raw; both have a u32 byte-length prefix.
## Schema order defines payload order. Floats must be finite. No Variant objects,
## resources, compression, networking or executable deserialization are supported.
## Uses native StreamPeerBuffer bulk operations, not per-byte GDScript loops.
## No architecture-specific SIMD intrinsics are exposed by GDScript.

const HEADER_BYTES: int = 44
const TRAILER_BYTES: int = 32
const MAGIC: int = 0x31505342
const FORMAT_VERSION: int = 1
const MAX_PACKET_BYTES: int = 64 * 1024 * 1024
const FIXED_BYTES: Dictionary = {
	"bool": 1, "u8": 1, "u16": 2, "u32": 4, "i32": 4, "i64": 8,
	"f32": 4, "f64": 8, "vector2": 8, "vector3": 12,
	"string": 4, "bytes": 4,
}

var _schema: Array = []
var _schema_version: int = 1
var _max_packet_bytes: int = 1024 * 1024
var _schema_digest: PackedByteArray = PackedByteArray()
var _last_error: String = ""

## Atomically configure an ordered schema, application version and total byte cap.
## Returns false on invalid input, retaining the previous usable configuration.
func configure(schema: Array, schema_version: int = 1, max_packet_bytes: int = 1024 * 1024) -> bool:
	_last_error = ""
	if schema.is_empty() or schema.size() > 1024:
		return _fail("Schema must contain 1..1024 fields.")
	if schema_version < 0 or schema_version > 65535:
		return _fail("Schema version must fit u16.")
	if max_packet_bytes < HEADER_BYTES + TRAILER_BYTES or max_packet_bytes > MAX_PACKET_BYTES:
		return _fail("Packet limit is outside the supported bounds.")
	var normalized: Array = []
	var keys: Dictionary = {}
	var identity: StreamPeerBuffer = StreamPeerBuffer.new()
	identity.big_endian = false
	var minimum_bytes: int = HEADER_BYTES + TRAILER_BYTES
	for entry in schema:
		if not entry is Dictionary or entry.size() != 2:
			return _fail("Each schema field must contain only key and type.")
		var field_key = entry.get("key")
		var field_type = entry.get("type")
		if not field_key is String or field_key.is_empty() or field_key.length() > 255 or keys.has(field_key):
			return _fail("Field keys must be unique nonempty strings of at most 255 characters.")
		if not field_type is String or not FIXED_BYTES.has(field_type):
			return _fail("Unsupported field type.")
		keys[field_key] = true
		normalized.append({"key": field_key, "type": field_type})
		var key_bytes: PackedByteArray = field_key.to_utf8_buffer()
		identity.put_u32(key_bytes.size())
		identity.put_data(key_bytes)
		var type_bytes: PackedByteArray = field_type.to_utf8_buffer()
		identity.put_u32(type_bytes.size())
		identity.put_data(type_bytes)
		minimum_bytes += int(FIXED_BYTES[field_type])
	if minimum_bytes > max_packet_bytes:
		return _fail("Schema cannot fit within the packet limit.")
	_schema = normalized
	_schema_version = schema_version
	_max_packet_bytes = max_packet_bytes
	_schema_digest = _sha256(identity.data_array)
	return true

## Encode exactly the configured fields. Empty bytes indicate failure; inspect error.
## Validation happens before allocation of the output frame. Input is never mutated.
func pack(values: Dictionary) -> PackedByteArray:
	_last_error = ""
	if _schema.is_empty() or values.size() != _schema.size():
		_fail("Configure a schema and provide exactly its fields.")
		return PackedByteArray()
	var variable_data: Dictionary = {}
	var payload_bytes: int = 0
	for field in _schema:
		var field_key: String = field["key"]
		var field_type: String = field["type"]
		if not values.has(field_key) or not _valid_value(values[field_key], field_type):
			_fail("Missing or invalid value for " + field_key + ".")
			return PackedByteArray()
		payload_bytes += int(FIXED_BYTES[field_type])
		if field_type == "string" or field_type == "bytes":
			var blob: PackedByteArray
			if field_type == "string":
				# Reject excessive strings before allocating UTF-8 storage.
				if values[field_key].length() > _max_packet_bytes:
					_fail("String exceeds packet limit.")
					return PackedByteArray()
				blob = values[field_key].to_utf8_buffer()
			else:
				blob = values[field_key]
			variable_data[field_key] = blob
			payload_bytes += blob.size()
		if payload_bytes > _max_packet_bytes - HEADER_BYTES - TRAILER_BYTES:
			_fail("Payload exceeds packet limit.")
			return PackedByteArray()
	var stream: StreamPeerBuffer = StreamPeerBuffer.new()
	stream.big_endian = false
	stream.resize(HEADER_BYTES + payload_bytes)
	stream.put_u32(MAGIC)
	stream.put_u16(FORMAT_VERSION)
	stream.put_u16(_schema_version)
	stream.put_u32(payload_bytes)
	stream.put_data(_schema_digest)
	for field in _schema:
		var field_key: String = field["key"]
		var field_type: String = field["type"]
		var value = values[field_key]
		match field_type:
			"bool": stream.put_u8(1 if value else 0)
			"u8": stream.put_u8(value)
			"u16": stream.put_u16(value)
			"u32": stream.put_u32(value)
			"i32": stream.put_32(value)
			"i64": stream.put_64(value)
			"f32": stream.put_float(value)
			"f64": stream.put_double(value)
			"vector2", "vector3":
				stream.put_float(value.x)
				stream.put_float(value.y)
				if field_type == "vector3":
					stream.put_float(value.z)
			"string", "bytes":
				var blob: PackedByteArray = variable_data[field_key]
				stream.put_u32(blob.size())
				stream.put_data(blob)
	var result: PackedByteArray = stream.data_array
	result.append_array(_sha256(result))
	return result

## Decode a complete frame atomically. Returns {} on any error, with no partial data.
## Integrity is accidental-corruption detection, not authentication or encryption.
func unpack(packet: PackedByteArray) -> Dictionary:
	_last_error = ""
	if _schema.is_empty() or packet.size() < HEADER_BYTES + TRAILER_BYTES or packet.size() > _max_packet_bytes:
		return _decode_error("Unconfigured schema or invalid frame size.")
	var stream: StreamPeerBuffer = StreamPeerBuffer.new()
	stream.big_endian = false
	stream.data_array = packet
	if stream.get_u32() != MAGIC or stream.get_u16() != FORMAT_VERSION or stream.get_u16() != _schema_version:
		return _decode_error("Frame magic or version mismatch.")
	var payload_bytes: int = stream.get_u32()
	if payload_bytes != packet.size() - HEADER_BYTES - TRAILER_BYTES:
		return _decode_error("Frame length mismatch.")
	var digest_result: Array = stream.get_data(32)
	if digest_result[1] != _schema_digest:
		return _decode_error("Schema mismatch.")
	var payload_end: int = HEADER_BYTES + payload_bytes
	# Hash bounded chunks to avoid a full-frame temporary copy on mobile.
	var hasher: HashingContext = HashingContext.new()
	hasher.start(HashingContext.HASH_SHA256)
	var offset: int = 0
	while offset < payload_end:
		var chunk_end: int = mini(offset + 65536, payload_end)
		hasher.update(packet.slice(offset, chunk_end))
		offset = chunk_end
	if hasher.finish() != packet.slice(payload_end):
		return _decode_error("Frame checksum mismatch.")
	var values: Dictionary = {}
	for field in _schema:
		var field_key: String = field["key"]
		var field_type: String = field["type"]
		if stream.get_position() + int(FIXED_BYTES[field_type]) > payload_end:
			return _decode_error("Truncated field.")
		var value: Variant = null
		match field_type:
			"bool":
				var flag: int = stream.get_u8()
				if flag > 1:
					return _decode_error("Noncanonical boolean.")
				value = flag == 1
			"u8": value = stream.get_u8()
			"u16": value = stream.get_u16()
			"u32": value = stream.get_u32()
			"i32": value = stream.get_32()
			"i64": value = stream.get_64()
			"f32": value = stream.get_float()
			"f64": value = stream.get_double()
			"vector2": value = Vector2(stream.get_float(), stream.get_float())
			"vector3": value = Vector3(stream.get_float(), stream.get_float(), stream.get_float())
			"string", "bytes":
				var blob_bytes: int = stream.get_u32()
				if blob_bytes > payload_end - stream.get_position():
					return _decode_error("Variable field length exceeds payload.")
				var blob_result: Array = stream.get_data(blob_bytes)
				var blob: PackedByteArray = blob_result[1]
				if field_type == "string":
					# Strict validation prevents Godot UTF-8 decoding error output.
					if not _valid_utf8(blob):
						return _decode_error("Invalid UTF-8 string.")
					value = blob.get_string_from_utf8()
				else:
					value = blob
		if not _valid_value(value, field_type):
			return _decode_error("Invalid decoded value.")
		values[field_key] = value
	if stream.get_position() != payload_end:
		return _decode_error("Unexpected trailing payload.")
	return values

## Save configuration as an independent Dictionary; no runtime objects are stored.
func save_state() -> Dictionary:
	return {"schema": _schema.duplicate(true), "schema_version": _schema_version, "max_packet_bytes": _max_packet_bytes}

## Restore configuration atomically, validating all fields before committing.
func load_state(state: Dictionary) -> bool:
	_last_error = ""
	if state.size() != 3 or not state.get("schema") is Array or not state.get("schema_version") is int or not state.get("max_packet_bytes") is int:
		return _fail("Invalid configuration state.")
	return configure(state["schema"], state["schema_version"], state["max_packet_bytes"])

## Last failure description; cleared by each pack, unpack, configure or load call.
func get_last_error() -> String:
	return _last_error

func _fail(message: String) -> bool:
	_last_error = message
	return false

func _decode_error(message: String) -> Dictionary:
	_last_error = message
	return {}

func _valid_value(value: Variant, field_type: String) -> bool:
	match field_type:
		"bool": return value is bool
		"u8": return value is int and value >= 0 and value <= 255
		"u16": return value is int and value >= 0 and value <= 65535
		"u32": return value is int and value >= 0 and value <= 0xFFFFFFFF
		"i32": return value is int and value >= -2147483648 and value <= 2147483647
		"i64": return value is int
		"f32": return (value is float or value is int) and _finite_f32(float(value))
		"f64": return (value is float or value is int) and is_finite(float(value))
		"vector2": return value is Vector2 and _finite_f32(value.x) and _finite_f32(value.y)
		"vector3": return value is Vector3 and _finite_f32(value.x) and _finite_f32(value.y) and _finite_f32(value.z)
		"string": return value is String
		"bytes": return value is PackedByteArray
	return false

func _finite_f32(value: float) -> bool:
	return is_finite(value) and absf(value) <= 3.4028234663852886e38

func _sha256(blob: PackedByteArray) -> PackedByteArray:
	var hasher: HashingContext = HashingContext.new()
	hasher.start(HashingContext.HASH_SHA256)
	hasher.update(blob)
	return hasher.finish()

func _valid_utf8(blob: PackedByteArray) -> bool:
	var offset: int = 0
	while offset < blob.size():
		var first: int = blob[offset]
		offset += 1
		if first == 0:
			return false
		if first < 0x80:
			continue
		var continuation: int
		var codepoint: int
		var minimum: int
		if first >= 0xC2 and first <= 0xDF:
			continuation = 1
			codepoint = first & 0x1F
			minimum = 0x80
		elif first >= 0xE0 and first <= 0xEF:
			continuation = 2
			codepoint = first & 0x0F
			minimum = 0x800
		elif first >= 0xF0 and first <= 0xF4:
			continuation = 3
			codepoint = first & 0x07
			minimum = 0x10000
		else:
			return false
		if continuation > blob.size() - offset:
			return false
		for index in continuation:
			var next: int = blob[offset + index]
			if next < 0x80 or next > 0xBF:
				return false
			codepoint = (codepoint << 6) | (next & 0x3F)
		offset += continuation
		if codepoint < minimum or codepoint > 0x10FFFF or (codepoint >= 0xD800 and codepoint <= 0xDFFF):
			return false
	return true
