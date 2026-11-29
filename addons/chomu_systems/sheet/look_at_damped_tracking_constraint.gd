extends RefCounted
class_name ChomuLookAtDampedTrackingConstraint
## Stateful, allocation-light camera aim constraint. Call step() once per simulation tick
## and apply its world-space quaternion to the camera. Cameras look along local -Z.
## Uses shortest-arc exponential damping, independent of tick size for a fixed target
## when the speed cap is inactive. No scene, rendering, randomness, or history buffer.

const EPSILON: float = 0.000001
var _rotation: Quaternion = Quaternion.IDENTITY
var _half_life: float = 0.15
var _max_angular_speed: float = 0.0
var _up: Vector3 = Vector3.UP
var _target_offset: Vector3 = Vector3.ZERO

## Partial configuration: half_life (seconds, 0 = instant), max_angular_speed
## (radians/second, 0 = unlimited), up_direction and target_offset (world space).
## Invalid or unknown entries reject the entire change. Up is normalized.
func configure(options: Dictionary) -> bool:
	for key in options:
		match key:
			"half_life", "max_angular_speed":
				if not _valid_number(options[key]):
					return false
				if float(options[key]) < 0.0:
					return false
			"up_direction", "target_offset":
				if not options[key] is Vector3:
					return false
				var vector: Vector3 = options[key]
				if not vector.is_finite():
					return false
				if key == "up_direction" and vector.length_squared() < EPSILON:
					return false
			_:
				return false
	_half_life = float(options.get("half_life", _half_life))
	_max_angular_speed = float(options.get("max_angular_speed", _max_angular_speed))
	_up = options.get("up_direction", _up)
	_up = _up.normalized()
	_target_offset = options.get("target_offset", _target_offset)
	return true

## Returns an independent configuration Dictionary in native Godot value types.
func get_config() -> Dictionary:
	return {"half_life": _half_life, "max_angular_speed": _max_angular_speed,
		"up_direction": _up, "target_offset": _target_offset}

## Initializes or teleports the world-space orientation; rejects invalid quaternions.
func reset(rotation: Quaternion = Quaternion.IDENTITY) -> bool:
	if not _valid_rotation(rotation):
		return false
	_rotation = rotation.normalized()
	return true

## Current normalized world rotation. The caller owns camera position and scale.
func get_rotation() -> Quaternion:
	return _rotation

## Advances toward target + target_offset. Negative/nonfinite dt, invalid positions,
## zero dt, or coincident targets hold the previous orientation. A parallel up vector
## uses a deterministic alternate axis. Moving targets are sampled at each call.
func step(origin: Vector3, target: Vector3, delta: float) -> Quaternion:
	if not is_finite(delta) or delta <= 0.0 or not origin.is_finite() or not target.is_finite():
		return _rotation
	var direction: Vector3 = target + _target_offset - origin
	if not direction.is_finite() or direction.length_squared() < EPSILON:
		return _rotation
	direction = direction.normalized()
	var aim_up: Vector3 = _up
	if absf(direction.dot(aim_up)) > 0.9999:
		aim_up = Vector3.RIGHT if absf(direction.x) < 0.9 else Vector3.FORWARD
	var desired: Quaternion = Basis.looking_at(direction, aim_up).get_rotation_quaternion()
	# Explicitly choose the equivalent quaternion on the shortest hemisphere.
	if _rotation.dot(desired) < 0.0:
		desired = -desired
	var blend: float = 1.0
	if _half_life > 0.0:
		blend = 1.0 - exp(-log(2.0) * delta / _half_life)
	if _max_angular_speed > 0.0:
		var angle: float = 2.0 * acos(clampf(_rotation.dot(desired), 0.0, 1.0))
		if angle > EPSILON:
			blend = minf(blend, _max_angular_speed * delta / angle)
	_rotation = _rotation.slerp(desired, clampf(blend, 0.0, 1.0)).normalized()
	return _rotation

## Versioned snapshot containing configuration and quaternion, suitable for Godot
## Variant persistence (e.g. FileAccess.store_var). Does not retain caller containers.
func save_state() -> Dictionary:
	return {"version": 1, "config": get_config(), "rotation": _rotation}

## Restores a complete snapshot atomically. Malformed/unsupported data returns false.
func load_state(state: Dictionary) -> bool:
	if typeof(state.get("version")) != TYPE_INT or state.get("version") != 1:
		return false
	if not state.get("config") is Dictionary or not state.get("rotation") is Quaternion:
		return false
	var config: Dictionary = state["config"]
	if config.size() != 4:
		return false
	for key in ["half_life", "max_angular_speed", "up_direction", "target_offset"]:
		if not config.has(key):
			return false
	var rotation: Quaternion = state["rotation"]
	if not _valid_rotation(rotation):
		return false
	if not configure(config):
		return false
	_rotation = rotation.normalized()
	return true

static func _valid_number(value: Variant) -> bool:
	return (typeof(value) == TYPE_FLOAT or typeof(value) == TYPE_INT) and is_finite(float(value))

static func _valid_rotation(value: Quaternion) -> bool:
	return value.is_finite() and value.length_squared() > EPSILON
