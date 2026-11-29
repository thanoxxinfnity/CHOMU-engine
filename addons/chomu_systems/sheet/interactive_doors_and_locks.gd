extends RefCounted
class_name ChomuInteractiveDoorsAndLocks
## Deterministic, rendering-independent door controller. One instance per door.
## Call advance(delta) from physics ticks, or use EXTERNAL and report actual
## animation/physics openness. Connect motion_changed to a hinge/slider adapter
## and state_changed/access_denied to AI and audio. No scene objects are retained.

signal state_changed(previous: int, current: int)
signal motion_changed(openness: float, target: float)
signal access_denied(required_key: String)

## CLOSED/LOCKED have openness 0; OPEN has openness 1. Moving doors can reverse.
enum State { CLOSED, OPENING, OPEN, CLOSING, LOCKED }
enum Driver { TIMED, EXTERNAL }

var _state: int = State.CLOSED
var _openness: float = 0.0
var _open_seconds: float = 1.0
var _close_seconds: float = 1.0
var _required_key: String = ""
var _driver: int = Driver.TIMED

## Configure a fresh door atomically. Omitted settings use these defaults:
## open_seconds/close_seconds: 1.0 (full travel), required_key: "",
## driver: Driver.TIMED, initially_locked: false. Returns false for invalid data.
## Reset/load are silent; query the snapshot to synchronize attached adapters.
func configure(settings: Dictionary) -> bool:
	var snapshot: Dictionary = {
		"version": 1,
		"state": State.LOCKED if settings.get("initially_locked", false) == true else State.CLOSED,
		"openness": 0.0,
		"open_seconds": settings.get("open_seconds", 1.0),
		"close_seconds": settings.get("close_seconds", 1.0),
		"required_key": settings.get("required_key", ""),
		"driver": settings.get("driver", Driver.TIMED),
	}
	if typeof(settings.get("initially_locked", false)) != TYPE_BOOL:
		return false
	return load_state(snapshot)

## Request opening. A locked door requires its configured nonempty key in keys;
## successful access unlocks it and starts opening. Keys are never consumed.
## An empty required_key means unlock() is required for a locked door.
func request_open(keys: Array = []) -> bool:
	if _state == State.LOCKED:
		if not unlock(keys):
			return false
	if _state == State.OPEN or _state == State.OPENING:
		return true
	_change_state(State.OPENING)
	motion_changed.emit(_openness, 1.0)
	return true

## Close or reverse an opening door. Locked/closed doors are already closed.
func request_close() -> bool:
	if _state == State.LOCKED or _state == State.CLOSED or _state == State.CLOSING:
		return true
	_change_state(State.CLOSING)
	motion_changed.emit(_openness, 0.0)
	return true

## Lock only a fully closed door; never teleports a moving/open door.
func lock() -> bool:
	if _state == State.LOCKED:
		return true
	if _state != State.CLOSED:
		return false
	_change_state(State.LOCKED)
	return true

## Unlock using inventory item IDs, or authorized=true for a switch/script.
func unlock(keys: Array = [], authorized: bool = false) -> bool:
	if _state != State.LOCKED:
		return true
	if not authorized and (_required_key.is_empty() or not keys.has(_required_key)):
		access_denied.emit(_required_key)
		return false
	_change_state(State.CLOSED)
	return true

## Advance timed motion in seconds. Ignores negative/nonfinite delta and EXTERNAL.
## Speeds describe full travel; reversal preserves the current position.
func advance(delta: float) -> void:
	if _driver != Driver.TIMED or not is_finite(delta) or delta <= 0.0:
		return
	if _state == State.OPENING:
		var next_position: float = _openness + delta / _open_seconds
		_apply_progress(1.0 if next_position >= 1.0 - 1.0e-9 else next_position)
	elif _state == State.CLOSING:
		var next_position: float = _openness - delta / _close_seconds
		_apply_progress(0.0 if next_position <= 1.0e-9 else next_position)

## EXTERNAL adapters report normalized actual openness while moving. Values must
## be finite, in [0,1], and monotonic toward the requested endpoint. Reaching the
## endpoint completes the transition; a blocked hinge can simply stop reporting.
func report_openness(value: float) -> bool:
	if _driver != Driver.EXTERNAL or not is_finite(value) or value < 0.0 or value > 1.0:
		return false
	if _state == State.OPENING and value >= _openness:
		_apply_progress(value)
		return true
	if _state == State.CLOSING and value <= _openness:
		_apply_progress(value)
		return true
	return false

## Current State enum value (read-only).
func get_state() -> int:
	return _state

## Current normalized physical/visual position (read-only).
func get_openness() -> float:
	return _openness

## Desired endpoint for adapters; stable states return their current endpoint.
func get_target() -> float:
	return 1.0 if _state == State.OPENING or _state == State.OPEN else 0.0

## Detached, JSON-compatible snapshot including configuration and in-flight motion.
func save_state() -> Dictionary:
	return {"version": 1, "state": _state, "openness": _openness,
		"open_seconds": _open_seconds, "close_seconds": _close_seconds,
		"required_key": _required_key, "driver": _driver}

## Restore atomically and silently. Accepts JSON-decoded numeric enums; rejects
## unsupported versions, missing fields, nonfinite numbers and inconsistent states.
func load_state(data: Dictionary) -> bool:
	for field in ["version", "state", "openness", "open_seconds", "close_seconds", "required_key", "driver"]:
		if not data.has(field):
			return false
	if not _integer_between(data["version"], 1, 1):
		return false
	if not _integer_between(data["state"], State.CLOSED, State.LOCKED):
		return false
	if not _integer_between(data["driver"], Driver.TIMED, Driver.EXTERNAL):
		return false
	if typeof(data["required_key"]) != TYPE_STRING:
		return false
	for field in ["openness", "open_seconds", "close_seconds"]:
		if not _finite_number(data[field]):
			return false
	var position: float = float(data["openness"])
	var opening_time: float = float(data["open_seconds"])
	var closing_time: float = float(data["close_seconds"])
	var restored_state: int = int(data["state"])
	if position < 0.0 or position > 1.0 or opening_time <= 0.0 or closing_time <= 0.0:
		return false
	if (restored_state == State.CLOSED or restored_state == State.LOCKED) and position != 0.0:
		return false
	if restored_state == State.OPEN and position != 1.0:
		return false
	if restored_state == State.OPENING and position == 1.0:
		return false
	if restored_state == State.CLOSING and position == 0.0:
		return false
	_state = restored_state
	_openness = position
	_open_seconds = opening_time
	_close_seconds = closing_time
	_required_key = data["required_key"]
	_driver = int(data["driver"])
	return true

func _apply_progress(value: float) -> void:
	_openness = value
	var target: float = get_target()
	if _state == State.OPENING and _openness == 1.0:
		_change_state(State.OPEN)
	elif _state == State.CLOSING and _openness == 0.0:
		_change_state(State.CLOSED)
	motion_changed.emit(_openness, target)

func _change_state(next_state: int) -> void:
	var previous: int = _state
	_state = next_state
	state_changed.emit(previous, _state)

func _finite_number(value: Variant) -> bool:
	return (typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT) and is_finite(float(value))

func _integer_between(value: Variant, lower: int, upper: int) -> bool:
	if not _finite_number(value):
		return false
	var number: float = float(value)
	return number >= float(lower) and number <= float(upper) and number == floor(number)
