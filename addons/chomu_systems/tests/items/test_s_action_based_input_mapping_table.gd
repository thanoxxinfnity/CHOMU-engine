extends RefCounted
const Impl := preload("res://addons/chomu_systems/sheet/action_based_input_mapping_table.gd")

func _key(code: int, down: bool, physical: int = 0) -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = physical
	event.pressed = down
	return event

func _button(device: int, down: bool) -> InputEventJoypadButton:
	var event := InputEventJoypadButton.new()
	event.device = device
	event.button_index = JOY_BUTTON_A
	event.pressed = down
	return event

func _axis(value: float, device: int = 0) -> InputEventJoypadMotion:
	var event := InputEventJoypadMotion.new()
	event.device = device
	event.axis = JOY_AXIS_LEFT_X
	event.axis_value = value
	return event

func run(t: Node) -> void:
	var table := Impl.new()
	var valid: bool = table.define_action(&"jump", [{"kind": "key", "code": KEY_SPACE}, {"kind": "joy_button", "button": JOY_BUTTON_A}])
	var invalid: bool = table.define_action(&"bad", [{"kind": "joy_axis", "axis": -1}])
	t.check("S-19 validated data layout", valid and not invalid and not table.define_action(&"jump") and not table.define_action(&"nan", [], NAN), "Rejected definitions preserve existing state")
	var changes: Array = []
	var edges: Array = []
	table.action_changed.connect(func(action: StringName, value: float): changes.append([action, value]))
	table.action_pressed.connect(func(action: StringName): edges.append([action, true]))
	table.action_released.connect(func(action: StringName): edges.append([action, false]))
	table.process_event(_key(KEY_SPACE, true))
	table.process_event(_button(0, true))
	table.process_event(_key(KEY_SPACE, false))
	t.check("S-19 alternative sources combine", table.get_strength(&"jump") == 1.0 and changes.size() == 1 and table.is_just_pressed(&"jump"), "Releasing keyboard preserves a held gamepad action")
	table.begin_frame()
	table.process_event(_button(0, false))
	t.check("S-19 frame edges and signals", not table.is_pressed(&"jump") and not table.is_just_pressed(&"jump") and table.is_just_released(&"jump") and changes.size() == 2 and edges == [[&"jump", true], [&"jump", false]], "Signals fire only for actual transitions")
	table.begin_frame()
	var echo_event := _key(KEY_SPACE, true)
	echo_event.echo = true
	var echo_matched: bool = table.process_event(echo_event)
	table.process_event(_key(KEY_SPACE, true))
	table.process_event(_key(KEY_SPACE, false))
	t.check("S-19 short taps and echo", not echo_matched and table.is_just_pressed(&"jump") and table.is_just_released(&"jump") and not table.is_pressed(&"jump"), "Both edges latch for a tap in one frame")
	table.process_event(_button(1, true))
	table.process_event(_button(2, true))
	table.process_event(_button(1, false))
	var held: bool = table.is_pressed(&"jump")
	table.release_all(2)
	t.check("S-19 independent devices", held and not table.is_pressed(&"jump"), "Device disconnect clears only its own held sources")
	table.define_action(&"right", [{"kind": "joy_axis", "axis": JOY_AXIS_LEFT_X, "direction": 1, "device": 3}], 0.2)
	table.define_action(&"left", [{"kind": "joy_axis", "axis": JOY_AXIS_LEFT_X, "direction": -1, "device": 3}], 0.2)
	table.process_event(_axis(1.0, 2))
	var filtered: bool = not table.is_pressed(&"right")
	table.process_event(_axis(0.1, 3))
	var dead: bool = not table.is_pressed(&"right")
	table.process_event(_axis(0.6, 3))
	var rescaled: bool = is_equal_approx(table.get_strength(&"right"), 0.5)
	table.process_event(_axis(-1.0, 3))
	t.check("S-19 axis direction deadzone and filter", filtered and dead and rescaled and not table.is_pressed(&"right") and table.get_strength(&"left") == 1.0, "Signed axes rescale continuously outside the deadzone")
	table.define_action(&"shortcut", [{"kind": "key", "code": KEY_W, "physical": true, "ctrl": true}])
	var modified := _key(KEY_Z, true, KEY_W)
	var no_modifier: bool = not table.process_event(modified)
	modified.ctrl_pressed = true
	table.process_event(modified)
	var shortcut_held: bool = table.is_pressed(&"shortcut")
	table.process_event(_key(KEY_Z, false, KEY_W))
	t.check("S-19 physical keys and modifiers", no_modifier and shortcut_held and not table.is_pressed(&"shortcut"), "Physical layout mapping releases even if modifier was released first")
	table.define_action(&"shoot")
	table.bind(&"shoot", {"kind": "mouse_button", "button": MOUSE_BUTTON_LEFT})
	var mouse := InputEventMouseButton.new()
	mouse.button_index = MOUSE_BUTTON_LEFT
	mouse.pressed = true
	table.process_event(mouse)
	var mouse_held: bool = table.is_pressed(&"shoot")
	var detached: Array = table.get_bindings(&"shoot")
	detached[0]["button"] = MOUSE_BUTTON_RIGHT
	var removed: bool = table.unbind(&"shoot", 0)
	table.define_action(&"scroll", [{"kind": "mouse_button", "button": MOUSE_BUTTON_WHEEL_UP}])
	mouse.button_index = MOUSE_BUTTON_WHEEL_UP
	table.process_event(mouse)
	var wheel_pulse: bool = table.is_just_pressed(&"scroll") and table.is_just_released(&"scroll") and not table.is_pressed(&"scroll")
	t.check("S-19 mouse and runtime rebinding", mouse_held and removed and table.is_just_released(&"shoot") and not table.is_pressed(&"shoot") and not table.unbind(&"shoot", 0) and wheel_pulse, "Unbinding releases held inputs; mouse wheels produce pulses")
	table.process_event(_button(4, true))
	var snapshot: Dictionary = table.save_state()
	var restored := Impl.new()
	var decoded: Dictionary = JSON.parse_string(JSON.stringify(snapshot))
	var loaded: bool = restored.load_state(decoded)
	var equal_held: bool = restored.get_strength(&"left") == 1.0 and restored.is_pressed(&"jump") and restored.is_just_pressed(&"jump")
	restored.process_event(_button(4, false))
	restored.release_all()
	t.check("S-19 JSON state round trip", loaded and equal_held and not restored.is_pressed(&"jump") and not restored.is_pressed(&"left") and table.is_pressed(&"jump"), "Restores held sources and edges without sharing mutable data")
	var corrupt: Dictionary = table.save_state()
	corrupt["actions"][&"jump"]["bindings"][0]["values"] = {"0": INF}
	var rejected: bool = not table.load_state(corrupt)
	snapshot["actions"].clear()
	t.check("S-19 atomic load and snapshot isolation", rejected and table.is_pressed(&"jump") and table.get_bindings(&"jump").size() == 2 and table.get_strength(&"unknown") == 0.0, "Corrupt snapshots cannot partially replace live state")
