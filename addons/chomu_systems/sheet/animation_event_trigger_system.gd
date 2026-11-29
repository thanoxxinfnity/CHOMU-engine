extends RefCounted
class_name ChomuAnimationEventTriggerSystem
## Headless animation marker timeline. Feed time from your animation/game clock;
## connect event_triggered to audio, particles, gameplay or another event consumer.
## No per-frame allocations or rendering/scene dependencies while no markers fire.
## Marker layout: {frame: int, id: String/StringName, payload: Dictionary = {},
## probability: float = 1.0}. Frames are zero-based in [0, duration_frames).
## Markers at the same frame retain input order. Payloads are deep copied.

## Receives {id, frame, loop_index, payload}; one RNG draw per crossed marker.
signal event_triggered(event: Dictionary)
## Emitted once when a non-looping timeline reaches its duration boundary.
signal finished()

var _duration: int = 0
var _fps: float = 60.0
var _looping: bool = true
var _seed: int = 0
var _markers: Array = []
var _frame: int = 0
var _fraction: float = 0.0
var _loop_index: int = 0
var _playing: bool = false
var _busy: bool = false
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()

## Configure an independent timeline; invalid input leaves existing state intact.
## Explicit integer frame stepping is authoritative; fps only converts seconds.
func configure(duration_frames: int, markers: Array, fps: float = 60.0, looping: bool = true, seed_value: int = 0) -> bool:
	if _busy:
		return false
	var prepared: Dictionary = _prepare(duration_frames, markers, fps)
	if prepared.is_empty():
		return false
	_duration = duration_frames
	_fps = fps
	_looping = looping
	_seed = seed_value
	_markers = prepared["markers"]
	_frame = 0
	_fraction = 0.0
	_loop_index = 0
	_playing = false
	_rng.seed = _seed
	return true

## Restart by default, reseeding RNG and emitting frame-zero markers immediately.
## play(false) resumes a stopped timeline without repeating its current markers.
## Mutating calls from signal callbacks are rejected; batch state is already final.
func play(restart: bool = true) -> Array:
	if _busy or _duration == 0:
		return []
	var events: Array = []
	if restart:
		_frame = 0
		_fraction = 0.0
		_loop_index = 0
		_rng.seed = _seed
		_collect(0, 0, events)
	elif _frame == _duration:
		return []
	_playing = true
	_publish(events, false)
	return events

## Stop without discarding the cursor, fractional frame, or RNG state.
func stop() -> bool:
	if _busy:
		return false
	_playing = false
	return true

## Advance seconds using retained subframe time. Negative/nonfinite time is ignored.
## Drive this OR advance_frames from a single clock to avoid double advancement.
func advance(delta_seconds: float) -> Array:
	if _busy or not _playing or not is_finite(delta_seconds) or delta_seconds < 0.0:
		return []
	var total: float = _fraction + delta_seconds * _fps
	if not is_finite(total) or total >= 9223372036854775807.0:
		return []
	var steps: int = int(floor(total))
	_fraction = total - float(steps)
	return advance_frames(steps)

## Cross (old_frame, new_frame] and emit every encountered marker in order.
## Handles skipped frames and arbitrary loop counts without stepping each frame.
## Each wrap emits frame zero again. Non-loop completion occurs at duration_frames.
## Returned event dictionaries and signal arguments are independent deep copies.
func advance_frames(frame_count: int) -> Array:
	if _busy or not _playing or frame_count < 0:
		return []
	var events: Array = []
	var remaining: int = frame_count
	var ended: bool = false
	while remaining > 0 and _playing:
		var step_count: int = mini(remaining, _duration - _frame)
		var next_frame: int = _frame + step_count
		_collect(_frame + 1, mini(next_frame, _duration - 1), events)
		_frame = next_frame
		remaining -= step_count
		if _frame == _duration:
			if _looping:
				_frame = 0
				_loop_index += 1
				_collect(0, 0, events)
			else:
				_playing = false
				_fraction = 0.0
				ended = true
	_publish(events, ended)
	return events

## Self-contained snapshot including configuration, subframe cursor and RNG state.
## Dictionary values retain native Godot types; no file I/O or JSON is required.
## Empty means this timeline has not yet been configured.
func save_state() -> Dictionary:
	if _duration == 0:
		return {}
	return {
		"version": 1, "duration_frames": _duration, "fps": _fps,
		"looping": _looping, "seed": _seed, "markers": _markers.duplicate(true),
		"frame": _frame, "fraction": _fraction, "loop_index": _loop_index,
		"playing": _playing, "rng_state": _rng.state,
	}

## Transactional restore; malformed/unsupported state returns false, without signals.
func load_state(state: Dictionary) -> bool:
	if _busy:
		return false
	for key in ["version", "duration_frames", "seed", "frame", "loop_index", "rng_state"]:
		if typeof(state.get(key)) != TYPE_INT:
			return false
	if state["version"] != 1 or typeof(state.get("markers")) != TYPE_ARRAY:
		return false
	if typeof(state.get("looping")) != TYPE_BOOL or typeof(state.get("playing")) != TYPE_BOOL:
		return false
	if not _is_number(state.get("fps")) or not _is_number(state.get("fraction")):
		return false
	var duration_frames: int = state["duration_frames"]
	var cursor: int = state["frame"]
	var fraction: float = state["fraction"]
	var cycle: int = state["loop_index"]
	if cursor < 0 or cursor > duration_frames or cycle < 0:
		return false
	if not is_finite(fraction) or fraction < 0.0 or fraction >= 1.0:
		return false
	if cursor == duration_frames and (state["looping"] or state["playing"] or fraction != 0.0):
		return false
	if not state["looping"] and cycle != 0:
		return false
	if not configure(duration_frames, state["markers"], state["fps"], state["looping"], state["seed"]):
		return false
	_frame = cursor
	_fraction = fraction
	_loop_index = cycle
	_playing = state["playing"]
	_rng.state = state["rng_state"]
	return true

func _is_number(value: Variant) -> bool:
	return typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT

func _prepare(duration_frames: int, markers: Array, fps: float) -> Dictionary:
	if duration_frames <= 0 or not is_finite(fps) or fps <= 0.0:
		return {}
	var prepared: Array = []
	for index in markers.size():
		if typeof(markers[index]) != TYPE_DICTIONARY:
			return {}
		var marker: Dictionary = markers[index]
		if typeof(marker.get("frame")) != TYPE_INT:
			return {}
		var event_frame: int = marker["frame"]
		var event_id: Variant = marker.get("id")
		var probability: Variant = marker.get("probability", 1.0)
		if event_frame < 0 or event_frame >= duration_frames:
			return {}
		if typeof(event_id) != TYPE_STRING and typeof(event_id) != TYPE_STRING_NAME:
			return {}
		if str(event_id).is_empty() or typeof(marker.get("payload", {})) != TYPE_DICTIONARY:
			return {}
		if not _is_number(probability):
			return {}
		var chance: float = probability
		if not is_finite(chance) or chance < 0.0 or chance > 1.0:
			return {}
		prepared.append({"frame": event_frame, "id": StringName(event_id),
			"payload": marker.get("payload", {}).duplicate(true),
			"probability": chance, "_order": index})
	prepared.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a["frame"] == b["frame"]:
			return a["_order"] < b["_order"]
		return a["frame"] < b["frame"])
	for marker: Dictionary in prepared:
		marker.erase("_order")
	return {"markers": prepared}

func _collect(first_frame: int, last_frame: int, events: Array) -> void:
	for marker: Dictionary in _markers:
		var event_frame: int = marker["frame"]
		if event_frame > last_frame:
			break
		if event_frame < first_frame:
			continue
		var roll: float = _rng.randf()
		if marker["probability"] >= 1.0 or roll < marker["probability"]:
			events.append({"id": marker["id"], "frame": event_frame,
				"loop_index": _loop_index, "payload": marker["payload"].duplicate(true)})

func _publish(events: Array, ended: bool) -> void:
	_busy = true
	for event: Dictionary in events:
		event_triggered.emit(event.duplicate(true))
	if ended:
		finished.emit()
	_busy = false
