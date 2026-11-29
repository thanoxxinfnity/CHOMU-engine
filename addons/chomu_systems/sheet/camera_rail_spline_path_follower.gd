extends RefCounted
class_name ChomuCameraRailSplinePathFollower
## Render-independent, distance-driven cinematic rail in local coordinates.
## Uses Godot's native Curve3D baked cache (packed vectors); no per-frame cache rebuild,
## scene nodes, rendering, randomness, or platform-specific SIMD assumptions.
## Apply get_transform() to a Camera3D transform, or compose with a rail world transform.

## Emitted after configure, reset, seek, or a moving advance.
signal pose_changed(pose: Transform3D)
## Emitted once when ONCE playback reaches its destination; playback then stops.
signal finished()

## LOOP wraps discontinuously unless the author closes the curve. PING_PONG reflects.
enum PlaybackMode { ONCE, LOOP, PING_PONG }
const EPSILON: float = 0.000001

var _curve: Curve3D
var _config: Dictionary = {}
var _length: float = 0.0
var _distance: float = 0.0
var _speed: float = 1.0
var _mode: int = PlaybackMode.ONCE
var _up: Vector3 = Vector3.UP
var _look_ahead: float = 0.05
var _direction: int = 1
var _playing: bool = false
var _completed: bool = false

## Atomically configure a rail. Required: points: PackedVector3Array (2+ local positions).
## Optional in_handles/out_handles: equally sized PackedVector3Arrays of relative Bezier
## handles (default zero); speed: units/second >= 0 (1); mode: PlaybackMode (ONCE);
## bake_interval: positive distance (0.1); up: nonzero Vector3 (UP);
## look_ahead: positive tangent sampling distance (0.05). Values must be finite.
## Input arrays are copied. Resets to distance zero, forward, paused on success.
func configure(data: Dictionary) -> bool:
	var built: Dictionary = _build_rail(data)
	if built.is_empty():
		return false
	_apply_rail(built)
	pose_changed.emit(get_transform())
	return true

## Start/resume playback. Returns false until a valid rail is configured.
func play() -> bool:
	if _curve == null:
		return false
	_playing = true
	_completed = false
	return true

## Pause without losing distance or travel direction.
func pause() -> void:
	_playing = false

## Reset at a clamped distance and select forward/reverse travel; leaves playback paused.
func reset(distance: float = 0.0, forward: bool = true) -> void:
	if not is_finite(distance):
		return
	_distance = clampf(distance, 0.0, _length)
	_direction = 1 if forward else -1
	_playing = false
	_completed = false
	pose_changed.emit(get_transform())

## Seek to a clamped distance, preserving playback and travel direction.
func seek(distance: float) -> void:
	if not is_finite(distance):
		return
	_distance = clampf(distance, 0.0, _length)
	_completed = false
	pose_changed.emit(get_transform())

## Advance explicitly in seconds; negative/nonfinite deltas are ignored. Uses distance
## arithmetic, including arbitrarily many wraps/reflections in one tick, without loops.
## Deterministic for the same inputs; frame partition differences are float tolerance only.
func advance(delta: float) -> Transform3D:
	if not _playing or delta <= 0.0 or not is_finite(delta) or _speed == 0.0:
		return get_transform()
	var travel: float = _speed * delta
	if not is_finite(travel):
		return get_transform()
	var reached_end: bool = false
	match _mode:
		PlaybackMode.ONCE:
			_distance = clampf(_distance + travel * _direction, 0.0, _length)
			reached_end = _distance >= _length if _direction > 0 else _distance <= 0.0
			if reached_end:
				_playing = false
				_completed = true
		PlaybackMode.LOOP:
			_distance = fposmod(_distance + travel * _direction, _length)
		PlaybackMode.PING_PONG:
			var phase: float = _distance if _direction > 0 else 2.0 * _length - _distance
			phase = fposmod(phase + travel, 2.0 * _length)
			_distance = phase if phase <= _length else 2.0 * _length - phase
			_direction = 1 if phase < _length else -1
	var pose: Transform3D = get_transform()
	pose_changed.emit(pose)
	if reached_end:
		finished.emit()
	return pose

## Sample without mutating playback. Camera -Z faces increasing rail distance,
## independent of playback direction, with roll constrained by the configured up vector.
## Vertical tangents choose a stable alternate up axis. Unconfigured returns identity.
func sample(distance: float) -> Transform3D:
	if _curve == null:
		return Transform3D.IDENTITY
	var offset: float = clampf(distance, 0.0, _length) if is_finite(distance) else _distance
	var position: Vector3 = _curve.sample_baked(offset, true)
	var before: float = maxf(0.0, offset - _look_ahead)
	var after: float = minf(_length, offset + _look_ahead)
	var tangent: Vector3 = _curve.sample_baked(after, true) - _curve.sample_baked(before, true)
	# Degenerate cusps have no unique tangent; use the enclosing baked segment.
	if tangent.length_squared() < EPSILON * EPSILON:
		tangent = _curve.sample_baked(minf(_length, offset + _config["bake_interval"]), false) - position
	if tangent.length_squared() < EPSILON * EPSILON:
		tangent = position - _curve.sample_baked(maxf(0.0, offset - _config["bake_interval"]), false)
	if tangent.length_squared() < EPSILON * EPSILON:
		tangent = Vector3.FORWARD
	tangent = tangent.normalized()
	var reference_up: Vector3 = _up
	if absf(tangent.dot(reference_up)) > 0.999:
		reference_up = Vector3.RIGHT if absf(tangent.x) < 0.9 else Vector3.FORWARD
	return Transform3D(Basis.looking_at(tangent, reference_up), position)

## Current local camera pose; safe before configuration.
func get_transform() -> Transform3D:
	return sample(_distance)

## Cached arc length in local units (approximation controlled by bake_interval).
func get_length() -> float:
	return _length

## Current distance in local units.
func get_distance() -> float:
	return _distance

## Current travel direction, +1 or -1; does not change the camera facing convention.
func get_direction() -> int:
	return _direction

## Whether explicit advance calls currently move the camera.
func is_playing() -> bool:
	return _playing

## Complete versioned snapshot, including copied rail data and all playback state.
## Native Dictionary/Vector3/packed-array data; suitable for Godot Variant persistence.
func save_state() -> Dictionary:
	return {"version": 1, "config": _config.duplicate(true), "distance": _distance,
		"direction": _direction, "playing": _playing, "completed": _completed}

## Restore a snapshot atomically, validating configuration and runtime data.
## Unconfigured snapshots are supported. Returns false without changing state on error.
func load_state(state: Dictionary) -> bool:
	if state.get("version") != 1 or not state.get("config") is Dictionary:
		return false
	if not _finite_number(state.get("distance")) or not state.get("direction") is int:
		return false
	if not state.get("playing") is bool or not state.get("completed") is bool:
		return false
	var offset: float = state["distance"]
	var direction: int = state["direction"]
	var playing: bool = state["playing"]
	var completed: bool = state["completed"]
	if offset < 0.0 or (direction != 1 and direction != -1):
		return false
	var data: Dictionary = state["config"]
	if data.is_empty():
		if offset != 0.0 or playing or completed:
			return false
		_curve = null
		_config = {}
		_length = 0.0
	else:
		var built: Dictionary = _build_rail(data)
		if built.is_empty() or offset > float(built["length"]):
			return false
		if completed and (playing or data.get("mode", PlaybackMode.ONCE) != PlaybackMode.ONCE or (offset != 0.0 and offset != float(built["length"]))):
			return false
		_apply_rail(built)
	_distance = offset
	_direction = direction
	_playing = playing
	_completed = completed
	pose_changed.emit(get_transform())
	return true

func _apply_rail(built: Dictionary) -> void:
	_curve = built["curve"]
	_config = built["config"]
	_length = built["length"]
	_speed = _config["speed"]
	_mode = _config["mode"]
	_up = _config["up"]
	_look_ahead = _config["look_ahead"]
	_distance = 0.0
	_direction = 1
	_playing = false
	_completed = false

static func _finite_number(value: Variant) -> bool:
	return (value is float or value is int) and is_finite(float(value))

func _build_rail(data: Dictionary) -> Dictionary:
	if not data.get("points") is PackedVector3Array:
		return {}
	var points: PackedVector3Array = data["points"].duplicate()
	if points.size() < 2:
		return {}
	var zero_handles: PackedVector3Array = PackedVector3Array()
	zero_handles.resize(points.size())
	var incoming: Variant = data.get("in_handles", zero_handles)
	var outgoing: Variant = data.get("out_handles", zero_handles)
	if not incoming is PackedVector3Array or not outgoing is PackedVector3Array:
		return {}
	if incoming.size() != points.size() or outgoing.size() != points.size():
		return {}
	for key: String in ["speed", "bake_interval", "look_ahead"]:
		if data.has(key) and not _finite_number(data[key]):
			return {}
	var speed: float = data.get("speed", 1.0)
	var interval: float = data.get("bake_interval", 0.1)
	var ahead: float = data.get("look_ahead", 0.05)
	var mode_value: Variant = data.get("mode", PlaybackMode.ONCE)
	var up_value: Variant = data.get("up", Vector3.UP)
	if speed < 0.0 or interval <= 0.0 or ahead <= 0.0:
		return {}
	if not mode_value is int or mode_value < PlaybackMode.ONCE or mode_value > PlaybackMode.PING_PONG:
		return {}
	if not up_value is Vector3 or not up_value.is_finite() or up_value.length_squared() < EPSILON * EPSILON:
		return {}
	var curve: Curve3D = Curve3D.new()
	# Orientation is sampled here; avoid extra cached frames and degenerate frame baking.
	curve.up_vector_enabled = false
	curve.bake_interval = interval
	for index: int in points.size():
		if not points[index].is_finite() or not incoming[index].is_finite() or not outgoing[index].is_finite():
			return {}
		curve.add_point(points[index], incoming[index], outgoing[index])
	var rail_length: float = curve.get_baked_length()
	if not is_finite(rail_length) or rail_length <= EPSILON:
		return {}
	var normalized: Dictionary = {"points": points, "in_handles": incoming.duplicate(),
		"out_handles": outgoing.duplicate(), "speed": speed, "mode": mode_value,
		"bake_interval": interval, "look_ahead": ahead, "up": up_value.normalized()}
	return {"curve": curve, "config": normalized, "length": rail_length}
