extends RefCounted
class_name ChomuFpsMemoryDebugOverlay

## Emitted when a frame sample is appended, with the normalized sample Dictionary.
signal sample_recorded(sample: Dictionary)
## Emitted when a system's measured duration exceeds its configured budget.
signal budget_exceeded(system_id: String, duration_ms: float, budget_ms: float)

## Maximum number of frame times retained in the bounded history ring.
@export var history_capacity: int = 120

var _frame_times: Array[float] = []
var _history_write_index: int = 0
var _history_count: int = 0
var _total_samples: int = 0
var _latest_sample: Dictionary = {}
var _system_budgets: Dictionary = {}
var _system_last_ms: Dictionary = {}
var _system_average_ms: Dictionary = {}
var _system_sample_counts: Dictionary = {}
var _system_active_started_usec: Dictionary = {}

## Configure ring capacity. Existing recent samples are preserved, oldest first.
func configure_history(capacity: int) -> void:
	var next_capacity: int = maxi(1, capacity)
	var recent: Array[float] = get_frame_times()
	history_capacity = next_capacity
	_frame_times.clear()
	for i in range(maxi(0, recent.size() - next_capacity), recent.size()):
		_frame_times.append(recent[i])
	_history_count = _frame_times.size()
	_history_write_index = _history_count % next_capacity

## Record a frame using supplied values. This is deterministic and avoids renderer dependencies.
func record_sample(delta_seconds: float, memory_bytes: int = -1, static_memory_bytes: int = -1, timestamp_usec: int = -1) -> Dictionary:
	var safe_delta: float = maxf(0.0, delta_seconds)
	var frame_ms: float = safe_delta * 1000.0
	var sample_memory: int = memory_bytes
	var static_memory: int = static_memory_bytes
	if sample_memory < 0:
		sample_memory = OS.get_static_memory_usage()
	if static_memory < 0:
		static_memory = OS.get_static_memory_usage()
	var tick: int = timestamp_usec
	if tick < 0:
		tick = Time.get_ticks_usec()
	var sample: Dictionary = {
		"timestamp_usec": tick,
		"delta_seconds": safe_delta,
		"frame_time_ms": frame_ms,
		"fps": 1.0 / safe_delta if safe_delta > 0.0 else 0.0,
		"memory_bytes": sample_memory,
		"static_memory_bytes": static_memory,
		"system_timings": get_system_timings()
	}
	_push_frame_time(frame_ms)
	_latest_sample = sample.duplicate(true)
	_total_samples += 1
	sample_recorded.emit(_latest_sample.duplicate(true))
	return _latest_sample.duplicate(true)

## Capture frame delta and process memory from the current Godot runtime.
func capture_current_sample(delta_seconds: float) -> Dictionary:
	return record_sample(delta_seconds, OS.get_static_memory_usage(), OS.get_static_memory_usage())

## Register or update a system's millisecond budget.
func set_system_budget(system_id: String, budget_ms: float) -> void:
	if system_id.is_empty():
		return
	_system_budgets[system_id] = maxf(0.0, budget_ms)

## Begin measuring a named system using monotonic microseconds.
func begin_system(system_id: String, timestamp_usec: int = -1) -> void:
	if system_id.is_empty():
		return
	var tick: int = timestamp_usec if timestamp_usec >= 0 else Time.get_ticks_usec()
	_system_active_started_usec[system_id] = tick

## Finish a named system measurement, update its rolling mean, and report budget overruns.
func end_system(system_id: String, timestamp_usec: int = -1) -> float:
	if not _system_active_started_usec.has(system_id):
		return -1.0
	var started: int = int(_system_active_started_usec[system_id])
	_system_active_started_usec.erase(system_id)
	var tick: int = timestamp_usec if timestamp_usec >= 0 else Time.get_ticks_usec()
	var duration_ms: float = maxf(0.0, float(tick - started) / 1000.0)
	var count: int = int(_system_sample_counts.get(system_id, 0))
	var previous_mean: float = float(_system_average_ms.get(system_id, 0.0))
	_system_last_ms[system_id] = duration_ms
	_system_sample_counts[system_id] = count + 1
	_system_average_ms[system_id] = previous_mean + (duration_ms - previous_mean) / float(count + 1)
	if _system_budgets.has(system_id) and duration_ms > float(_system_budgets[system_id]):
		budget_exceeded.emit(system_id, duration_ms, float(_system_budgets[system_id]))
	return duration_ms

## Return retained frame times in chronological order.
func get_frame_times() -> Array[float]:
	var result: Array[float] = []
	if _history_count == 0:
		return result
	var first: int = (_history_write_index - _history_count + history_capacity) % history_capacity
	for i in _history_count:
		result.append(_frame_times[(first + i) % history_capacity])
	return result

## Return latest sample data, or an empty Dictionary before the first sample.
func get_latest_sample() -> Dictionary:
	return _latest_sample.duplicate(true)

## Return per-system budgets, latest durations, means, and sample counts.
func get_system_timings() -> Dictionary:
	var result: Dictionary = {}
	for key in _system_budgets.keys():
		var id: String = str(key)
		result[id] = {
			"budget_ms": float(_system_budgets[id]),
			"last_ms": float(_system_last_ms.get(id, 0.0)),
			"average_ms": float(_system_average_ms.get(id, 0.0)),
			"sample_count": int(_system_sample_counts.get(id, 0)),
			"over_budget": float(_system_last_ms.get(id, 0.0)) > float(_system_budgets[id])
		}
	return result

## Return FPS and frame-time summary values across retained history.
func get_frame_summary() -> Dictionary:
	var times: Array[float] = get_frame_times()
	if times.is_empty():
		return {"sample_count": 0, "average_ms": 0.0, "minimum_ms": 0.0, "maximum_ms": 0.0, "average_fps": 0.0}
	var total: float = 0.0
	var minimum: float = times[0]
	var maximum: float = times[0]
	for frame_ms in times:
		total += frame_ms
		minimum = minf(minimum, frame_ms)
		maximum = maxf(maximum, frame_ms)
	var average: float = total / float(times.size())
	return {"sample_count": times.size(), "average_ms": average, "minimum_ms": minimum, "maximum_ms": maximum, "average_fps": 1000.0 / average if average > 0.0 else 0.0}

## Serialize retained history, counters, latest sample, and budgets for save/load.
func save_state() -> Dictionary:
	return {
		"version": 1,
		"history_capacity": history_capacity,
		"frame_times": get_frame_times(),
		"total_samples": _total_samples,
		"latest_sample": _latest_sample.duplicate(true),
		"system_budgets": _system_budgets.duplicate(true),
		"system_last_ms": _system_last_ms.duplicate(true),
		"system_average_ms": _system_average_ms.duplicate(true),
		"system_sample_counts": _system_sample_counts.duplicate(true)
	}

## Restore a state Dictionary. Invalid/missing fields fall back to safe defaults.
func load_state(state: Dictionary) -> void:
	configure_history(int(state.get("history_capacity", history_capacity)))
	_frame_times.clear()
	var times: Variant = state.get("frame_times", [])
	if times is Array:
		for item in times:
			if item is int or item is float:
				_push_frame_time(maxf(0.0, float(item)))
	_total_samples = maxi(0, int(state.get("total_samples", _history_count)))
	var latest: Variant = state.get("latest_sample", {})
	_latest_sample = latest.duplicate(true) if latest is Dictionary else {}
	_system_budgets = _dictionary_copy(state.get("system_budgets", {}))
	_system_last_ms = _dictionary_copy(state.get("system_last_ms", {}))
	_system_average_ms = _dictionary_copy(state.get("system_average_ms", {}))
	_system_sample_counts = _dictionary_copy(state.get("system_sample_counts", {}))
	_system_active_started_usec.clear()

func _push_frame_time(frame_ms: float) -> void:
	if _frame_times.size() < history_capacity:
		_frame_times.append(frame_ms)
	else:
		_frame_times[_history_write_index] = frame_ms
	_history_write_index = (_history_write_index + 1) % history_capacity
	_history_count = mini(history_capacity, _history_count + 1)

func _dictionary_copy(value: Variant) -> Dictionary:
	return value.duplicate(true) if value is Dictionary else {}
