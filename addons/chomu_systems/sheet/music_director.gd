extends RefCounted
class_name ChomuMusicDirector
## Deterministic, clock-driven music transport. Call advance() with game/audio time.
## An audio adapter consumes get_mix() and the instance signals; no audio device,
## scene tree, rendering, or wall clock is required. All times are seconds.
## Cues loop at their declared duration. State changes select weighted cues,
## avoid an immediate repeat when possible, and crossfade at musical boundaries.

signal cue_started(instance_id: int, cue_id: String)
signal cue_finished(instance_id: int, cue_id: String)
signal state_changed(state_id: String)

var _cues: Dictionary = {}
var _states: Dictionary = {}
var _rng := RandomNumberGenerator.new()
var _voices: Array = []
var _current: String = ""
var _last_cue: String = ""
var _pending: Dictionary = {}
var _next_id: int = 1

## Configure atomically and reset playback. cues maps IDs to dictionaries:
## {duration: float > 0, bpm: float > 0 (default 120),
## beats_per_bar: int > 0 (default 4), weight: float > 0 (default 1)}.
## states maps state IDs to nonempty Arrays of unique cue IDs.
## Durations describe authored loop points; the adapter owns streams/assets.
func configure(cues: Dictionary, states: Dictionary, random_seed: int = 0) -> bool:
	if cues.is_empty() or states.is_empty():
		return false
	var normalized: Dictionary = {}
	for key in cues:
		if not key is String or key.is_empty() or not cues[key] is Dictionary:
			return false
		var entry: Dictionary = cues[key]
		var duration = entry.get("duration", 0.0)
		var bpm = entry.get("bpm", 120.0)
		var beats = entry.get("beats_per_bar", 4)
		var weight = entry.get("weight", 1.0)
		if not _positive(duration) or not _positive(bpm) or not _positive(weight):
			return false
		if not _positive(beats) or float(beats) != floor(float(beats)):
			return false
		normalized[key] = {"duration": float(duration), "bpm": float(bpm),
			"beats_per_bar": int(beats), "weight": float(weight)}
	for key in states:
		if not key is String or key.is_empty() or not states[key] is Array or states[key].is_empty():
			return false
		var seen: Dictionary = {}
		for cue in states[key]:
			if not cue is String or not normalized.has(cue) or seen.has(cue):
				return false
			seen[cue] = true
	stop()
	_cues = normalized
	_states = states.duplicate(true)
	_rng.seed = random_seed
	_next_id = 1
	return true

## Latest request replaces any queued request. quantize is immediate, beat, or
## bar; an exact boundary fires now. Same active state is a no-op unless
## restart is true. An unconfigured/invalid request leaves transport untouched.
func request_state(state_id: String, fade_seconds: float = 1.0,
		quantize: String = "bar", restart: bool = false) -> bool:
	if not _states.has(state_id) or not is_finite(fade_seconds) or fade_seconds < 0.0:
		return false
	if quantize not in ["immediate", "beat", "bar"]:
		return false
	_pending.clear()
	if state_id == _current and not restart:
		return true
	var delay: float = 0.0
	if not _voices.is_empty() and quantize != "immediate":
		var leader: Dictionary = _voices.back()
		var cue: Dictionary = _cues[leader["cue"]]
		var interval: float = 60.0 / cue["bpm"]
		if quantize == "bar":
			interval *= cue["beats_per_bar"]
		var phase: float = fposmod(leader["elapsed"], interval)
		if phase > 0.000000001 and interval - phase > 0.000000001:
			delay = interval - phase
	_pending = {"state": state_id, "fade": fade_seconds, "remaining": delay}
	if delay == 0.0:
		_commit()
	return true

## Advance the transport, splitting at queued transitions. Equal-power fades
## interpolate squared gains, including interrupted fades. Suitable profiler
## zone: "Music director/Core implementation". Returns false for invalid time.
func advance(delta: float) -> bool:
	if not is_finite(delta) or delta < 0.0:
		return false
	if not _pending.is_empty():
		var wait_time: float = _pending["remaining"]
		if delta >= wait_time:
			_tick(wait_time)
			delta -= wait_time
			_commit()
		else:
			_pending["remaining"] = wait_time - delta
	_tick(delta)
	return true

## Independent adapter snapshot: id, cue, position, elapsed, loops, gain and
## fade parameters. Set player volume to linear_to_db(gain), seek to position.
## IDs distinguish overlapping instances of the same cue. Gains are linear.
func get_mix() -> Array:
	return _voices.duplicate(true)

## The committed state; a queued state is exposed in save_state().pending.
func get_current_state() -> String:
	return _current

## Immediately silence transport and cancel requests, retaining configuration.
func stop() -> void:
	var previous: Array = _voices
	_voices = []
	_pending = {}
	_current = ""
	_last_cue = ""
	for voice in previous:
		cue_finished.emit(voice["id"], voice["cue"])

## Deep, serializable snapshot including configuration and RNG continuation.
## RNG integers are strings so JSON round trips preserve all 64 bits.
func save_state() -> Dictionary:
	return {"version": 1, "cues": _cues.duplicate(true), "states": _states.duplicate(true),
		"voices": get_mix(), "current": _current, "last_cue": _last_cue,
		"pending": _pending.duplicate(true), "next_id": _next_id,
		"rng_seed": str(_rng.seed), "rng_state": str(_rng.state)}

## Atomic restore, without emitting playback signals. Reconcile the adapter
## from get_mix() after loading. Invalid snapshots leave this object unchanged.
func load_state(data: Dictionary) -> bool:
	if data.get("version") != 1 or not data.get("cues") is Dictionary or not data.get("states") is Dictionary:
		return false
	var candidate = get_script().new()
	# Use the script itself rather than requiring a refreshed global class cache.
	if not candidate.configure(data["cues"], data["states"]):
		return false
	if not data.get("voices") is Array or not data.get("pending") is Dictionary:
		return false
	var current = data.get("current")
	var last_cue = data.get("last_cue")
	if not current is String or not last_cue is String:
		return false
	if (current != "" and not candidate._states.has(current)) or (last_cue != "" and not candidate._cues.has(last_cue)):
		return false
	var next_id = data.get("next_id", 0)
	if not _positive(next_id) or float(next_id) != floor(float(next_id)):
		return false
	var ids: Dictionary = {}
	for voice in data["voices"]:
		if not voice is Dictionary or not candidate._cues.has(voice.get("cue")):
			return false
		var voice_id = voice.get("id", 0)
		if not _positive(voice_id) or float(voice_id) != floor(float(voice_id)) or voice_id >= next_id or ids.has(voice_id):
			return false
		ids[voice_id] = true
		for field in ["position", "elapsed", "loops", "gain", "from", "target", "fade_time", "fade_duration"]:
			if not _nonnegative(voice.get(field)):
				return false
		if voice["gain"] > 1.0 or voice["from"] > 1.0 or voice["target"] not in [0.0, 1.0]:
			return false
		if voice["position"] >= candidate._cues[voice["cue"]]["duration"] or voice["fade_time"] > voice["fade_duration"]:
			return false
	var pending: Dictionary = data["pending"]
	if not pending.is_empty():
		if not candidate._states.has(pending.get("state")) or not _nonnegative(pending.get("fade")) or not _nonnegative(pending.get("remaining")):
			return false
	for field in ["rng_seed", "rng_state"]:
		if not data.get(field) is String or not data[field].is_valid_int():
			return false
	_cues = candidate._cues
	_states = candidate._states
	_voices = data["voices"].duplicate(true)
	_current = current
	_last_cue = last_cue
	_pending = pending.duplicate(true)
	_next_id = int(next_id)
	_rng.seed = int(data["rng_seed"])
	_rng.state = int(data["rng_state"])
	return true

func _commit() -> void:
	var requested: Dictionary = _pending
	_pending = {}
	var options: Array = _states[requested["state"]].duplicate()
	if options.size() > 1:
		options.erase(_last_cue)
	var total: float = 0.0
	for cue_id in options:
		total += _cues[cue_id]["weight"]
	var draw: float = _rng.randf() * total
	var chosen: String = options.back()
	for cue_id in options:
		draw -= _cues[cue_id]["weight"]
		if draw < 0.0:
			chosen = cue_id
			break
	var fade: float = requested["fade"]
	for voice in _voices:
		voice["from"] = voice["gain"]
		voice["target"] = 0.0
		voice["fade_time"] = 0.0
		voice["fade_duration"] = fade
	var instance_id: int = _next_id
	_next_id += 1
	_voices.append({"id": instance_id, "cue": chosen, "position": 0.0,
		"elapsed": 0.0, "loops": 0, "gain": 0.0 if fade > 0.0 else 1.0,
		"from": 0.0, "target": 1.0, "fade_time": 0.0, "fade_duration": fade})
	_current = requested["state"]
	_last_cue = chosen
	_tick(0.0)
	cue_started.emit(instance_id, chosen)
	state_changed.emit(_current)

func _tick(delta: float) -> void:
	var finished: Array = []
	for voice in _voices:
		voice["elapsed"] += delta
		var duration: float = _cues[voice["cue"]]["duration"]
		voice["position"] = fposmod(voice["elapsed"], duration)
		voice["loops"] = int(floor(voice["elapsed"] / duration))
		voice["fade_time"] = minf(voice["fade_time"] + delta, voice["fade_duration"])
		var fraction: float = 1.0
		if voice["fade_duration"] > 0.0:
			fraction = voice["fade_time"] / voice["fade_duration"]
		voice["gain"] = sqrt(lerpf(voice["from"] * voice["from"], voice["target"] * voice["target"], fraction))
		if fraction == 1.0 and voice["target"] == 0.0:
			finished.append(voice)
	for voice in finished:
		_voices.erase(voice)
		cue_finished.emit(voice["id"], voice["cue"])

func _positive(value: Variant) -> bool:
	return _nonnegative(value) and value > 0.0

func _nonnegative(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and value >= 0.0
