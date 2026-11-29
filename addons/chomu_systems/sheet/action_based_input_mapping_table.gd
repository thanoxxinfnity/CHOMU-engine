extends RefCounted
class_name ChomuActionBasedInputMappingTable
## Event-driven action table. Feed events from _input(), call begin_frame() once
## before each input frame, and release_all() on focus loss. No global InputMap
## changes or device polling. Multiple bindings/devices combine by maximum strength.
## Binding layout: {kind: "key", code: KEY_SPACE, physical: false,
## shift: false, ctrl: false, alt: false, meta: false, device: -1},
## {kind: "mouse_button"/"joy_button", button: int, device: -1}, or
## {kind: "joy_axis", axis: int, direction: -1/1, device: -1}.
## device -1 accepts all devices; key presses require exact modifiers.

signal action_changed(action: StringName, strength: float)
signal action_pressed(action: StringName)
signal action_released(action: StringName)

var _actions: Dictionary = {}

## Add an action atomically. Duplicate names and invalid bindings are rejected.
## Axes use continuous deadzone rescaling: (magnitude - deadzone)/(1 - deadzone).
func define_action(action: StringName, bindings: Array = [], deadzone: float = 0.2) -> bool:
	if action == &"" or _actions.has(action) or not is_finite(deadzone) or deadzone < 0.0 or deadzone >= 1.0:
		return false
	var normalized: Array = []
	for entry in bindings:
		if not entry is Dictionary:
			return false
		var binding: Dictionary = _normalize_binding(entry)
		if binding.is_empty():
			return false
		binding["values"] = {}
		normalized.append(binding)
	_actions[action] = {"deadzone": deadzone, "bindings": normalized, "strength": 0.0, "pressed": false, "released": false}
	return true

## Append a binding. Its index is its position in get_bindings().
func bind(action: StringName, descriptor: Dictionary) -> bool:
	if not _actions.has(action):
		return false
	var binding: Dictionary = _normalize_binding(descriptor)
	if binding.is_empty():
		return false
	binding["values"] = {}
	_actions[action]["bindings"].append(binding)
	return true

## Remove a binding and immediately recompute the action (including release edges).
func unbind(action: StringName, binding_index: int) -> bool:
	if not _actions.has(action):
		return false
	var bindings: Array = _actions[action]["bindings"]
	if binding_index < 0 or binding_index >= bindings.size():
		return false
	bindings.remove_at(binding_index)
	_recompute(action)
	return true

## Return a detached, data-only binding list without transient source values.
func get_bindings(action: StringName) -> Array:
	var result: Array = []
	if _actions.has(action):
		for binding in _actions[action]["bindings"]:
			var descriptor: Dictionary = binding.duplicate(true)
			descriptor.erase("values")
			result.append(descriptor)
	return result

## Clear latched edges; held strengths persist. A press and release in one frame
## set both flags, so short taps are never lost.
func begin_frame() -> void:
	for state in _actions.values():
		state["pressed"] = false
		state["released"] = false

## Consume one real or synthetic input event. Returns whether a binding matched.
## Key echo is ignored. Independent device values prevent one controller's
## release from cancelling another controller's held button.
## Mouse wheel presses are pulses: both frame edges latch, with no held strength.
func process_event(event: InputEvent) -> bool:
	if event == null or (event is InputEventKey and event.echo):
		return false
	var matched: bool = false
	for action in _actions.keys():
		var touched: bool = false
		for binding in _actions[action]["bindings"]:
			if binding["device"] != -1 and binding["device"] != event.device:
				continue
			var value: float = _event_value(binding, event)
			if value < 0.0:
				continue
			touched = true
			var sources: Dictionary = binding["values"]
			var source: String = str(event.device)
			if value == 0.0:
				sources.erase(source)
			else:
				sources[source] = value
		if touched:
			matched = true
			_recompute(action)
	if event is InputEventMouseButton and event.pressed and event.button_index >= MOUSE_BUTTON_WHEEL_UP and event.button_index <= MOUSE_BUTTON_WHEEL_RIGHT:
		var release_event: InputEventMouseButton = event.duplicate()
		release_event.pressed = false
		process_event(release_event)
	return matched

## Current normalized strength, or zero for an unknown action.
func get_strength(action: StringName) -> float:
	return float(_actions[action]["strength"]) if _actions.has(action) else 0.0

## Whether any bound source exceeds the action deadzone.
func is_pressed(action: StringName) -> bool:
	return get_strength(action) > 0.0

## Whether an up-to-down transition occurred since begin_frame().
func is_just_pressed(action: StringName) -> bool:
	return bool(_actions[action]["pressed"]) if _actions.has(action) else false

## Whether a down-to-up transition occurred since begin_frame().
func is_just_released(action: StringName) -> bool:
	return bool(_actions[action]["released"]) if _actions.has(action) else false

## Clear held inputs on focus loss, or for a disconnected device only.
func release_all(device: int = -1) -> void:
	for action in _actions.keys():
		for binding in _actions[action]["bindings"]:
			if device == -1:
				binding["values"].clear()
			else:
				binding["values"].erase(str(device))
		_recompute(action)

## Detached, versioned snapshot including bindings, held sources and frame edges.
## Contains only Dictionary/Array/scalar data and supports JSON round trips.
func save_state() -> Dictionary:
	return {"version": 1, "actions": _actions.duplicate(true)}

## Atomically validate/restore a snapshot. Failure leaves this table untouched.
## Restoration emits no input signals.
func load_state(snapshot: Dictionary) -> bool:
	if snapshot.get("version") != 1 or not snapshot.get("actions") is Dictionary:
		return false
	var restored: Dictionary = {}
	for action in snapshot["actions"]:
		if not (action is String or action is StringName) or str(action).is_empty():
			return false
		var state = snapshot["actions"][action]
		if not state is Dictionary or not state.get("bindings") is Array:
			return false
		var deadzone = state.get("deadzone")
		if not _is_number(deadzone) or not is_finite(float(deadzone)) or deadzone < 0.0 or deadzone >= 1.0:
			return false
		if not state.get("pressed") is bool or not state.get("released") is bool:
			return false
		var bindings: Array = []
		for entry in state["bindings"]:
			if not entry is Dictionary:
				return false
			var binding: Dictionary = _normalize_binding(entry)
			if binding.is_empty() or not entry.get("values") is Dictionary:
				return false
			var sources: Dictionary = {}
			for source in entry["values"]:
				var value = entry["values"][source]
				if not source is String or not source.is_valid_int() or str(int(source)) != source:
					return false
				if binding["device"] != -1 and int(source) != binding["device"]:
					return false
				if not _is_number(value) or not is_finite(float(value)) or value <= 0.0 or value > 1.0:
					return false
				if binding["kind"] != "joy_axis" and value != 1.0:
					return false
				sources[source] = float(value)
			binding["values"] = sources
			bindings.append(binding)
		var rebuilt: Dictionary = {"deadzone": float(deadzone), "bindings": bindings, "pressed": state["pressed"], "released": state["released"]}
		rebuilt["strength"] = _strength(rebuilt)
		restored[StringName(action)] = rebuilt
	_actions = restored
	return true

func _is_number(value: Variant) -> bool:
	return value is int or value is float

func _integer(value: Variant) -> bool:
	return _is_number(value) and is_finite(float(value)) and float(value) == floor(float(value))

func _normalize_binding(entry: Dictionary) -> Dictionary:
	var kind = entry.get("kind", "")
	var device = entry.get("device", -1)
	if not _integer(device) or device < -1 or device > 2147483647:
		return {}
	var result: Dictionary = {"kind": kind, "device": int(device)}
	match kind:
		"key":
			var code = entry.get("code", 0)
			if not _integer(code) or code <= 0 or code > 0xFFFFFFFF:
				return {}
			result["code"] = int(code)
			for flag in ["physical", "shift", "ctrl", "alt", "meta"]:
				if not entry.get(flag, false) is bool:
					return {}
				result[flag] = entry.get(flag, false)
		"mouse_button", "joy_button", "joy_axis":
			var field: String = "axis" if kind == "joy_axis" else "button"
			var index = entry.get(field, -1)
			var upper: int = JOY_AXIS_MAX if kind == "joy_axis" else JOY_BUTTON_MAX
			if kind == "mouse_button":
				upper = MOUSE_BUTTON_XBUTTON2 + 1
			if not _integer(index) or index < (1 if kind == "mouse_button" else 0) or index >= upper:
				return {}
			result[field] = int(index)
			if kind == "joy_axis":
				var direction = entry.get("direction", 1)
				if not _integer(direction) or (direction != -1 and direction != 1):
					return {}
				result["direction"] = int(direction)
		_:
			return {}
	return result

func _event_value(binding: Dictionary, event: InputEvent) -> float:
	match binding["kind"]:
		"key":
			if event is InputEventKey:
				var code: int = event.physical_keycode if binding["physical"] else event.keycode
				if code == binding["code"]:
					if not event.pressed:
						return 0.0
					if event.shift_pressed == binding["shift"] and event.ctrl_pressed == binding["ctrl"] and event.alt_pressed == binding["alt"] and event.meta_pressed == binding["meta"]:
						return 1.0
		"mouse_button":
			if event is InputEventMouseButton and event.button_index == binding["button"]:
				return 1.0 if event.pressed else 0.0
		"joy_button":
			if event is InputEventJoypadButton and event.button_index == binding["button"]:
				return 1.0 if event.pressed else 0.0
		"joy_axis":
			if event is InputEventJoypadMotion and event.axis == binding["axis"] and is_finite(event.axis_value):
				return clampf(event.axis_value * binding["direction"], 0.0, 1.0)
	return -1.0

func _strength(state: Dictionary) -> float:
	var magnitude: float = 0.0
	for binding in state["bindings"]:
		for value in binding["values"].values():
			magnitude = maxf(magnitude, value)
	return maxf(0.0, (magnitude - state["deadzone"]) / (1.0 - state["deadzone"]))

func _recompute(action: StringName) -> void:
	var state: Dictionary = _actions[action]
	var previous: float = state["strength"]
	var current: float = _strength(state)
	state["strength"] = current
	if previous == current:
		return
	var pressed_edge: bool = previous == 0.0 and current > 0.0
	var released_edge: bool = previous > 0.0 and current == 0.0
	state["pressed"] = state["pressed"] or pressed_edge
	state["released"] = state["released"] or released_edge
	action_changed.emit(action, current)
	if pressed_edge:
		action_pressed.emit(action)
	if released_edge:
		action_released.emit(action)
