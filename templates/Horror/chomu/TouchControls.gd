class_name ChomuTouchControls
extends CanvasLayer
## Mobile touch controls: floating virtual joystick (left half), drag-to-look
## (right half) and round action buttons. Drives the normal InputMap actions,
## so gameplay code only uses Input.get_vector()/is_action_pressed().
## Visible automatically on touch screens (or with --chomu-touch).
##
## Usage:
##   var tc := ChomuTouchControls.new()
##   tc.buttons = [{"action":"jump","label":"JUMP"}, {"action":"fire","label":"FIRE","size":1.3}]
##   add_child(tc)
##   ... in _process: var look := tc.consume_look()

const JOY_R := 90.0
const BTN_R := 52.0

@export var buttons: Array = []          # [{action, label, size?}]
@export var look_sensitivity := 0.22     # degrees per pixel
@export var joystick_enabled := true
@export var look_enabled := true

var look_delta := Vector2.ZERO
var joy_vector := Vector2.ZERO

var _root: Control
var _joy_idx := -1
var _joy_center := Vector2.ZERO
var _joy_pos := Vector2.ZERO
var _look_idx := -1
var _look_last := Vector2.ZERO
var _btn_rects: Array = []   # [{action, label, center, r, idx}]

func _ready() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.draw.connect(_draw_ui)
	add_child(_root)
	visible = Chomu.is_touch()
	get_viewport().size_changed.connect(_layout)
	_layout()

func set_buttons(b: Array) -> void:
	buttons = b
	_layout()

func consume_look() -> Vector2:
	var d := look_delta * look_sensitivity
	look_delta = Vector2.ZERO
	return d

func _layout() -> void:
	_btn_rects.clear()
	var vs := get_viewport().get_visible_rect().size
	# arc of buttons around the bottom-right corner
	var anchor := Vector2(vs.x - 110, vs.y - 110)
	var slots := [Vector2(0, 0), Vector2(-150, 10), Vector2(-20, -140), Vector2(-135, -120),
		Vector2(-270, 30), Vector2(-40, -265), Vector2(-255, -105)]
	for i in buttons.size():
		var b: Dictionary = buttons[i]
		var s: float = b.get("size", 1.0)
		var off: Vector2 = b.get("offset", slots[min(i, slots.size() - 1)])
		_btn_rects.append({"action": b.action, "label": b.get("label", b.action), "center": anchor + off,
			"r": BTN_R * s, "idx": -1, "toggle": b.get("toggle", false)})
	if _root:
		_root.queue_redraw()

func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventScreenTouch:
		var vs := get_viewport().get_visible_rect().size
		if event.pressed:
			for b in _btn_rects:
				if b.idx == -1 and event.position.distance_to(b.center) <= b.r * 1.15:
					b.idx = event.index
					Input.action_press(b.action)
					_root.queue_redraw()
					get_viewport().set_input_as_handled()
					return
			if joystick_enabled and event.position.x < vs.x * 0.45 and event.position.y > vs.y * 0.25 and _joy_idx == -1:
				_joy_idx = event.index
				_joy_center = event.position
				_joy_pos = event.position
				_root.queue_redraw()
				get_viewport().set_input_as_handled()
			elif look_enabled and event.position.x >= vs.x * 0.45 and _look_idx == -1:
				_look_idx = event.index
				_look_last = event.position
		else:
			for b in _btn_rects:
				if b.idx == event.index:
					b.idx = -1
					Input.action_release(b.action)
					_root.queue_redraw()
			if event.index == _joy_idx:
				_joy_idx = -1
				_set_joy(Vector2.ZERO)
				_root.queue_redraw()
			if event.index == _look_idx:
				_look_idx = -1
	elif event is InputEventScreenDrag:
		if event.index == _joy_idx:
			var d: Vector2 = event.position - _joy_center
			if d.length() > JOY_R:
				_joy_center = event.position - d.normalized() * JOY_R  # floating base follows the thumb
				d = d.normalized() * JOY_R
			_joy_pos = _joy_center + d
			_set_joy(d / JOY_R)
			_root.queue_redraw()
			get_viewport().set_input_as_handled()
		elif event.index == _look_idx:
			look_delta += event.position - _look_last
			_look_last = event.position

func _set_joy(v: Vector2) -> void:
	joy_vector = v
	_axis("move_left", "move_right", v.x)
	_axis("move_forward", "move_back", v.y)
	if v.length() > 0.92 and InputMap.has_action("sprint_auto"):
		Input.action_press("sprint_auto")

func _axis(neg: String, pos: String, val: float) -> void:
	if val < -0.05:
		Input.action_press(neg, -val)
		Input.action_release(pos)
	elif val > 0.05:
		Input.action_press(pos, val)
		Input.action_release(neg)
	else:
		Input.action_release(neg)
		Input.action_release(pos)

func _draw_ui() -> void:
	var vs := get_viewport().get_visible_rect().size
	var o := Chomu.ORANGE
	if joystick_enabled:
		var c := _joy_center if _joy_idx != -1 else Vector2(170, vs.y - 170)
		var k := _joy_pos if _joy_idx != -1 else c
		_root.draw_circle(c, JOY_R + 8, Color(Chomu.SLATE, 0.45))
		_root.draw_arc(c, JOY_R + 8, 0, TAU, 64, Color(o, 0.7), 3.0, true)
		_root.draw_circle(k, 40, Color(o, 0.85 if _joy_idx != -1 else 0.55))
		_root.draw_arc(k, 40, 0, TAU, 48, Color(1, 1, 1, 0.6), 2.0, true)
	var font := ThemeDB.fallback_font
	for b in _btn_rects:
		var pressed: bool = b.idx != -1
		_root.draw_circle(b.center, b.r, Color(o, 0.85) if pressed else Color(Chomu.SLATE, 0.6))
		_root.draw_arc(b.center, b.r, 0, TAU, 48, Color(o, 0.95), 3.0, true)
		var fs := int(clamp(b.r * 0.36, 14, 26))
		var txt: String = b.label
		var w := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_CENTER, -1, fs).x
		_root.draw_string(font, b.center + Vector2(-w * 0.5, fs * 0.35), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)
