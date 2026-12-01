extends RefCounted
class_name ChomuEntitySnapshotBuffer
## Bounded, deterministic full snapshots for replay/rewind, independent of Nodes.
## Entity input/output: {integer_entity_id: PackedFloat32Array(channel_values)}.
## Channels are continuous numeric fields in schema order (e.g. x, y, z, health).
## IDs are sorted; spawn/despawn changes take effect at the newer snapshot tick.
## Layout: fixed slot-major packed IDs and float32 values, plus ticks/counts.
## No per-frame retained Dictionaries; oldest slots are overwritten at capacity.
## Native Vector4.lerp batches interpolation; SIMD/NEON depends on the Godot build,
## since pure GDScript cannot issue architecture-specific intrinsics.

const STATE_VERSION: int = 1
const MAX_STORAGE_BYTES: int = 16 * 1024 * 1024

var _channels: PackedStringArray = PackedStringArray()
var _capacity: int = 0
var _max_entities: int = 0
var _interval_ticks: int = 1
var _head: int = 0
var _count: int = 0
var _ticks: PackedInt64Array = PackedInt64Array()
var _counts: PackedInt32Array = PackedInt32Array()
var _ids: PackedInt64Array = PackedInt64Array()
var _values: PackedFloat32Array = PackedFloat32Array()

func _init() -> void:
	configure(PackedStringArray(["x", "y", "z"]))

## Set schema, retained frame count, entity bound, and fixed physics-tick interval.
## Successful configuration clears history. Invalid settings leave it untouched.
## Storage is capped at 16 MiB (excluding schema and temporary query/save results).
func configure(channels: PackedStringArray, capacity: int = 120, max_entities: int = 64, interval_ticks: int = 1) -> Error:
	if channels.is_empty() or channels.size() > 64 or capacity < 1 or capacity > 65536:
		return ERR_INVALID_PARAMETER
	if max_entities < 1 or max_entities > 4096 or interval_ticks < 1:
		return ERR_INVALID_PARAMETER
	var unique: Dictionary = {}
	for channel in channels:
		if channel.is_empty() or unique.has(channel):
			return ERR_INVALID_PARAMETER
		unique[channel] = true
	var required_bytes: int = capacity * (12 + max_entities * (8 + 4 * channels.size()))
	if required_bytes > MAX_STORAGE_BYTES:
		return ERR_OUT_OF_MEMORY
	_channels = channels.duplicate()
	_capacity = capacity
	_max_entities = max_entities
	_interval_ticks = interval_ticks
	_ticks.resize(capacity)
	_counts.resize(capacity)
	_ids.resize(capacity * max_entities)
	_values.resize(capacity * max_entities * channels.size())
	clear()
	return OK

## Release history logically, retaining allocated storage for reuse.
func clear() -> void:
	_head = 0
	_count = 0

## Return copied schema/configuration and current retained storage usage in bytes.
func get_config() -> Dictionary:
	return {"channels": _channels.duplicate(), "capacity": _capacity,
		"max_entities": _max_entities, "interval_ticks": _interval_ticks,
		"storage_bytes": _capacity * (12 + _max_entities * (8 + 4 * _channels.size()))}

## Number of retained snapshots; chronological ticks are returned as an owned copy.
func get_snapshot_count() -> int:
	return _count

## Return chronological integer ticks, without exposing ring storage.
func get_ticks() -> PackedInt64Array:
	var result: PackedInt64Array = PackedInt64Array()
	result.resize(_count)
	for index in _count:
		result[index] = _ticks[(_head + index) % _capacity]
	return result

## Call each physics tick; off-interval calls return false without recording.
## First capture accepts any nonnegative interval-aligned tick. Later captures
## must be exactly one interval apart: missed samples cannot be reconstructed.
## Rejects overflow, noninteger IDs, wrong channel lengths, and nonfinite values
## atomically. Empty worlds are valid; input buffers are copied into the ring.
func capture(tick: int, entities: Dictionary) -> bool:
	if tick < 0 or tick % _interval_ticks != 0 or entities.size() > _max_entities:
		return false
	if _count > 0:
		var newest_tick: int = _ticks[(_head + _count - 1) % _capacity]
		if tick <= newest_tick or tick - newest_tick != _interval_ticks:
			return false
	var entity_ids: Array = entities.keys()
	for entity_id in entity_ids:
		if typeof(entity_id) != TYPE_INT:
			return false
		var channel_values = entities[entity_id]
		if typeof(channel_values) != TYPE_PACKED_FLOAT32_ARRAY or channel_values.size() != _channels.size():
			return false
		for value in channel_values:
			if not is_finite(value):
				return false
	entity_ids.sort()
	var slot: int = (_head + _count) % _capacity
	if _count == _capacity:
		slot = _head
		_head = (_head + 1) % _capacity
	else:
		_count += 1
	_ticks[slot] = tick
	_counts[slot] = entity_ids.size()
	for entity_index in entity_ids.size():
		var entity_id: int = entity_ids[entity_index]
		_ids[slot * _max_entities + entity_index] = entity_id
		var channel_values: PackedFloat32Array = entities[entity_id]
		var base: int = (slot * _max_entities + entity_index) * _channels.size()
		for channel_index in _channels.size():
			_values[base + channel_index] = channel_values[channel_index]
	return true

## Return {tick: int, entities: Dictionary} for an exact retained tick, or {}.
## Returned packed arrays and Dictionaries are independent of internal storage.
func get_snapshot(tick: int) -> Dictionary:
	var slot: int = _slot_for_tick(tick)
	return _read_slot(slot) if slot >= 0 else {}

## Sample continuous channels linearly, clamping to the retained time span.
## Missing/new entities use the older frame's membership until the next tick.
## Returns {tick: float, entities: Dictionary}, or {} if empty/nonfinite time.
## For very large (>2^53) ticks use get_snapshot's exact integer API instead.
## Discrete fields/angles need application-specific handling, not linear channels.
func sample(tick: float) -> Dictionary:
	if _count == 0 or not is_finite(tick):
		return {}
	var first_tick: int = _ticks[_head]
	var last_tick: int = _ticks[(_head + _count - 1) % _capacity]
	var sampled_tick: float = clampf(tick, float(first_tick), float(last_tick))
	var offset: int = clampi(int(floor((sampled_tick - float(first_tick)) / float(_interval_ticks))), 0, _count - 1)
	var older_slot: int = (_head + offset) % _capacity
	var result: Dictionary = _read_slot(older_slot)
	result["tick"] = sampled_tick
	if offset == _count - 1 or sampled_tick == float(_ticks[older_slot]):
		return result
	var newer: Dictionary = _read_slot((_head + offset + 1) % _capacity)["entities"]
	var older: Dictionary = result["entities"]
	var weight: float = (sampled_tick - float(_ticks[older_slot])) / float(_interval_ticks)
	for entity_id in older:
		if newer.has(entity_id):
			older[entity_id] = _blend(older[entity_id], newer[entity_id], weight)
	return result

## Restore an exact retained frame and discard all later frames for branching.
## Returns the owned snapshot, or {} without changing history if tick is absent.
## The caller applies entity creation/removal and channel values to its world.
func rewind_to(tick: int) -> Dictionary:
	var slot: int = _slot_for_tick(tick)
	if slot < 0:
		return {}
	var result: Dictionary = _read_slot(slot)
	_count = (slot - _head + _capacity) % _capacity + 1
	return result

## Versioned Dictionary persistence: config plus chronological {tick, ids, values}
## frames. Values are flattened entity-major, channel-minor, float32 arrays.
## Suitable for store_var/get_var; JSON does not preserve packed array types.
func save_state() -> Dictionary:
	var frames: Array = []
	for offset in _count:
		var slot: int = (_head + offset) % _capacity
		var entity_count: int = _counts[slot]
		var id_base: int = slot * _max_entities
		var value_base: int = id_base * _channels.size()
		frames.append({"tick": _ticks[slot],
			"ids": _ids.slice(id_base, id_base + entity_count),
			"values": _values.slice(value_base, value_base + entity_count * _channels.size())})
	return {"version": STATE_VERSION, "config": get_config(), "frames": frames}

## Validate and restore atomically; malformed/unsupported state leaves this buffer
## unchanged. Validation uses a temporary buffer (at most one extra ring).
func load_state(state: Dictionary) -> Error:
	if typeof(state.get("version")) != TYPE_INT or state["version"] != STATE_VERSION:
		return ERR_INVALID_DATA
	if typeof(state.get("config")) != TYPE_DICTIONARY or typeof(state.get("frames")) != TYPE_ARRAY:
		return ERR_INVALID_DATA
	var config: Dictionary = state["config"]
	if typeof(config.get("channels")) != TYPE_PACKED_STRING_ARRAY:
		return ERR_INVALID_DATA
	for key in ["capacity", "max_entities", "interval_ticks"]:
		if typeof(config.get(key)) != TYPE_INT:
			return ERR_INVALID_DATA
	var frames: Array = state["frames"]
	if frames.size() > config["capacity"]:
		return ERR_INVALID_DATA
	var candidate = get_script().new()
	var configured: Error = candidate.configure(config["channels"], config["capacity"], config["max_entities"], config["interval_ticks"])
	if configured != OK:
		return configured
	for frame in frames:
		if typeof(frame) != TYPE_DICTIONARY:
			return ERR_INVALID_DATA
		if typeof(frame.get("tick")) != TYPE_INT or typeof(frame.get("ids")) != TYPE_PACKED_INT64_ARRAY or typeof(frame.get("values")) != TYPE_PACKED_FLOAT32_ARRAY:
			return ERR_INVALID_DATA
		var frame_ids: PackedInt64Array = frame["ids"]
		var frame_values: PackedFloat32Array = frame["values"]
		if frame_ids.size() > config["max_entities"] or frame_values.size() != frame_ids.size() * config["channels"].size():
			return ERR_INVALID_DATA
		var entities: Dictionary = {}
		for index in frame_ids.size():
			if index > 0 and frame_ids[index] <= frame_ids[index - 1]:
				return ERR_INVALID_DATA
			var base: int = index * config["channels"].size()
			entities[frame_ids[index]] = frame_values.slice(base, base + config["channels"].size())
		if not candidate.capture(frame["tick"], entities):
			return ERR_INVALID_DATA
	_channels = candidate._channels
	_capacity = candidate._capacity
	_max_entities = candidate._max_entities
	_interval_ticks = candidate._interval_ticks
	_head = candidate._head
	_count = candidate._count
	_ticks = candidate._ticks
	_counts = candidate._counts
	_ids = candidate._ids
	_values = candidate._values
	return OK

func _slot_for_tick(tick: int) -> int:
	if _count == 0 or tick < _ticks[_head]:
		return -1
	var newest: int = _ticks[(_head + _count - 1) % _capacity]
	if tick > newest:
		return -1
	var difference: int = tick - _ticks[_head]
	if difference % _interval_ticks != 0:
		return -1
	@warning_ignore("integer_division")
	var offset: int = difference / _interval_ticks
	return (_head + offset) % _capacity

func _read_slot(slot: int) -> Dictionary:
	var entities: Dictionary = {}
	for index in _counts[slot]:
		var entity_id: int = _ids[slot * _max_entities + index]
		var base: int = (slot * _max_entities + index) * _channels.size()
		entities[entity_id] = _values.slice(base, base + _channels.size())
	return {"tick": _ticks[slot], "entities": entities}

func _blend(left: PackedFloat32Array, right: PackedFloat32Array, weight: float) -> PackedFloat32Array:
	var result: PackedFloat32Array = PackedFloat32Array()
	result.resize(left.size())
	var index: int = 0
	while index + 4 <= left.size():
		var a: Vector4 = Vector4(left[index], left[index + 1], left[index + 2], left[index + 3])
		var b: Vector4 = Vector4(right[index], right[index + 1], right[index + 2], right[index + 3])
		var blended: Vector4 = a.lerp(b, weight)
		result[index] = blended.x
		result[index + 1] = blended.y
		result[index + 2] = blended.z
		result[index + 3] = blended.w
		index += 4
	while index < left.size():
		result[index] = lerpf(left[index], right[index], weight)
		index += 1
	return result
