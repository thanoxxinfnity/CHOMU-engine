extends RefCounted
class_name ChomuCheckpointSaveState
## Component checkpoints for gameplay, AI blackboards and audio parameters; no Nodes/resources.
## IDs and nested Dictionary keys are Strings. Values are plain Godot data (no Objects).
## Binary layout (little endian): magic u32, format u32, raw length u32, compressed
## length u32, SHA-256 of compressed bytes (32 bytes), Zstandard payload. Payload uses the
## cereal BinaryArchive layout (little-endian hosts, no native dependency):
## uint32 schema; int64 revision, base; bool full;
## map<string, vector<uint8_t>> components; vector<string> removed.
## cereal size_type is uint64. Each component blob is Godot Variant binary data;
## C++ readers can read the archive with cereal and retain component blobs.
## Packed buffers and Godot's native Zstandard codec avoid GDScript byte loops and
## allow engine/platform SIMD dispatch (including ARM NEON); no NEON is emulated.
## A packet holds only changed components, not a second world. max_bytes bounds raw
## and compressed packets; decode checks lengths before decompression. No rendering/network.

const MAGIC: int = 0x43534D43
const FORMAT: int = 1
const HEADER_BYTES: int = 48

## Maximum uncompressed OR compressed packet size. Tune for the target RAM budget.
var max_bytes: int = 8 * 1024 * 1024
var _schema_version: int = 1
var _revision: int = 0
var _components: Dictionary = {}
var _baseline: Dictionary = {}
var _dirty: Dictionary = {}
var _migrations: Dictionary = {}

## Schema versions start at 1. Each migration transforms a complete components map.
func _init(schema_version: int = 1) -> void:
	_schema_version = maxi(1, schema_version)

## Returns false for unsupported data; takes an isolated copy, with sorted map keys.
## Equality is binary equality, so repeated identical writes do not grow deltas.
func set_component(component_id: String, value: Variant) -> bool:
	if component_id.is_empty() or not _is_data(value):
		return false
	var canonical: Variant = _canonical(value)
	_components[component_id] = canonical
	_refresh_dirty(component_id)
	return true

## Removing a missing component is harmless. Removal is represented by a tombstone.
func remove_component(component_id: String) -> bool:
	if not _components.has(component_id):
		return false
	_components.erase(component_id)
	_refresh_dirty(component_id)
	return true

## Returns an isolated value, or fallback when the ID is absent.
func get_component(component_id: String, fallback: Variant = null) -> Variant:
	return _canonical(_components.get(component_id, fallback))

## capture(true) establishes a full checkpoint; subsequent capture() packets are
## deltas against the previous revision. Empty captures still advance the sequence.
## Layout: {schema_version, revision, base_revision, full, components, removed}.
## All recipients must apply every delta in order; a full packet resynchronizes.
func capture(full: bool = false) -> Dictionary:
	var changes: Dictionary = {}
	var removed: Array = []
	var ids: Array = _components.keys() if full else _dirty.keys()
	ids.sort()
	for component_id: String in ids:
		if _components.has(component_id):
			changes[component_id] = _canonical(_components[component_id])
		else:
			removed.append(component_id)
	var previous: int = _revision
	_revision += 1
	var packet: Dictionary = _packet(full, previous, changes, removed)
	_baseline = _components.duplicate(true)
	_dirty.clear()
	return packet

## Full Dictionary persistence. Restoration treats these values as the baseline;
## local edits not yet captured are included. This does not advance the revision.
func save_state() -> Dictionary:
	return _packet(true, -1, _canonical(_components), [])

## Restores a full Dictionary atomically, including its revision; applies registered
## schema migrations in order. Invalid, future or unmigratable input returns false.
func load_state(state: Dictionary) -> bool:
	if not _valid_packet(state) or not state["full"]:
		return false
	return apply_snapshot(state)

## Registers old_version -> old_version + 1. Callable receives an isolated component
## map and returns the new map (or null to fail). Migrations must be deterministic.
func register_migration(old_version: int, migration: Callable) -> bool:
	if old_version < 1 or old_version >= _schema_version or not migration.is_valid():
		return false
	_migrations[old_version] = migration
	return true

## Applies a checkpoint atomically. Deltas require the exact baseline revision and
## current schema. Migrate old full saves first, then start a fresh delta chain.
func apply_snapshot(packet: Dictionary) -> bool:
	if not _valid_packet(packet):
		return false
	var full: bool = packet["full"]
	var version: int = packet["schema_version"]
	if version > _schema_version:
		return false
	if not full and (version != _schema_version or packet["base_revision"] != _revision or not _dirty.is_empty()):
		return false
	var candidate: Dictionary = {} if full else _components.duplicate(true)
	for component_id: String in packet["removed"]:
		candidate.erase(component_id)
	candidate.merge(packet["components"], true)
	candidate = candidate.duplicate(true)
	while version < _schema_version:
		if not _migrations.has(version):
			return false
		var migration: Callable = _migrations[version]
		var migrated: Variant = migration.call(candidate.duplicate(true))
		if not migrated is Dictionary or not _is_data(migrated):
			return false
		candidate = migrated
		version += 1
	_components = _canonical(candidate)
	_baseline = _components.duplicate(true)
	_dirty.clear()
	_revision = packet["revision"]
	return true

## Encodes a full/delta packet as a deterministic cereal archive + Zstandard buffer.
## Empty bytes indicate invalid input or a size limit violation. Godot's Variant
## codec stores component values inside cereal byte vectors (objects disabled).
func encode_snapshot(packet: Dictionary) -> PackedByteArray:
	if not _valid_packet(packet):
		return PackedByteArray()
	var raw: PackedByteArray = _encode_archive(packet)
	if raw.is_empty() or raw.size() > max_bytes:
		return PackedByteArray()
	var compressed: PackedByteArray = raw.compress(FileAccess.COMPRESSION_ZSTD)
	if compressed.is_empty() or compressed.size() > max_bytes:
		return PackedByteArray()
	var buffer := StreamPeerBuffer.new()
	buffer.big_endian = false
	buffer.put_u32(MAGIC)
	buffer.put_u32(FORMAT)
	buffer.put_u32(raw.size())
	buffer.put_u32(compressed.size())
	buffer.put_data(_digest(compressed))
	buffer.put_data(compressed)
	return buffer.data_array

## Returns {} on malformed headers, truncation, corruption or unsupported format.
## Validate header lengths before calling native decompression or Variant decoding.
func decode_snapshot(bytes: PackedByteArray) -> Dictionary:
	if bytes.size() < HEADER_BYTES or bytes.size() > max_bytes + HEADER_BYTES:
		return {}
	var buffer := StreamPeerBuffer.new()
	buffer.big_endian = false
	buffer.data_array = bytes
	if buffer.get_u32() != MAGIC or buffer.get_u32() != FORMAT:
		return {}
	var raw_length: int = buffer.get_u32()
	var compressed_length: int = buffer.get_u32()
	if raw_length <= 0 or raw_length > max_bytes or compressed_length <= 0 or compressed_length > max_bytes or bytes.size() != HEADER_BYTES + compressed_length:
		return {}
	var compressed: PackedByteArray = bytes.slice(HEADER_BYTES)
	if _digest(compressed) != bytes.slice(16, HEADER_BYTES):
		return {}
	var raw: PackedByteArray = compressed.decompress(raw_length, FileAccess.COMPRESSION_ZSTD)
	if raw.size() != raw_length:
		return {}
	return _decode_archive(raw)

func _packet(full: bool, base_revision: int, changes: Dictionary, removed: Array) -> Dictionary:
	return {"schema_version": _schema_version, "revision": _revision, "base_revision": -1 if full else base_revision, "full": full, "components": changes, "removed": removed}

func _refresh_dirty(component_id: String) -> void:
	if _components.has(component_id) == _baseline.has(component_id):
		if not _components.has(component_id) or var_to_bytes(_components[component_id]) == var_to_bytes(_baseline[component_id]):
			_dirty.erase(component_id)
			return
	_dirty[component_id] = true

func _valid_packet(packet: Dictionary) -> bool:
	if packet.size() != 6:
		return false
	for field: String in ["schema_version", "revision", "base_revision"]:
		if not packet.get(field) is int:
			return false
	if packet["schema_version"] < 1 or packet["revision"] < 0 or not packet.get("full") is bool:
		return false
	if not packet.get("components") is Dictionary or not packet.get("removed") is Array:
		return false
	if not _is_data(packet["components"]):
		return false
	if packet["full"]:
		if packet["base_revision"] != -1 or not packet["removed"].is_empty():
			return false
	elif packet["base_revision"] < 0 or packet["revision"] != packet["base_revision"] + 1:
		return false
	var seen: Dictionary = {}
	for component_id: Variant in packet["removed"]:
		if not component_id is String or component_id.is_empty() or seen.has(component_id) or packet["components"].has(component_id):
			return false
		seen[component_id] = true
	for component_id: String in packet["components"]:
		if component_id.is_empty():
			return false
	return true

func _is_data(value: Variant, depth: int = 0) -> bool:
	if depth > 32:
		return false
	if value is Dictionary:
		for key: Variant in value:
			if not key is String or not _is_data(value[key], depth + 1):
				return false
		return true
	if value is Array:
		for item: Variant in value:
			if not _is_data(item, depth + 1):
				return false
		return true
	return typeof(value) not in [TYPE_OBJECT, TYPE_CALLABLE, TYPE_SIGNAL, TYPE_RID]

func _canonical(value: Variant) -> Variant:
	if value is Dictionary:
		var result: Dictionary = {}
		var keys: Array = value.keys()
		keys.sort()
		for key: Variant in keys:
			result[key] = _canonical(value[key])
		return result
	if value is Array:
		var result: Array = []
		for item: Variant in value:
			result.append(_canonical(item))
		return result
	if typeof(value) >= TYPE_PACKED_BYTE_ARRAY:
		return value.duplicate()
	return value

func _digest(bytes: PackedByteArray) -> PackedByteArray:
	var hashing := HashingContext.new()
	hashing.start(HashingContext.HASH_SHA256)
	hashing.update(bytes)
	return hashing.finish()

## cereal BinaryArchive writes arithmetic values directly; strings/containers have
## a uint64 element count. Sorting IDs gives deterministic std::map ordering.
func _encode_archive(packet: Dictionary) -> PackedByteArray:
	var archive := StreamPeerBuffer.new()
	archive.big_endian = false
	archive.put_u32(packet["schema_version"])
	archive.put_64(packet["revision"])
	archive.put_64(packet["base_revision"])
	archive.put_u8(1 if packet["full"] else 0)
	var ids: Array = packet["components"].keys()
	ids.sort()
	archive.put_u64(ids.size())
	for component_id: String in ids:
		_put_blob(archive, component_id.to_utf8_buffer())
		_put_blob(archive, var_to_bytes(_canonical(packet["components"][component_id])))
	var removed: Array = packet["removed"].duplicate()
	removed.sort()
	archive.put_u64(removed.size())
	for component_id: String in removed:
		_put_blob(archive, component_id.to_utf8_buffer())
	return archive.data_array

func _put_blob(archive: StreamPeerBuffer, bytes: PackedByteArray) -> void:
	archive.put_u64(bytes.size())
	archive.put_data(bytes)

func _decode_archive(raw: PackedByteArray) -> Dictionary:
	if raw.size() < 37:
		return {}
	var archive := StreamPeerBuffer.new()
	archive.big_endian = false
	archive.data_array = raw
	var version: int = archive.get_u32()
	var revision: int = archive.get_64()
	var base_revision: int = archive.get_64()
	var full_flag: int = archive.get_u8()
	if full_flag > 1:
		return {}
	var count: int = archive.get_u64()
	if count < 0 or count > int(archive.get_available_bytes() / 16.0):
		return {}
	var components: Dictionary = {}
	for _index: int in count:
		var id_bytes: PackedByteArray = _read_blob(archive)
		var value_bytes: PackedByteArray = _read_blob(archive)
		if id_bytes.is_empty() or value_bytes.size() < 4:
			return {}
		var component_id: String = id_bytes.get_string_from_utf8()
		if components.has(component_id):
			return {}
		components[component_id] = bytes_to_var(value_bytes)
	if archive.get_available_bytes() < 8:
		return {}
	count = archive.get_u64()
	if count < 0 or count > int(archive.get_available_bytes() / 8.0):
		return {}
	var removed: Array = []
	for _index: int in count:
		var id_bytes: PackedByteArray = _read_blob(archive)
		if id_bytes.is_empty():
			return {}
		removed.append(id_bytes.get_string_from_utf8())
	var packet: Dictionary = {"schema_version": version, "revision": revision, "base_revision": base_revision, "full": full_flag == 1, "components": components, "removed": removed}
	return packet if archive.get_available_bytes() == 0 and _valid_packet(packet) else {}

func _read_blob(archive: StreamPeerBuffer) -> PackedByteArray:
	if archive.get_available_bytes() < 8:
		return PackedByteArray()
	var length: int = archive.get_u64()
	if length <= 0 or length > archive.get_available_bytes():
		return PackedByteArray()
	var result: Array = archive.get_data(length)
	return result[1]
