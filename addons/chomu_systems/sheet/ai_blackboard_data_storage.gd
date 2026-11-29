extends RefCounted
class_name ChomuAiBlackboardDataStorage
## Shared AI working memory: pass one instance to all members of a squad.
## Layout: StringName key -> [owned Variant value, absolute expiry or -1.0].
## Call advance_time() once per simulation tick, not once per enemy. No wall clock,
## rendering, Nodes, random choices, or per-entry timers are required. Scalar and
## packed-array values suit mobile workloads; capacity bounds the number of facts.
## Arrays/Dictionaries are copied at the boundary. Objects, RIDs, Callables and
## Signals are rejected; nested containers are limited to 16 levels (no cycles).

## Emitted after a fact is committed. Arguments are independent value snapshots.
signal value_changed(key: StringName, value: Variant, previous: Variant)
## Emitted on explicit removal, expiry or clear; previous is a value snapshot.
signal value_removed(key: StringName, previous: Variant)

const MAX_CAPACITY: int = 65536
const MAX_DEPTH: int = 16
const STATE_VERSION: int = 1

var _entries: Dictionary = {}
var _clock: float = 0.0
var _capacity: int = 256

## Maximum live keys. Full boards reject new keys but permit existing-key updates.
func _init(max_entries: int = 256) -> void:
	_capacity = clampi(max_entries, 1, MAX_CAPACITY)

## Store a fact. TTL -1 means permanent; otherwise TTL must be finite and > 0.
## Empty keys, unsupported data and capacity overflow return false without edits.
func set_value(key: StringName, value: Variant, ttl_seconds: float = -1.0) -> bool:
	if key == &"" or not _valid_value(value, 0):
		return false
	if not is_finite(ttl_seconds) or (ttl_seconds != -1.0 and ttl_seconds <= 0.0):
		return false
	if not _entries.has(key) and _entries.size() >= _capacity:
		return false
	var expiry: float = -1.0 if ttl_seconds == -1.0 else _clock + ttl_seconds
	if not is_finite(expiry) or (ttl_seconds > 0.0 and expiry <= _clock):
		return false
	var previous: Variant = get_value(key)
	_entries[key] = [_copy_value(value), expiry]
	value_changed.emit(key, _copy_value(value), previous)
	return true

## Return an independent snapshot, or a copied fallback for an absent key.
## Stored null is a valid fact: use has_value() to distinguish it from absence.
func get_value(key: StringName, fallback: Variant = null) -> Variant:
	if not _entries.has(key):
		return _copy_value(fallback)
	var entry: Array = _entries[key]
	return _copy_value(entry[0])

## True while the key is present, including facts whose value is null.
func has_value(key: StringName) -> bool:
	return _entries.has(key)

## Remove a key; return whether it existed.
func erase(key: StringName) -> bool:
	if not _entries.has(key):
		return false
	var previous: Variant = get_value(key)
	_entries.erase(key)
	value_removed.emit(key, previous)
	return true

## Remove all current facts; notifications follow lexicographic key order.
func clear() -> void:
	var removed: Dictionary = _entries
	var keys: Array[StringName] = get_keys()
	_entries = {}
	for key: StringName in keys:
		var entry: Array = removed[key]
		value_removed.emit(key, _copy_value(entry[0]))

## Sorted keys make iteration and snapshots deterministic across insert orders.
func get_keys() -> Array[StringName]:
	var keys: Array[StringName] = []
	for key: StringName in _entries:
		keys.append(key)
	keys.sort_custom(func(left: StringName, right: StringName) -> bool: return String(left) < String(right))
	return keys

## Number of live facts.
func get_count() -> int:
	return _entries.size()

## Configured live-key bound.
func get_capacity() -> int:
	return _capacity

## Current simulation time in seconds, persisted in save_state().
func get_time() -> float:
	return _clock

## Advance the logical clock and expire facts at time >= expiry. Invalid/negative
## deltas are rejected. All expired facts are removed before sorted notifications.
func advance_time(delta_seconds: float) -> bool:
	if not is_finite(delta_seconds) or delta_seconds < 0.0:
		return false
	var next_time: float = _clock + delta_seconds
	if not is_finite(next_time):
		return false
	_clock = next_time
	var expired: Array[StringName] = []
	var previous_values: Array = []
	for key: StringName in get_keys():
		var entry: Array = _entries[key]
		var expiry: float = entry[1]
		if expiry >= 0.0 and expiry <= _clock:
			expired.append(key)
			previous_values.append(entry[0])
	for key: StringName in expired:
		_entries.erase(key)
	for index: int in expired.size():
		value_removed.emit(expired[index], _copy_value(previous_values[index]))
	return true

## Owned, Variant-preserving snapshot: {version, capacity, time, entries}.
## entries is a sorted Array of {key: String, value: Variant, expires_at: float}.
## Use Godot Variant serialization to retain vectors/packed arrays (not JSON).
func save_state() -> Dictionary:
	var records: Array = []
	for key: StringName in get_keys():
		var entry: Array = _entries[key]
		records.append({"key": String(key), "value": _copy_value(entry[0]), "expires_at": entry[1]})
	return {"version": STATE_VERSION, "capacity": _capacity, "time": _clock, "entries": records}

## Atomically restore a validated snapshot, without change/removal signals.
## Reject malformed, duplicate, over-capacity or already-expired records. Failure
## leaves the board intact; success restores TTLs relative to the saved clock.
func load_state(state: Dictionary) -> bool:
	if typeof(state.get("version")) != TYPE_INT or state["version"] != STATE_VERSION:
		return false
	if typeof(state.get("capacity")) != TYPE_INT or not _is_number(state.get("time")):
		return false
	var capacity: int = state["capacity"]
	var saved_time: float = state["time"]
	if capacity < 1 or capacity > MAX_CAPACITY or not is_finite(saved_time) or saved_time < 0.0:
		return false
	if typeof(state.get("entries")) != TYPE_ARRAY:
		return false
	var records: Array = state["entries"]
	if records.size() > capacity:
		return false
	var restored: Dictionary = {}
	for record: Variant in records:
		if typeof(record) != TYPE_DICTIONARY:
			return false
		var item: Dictionary = record
		if typeof(item.get("key")) != TYPE_STRING or not item.has("value"):
			return false
		var key: StringName = StringName(item["key"])
		if key == &"" or restored.has(key) or not _valid_value(item["value"], 0):
			return false
		if not _is_number(item.get("expires_at")):
			return false
		var expiry: float = item["expires_at"]
		if not is_finite(expiry) or (expiry != -1.0 and expiry <= saved_time):
			return false
		restored[key] = [_copy_value(item["value"]), expiry]
	_entries = restored
	_capacity = capacity
	_clock = saved_time
	return true

func _is_number(value: Variant) -> bool:
	return typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT

func _copy_value(value: Variant) -> Variant:
	if value is Array or value is Dictionary:
		return value.duplicate(true)
	# Packed arrays use copy-on-write value semantics.
	return value

func _valid_value(value: Variant, depth: int) -> bool:
	if depth > MAX_DEPTH:
		return false
	match typeof(value):
		TYPE_ARRAY:
			for element: Variant in value:
				if not _valid_value(element, depth + 1):
					return false
		TYPE_DICTIONARY:
			for key: Variant in value:
				if typeof(key) != TYPE_STRING and typeof(key) != TYPE_STRING_NAME:
					return false
				if not _valid_value(value[key], depth + 1):
					return false
		TYPE_OBJECT, TYPE_CALLABLE, TYPE_SIGNAL, TYPE_RID:
			return false
	return true
