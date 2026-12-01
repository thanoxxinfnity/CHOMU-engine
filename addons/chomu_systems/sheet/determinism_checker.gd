extends RefCounted
class_name ChomuDeterminismChecker
## Compares caller-supplied fixed-tick physics snapshots against a golden run.
## Snapshot layout: {stable_body_id: {position: Vector3, velocity: Vector3, ...}}.
## Use stable string IDs, fixed timesteps and identical inputs/RNG seeds. This
## detects divergence; it does not make the physics engine platform deterministic.
## Supported values: null, bool, int, finite float, String/StringName, Vector2/3/4,
## Quaternion, Basis, Transform2D/3D, Array, PackedByteArray and string-key Dictionary.
## Dictionary insertion order is ignored; array order and numeric types matter.
## Cycles/objects/nonfinite numbers are rejected. Quantization rounds floats to
## the nearest quantum (zero means exact IEEE doubles), not pairwise epsilon tests.

signal divergence_detected(tick: int, expected: String, actual: String)

const PROFILE_ZONE := "Determinism checker/Core implementation"
const STATE_VERSION := 1
const MAX_DEPTH := 64

## Optional Tracy adapter: called with (PROFILE_ZONE, entering: bool).
## The adapter should begin/end the named Tracy zone synchronously.
var profile_zone: Callable
var _rng := RandomNumberGenerator.new()
var _rng_seed: int = 0
var _quantum: float = 0.0
var _capacity: int = 256
var _reference: Dictionary = {}
var _history: Dictionary = {}
var _last_tick: int = -1
var _first_divergence: Dictionary = {}

func _init() -> void:
	_rng.seed = 0

## Clears all state and configures bounded history. Returns false without changes
## for invalid configuration. Golden reference ticks are not evicted.
func configure(quantum: float = 0.0, history_capacity: int = 256) -> bool:
	if not is_finite(quantum) or quantum < 0.0 or history_capacity < 1:
		return false
	_quantum = quantum
	_capacity = history_capacity
	_reference.clear()
	_history.clear()
	_last_tick = -1
	_first_divergence.clear()
	seed_random(0)
	return true

## Seeds the checker-owned input RNG, allowing reproducible randomized simulations.
func seed_random(seed_value: int) -> void:
	_rng_seed = seed_value
	_rng.seed = seed_value

## Returns the next unsigned 32-bit random input value.
func random_u32() -> int:
	return _rng.randi()

## Returns a reproducible random float in the inclusive range [from, to].
func random_float_range(from_value: float, to_value: float) -> float:
	return _rng.randf_range(from_value, to_value)

## SHA-256 of a canonical little-endian snapshot, or empty string if unsupported.
## Can also be used independently of recording. No caller data is retained.
func fingerprint(snapshot: Dictionary) -> String:
	if profile_zone.is_valid():
		profile_zone.call(PROFILE_ZONE, true)
	var stream := StreamPeerBuffer.new()
	stream.big_endian = false
	var valid: bool = _encode(snapshot, stream, 0)
	var digest := ""
	if valid:
		var hashing := HashingContext.new()
		hashing.start(HashingContext.HASH_SHA256)
		hashing.update(stream.data_array)
		digest = hashing.finish().hex_encode()
	if profile_zone.is_valid():
		profile_zone.call(PROFILE_ZONE, false)
	return digest

## Installs {tick: SHA256_hex} from a golden run. Resets comparison progress.
## Invalid references leave the checker unchanged. Missing ticks are 'unreferenced'.
func set_reference(hashes: Dictionary) -> bool:
	if not _valid_hashes(hashes):
		return false
	_reference = hashes.duplicate(true)
	_history.clear()
	_last_tick = -1
	_first_divergence.clear()
	return true

## Records strictly increasing nonnegative ticks. Returns {ok, tick, status,
## actual, expected}; status is match, mismatch, unreferenced, or invalid.
## First divergence is latched; the signal is emitted for each mismatching tick.
func record_tick(tick: int, snapshot: Dictionary) -> Dictionary:
	var result := {"ok": false, "tick": tick, "status": "invalid", "actual": "", "expected": ""}
	if tick < 0 or tick <= _last_tick:
		return result
	var actual := fingerprint(snapshot)
	if actual.is_empty():
		return result
	var expected: String = _reference.get(tick, "")
	result["ok"] = true
	result["actual"] = actual
	result["expected"] = expected
	result["status"] = "unreferenced" if expected.is_empty() else ("match" if actual == expected else "mismatch")
	_last_tick = tick
	_history[tick] = actual
	if _history.size() > _capacity:
		_history.erase(_history.keys()[0])
	if result["status"] == "mismatch":
		if _first_divergence.is_empty():
			_first_divergence = result.duplicate(true)
		divergence_detected.emit(tick, expected, actual)
	return result

## Returns detached copies. History can become the reference for a second run.
func get_history() -> Dictionary:
	return _history.duplicate(true)

func get_first_divergence() -> Dictionary:
	return _first_divergence.duplicate(true)

## Dictionary state uses integer tick keys; preserve Variant types when persisting
## (e.g. FileAccess.store_var/get_var). Callback connections are intentionally external.
func save_state() -> Dictionary:
	return {"version": STATE_VERSION, "quantum": _quantum, "capacity": _capacity,
		"reference": _reference.duplicate(true), "history": _history.duplicate(true),
		"last_tick": _last_tick, "first_divergence": _first_divergence.duplicate(true),
		"rng_seed": _rng_seed, "rng_state": _rng.state}

## Validates the entire saved state before replacing any live state.
func load_state(state: Dictionary) -> bool:
	if state.get("version") != STATE_VERSION:
		return false
	var quantum = state.get("quantum")
	var capacity = state.get("capacity")
	var last_tick = state.get("last_tick")
	var reference = state.get("reference")
	var history = state.get("history")
	var first = state.get("first_divergence")
	var rng_seed = state.get("rng_seed")
	var rng_state = state.get("rng_state")
	if typeof(quantum) != TYPE_FLOAT or not is_finite(quantum) or quantum < 0.0:
		return false
	if typeof(capacity) != TYPE_INT or capacity < 1 or typeof(last_tick) != TYPE_INT or last_tick < -1:
		return false
	if typeof(rng_seed) != TYPE_INT or typeof(rng_state) != TYPE_INT:
		return false
	if not reference is Dictionary or not history is Dictionary or not first is Dictionary:
		return false
	if not _valid_hashes(reference) or not _valid_hashes(history) or history.size() > capacity:
		return false
	var previous: int = -1
	for tick in history:
		if tick <= previous or tick > last_tick:
			return false
		previous = tick
	if (history.is_empty() and last_tick != -1) or (not history.is_empty() and previous != last_tick):
		return false
	if not first.is_empty():
		var first_tick = first.get("tick")
		if typeof(first_tick) != TYPE_INT or first_tick < 0 or first_tick > last_tick:
			return false
		if first.get("ok") != true or first.get("status") != "mismatch":
			return false
		if not _valid_digest(first.get("actual")) or not _valid_digest(first.get("expected")):
			return false
		if first["actual"] == first["expected"] or reference.get(first_tick) != first["expected"]:
			return false
	_quantum = quantum
	_capacity = capacity
	_last_tick = last_tick
	_reference = reference.duplicate(true)
	_history = history.duplicate(true)
	_first_divergence = first.duplicate(true)
	_rng_seed = rng_seed
	_rng.seed = rng_seed
	_rng.state = rng_state
	return true

func _valid_digest(value: Variant) -> bool:
	if not value is String or value.length() != 64:
		return false
	for character in value:
		if not character in "0123456789abcdef":
			return false
	return true

func _valid_hashes(hashes: Dictionary) -> bool:
	for tick in hashes:
		if typeof(tick) != TYPE_INT or tick < 0 or not _valid_digest(hashes[tick]):
			return false
	return true

func _encode(value: Variant, stream: StreamPeerBuffer, depth: int) -> bool:
	if depth > MAX_DEPTH:
		return false
	var kind: int = typeof(value)
	# StringName and String have identical snapshot semantics.
	if kind == TYPE_STRING_NAME:
		kind = TYPE_STRING
	stream.put_u8(kind)
	match kind:
		TYPE_NIL:
			pass
		TYPE_BOOL:
			stream.put_u8(1 if value else 0)
		TYPE_INT:
			stream.put_64(value)
		TYPE_FLOAT:
			var number: float = value
			if not is_finite(number):
				return false
			if _quantum > 0.0:
				number = round(number / _quantum) * _quantum
			if not is_finite(number):
				return false
			stream.put_double(0.0 if number == 0.0 else number)
		TYPE_STRING:
			var bytes: PackedByteArray = str(value).to_utf8_buffer()
			stream.put_u32(bytes.size())
			stream.put_data(bytes)
		TYPE_VECTOR2, TYPE_VECTOR3, TYPE_VECTOR4, TYPE_QUATERNION:
			var component_count: int = 2 if kind == TYPE_VECTOR2 else (3 if kind == TYPE_VECTOR3 else 4)
			for index in component_count:
				if not _encode(float(value[index]), stream, depth + 1):
					return false
		TYPE_BASIS, TYPE_TRANSFORM2D:
			for index in 3:
				if not _encode(value[index], stream, depth + 1):
					return false
		TYPE_TRANSFORM3D:
			return _encode(value.basis, stream, depth + 1) and _encode(value.origin, stream, depth + 1)
		TYPE_ARRAY:
			stream.put_u32(value.size())
			for element in value:
				if not _encode(element, stream, depth + 1):
					return false
		TYPE_PACKED_BYTE_ARRAY:
			stream.put_u32(value.size())
			stream.put_data(value)
		TYPE_DICTIONARY:
			var keys: Array = value.keys()
			for key in keys:
				if not key is String:
					return false
			keys.sort()
			stream.put_u32(keys.size())
			for key in keys:
				if not _encode(key, stream, depth + 1) or not _encode(value[key], stream, depth + 1):
					return false
		_:
			return false
	return true
