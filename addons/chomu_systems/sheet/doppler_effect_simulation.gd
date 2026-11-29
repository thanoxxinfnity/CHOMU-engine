extends RefCounted
class_name ChomuDopplerEffectSimulation
## Allocation-free Doppler pitch control for one source/listener pair.
## Positions and velocities share a world frame; velocities are world units/second.
## Call advance() once per audio-control/physics tick and multiply authored pitch by
## its result. Disable AudioStreamPlayer3D's built-in Doppler tracking when using
## this controller, to avoid applying the effect twice. No PCM or Nodes are held.
## Uses scalar radial projections (no native/NEON extension required), constant RAM,
## and no rendering, audio-device, clock, or random dependencies.

const STATE_VERSION: int = 1
const RADIAL_LIMIT: float = 0.95

var _speed_of_sound: float = 343.0
var _units_per_meter: float = 1.0
var _strength: float = 1.0
var _minimum_pitch: float = 0.25
var _maximum_pitch: float = 4.0
var _smoothing_seconds: float = 0.05
var _pitch: float = 1.0

## Atomically updates any subset of settings; false leaves all state untouched.
## speed_of_sound is meters/second (>0); units_per_meter converts world units (>0).
## strength scales radial velocity (>=0, zero disables Doppler).
## minimum_pitch/maximum_pitch are positive multiplier bounds containing 1.
## smoothing_seconds is the exponential time constant (>=0; zero is immediate).
## Unknown keys are rejected to expose configuration typos.
func configure(settings: Dictionary) -> bool:
	var candidate: Dictionary = get_configuration()
	for key: Variant in settings:
		if not candidate.has(key) or not _finite_number(settings[key]):
			return false
		candidate[key] = float(settings[key])
	var sound: float = candidate["speed_of_sound"]
	var units: float = candidate["units_per_meter"]
	var strength: float = candidate["strength"]
	var lower: float = candidate["minimum_pitch"]
	var upper: float = candidate["maximum_pitch"]
	var smoothing: float = candidate["smoothing_seconds"]
	if sound <= 0.0 or units <= 0.0 or strength < 0.0 or smoothing < 0.0:
		return false
	if lower <= 0.0 or lower > 1.0 or upper < 1.0:
		return false
	if not is_finite(sound * units) or sound * units <= 0.0:
		return false
	_speed_of_sound = sound
	_units_per_meter = units
	_strength = strength
	_minimum_pitch = lower
	_maximum_pitch = upper
	_smoothing_seconds = smoothing
	_pitch = clampf(_pitch, lower, upper)
	return true

## Returns a detached, JSON-compatible dictionary of all configuration fields.
func get_configuration() -> Dictionary:
	return {
		"speed_of_sound": _speed_of_sound,
		"units_per_meter": _units_per_meter,
		"strength": _strength,
		"minimum_pitch": _minimum_pitch,
		"maximum_pitch": _maximum_pitch,
		"smoothing_seconds": _smoothing_seconds,
	}

## Pure instantaneous ratio: (c + listener_toward_source) / (c + source_away).
## Radial speeds are capped at 95% of c after strength scaling: this is a game
## pitch effect, not a supersonic/shock-wave model. Coincident or invalid inputs
## return unity because the propagation direction is undefined.
func calculate_pitch(source_position: Vector3, source_velocity: Vector3,
		listener_position: Vector3, listener_velocity: Vector3) -> float:
	if not _valid_vectors(source_position, source_velocity, listener_position, listener_velocity):
		return 1.0
	var offset: Vector3 = source_position - listener_position
	var distance: float = offset.length()
	if not is_finite(distance) or distance <= 0.000001:
		return 1.0
	var direction: Vector3 = offset / distance
	var wave_speed: float = _speed_of_sound * _units_per_meter
	var source_radial: float = source_velocity.dot(direction) / wave_speed * _strength
	var listener_radial: float = listener_velocity.dot(direction) / wave_speed * _strength
	# Avoid undefined infinity * zero for extreme, but finite, supplied velocities.
	if _strength == 0.0:
		return 1.0
	if is_nan(source_radial) or is_nan(listener_radial):
		return 1.0
	source_radial = clampf(source_radial, -RADIAL_LIMIT, RADIAL_LIMIT)
	listener_radial = clampf(listener_radial, -RADIAL_LIMIT, RADIAL_LIMIT)
	return clampf((1.0 + listener_radial) / (1.0 + source_radial), _minimum_pitch, _maximum_pitch)

## Advances the smoothed multiplier. delta_seconds must be finite and >0;
## invalid ticks/geometry preserve state. Smoothing is exponential in log pitch
## (musical intervals), so a constant target is independent of tick partitioning.
func advance(delta_seconds: float, source_position: Vector3, source_velocity: Vector3,
		listener_position: Vector3, listener_velocity: Vector3) -> float:
	if not is_finite(delta_seconds) or delta_seconds <= 0.0:
		return _pitch
	if not _valid_vectors(source_position, source_velocity, listener_position, listener_velocity):
		return _pitch
	var target: float = calculate_pitch(source_position, source_velocity, listener_position, listener_velocity)
	if _smoothing_seconds == 0.0:
		_pitch = target
	else:
		var weight: float = 1.0 - exp(-delta_seconds / _smoothing_seconds)
		_pitch = clampf(exp(lerpf(log(_pitch), log(target), weight)), _minimum_pitch, _maximum_pitch)
	return _pitch

## Current multiplier. Multiply by the source's authored pitch_scale externally.
func get_pitch() -> float:
	return _pitch

## Clears smoothing history, e.g. on teleport, voice reuse, or listener change.
## Non-finite values are rejected; finite values are clamped to configured bounds.
func reset(pitch: float = 1.0) -> void:
	if is_finite(pitch):
		_pitch = clampf(pitch, _minimum_pitch, _maximum_pitch)

## Detached state containing version, configuration, and current multiplier.
func save_state() -> Dictionary:
	return {"version": STATE_VERSION, "configuration": get_configuration(), "pitch": _pitch}

## Restores save_state() output (including JSON round trips). Invalid state is
## rejected atomically; no partial configuration or smoothing changes occur.
func load_state(state: Dictionary) -> bool:
	if not _finite_number(state.get("version")) or float(state["version"]) != float(STATE_VERSION):
		return false
	if not state.get("configuration") is Dictionary or not _finite_number(state.get("pitch")):
		return false
	var settings: Dictionary = state["configuration"]
	if settings.size() != get_configuration().size():
		return false
	var previous: Dictionary = get_configuration()
	var previous_pitch: float = _pitch
	if not configure(settings):
		return false
	var restored_pitch: float = float(state["pitch"])
	if restored_pitch < _minimum_pitch or restored_pitch > _maximum_pitch:
		configure(previous)
		_pitch = previous_pitch
		return false
	_pitch = restored_pitch
	return true

static func _finite_number(value: Variant) -> bool:
	return (value is float or value is int) and is_finite(float(value))

static func _valid_vectors(a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> bool:
	return a.is_finite() and b.is_finite() and c.is_finite() and d.is_finite()
