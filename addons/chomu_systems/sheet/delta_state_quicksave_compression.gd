extends RefCounted
class_name ChomuDeltaStateQuicksaveCompression
## Baseline-relative quicksaves. State layout: {String component_id: {String field: value}}.
## Nested containers are atomic fields; removed fields/components have explicit tombstones.
## Values support scalar, math and packed-array Variants, and String-keyed containers;
## Objects, Resources, Callables, Signals and cyclic/deep containers are rejected.
## Saves use Godot's native Zstandard implementation (including platform optimizations),
## not a script SIMD loop. No renderer, filesystem, RNG or scene dependencies.
## Binary packets are for trusted local saves, not an authenticated network protocol.

const VERSION: int = 1
const MAGIC: int = 0x53445143
const MAX_DEPTH: int = 32
const MAX_VALUES: int = 100000
const MAX_BYTES: int = 8 * 1024 * 1024

## Last validation failure; cleared by each public operation except save_state().
var last_error: String = ""
var _baseline: Dictionary = {}
var _baseline_hash: String = ""
var _visited: int = 0

## Install a detached baseline. Existing state survives failed validation.
func set_baseline(state: Dictionary) -> bool:
	last_error = ""
	var normalized: Dictionary = _state(state)
	if not last_error.is_empty():
		return false
	_baseline = normalized
	_baseline_hash = _digest(var_to_bytes(_baseline))
	return true

## Build {version, baseline, target, set, erase, drop}, without advancing baseline.
## set maps IDs to changed field values; erase maps IDs to removed field names;
## drop lists removed IDs. Empty new components are represented by set[id] = {}.
## Returns {} on failure. Dictionary key order does not affect hashes or packets.
func create_delta(state: Dictionary) -> Dictionary:
	last_error = ""
	var current: Dictionary = _state(state)
	if not last_error.is_empty():
		return {}
	var writes: Dictionary = {}
	var erasures: Dictionary = {}
	var drops: Array = []
	for component in current:
		var fields: Dictionary = current[component]
		if not _baseline.has(component):
			writes[component] = fields.duplicate(true)
			continue
		var previous: Dictionary = _baseline[component]
		var changed: Dictionary = {}
		var removed: Array = []
		for field in fields:
			if not previous.has(field) or var_to_bytes(previous[field]) != var_to_bytes(fields[field]):
				changed[field] = fields[field]
		for field in previous:
			if not fields.has(field):
				removed.append(field)
		if not changed.is_empty():
			writes[component] = changed
		if not removed.is_empty():
			erasures[component] = removed
	for component in _baseline:
		if not current.has(component):
			drops.append(component)
	return {"version": VERSION, "baseline": _base_hash(), "target": _digest(var_to_bytes(current)), "set": writes, "erase": erasures, "drop": drops}

## Reconstruct a detached state. Returns {ok: bool, state: Dictionary, error: String}.
## Rejects incompatible baselines, malformed tombstones and a wrong target hash.
## Neither success nor failure advances the baseline; call set_baseline explicitly.
func apply_delta(delta: Dictionary) -> Dictionary:
	last_error = ""
	var patch: Dictionary = _patch(delta)
	if not last_error.is_empty():
		return _failure()
	var restored: Dictionary = _baseline.duplicate(true)
	var drops: Array = patch["drop"]
	var erasures: Dictionary = patch["erase"]
	var writes: Dictionary = patch["set"]
	for component in drops:
		if not component is String or not restored.has(component) or writes.has(component) or erasures.has(component):
			last_error = "Invalid component tombstone."
			return _failure()
		restored.erase(component)
	for component in erasures:
		if not restored.has(component) or not erasures[component] is Array:
			last_error = "Invalid field tombstones."
			return _failure()
		var fields: Dictionary = restored[component]
		for field in erasures[component]:
			if not field is String or not fields.has(field) or (writes.has(component) and writes[component].has(field)):
				last_error = "Invalid or overlapping field tombstone."
				return _failure()
			fields.erase(field)
	for component in writes:
		if not restored.has(component):
			restored[component] = {}
		var fields: Dictionary = restored[component]
		for field in writes[component]:
			fields[field] = writes[component][field]
	restored = _state(restored)
	if not last_error.is_empty():
		return _failure()
	if _digest(var_to_bytes(restored)) != patch["target"]:
		last_error = "Target hash mismatch."
		return _failure()
	return {"ok": true, "state": restored, "error": ""}

## Encode a valid delta using Zstandard. Layout: little-endian magic u32,
## uncompressed byte count u32, SHA-256 of compressed bytes (32 bytes), payload.
## Fixed 8 MiB payload bounds cap decompression; temporary serialization and
## validation copies still require working memory. Only the baseline is retained. Returns an empty byte array on failure.
func encode_delta(delta: Dictionary) -> PackedByteArray:
	var checked: Dictionary = apply_delta(delta)
	if not checked["ok"]:
		return PackedByteArray()
	_visited = 0
	var canonical = _canonical(delta, 0)
	var raw: PackedByteArray = var_to_bytes(canonical)
	if raw.size() > MAX_BYTES:
		last_error = "Delta exceeds byte limit."
		return PackedByteArray()
	var compressed: PackedByteArray = raw.compress(FileAccess.COMPRESSION_ZSTD)
	if compressed.is_empty() or compressed.size() > MAX_BYTES:
		last_error = "Compressed delta exceeds byte limit."
		return PackedByteArray()
	var buffer := StreamPeerBuffer.new()
	buffer.big_endian = false
	buffer.put_u32(MAGIC)
	buffer.put_u32(raw.size())
	buffer.put_data(_hash(compressed))
	buffer.put_data(compressed)
	return buffer.data_array

## Decode and validate a local packet against this baseline. Returns {} on failure.
## Object deserialization is disabled. Checksums detect accidental corruption.
func decode_delta(packet: PackedByteArray) -> Dictionary:
	last_error = ""
	if packet.size() <= 40 or packet.size() > MAX_BYTES + 40:
		last_error = "Invalid packet length."
		return {}
	var buffer := StreamPeerBuffer.new()
	buffer.big_endian = false
	buffer.data_array = packet
	var magic: int = buffer.get_u32()
	var raw_length: int = buffer.get_u32()
	if magic != MAGIC or raw_length <= 0 or raw_length > MAX_BYTES:
		last_error = "Invalid packet header."
		return {}
	var compressed: PackedByteArray = packet.slice(40)
	if packet.slice(8, 40) != _hash(compressed):
		last_error = "Packet checksum mismatch."
		return {}
	var raw: PackedByteArray = compressed.decompress(raw_length, FileAccess.COMPRESSION_ZSTD)
	if raw.size() != raw_length:
		last_error = "Decompression length mismatch."
		return {}
	var decoded = bytes_to_var(raw)
	if not decoded is Dictionary:
		last_error = "Payload is not a delta."
		return {}
	var checked: Dictionary = apply_delta(decoded)
	return decoded if checked["ok"] else {}

## Persist the baseline as a detached Dictionary; quicksave packets require it.
func save_state() -> Dictionary:
	var previous_error: String = last_error
	last_error = ""
	_visited = 0
	var detached = _canonical(_baseline, 0)
	last_error = previous_error
	return {"version": VERSION, "baseline": detached}

## Restore a saved baseline transactionally. Hashes are derived, never trusted.
func load_state(saved: Dictionary) -> bool:
	last_error = ""
	if saved.get("version") != VERSION or not saved.get("baseline") is Dictionary:
		last_error = "Invalid saved baseline."
		return false
	return set_baseline(saved["baseline"])

func _patch(delta: Dictionary) -> Dictionary:
	_visited = 0
	var normalized = _canonical(delta, 0)
	if not last_error.is_empty():
		return {}
	if var_to_bytes(normalized).size() > MAX_BYTES:
		last_error = "Delta exceeds byte limit."
		return {}
	if normalized.size() != 6 or normalized.get("version") != VERSION or normalized.get("baseline") != _base_hash() or not normalized.get("target") is String or not normalized.get("set") is Dictionary or not normalized.get("erase") is Dictionary or not normalized.get("drop") is Array:
		last_error = "Invalid delta schema, version or baseline."
		return {}
	for component in normalized["set"]:
		if not normalized["set"][component] is Dictionary:
			last_error = "Component fields must be Dictionaries."
			return {}
	return normalized

func _state(state: Dictionary) -> Dictionary:
	_visited = 0
	var normalized = _canonical(state, 0)
	if not last_error.is_empty():
		return {}
	for component in normalized:
		if not normalized[component] is Dictionary:
			last_error = "Component fields must be Dictionaries."
			return {}
	if var_to_bytes(normalized).size() > MAX_BYTES:
		last_error = "State exceeds byte limit."
		return {}
	return normalized

func _canonical(value: Variant, depth: int) -> Variant:
	_visited += 1
	if depth > MAX_DEPTH or _visited > MAX_VALUES:
		last_error = "Container depth or value count exceeded."
		return null
	match typeof(value):
		TYPE_DICTIONARY:
			var result: Dictionary = {}
			var keys: Array = value.keys()
			for key in keys:
				if not key is String:
					last_error = "Dictionary keys must be Strings."
					return null
			keys.sort()
			for key in keys:
				result[key] = _canonical(value[key], depth + 1)
				if not last_error.is_empty():
					return null
			return result
		TYPE_ARRAY:
			var result: Array = []
			for entry in value:
				result.append(_canonical(entry, depth + 1))
				if not last_error.is_empty():
					return null
			return result
		TYPE_NIL, TYPE_BOOL, TYPE_INT, TYPE_FLOAT, TYPE_STRING, TYPE_VECTOR2, TYPE_VECTOR2I, TYPE_RECT2, TYPE_RECT2I, TYPE_VECTOR3, TYPE_VECTOR3I, TYPE_TRANSFORM2D, TYPE_VECTOR4, TYPE_VECTOR4I, TYPE_PLANE, TYPE_QUATERNION, TYPE_AABB, TYPE_BASIS, TYPE_TRANSFORM3D, TYPE_PROJECTION, TYPE_COLOR:
			return value
		TYPE_PACKED_BYTE_ARRAY, TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_INT64_ARRAY, TYPE_PACKED_FLOAT32_ARRAY, TYPE_PACKED_FLOAT64_ARRAY, TYPE_PACKED_STRING_ARRAY, TYPE_PACKED_VECTOR2_ARRAY, TYPE_PACKED_VECTOR3_ARRAY, TYPE_PACKED_COLOR_ARRAY, TYPE_PACKED_VECTOR4_ARRAY:
			return value.duplicate()
	last_error = "Unsupported Variant type."
	return null

func _base_hash() -> String:
	if _baseline_hash.is_empty():
		_baseline_hash = _digest(var_to_bytes(_baseline))
	return _baseline_hash

func _hash(bytes: PackedByteArray) -> PackedByteArray:
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(bytes)
	return context.finish()

func _digest(bytes: PackedByteArray) -> String:
	return _hash(bytes).hex_encode()

func _failure() -> Dictionary:
	return {"ok": false, "state": {}, "error": last_error}
