extends RefCounted
class_name ChomuThermalPID

## Partial thermal governor: callers must supply headroom; no native sensors.
## Stages shed load in order: DRS, effects, then simulation LOD.

var kp: float = 2.0
var ki: float = 1.0
var kd: float = 0.1
var target_headroom: float = 0.25

## Schmitt thresholds sit 0.25 either side of each half-integer boundary.
const HYSTERESIS: float = 0.25
const INTEGRAL_LIMIT: float = 3.0

var _integral: float = 0.0
var _last_error: float = 0.0
var _current_stage: int = 0
var _output: float = 0.0
var _has_sample: bool = false

## Headroom is 0 at throttling and 1 when cool. Invalid samples hold state.
## Updates the stage automatically, moving at most one stage per sample.
func update(headroom: float, dt: float) -> float:
	if not is_finite(headroom) or not is_finite(dt) or dt <= 0.0:
		return _output

	var error: float = target_headroom - clampf(headroom, 0.0, 1.0)
	var derivative: float = 0.0
	if _has_sample:
		derivative = (error - _last_error) / dt
	_last_error = error
	_has_sample = true

	var candidate: float = clampf(_integral + error * dt, -INTEGRAL_LIMIT, INTEGRAL_LIMIT)
	var base: float = kp * error + kd * derivative
	var candidate_output: float = base + ki * candidate
	var integral_delta: float = ki * (candidate - _integral)
	# Freeze integration when it would push further into actuator saturation.
	if (candidate_output >= 0.0 and candidate_output <= 3.0) or (candidate_output > 3.0 and integral_delta < 0.0) or (candidate_output < 0.0 and integral_delta > 0.0):
		_integral = candidate

	_output = clampf(base + ki * _integral, 0.0, 3.0)
	_advance_stage(_output)
	return _output

## Returns 0 none, 1 lower DRS, 2 reduce effects, or 3 reduce sim LOD.
## Optional output preserves the original stage(update(...)) calling pattern.
func stage(pid_output: float = -1.0) -> int:
	if is_finite(pid_output) and pid_output >= 0.0:
		var bounded: float = clampf(pid_output, 0.0, 3.0)
		# update() already applied this sample; do not advance it twice.
		if bounded != _output:
			_output = bounded
			_advance_stage(_output)
	return _current_stage

func _advance_stage(pid_output: float) -> void:
	if _current_stage < 3 and pid_output >= float(_current_stage) + 0.5 + HYSTERESIS:
		_current_stage += 1
	elif _current_stage > 0 and pid_output <= float(_current_stage) - 0.5 - HYSTERESIS:
		_current_stage -= 1

## Linear temperature fallback, clamped to 0..1. Degenerate spans use a cutoff.
static func headroom_from_temp(celsius: float, cool: float = 35.0, hot: float = 48.0) -> float:
	if hot <= cool:
		return 1.0 if celsius < hot else 0.0
	return clampf((hot - celsius) / (hot - cool), 0.0, 1.0)
