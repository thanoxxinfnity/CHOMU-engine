extends Camera3D
## CHoMU starter fly camera: drag (finger or right mouse) to look, WASD / arrow keys to move,
## Q / E down / up, Shift faster. Two-finger drag on a phone moves forward / sideways.
## Replace it with your own player when you start building.

@export var speed := 6.0
@export var look_sensitivity := 0.25

var _yaw := 0.0
var _pitch := 0.0
var _touches := {}

func _ready() -> void:
	_yaw = rotation_degrees.y
	_pitch = rotation_degrees.x

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed:
			_touches[event.index] = event.position
		else:
			_touches.erase(event.index)
	elif event is InputEventScreenDrag:
		_touches[event.index] = event.position
		if _touches.size() >= 2:
			var b := global_transform.basis
			global_position += (-b.z * -event.relative.y + b.x * -event.relative.x) * 0.01
		else:
			_look(event.relative)
	elif event is InputEventMouseMotion and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		_look(event.relative)

func _look(rel: Vector2) -> void:
	_yaw -= rel.x * look_sensitivity
	_pitch = clampf(_pitch - rel.y * look_sensitivity, -85.0, 85.0)
	rotation_degrees = Vector3(_pitch, _yaw, 0.0)

func _process(delta: float) -> void:
	var dir := Vector3.ZERO
	if Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP):
		dir.z -= 1.0
	if Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN):
		dir.z += 1.0
	if Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT):
		dir.x -= 1.0
	if Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT):
		dir.x += 1.0
	if Input.is_physical_key_pressed(KEY_E):
		dir.y += 1.0
	if Input.is_physical_key_pressed(KEY_Q):
		dir.y -= 1.0
	if dir != Vector3.ZERO:
		var mult := 3.0 if Input.is_physical_key_pressed(KEY_SHIFT) else 1.0
		global_position += global_transform.basis * dir.normalized() * speed * mult * delta
