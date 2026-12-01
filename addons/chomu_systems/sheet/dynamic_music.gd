extends Node
class_name ChomuDynamicMusic
## Beat-synchronous layered music director. Call advance() manually or enable automatic.
## Configure before use. Streams must be authored at the shared BPM; enable looping on
## the AudioStream resource for looping music. No rendering or wall clock is consulted.
## Attach this node to the tree for audio. Null streams support silent simulation.

signal cue_started(cue_id: String)
signal transition_finished(cue_id: String)

## If true, _process drives the transport, including while fading to silence.
@export var automatic: bool = true

var _cues: Dictionary = {}
var _players: Dictionary = {}
var _bpm: float = 120.0
var _meter: int = 4
var _beat: float = 0.0
var _intensity: float = 1.0
var _weights: Dictionary = {}
var _origins: Dictionary = {}
var _ages: Dictionary = {}
var _target: String = ""
var _pending: Dictionary = {}
var _fade_time: float = 0.0
var _fade_length: float = 0.0

## Data: {cue_id: {layers: [{id: String, stream: AudioStream or null,
## gain_db: float = 0, intensity_from: float = 0, intensity_to: float = 0}]}}.
## Each cue needs unique nonempty layer IDs. Equal intensity endpoints mean always on;
## otherwise gain rises linearly between endpoints. Returns false atomically on bad data.
func configure(cues: Dictionary, bpm: float = 120.0, beats_per_bar: int = 4) -> bool:
	if not is_finite(bpm) or bpm <= 0.0 or beats_per_bar < 1 or cues.is_empty():
		return false
	for key in cues:
		if not key is String or key.is_empty() or not cues[key] is Dictionary:
			return false
		var layers = cues[key].get("layers", null)
		if not layers is Array or layers.is_empty():
			return false
		var ids: Dictionary = {}
		for layer in layers:
			if not layer is Dictionary:
				return false
			var layer_id = layer.get("id", "")
			if not layer_id is String or layer_id.is_empty() or ids.has(layer_id):
				return false
			ids[layer_id] = true
			var stream = layer.get("stream", null)
			if stream != null and not stream is AudioStream:
				return false
			for field in ["gain_db", "intensity_from", "intensity_to"]:
				var value = layer.get(field, 0.0)
				if not (value is float or value is int) or not is_finite(float(value)):
					return false
			var low: float = layer.get("intensity_from", 0.0)
			var high: float = layer.get("intensity_to", 0.0)
			if low < 0.0 or high > 1.0 or high < low:
				return false
	_clear_players()
	_cues = cues.duplicate(true)
	_beat = 0.0
	_bpm = bpm
	_meter = beats_per_bar
	_intensity = 1.0
	_weights.clear()
	_origins.clear()
	_ages.clear()
	_pending.clear()
	_target = ""
	_fade_time = 0.0
	_fade_length = 0.0
	for cue_id in _cues:
		var group: Dictionary = {}
		for layer in _cues[cue_id]["layers"]:
			var player := AudioStreamPlayer.new()
			player.stream = layer.get("stream", null)
			player.volume_linear = 0.0
			add_child(player)
			group[layer["id"]] = player
		_players[cue_id] = group
	return true

## Queue a cue (empty ID means silence). quantum_beats=0 starts immediately;
## 1 selects the next beat, beats_per_bar selects the next bar. Latest request wins.
## Fade duration is in beats. Requests exactly on a grid line start immediately.
func request_cue(cue_id: String, quantum_beats: float = 4.0, fade_beats: float = 1.0) -> bool:
	if (not cue_id.is_empty() and not _cues.has(cue_id)) or _cues.is_empty():
		return false
	if not is_finite(quantum_beats) or not is_finite(fade_beats) or quantum_beats < 0.0 or fade_beats < 0.0:
		return false
	var boundary: float = _beat
	if quantum_beats > 0.0:
		boundary = ceil((_beat - 0.000000001) / quantum_beats) * quantum_beats
	_pending = {"cue": cue_id, "beat": maxf(boundary, _beat), "fade": fade_beats}
	if boundary <= _beat:
		_begin_transition()
	return true

## Set gameplay intensity in [0,1]; layers stay synchronized even at zero volume.
func set_intensity(value: float) -> void:
	if is_finite(value):
		_intensity = clampf(value, 0.0, 1.0)
		_apply_audio()

## Advance deterministic musical time in seconds. Splits at queued boundaries so
## a large update produces the same envelope as many small updates.
func advance(delta: float) -> void:
	if not is_finite(delta) or delta < 0.0:
		return
	var remaining: float = delta * _bpm / 60.0
	if not _pending.is_empty():
		var until: float = maxf(0.0, float(_pending["beat"]) - _beat)
		if until <= remaining:
			_step(until)
			remaining -= until
			_begin_transition()
	_step(remaining)
	_apply_audio()

## Current beat, cue weights and per-layer linear amplitudes (suitable for telemetry).
func get_mix() -> Dictionary:
	var gains: Dictionary = {}
	for cue_id in _cues:
		var group: Dictionary = {}
		for layer in _cues[cue_id]["layers"]:
			group[layer["id"]] = _layer_gain(cue_id, layer)
		gains[cue_id] = group
	return {"beat": _beat, "target": _target, "weights": _weights.duplicate(), "gains": gains}

## Versioned, value-only snapshot; configure the same score before restoring.
## Audio seeks to each cue's musical age; exact sample seeking depends on stream codec.
func save_state() -> Dictionary:
	return {"version": 1, "bpm": _bpm, "meter": _meter, "beat": _beat,
		"intensity": _intensity, "target": _target, "pending": _pending.duplicate(true),
		"weights": _weights.duplicate(), "origins": _origins.duplicate(),
		"ages": _ages.duplicate(), "fade_time": _fade_time, "fade_length": _fade_length}

## Reject malformed or incompatible snapshots without changing the running mix.
func load_state(state: Dictionary) -> bool:
	if state.get("version") != 1 or state.get("bpm") != _bpm or state.get("meter") != _meter:
		return false
	for field in ["beat", "intensity", "fade_time", "fade_length"]:
		var value = state.get(field)
		if not (value is float or value is int) or not is_finite(float(value)) or value < 0.0:
			return false
	if state["intensity"] > 1.0 or state["fade_time"] > state["fade_length"]:
		return false
	var target = state.get("target")
	if not target is String or (target != "" and not _cues.has(target)):
		return false
	for field in ["weights", "origins", "ages"]:
		var values = state.get(field)
		if not values is Dictionary:
			return false
		for cue_id in values:
			var value = values[cue_id]
			if not _cues.has(cue_id) or not (value is float or value is int):
				return false
			if not is_finite(float(value)) or value < 0.0 or (field != "ages" and value > 1.0):
				return false
	var pending = state.get("pending")
	if not pending is Dictionary:
		return false
	if not pending.is_empty():
		var pending_id = pending.get("cue")
		if not pending_id is String or (pending_id != "" and not _cues.has(pending_id)):
			return false
		for field in ["beat", "fade"]:
			var value = pending.get(field)
			if not (value is float or value is int) or not is_finite(float(value)) or value < 0.0:
				return false
		if pending["beat"] < state["beat"]:
			return false
	_beat = state["beat"]
	_intensity = state["intensity"]
	_target = target
	_pending = pending.duplicate(true)
	_weights = state["weights"].duplicate()
	_origins = state["origins"].duplicate()
	_ages = state["ages"].duplicate()
	_fade_time = state["fade_time"]
	_fade_length = state["fade_length"]
	for group in _players.values():
		for player in group.values():
			player.stop()
	_apply_audio()
	return true

func _process(delta: float) -> void:
	if automatic:
		advance(delta)

func _begin_transition() -> void:
	_target = _pending["cue"]
	_fade_length = _pending["fade"]
	_fade_time = 0.0
	_origins = _weights.duplicate()
	if _target != "" and not _weights.has(_target):
		_weights[_target] = 0.0
		_ages[_target] = 0.0
	_pending.clear()
	cue_started.emit(_target)
	_step(0.0)
	_apply_audio()

func _step(beats: float) -> void:
	_beat += beats
	for cue_id in _ages:
		_ages[cue_id] += beats
	var was_fading: bool = _fade_time < _fade_length
	_fade_time = minf(_fade_time + beats, _fade_length)
	var fraction: float = 1.0 if _fade_length == 0.0 else _fade_time / _fade_length
	for cue_id in _weights.keys():
		var destination: float = 1.0 if cue_id == _target else 0.0
		_weights[cue_id] = lerpf(float(_origins.get(cue_id, 0.0)), destination, fraction)
		if fraction >= 1.0 and destination == 0.0:
			_weights.erase(cue_id)
			_ages.erase(cue_id)
	if was_fading and fraction >= 1.0:
		transition_finished.emit(_target)

func _layer_gain(cue_id: String, layer: Dictionary) -> float:
	var low: float = layer.get("intensity_from", 0.0)
	var high: float = layer.get("intensity_to", 0.0)
	var intensity_gain: float = 1.0 if high == low else clampf((_intensity - low) / (high - low), 0.0, 1.0)
	return float(_weights.get(cue_id, 0.0)) * db_to_linear(float(layer.get("gain_db", 0.0))) * intensity_gain

func _apply_audio() -> void:
	for cue_id in _players:
		for layer in _cues[cue_id]["layers"]:
			var player: AudioStreamPlayer = _players[cue_id][layer["id"]]
			player.volume_linear = _layer_gain(cue_id, layer)
			if not _weights.has(cue_id):
				player.stop()
			elif player.stream != null and not player.playing and is_inside_tree():
				var seconds: float = float(_ages.get(cue_id, 0.0)) * 60.0 / _bpm
				var duration: float = player.stream.get_length()
				player.play(fmod(seconds, duration) if duration > 0.0 else 0.0)

func _clear_players() -> void:
	for group in _players.values():
		for player in group.values():
			player.free()
	_players.clear()
