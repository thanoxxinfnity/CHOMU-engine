extends RefCounted
const Impl := preload("res://addons/chomu_systems/sheet/chorded_shortcut_key_handler.gd")

func _key(code: int, modifiers: int = 0, pressed: bool = true, echo: bool = false, physical: int = 0, device: int = 0) -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = physical
	event.ctrl_pressed = (modifiers & KEY_MASK_CTRL) != 0
	event.shift_pressed = (modifiers & KEY_MASK_SHIFT) != 0
	event.alt_pressed = (modifiers & KEY_MASK_ALT) != 0
	event.meta_pressed = (modifiers & KEY_MASK_META) != 0
	event.pressed = pressed
	event.echo = echo
	event.device = device
	return event

func run(t: Node) -> void:
	var handler := Impl.new()
	var fired: Array[StringName] = []
	handler.triggered.connect(func(action: StringName, _event: InputEventKey): fired.append(action))
	var registered: bool = handler.register_shortcut(&"save", {"keycode": KEY_S, "modifiers": KEY_MASK_CTRL})
	registered = handler.register_shortcut(&"save_as", {"keycode": KEY_S, "modifiers": KEY_MASK_CTRL | KEY_MASK_SHIFT}) and registered
	var simple: StringName = handler.handle_event(_key(KEY_S, KEY_MASK_CTRL))
	var release: StringName = handler.handle_event(_key(KEY_S, KEY_MASK_CTRL, false))
	var shifted: StringName = handler.handle_event(_key(KEY_S, KEY_MASK_CTRL | KEY_MASK_SHIFT))
	t.check("S-20 exact Ctrl+S and Ctrl+Shift+S dispatch once", registered and simple == &"save" and release == &"" and shifted == &"save_as" and fired == [&"save", &"save_as"])

	handler.reset_pressed_keys()
	var ignored: bool = handler.handle_event(_key(KEY_S)) == &""
	handler.reset_pressed_keys()
	ignored = handler.handle_event(_key(KEY_S, KEY_MASK_CTRL | KEY_MASK_ALT)) == &"" and ignored
	ignored = handler.handle_event(InputEventMouseButton.new()) == &"" and ignored
	t.check("S-20 unrelated keys extra modifiers and non-key events ignored", ignored)

	handler.reset_pressed_keys()
	var first: StringName = handler.handle_event(_key(KEY_S, KEY_MASK_CTRL))
	var duplicate: StringName = handler.handle_event(_key(KEY_S, KEY_MASK_CTRL))
	var echoed: StringName = handler.handle_event(_key(KEY_S, KEY_MASK_CTRL, true, true))
	handler.register_shortcut(&"repeat", {"keycode": KEY_R, "allow_echo": true})
	var repeat_ok: bool = handler.handle_event(_key(KEY_R)) == &"repeat"
	repeat_ok = handler.handle_event(_key(KEY_R, 0, true, true)) == &"repeat" and repeat_ok
	t.check("S-20 repeats suppressed by default and explicitly enabled", first == &"save" and duplicate == &"" and echoed == &"" and repeat_ok)

	handler.register_shortcut(&"release", {"keycode": KEY_K, "modifiers": KEY_MASK_CTRL, "on_release": true, "allow_echo": true})
	var release_ok: bool = handler.handle_event(_key(KEY_K, KEY_MASK_CTRL, false)) == &""
	release_ok = handler.handle_event(_key(KEY_K, KEY_MASK_CTRL)) == &"" and release_ok
	release_ok = handler.handle_event(_key(KEY_K, KEY_MASK_CTRL, true, true)) == &"" and release_ok
	handler.handle_event(_key(KEY_CTRL, 0, false))
	release_ok = handler.handle_event(_key(KEY_K, 0, false)) == &"release" and release_ok
	release_ok = handler.handle_event(_key(KEY_K, 0, false)) == &"" and release_ok
	t.check("S-20 release action armed once survives modifier-first release", release_ok)

	var conflicts := Impl.new()
	conflicts.register_shortcut(&"loose", {"keycode": KEY_S, "allow_extra_modifiers": true})
	conflicts.register_shortcut(&"specific", {"keycode": KEY_S, "modifiers": KEY_MASK_CTRL, "allow_extra_modifiers": true})
	conflicts.register_shortcut(&"exact", {"keycode": KEY_S, "modifiers": KEY_MASK_CTRL})
	conflicts.register_shortcut(&"tied", {"keycode": KEY_S, "modifiers": KEY_MASK_CTRL})
	var ranked: bool = conflicts.handle_event(_key(KEY_S, KEY_MASK_CTRL)) == &"exact"
	conflicts.register_shortcut(&"priority", {"keycode": KEY_S, "priority": 2, "allow_extra_modifiers": true})
	ranked = conflicts.handle_event(_key(KEY_S, KEY_MASK_CTRL)) == &"priority" and ranked
	conflicts.unregister_shortcut(&"priority")
	ranked = conflicts.handle_event(_key(KEY_S, KEY_MASK_CTRL | KEY_MASK_SHIFT)) == &"specific" and ranked
	t.check("S-20 conflicts rank priority specificity exactness and registration", ranked)

	handler.register_shortcut(&"physical", {"keycode": KEY_Q, "physical": true, "modifiers": KEY_MASK_META | KEY_MASK_ALT})
	var physical_ok: bool = handler.handle_event(_key(KEY_A, KEY_MASK_META | KEY_MASK_ALT, true, false, KEY_Q)) == &"physical"
	handler.reset_pressed_keys()
	physical_ok = handler.handle_event(_key(KEY_Q, KEY_MASK_META | KEY_MASK_ALT)) == &"" and physical_ok
	t.check("S-20 physical layout keys and Meta Alt modifiers", physical_ok)

	handler.handle_event(_key(KEY_K, KEY_MASK_CTRL))
	handler.reset_pressed_keys()
	var cleared: bool = handler.handle_event(_key(KEY_K, 0, false)) == &""
	handler.handle_event(_key(KEY_K, KEY_MASK_CTRL))
	handler.set_enabled(false)
	cleared = handler.handle_event(_key(KEY_S, KEY_MASK_CTRL)) == &"" and cleared
	handler.set_enabled(true)
	cleared = handler.handle_event(_key(KEY_K, 0, false)) == &"" and cleared
	handler.register_shortcut(&"save", {"keycode": KEY_S, "enabled": false, "modifiers": KEY_MASK_CTRL})
	cleared = handler.handle_event(_key(KEY_S, KEY_MASK_CTRL)) == &"" and cleared
	t.check("S-20 focus reset global disable and per-binding disable", cleared)

	var per_device := Impl.new()
	per_device.register_shortcut(&"up", {"keycode": KEY_U, "on_release": true})
	per_device.handle_event(_key(KEY_U, 0, true, false, 0, 1))
	var devices_ok: bool = per_device.handle_event(_key(KEY_U, 0, false, false, 0, 2)) == &""
	devices_ok = per_device.handle_event(_key(KEY_U, 0, false, false, 0, 1)) == &"up" and devices_ok
	per_device.handle_event(_key(KEY_U))
	per_device.unregister_shortcut(&"up")
	devices_ok = per_device.handle_event(_key(KEY_U, 0, false)) == &"" and devices_ok
	t.check("S-20 devices isolated and removed bindings cannot fire", devices_ok)

	var saved: Dictionary = conflicts.save_state()
	var restored := Impl.new()
	var json_state: Dictionary = JSON.parse_string(JSON.stringify(saved))
	var persisted: bool = restored.load_state(json_state)
	persisted = restored.handle_event(_key(KEY_S, KEY_MASK_CTRL)) == &"exact" and persisted
	var view: Array[Dictionary] = restored.get_shortcuts()
	view[0]["keycode"] = KEY_X
	var exported: Dictionary = restored.save_state()
	exported["shortcuts"].clear()
	persisted = restored.get_shortcuts().size() == 4 and persisted
	restored.set_enabled(false)
	var disabled := Impl.new()
	persisted = disabled.load_state(restored.save_state()) and not disabled.is_enabled() and persisted
	t.check("S-20 JSON state roundtrip preserves order settings and ownership", persisted)

	var before: Dictionary = restored.save_state()
	var invalid: Dictionary = before.duplicate(true)
	invalid["shortcuts"].append(invalid["shortcuts"][0].duplicate(true))
	var rejected: bool = not restored.load_state(invalid) and restored.save_state() == before
	rejected = not restored.register_shortcut(&"bad", {"keycode": KEY_S, "modifiers": 1}) and rejected
	rejected = not restored.register_shortcut(&"bad", {"keycode": 1.5}) and rejected
	rejected = not restored.load_state({"version": 99, "enabled": true, "shortcuts": []}) and rejected
	var release_state: Dictionary = handler.save_state()
	handler.handle_event(_key(KEY_K, KEY_MASK_CTRL))
	rejected = handler.load_state(release_state) and handler.handle_event(_key(KEY_K, 0, false)) == &"" and rejected
	t.check("S-20 invalid states atomic and successful load clears held keys", rejected)
