extends RefCounted
class_name ChomuFovDynamicZoomController
## Speed-driven FOV in degrees, independent of cameras, rendering and wall clocks.
## Call advance() once per simulation step and assign its result to Camera3D.fov.
## Constant-size scalar math/storage; no per-frame allocations or random state.
## GDScript uses engine vector operations rather than a platform-specific NEON API.

const STATE_VERSION: int = 1
const DEFAULT_CONFIG: Dictionary = {
	"base_fov": 75.0,
	"max_fov": 100.0,
	"start_speed": 5.0,
	"full_speed": 25.0,
	"speed_power": 1.0,
	"widen_half_life": 0.12,
	"recover_half_life": 0.25,
	"enabled": true,
}

var _config: Dictionary = DEFAULT_CONFIG.duplicate(true)
var _current_fov: float = 75.0
var _target_fov: float = 75.0
var _last_speed: float = 0.0

## Apply a partial configuration atomically. Unknown keys/types are rejected.
## FOV: 1..179 degrees, base <= max. Speeds: 0 <= start < full.
## speed_power > 0 bends normalized speed; 1 is linear. Half-lives are seconds
## and must be >= 0; zero snaps. Disabling recovers toward base_fov.
## Success preserves current FOV within the new bounds and recomputes the target.
func configure(patch: Dictionary) -> bool:
	var candidate: Dictionary = _validated_config(patch, _config)
	if candidate.is_empty():
		return false
	_config = candidate
	_current_fov = clampf(_current_fov, _config["base_fov"], _config["max_fov"])
	_target_fov = _fov_for_speed(_last_speed)
	return true

## Return an independent configuration snapshot; mutate through configure().
func get_config() -> Dictionary:
	return _config.duplicate(true)

## Advance using nonnegative speed in world units/second and elapsed seconds.
## Negative speed is treated as zero. Nonfinite inputs or negative delta are
## ignored atomically. Zero delta updates the target without advancing FOV.
## Exponential half-life damping is invariant to step subdivision at fixed speed.
func advance(speed: float, delta: float) -> float:
	if not is_finite(speed) or not is_finite(delta) or delta < 0.0:
		return _current_fov
	_last_speed = maxf(speed, 0.0)
	_target_fov = _fov_for_speed(_last_speed)
	if delta == 0.0:
		return _current_fov
	var half_life: float = _config["widen_half_life"] if _target_fov > _current_fov else _config["recover_half_life"]
	if half_life == 0.0:
		_current_fov = _target_fov
	else:
		var blend: float = 1.0 - exp(-log(2.0) * delta / half_life)
		_current_fov = clampf(lerpf(_current_fov, _target_fov, blend), _config["base_fov"], _config["max_fov"])
	return _current_fov

## Convenience input using total 3D velocity magnitude. Project onto the movement
## plane before calling if vertical motion should not contribute to the effect.
func advance_velocity(velocity: Vector3, delta: float) -> float:
	return advance(velocity.length(), delta)

## Snap to the target for speed, useful on spawn, teleport or camera cuts.
## Returns false without mutation for nonfinite speed.
func reset(speed: float = 0.0) -> bool:
	if not is_finite(speed):
		return false
	_last_speed = maxf(speed, 0.0)
	_target_fov = _fov_for_speed(_last_speed)
	_current_fov = _target_fov
	return true

## Current damped FOV in degrees.
func get_fov() -> float:
	return _current_fov

## Undamped FOV for the last accepted speed sample, in degrees.
func get_target_fov() -> float:
	return _target_fov

## Versioned, independent, JSON-compatible snapshot including configuration.
func save_state() -> Dictionary:
	return {
		"version": STATE_VERSION,
		"config": get_config(),
		"current_fov": _current_fov,
		"last_speed": _last_speed,
	}

## Restore atomically. Reject malformed/nonfinite/out-of-bounds state and unknown
## versions; accepts numeric JSON values. Target is derived, never trusted.
func load_state(state: Dictionary) -> bool:
	if not _is_number(state.get("version")) or float(state["version"]) != float(STATE_VERSION):
		return false
	if not state.get("config") is Dictionary:
		return false
	var saved_config: Dictionary = state["config"]
	if saved_config.size() != DEFAULT_CONFIG.size():
		return false
	var candidate: Dictionary = _validated_config(saved_config, DEFAULT_CONFIG)
	if candidate.is_empty():
		return false
	if not _is_number(state.get("current_fov")) or not _is_number(state.get("last_speed")):
		return false
	var restored_fov: float = float(state["current_fov"])
	var restored_speed: float = float(state["last_speed"])
	if restored_fov < float(candidate["base_fov"]) or restored_fov > float(candidate["max_fov"]) or restored_speed < 0.0:
		return false
	_config = candidate
	_current_fov = restored_fov
	_last_speed = restored_speed
	_target_fov = _fov_for_speed(_last_speed)
	return true

func _fov_for_speed(speed: float) -> float:
	if not _config["enabled"]:
		return float(_config["base_fov"])
	var normalized: float = clampf((speed - float(_config["start_speed"])) / (float(_config["full_speed"]) - float(_config["start_speed"])), 0.0, 1.0)
	return lerpf(_config["base_fov"], _config["max_fov"], pow(normalized, _config["speed_power"]))

func _validated_config(patch: Dictionary, base: Dictionary) -> Dictionary:
	var candidate: Dictionary = base.duplicate(true)
	for key: Variant in patch:
		if not candidate.has(key):
			return {}
		if key == "enabled":
			if not patch[key] is bool:
				return {}
			candidate[key] = patch[key]
		else:
			if not _is_number(patch[key]):
				return {}
			candidate[key] = float(patch[key])
	if candidate["base_fov"] < 1.0 or candidate["max_fov"] > 179.0 or candidate["base_fov"] > candidate["max_fov"]:
		return {}
	if candidate["start_speed"] < 0.0 or candidate["full_speed"] <= candidate["start_speed"]:
		return {}
	if candidate["speed_power"] <= 0.0 or candidate["widen_half_life"] < 0.0 or candidate["recover_half_life"] < 0.0:
		return {}
	return candidate

func _is_number(value: Variant) -> bool:
	return (value is float or value is int) and is_finite(float(value))
