extends RefCounted
class_name ChomuPlaytestAnalytics
## Local, headless playtest telemetry. No wall clock, files, network or player IDs
## are collected implicitly. Call advance() with simulation time for reproducibility.
## Profiling scope: Playtest analytics/Core implementation.

const STATE_VERSION: int = 1
var _schema: Dictionary = {}
var _capacity: int = 256
var _enabled: bool = true
var _active: bool = false
var _session_id: String = ""
var _metadata: Dictionary = {}
var _elapsed: float = 0.0
var _session_events: int = 0
var _next_sequence: int = 1
var _dropped: int = 0
var _events: Array = []
var _counts: Dictionary = {}
var _metrics: Dictionary = {}

## Reset all data and configure an event allowlist while no session is active.
## Layout: {"jump": {"required": ["area"], "metrics": ["height"]}}.
## Properties are scalar JSON values; configured metrics, when present, must be
## finite numbers. Overflow drops the oldest buffered event, retaining summaries.
func configure(schema: Dictionary, capacity: int = 256) -> bool:
	if _active or capacity < 1 or not _valid_schema(schema):
		return false
	_schema = schema.duplicate(true)
	_capacity = capacity
	_enabled = true
	_session_id = ""
	_metadata = {}
	_elapsed = 0.0
	_session_events = 0
	_next_sequence = 1
	_dropped = 0
	_events = []
	_counts = {}
	_metrics = {}
	return true

## Disable collection and purge all captured telemetry, including session metadata.
## Re-enabling requires begin_session() before events can be accepted again.
func set_enabled(enabled: bool) -> void:
	_enabled = enabled
	if not enabled:
		_active = false
		_session_id = ""
		_metadata = {}
		_elapsed = 0.0
		_session_events = 0
		_next_sequence = 1
		_dropped = 0
		_events.clear()
		_counts.clear()
		_metrics.clear()

## Start a caller-identified session. Metadata is copied and attached to each event.
## Repeated IDs are allowed; the global sequence identifies event ordering.
func begin_session(session_id: String, metadata: Dictionary = {}) -> bool:
	if not _enabled or _active or session_id.is_empty() or not _valid_properties(metadata):
		return false
	_active = true
	_session_id = session_id
	_metadata = metadata.duplicate(true)
	_elapsed = 0.0
	_session_events = 0
	return true

## Advance the active session's clock; invalid or negative deltas change nothing.
func advance(delta_seconds: float) -> bool:
	if not _active or not is_finite(delta_seconds) or delta_seconds < 0.0:
		return false
	var updated: float = _elapsed + delta_seconds
	if not is_finite(updated):
		return false
	_elapsed = updated
	return true

## Record a validated event. Returns false without mutation on invalid input.
## Events: {sequence, session_id, elapsed, event, properties, metadata}.
## Numeric summaries count only present configured metrics, using population variance.
func record(event: String, properties: Dictionary = {}) -> bool:
	if not _enabled or not _active or not _schema.has(event) or not _valid_properties(properties):
		return false
	var definition: Dictionary = _schema[event]
	for key in definition.get("required", []):
		if not properties.has(key):
			return false
	for key in definition.get("metrics", []):
		if properties.has(key) and not _is_number(properties[key]):
			return false
	# Precompute summaries so arithmetic overflow cannot partially accept an event.
	var updated_metrics: Dictionary = _metrics.duplicate(true)
	var event_metrics: Dictionary = updated_metrics.get(event, {})
	for key in definition.get("metrics", []):
		if not properties.has(key):
			continue
		var value: float = float(properties[key])
		var sample: Dictionary = event_metrics.get(key, {"count": 0, "sum": 0.0, "min": value, "max": value, "mean": 0.0, "m2": 0.0})
		var sample_count: int = sample["count"] + 1
		var difference: float = value - float(sample["mean"])
		var average: float = float(sample["mean"]) + difference / float(sample_count)
		var total: float = float(sample["sum"]) + value
		var m2: float = float(sample["m2"]) + difference * (value - average)
		if not is_finite(total) or not is_finite(average) or not is_finite(m2):
			return false
		event_metrics[key] = {"count": sample_count, "sum": total, "min": minf(sample["min"], value), "max": maxf(sample["max"], value), "mean": average, "m2": maxf(0.0, m2)}
	updated_metrics[event] = event_metrics
	_metrics = updated_metrics
	_counts[event] = int(_counts.get(event, 0)) + 1
	_events.append({"sequence": _next_sequence, "session_id": _session_id, "elapsed": _elapsed, "event": event, "properties": properties.duplicate(true), "metadata": _metadata.duplicate(true)})
	_next_sequence += 1
	_session_events += 1
	if _events.size() > _capacity:
		_events.pop_front()
		_dropped += 1
	return true

## End a session and return {session_id, duration, event_count, metadata}.
## Returns {} when inactive. Buffered events and lifetime summaries remain available.
func end_session() -> Dictionary:
	if not _active:
		return {}
	_active = false
	return {"session_id": _session_id, "duration": _elapsed, "event_count": _session_events, "metadata": _metadata.duplicate(true)}

## Return an owned snapshot of lifetime accepted counts, metric summaries and loss.
## Each metric contains count, sum, min, max, mean, m2 and population variance.
func get_summary() -> Dictionary:
	var metrics: Dictionary = _metrics.duplicate(true)
	for event in metrics:
		for key in metrics[event]:
			var sample: Dictionary = metrics[event][key]
			sample["variance"] = float(sample["m2"]) / float(sample["count"])
	return {"counts": _counts.duplicate(true), "metrics": metrics, "accepted": _next_sequence - 1, "dropped": _dropped, "buffered": _events.size()}

## Copy buffered events in sequence order. Draining does not reset summaries.
func get_events() -> Array:
	return _events.duplicate(true)

## Remove and return all buffered events for a caller-owned local export pipeline.
func drain_events() -> Array:
	var result: Array = get_events()
	_events.clear()
	return result

## Serialize all state as JSON-compatible data, including active session and clock.
## Treat this as playtest data: callers own persistence, retention and user consent.
func save_state() -> Dictionary:
	return {"version": STATE_VERSION, "schema": _schema.duplicate(true), "capacity": _capacity, "enabled": _enabled, "active": _active, "session_id": _session_id, "metadata": _metadata.duplicate(true), "elapsed": _elapsed, "session_events": _session_events, "next_sequence": _next_sequence, "dropped": _dropped, "events": get_events(), "counts": _counts.duplicate(true), "metrics": _metrics.duplicate(true)}

## Restore a versioned snapshot atomically. Malformed data leaves current state intact.
## Accepts integral JSON numbers so JSON.parse_string(JSON.stringify(state)) works.
func load_state(state: Dictionary) -> bool:
	if not _valid_state(state):
		return false
	_schema = state["schema"].duplicate(true)
	_capacity = int(state["capacity"])
	_enabled = state["enabled"]
	_active = state["active"]
	_session_id = state["session_id"]
	_metadata = state["metadata"].duplicate(true)
	_elapsed = float(state["elapsed"])
	_session_events = int(state["session_events"])
	_next_sequence = int(state["next_sequence"])
	_dropped = int(state["dropped"])
	_events = state["events"].duplicate(true)
	_counts = state["counts"].duplicate(true)
	_metrics = state["metrics"].duplicate(true)
	# JSON decodes all numbers as floats; restore structural integer fields.
	for entry in _events:
		entry["sequence"] = int(entry["sequence"])
	for event in _counts:
		_counts[event] = int(_counts[event])
	for event in _metrics:
		for key in _metrics[event]:
			_metrics[event][key]["count"] = int(_metrics[event][key]["count"])
	return true

func _is_number(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value))

func _is_integer(value: Variant, minimum: int = 0) -> bool:
	return _is_number(value) and float(value) >= float(minimum) and float(value) < 9.0e18 and float(value) == floorf(float(value))

func _valid_properties(properties: Dictionary) -> bool:
	for key in properties:
		if not key is String or key.is_empty():
			return false
		var value: Variant = properties[key]
		if not (value == null or value is String or value is bool or _is_number(value)):
			return false
	return true

func _valid_schema(schema: Dictionary) -> bool:
	for event in schema:
		if not event is String or event.is_empty() or not schema[event] is Dictionary:
			return false
		var definition: Dictionary = schema[event]
		for field in definition:
			if field != "required" and field != "metrics":
				return false
		for field in ["required", "metrics"]:
			var keys: Variant = definition.get(field, [])
			if not keys is Array:
				return false
			var seen: Dictionary = {}
			for key in keys:
				if not key is String or key.is_empty() or seen.has(key):
					return false
				seen[key] = true
	return true

func _valid_state(state: Dictionary) -> bool:
	if state.get("version") != STATE_VERSION:
		return false
	for key in ["schema", "metadata", "counts", "metrics"]:
		if not state.get(key) is Dictionary:
			return false
	if not _valid_schema(state["schema"]) or not _valid_properties(state["metadata"]):
		return false
	for key in ["capacity", "next_sequence"]:
		if not _is_integer(state.get(key), 1):
			return false
	for key in ["session_events", "dropped"]:
		if not _is_integer(state.get(key)):
			return false
	if not state.get("enabled") is bool or not state.get("active") is bool or not state.get("session_id") is String:
		return false
	if not _is_number(state.get("elapsed")) or float(state["elapsed"]) < 0.0:
		return false
	if state["active"] and (not state["enabled"] or state["session_id"].is_empty()):
		return false
	var accepted: int = int(state["next_sequence"]) - 1
	if int(state["session_events"]) > accepted or int(state["dropped"]) > accepted:
		return false
	var count_total: int = 0
	for event in state["counts"]:
		if not state["schema"].has(event) or not _is_integer(state["counts"][event], 1):
			return false
		count_total += int(state["counts"][event])
	if count_total != accepted:
		return false
	for event in state["metrics"]:
		if not state["counts"].has(event) or not state["metrics"][event] is Dictionary:
			return false
		for key in state["metrics"][event]:
			if not key in state["schema"][event].get("metrics", []):
				return false
			var sample: Variant = state["metrics"][event][key]
			if not sample is Dictionary or not _is_integer(sample.get("count"), 1):
				return false
			if int(sample["count"]) > int(state["counts"][event]):
				return false
			for field in ["sum", "min", "max", "mean", "m2"]:
				if not _is_number(sample.get(field)):
					return false
			if sample["min"] > sample["max"] or sample["mean"] < sample["min"] or sample["mean"] > sample["max"] or sample["m2"] < 0:
				return false
	if not state.get("events") is Array or state["events"].size() > int(state["capacity"]):
		return false
	if state["events"].size() + int(state["dropped"]) > accepted:
		return false
	var previous: int = 0
	for entry in state["events"]:
		if not entry is Dictionary or not _is_integer(entry.get("sequence"), 1):
			return false
		var sequence: int = int(entry["sequence"])
		if sequence <= previous or sequence > accepted:
			return false
		previous = sequence
		if not entry.get("event") is String or not state["counts"].has(entry["event"]):
			return false
		if not entry.get("session_id") is String or entry["session_id"].is_empty():
			return false
		if not _is_number(entry.get("elapsed")) or entry["elapsed"] < 0:
			return false
		for field in ["properties", "metadata"]:
			if not entry.get(field) is Dictionary or not _valid_properties(entry[field]):
				return false
		var definition: Dictionary = state["schema"][entry["event"]]
		for key in definition.get("required", []):
			if not entry["properties"].has(key):
				return false
		for key in definition.get("metrics", []):
			if entry["properties"].has(key) and not _is_number(entry["properties"][key]):
				return false
	if not state["enabled"] and (accepted != 0 or not state["session_id"].is_empty() or not state["metadata"].is_empty() or state["elapsed"] != 0):
		return false
	return true
