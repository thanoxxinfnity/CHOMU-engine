extends CharacterBody3D
## Horror first-person controller: flashlight (battery + flicker), stamina sprint,
## crouch, interaction ray (doors, keys, wardrobes) and hiding.

signal prompt_changed(text: String)

const WALK := 2.6
const RUN := 4.6
const CROUCH := 1.4
const MOUSE_SENS := 0.0022

var touch: ChomuTouchControls
var yaw := 0.0
var pitch := 0.0
var battery := 100.0
var stamina := 100.0
var torch_on := true
var hidden_in: Node3D = null
var frozen := false
var noise := 0.0           # how loud the player is (0..1) - the ghost listens to this
var head := Node3D.new()
var cam := Camera3D.new()
var torch := SpotLight3D.new()
var ray := RayCast3D.new()
var _bob := 0.0
var _step_t := 0.0
var _crouch := 0.0
var _flicker_t := 0.0
var _prompt := ""
var _steps: Array[AudioStream] = []
var _snd_step := AudioStreamPlayer.new()
var _snd_click := AudioStreamPlayer.new()
var _torch_rot := Basis()

func _ready() -> void:
	collision_layer = 2
	collision_mask = 1
	var col := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.32
	cap.height = 1.75
	col.shape = cap
	col.position.y = 0.875
	add_child(col)
	head.position.y = 1.6
	add_child(head)
	cam.fov = 72.0
	cam.near = 0.03
	head.add_child(cam)
	cam.current = true
	# flashlight: separate node that lags behind the camera slightly (feels hand-held)
	torch.light_color = Color(1.0, 0.93, 0.8)
	torch.light_energy = 5.0
	torch.spot_range = 22.0
	torch.spot_angle = 30.0
	torch.spot_angle_attenuation = 0.8
	torch.shadow_enabled = true
	torch.shadow_bias = 0.04
	torch.light_volumetric_fog_energy = 2.0
	torch.light_projector = _cookie()
	add_child(torch)
	ray.target_position = Vector3(0, 0, -2.3)
	ray.collision_mask = 1 | 16
	ray.collide_with_areas = true
	ray.add_exception(self)
	cam.add_child(ray)
	for i in 3:
		_steps.append(load("res://assets/audio/step_wood_%d.ogg" % i))
	_snd_step.volume_db = -8.0
	add_child(_snd_step)
	_snd_click.stream = load("res://assets/audio/torch_click.ogg")
	add_child(_snd_click)
	if not Chomu.is_touch():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _cookie() -> Texture2D:
	# soft hot-spot with a ring, like a cheap LED torch
	var s := 128
	var img := Image.create(s, s, false, Image.FORMAT_RGB8)
	for y in s:
		for x in s:
			var r := Vector2(x - s * 0.5 + 0.5, y - s * 0.5 + 0.5).length() / (s * 0.5)
			var v := clampf(1.0 - r, 0.0, 1.0)
			v = pow(v, 0.7) * 0.8 + exp(-pow((r - 0.55) * 9.0, 2.0)) * 0.25 + exp(-r * r * 30.0) * 0.4
			img.set_pixel(x, y, Color(v, v, v))
	return ImageTexture.create_from_image(img)

func _unhandled_input(event: InputEvent) -> void:
	if frozen:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and event.device != InputEvent.DEVICE_ID_EMULATION:
		yaw -= event.relative.x * MOUSE_SENS
		pitch = clampf(pitch - event.relative.y * MOUSE_SENS, -1.4, 1.4)
	elif event is InputEventMouseButton and event.pressed and not Chomu.is_touch() and not get_tree().paused:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _physics_process(delta: float) -> void:
	if frozen:
		return
	if touch:
		var lk := touch.consume_look()
		yaw -= deg_to_rad(lk.x)
		pitch = clampf(pitch - deg_to_rad(lk.y), -1.4, 1.4)
	if hidden_in:
		pitch = clampf(pitch, -0.3, 0.3)
		rotation.y = yaw
		head.rotation.x = pitch
		_torch_follow(delta)
		_update_torch(delta)
		if Input.is_action_just_pressed("interact"):
			hidden_in.interact(self)
		noise = 0.0
		return
	rotation.y = yaw
	head.rotation.x = pitch
	var input := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var dir := transform.basis * Vector3(input.x, 0, input.y)
	var crouching := Input.is_action_pressed("crouch")
	_crouch = move_toward(_crouch, 1.0 if crouching else 0.0, delta * 5.0)
	head.position.y = lerpf(1.6, 0.95, _crouch)
	var running := Input.is_action_pressed("sprint") and stamina > 1.0 and input.y < -0.2 and not crouching
	var speed := RUN if running else (CROUCH if crouching else WALK)
	stamina = clampf(stamina + (-22.0 if running else 12.0) * delta, 0.0, 100.0)
	velocity.x = lerpf(velocity.x, dir.x * speed, delta * 10.0)
	velocity.z = lerpf(velocity.z, dir.z * speed, delta * 10.0)
	velocity.y = 0.0 if is_on_floor() else velocity.y - 9.8 * delta
	move_and_slide()
	var hs := Vector2(velocity.x, velocity.z).length()
	noise = clampf(hs / RUN, 0.0, 1.0) * (0.3 if crouching else 1.0)
	if hs > 0.4:
		_bob += delta * hs * 2.2
		_step_t -= delta * hs
		if _step_t <= 0.0:
			_step_t = 1.5
			_snd_step.stream = _steps[randi() % _steps.size()]
			_snd_step.volume_db = -8.0 if not crouching else -20.0
			_snd_step.pitch_scale = randf_range(0.9, 1.1)
			_snd_step.play()
	cam.position = Vector3(cos(_bob) * 0.025, sin(_bob * 2.0) * 0.03, 0) * clampf(hs / WALK, 0, 1.4)
	_torch_follow(delta)
	_update_torch(delta)
	# interaction
	ray.force_raycast_update()
	var p := ""
	if ray.is_colliding():
		var c := ray.get_collider()
		var t: Node = c
		while t and not t.has_method("interact"):
			t = t.get_parent()
			if t == get_tree().current_scene:
				t = null
		if t:
			p = t.get_prompt() if t.has_method("get_prompt") else "Interact"
			if Input.is_action_just_pressed("interact"):
				t.interact(self)
	if p != _prompt:
		_prompt = p
		prompt_changed.emit(p)

func _torch_follow(delta: float) -> void:
	var target := cam.global_transform
	target.origin += target.basis * Vector3(0.18, -0.15, 0.0)
	torch.global_position = target.origin
	_torch_rot = _torch_rot.slerp(target.basis.orthonormalized(), clampf(delta * 12.0, 0, 1))
	torch.global_basis = _torch_rot

func _update_torch(delta: float) -> void:
	if Input.is_action_just_pressed("flashlight"):
		torch_on = not torch_on
		_snd_click.play()
	if torch_on:
		battery = maxf(battery - delta * 0.9, 0.0)
	else:
		battery = minf(battery + delta * 0.4, 100.0)
	var e := 5.0 * clampf(battery / 30.0, 0.15, 1.0)
	if battery < 25.0:
		_flicker_t -= delta
		if _flicker_t <= 0.0:
			_flicker_t = randf_range(0.05, 0.6)
			e *= 0.0 if randf() < 0.35 else 1.0
	torch.visible = torch_on and battery > 0.0
	torch.light_energy = lerpf(torch.light_energy, e, 0.5)

func enter_hide(spot: Node3D) -> void:
	hidden_in = spot
	velocity = Vector3.ZERO
	global_position = spot.hide_position()
	yaw = atan2(-spot.forward_dir().x, -spot.forward_dir().z)
	pitch = 0.0
	collision_layer = 0
	head.position.y = 1.45

func exit_hide() -> void:
	if hidden_in == null:
		return
	global_position = hidden_in.exit_position()
	hidden_in = null
	collision_layer = 2
	head.position.y = 1.6
