extends RefCounted
class_name ChomuChordedShortcutKeyHandler
## Headless chord dispatcher. Forward InputEventKey events from _shortcut_input().
## If handle_event() returns a nonempty action, the caller can mark input handled.
## No Input singleton polling, timers, rendering, platform remapping, or RNG needed.

## Emitted synchronously once for each dispatched action, including allowed echoes.
signal triggered(action: StringName, event: InputEventKey)

const MODIFIERS: int = KEY_MASK_CTRL | KEY_MASK_SHIFT | KEY_MASK_ALT | KEY_MASK_META
const STATE_VERSION: int = 1

var _bindings: Array[Dictionary] = []
var _held: Dictionary = {}
var _enabled: bool = true

## Register or replace an action, preserving its registration order on replacement.
## spec: keycode (required positive int), modifiers (KEY_MASK_* OR mask, default 0),
## physical (use physical_keycode, default false), allow_extra_modifiers (false),
## on_release (false), allow_echo (false), enabled (true), priority (int, default 0).
## Ctrl, Shift, Alt and Meta are explicit; use Meta for macOS command shortcuts.
## Higher priority wins, then more modifiers, then exact matching, then first added.
## One binding per action; invalid data returns false without changing state.
func register_shortcut(action: StringName, spec: Dictionary) -> bool:
	var binding: Dictionary = _normalize(action, spec)
	if binding.is_empty():
		return false
	for index in _bindings.size():
		if _bindings[index]["action"] == action:
			_bindings[index] = binding
			reset_pressed_keys()
			return true
	_bindings.append(binding)
	reset_pressed_keys()
	return true

## Remove an action. Configuration edits discard in-flight presses for safety.
func unregister_shortcut(action: StringName) -> bool:
	for index in _bindings.size():
		if _bindings[index]["action"] == action:
			_bindings.remove_at(index)
			reset_pressed_keys()
			return true
	return false

## Enable/disable dispatch, clearing held keys on either transition.
func set_enabled(value: bool) -> void:
	if value != _enabled:
		_enabled = value
		reset_pressed_keys()

## Return the global dispatch switch.
func is_enabled() -> bool:
	return _enabled

## Clear transient presses on focus loss or when the caller changes input context.
func reset_pressed_keys() -> void:
	_held.clear()

## Dispatch at most one action per event; return &"" for unhandled input.
## Release bindings must first win a non-echo press. They remember that chord even
## if modifiers are released first. Duplicate/orphan releases never fire.
## Echoes and duplicate presses require allow_echo, and never arm release actions.
func handle_event(event: InputEvent) -> StringName:
	if not _enabled or not event is InputEventKey:
		return &""
	var key_event: InputEventKey = event as InputEventKey
	var token_code: int = key_event.physical_keycode
	if token_code == 0:
		token_code = key_event.keycode
	if token_code == 0:
		return &""
	var token: int = ((key_event.device & 0xFFFFFFFF) << 32) | token_code
	if not key_event.pressed:
		var armed: StringName = _held.get(token, &"")
		_held.erase(token)
		if armed != &"":
			triggered.emit(armed, key_event)
		return armed
	var repeated: bool = key_event.echo or _held.has(token)
	if not repeated:
		_held[token] = &""
	var best_index: int = -1
	var event_modifiers: int = int(key_event.get_modifiers_mask()) & MODIFIERS
	for index in _bindings.size():
		var binding: Dictionary = _bindings[index]
		if not binding["enabled"]:
			continue
		if repeated and (not binding["allow_echo"] or binding["on_release"]):
			continue
		var code: int = key_event.physical_keycode if binding["physical"] else key_event.keycode
		if code != binding["keycode"]:
			continue
		var required: int = binding["modifiers"]
		if (event_modifiers & required) != required:
			continue
		if not binding["allow_extra_modifiers"] and event_modifiers != required:
			continue
		if best_index == -1 or _outranks(binding, _bindings[best_index]):
			best_index = index
	if best_index == -1:
		return &""
	var winner: Dictionary = _bindings[best_index]
	var action: StringName = winner["action"]
	if winner["on_release"]:
		_held[token] = action
		return &""
	triggered.emit(action, key_event)
	return action

## Return independent, normalized binding records in deterministic dispatch order.
func get_shortcuts() -> Array[Dictionary]:
	return _bindings.duplicate(true)

## Persist configuration as a JSON-compatible Dictionary. Transient held keys are
## deliberately excluded: restored handlers always start with all keys released.
func save_state() -> Dictionary:
	var records: Array = []
	for binding in _bindings:
		var record: Dictionary = binding.duplicate(true)
		record["action"] = str(record["action"])
		records.append(record)
	return {"version": STATE_VERSION, "enabled": _enabled, "shortcuts": records}

## Atomically restore validated state. Accept integer-valued JSON numeric fields;
## reject malformed/duplicate actions without modifying configuration or presses.
func load_state(state: Dictionary) -> bool:
	if not _is_integer(state.get("version")) or int(state["version"]) != STATE_VERSION:
		return false
	if typeof(state.get("enabled")) != TYPE_BOOL or not state.get("shortcuts") is Array:
		return false
	var restored: Array[Dictionary] = []
	var actions: Dictionary = {}
	for entry in state["shortcuts"]:
		if not entry is Dictionary:
			return false
		var action_value = entry.get("action")
		if typeof(action_value) != TYPE_STRING and typeof(action_value) != TYPE_STRING_NAME:
			return false
		var action: StringName = StringName(action_value)
		if actions.has(action):
			return false
		var binding: Dictionary = _normalize(action, entry)
		if binding.is_empty():
			return false
		actions[action] = true
		restored.append(binding)
	_bindings = restored
	_enabled = state["enabled"]
	reset_pressed_keys()
	return true

func _normalize(action: StringName, spec: Dictionary) -> Dictionary:
	if action == &"" or not _is_integer(spec.get("keycode")):
		return {}
	var key_value: int = int(spec["keycode"])
	if key_value <= 0 or key_value > 0x7FFFFF:
		return {}
	var result: Dictionary = {"action": action, "keycode": key_value}
	for field in ["modifiers", "priority"]:
		var numeric = spec.get(field, 0)
		if not _is_integer(numeric):
			return {}
		result[field] = int(numeric)
	if (int(result["modifiers"]) & ~MODIFIERS) != 0:
		return {}
	for field in ["physical", "allow_extra_modifiers", "on_release", "allow_echo", "enabled"]:
		var flag = spec.get(field, field == "enabled")
		if typeof(flag) != TYPE_BOOL:
			return {}
		result[field] = flag
	return result

func _is_integer(value: Variant) -> bool:
	if typeof(value) == TYPE_INT:
		return true
	if typeof(value) != TYPE_FLOAT:
		return false
	var number: float = value
	return is_finite(number) and absf(number) <= 9007199254740991.0 and floor(number) == number

func _outranks(candidate: Dictionary, current: Dictionary) -> bool:
	if candidate["priority"] != current["priority"]:
		return candidate["priority"] > current["priority"]
	var candidate_count: int = _modifier_count(candidate["modifiers"])
	var current_count: int = _modifier_count(current["modifiers"])
	if candidate_count != current_count:
		return candidate_count > current_count
	return not candidate["allow_extra_modifiers"] and current["allow_extra_modifiers"]

func _modifier_count(mask: int) -> int:
	var count: int = 0
	for flag in [KEY_MASK_CTRL, KEY_MASK_SHIFT, KEY_MASK_ALT, KEY_MASK_META]:
		if (mask & flag) != 0:
			count += 1
	return count
