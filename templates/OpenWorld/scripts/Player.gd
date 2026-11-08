extends CharacterBody3D
## Third-person controller: camera on a SpringArm3D (no clipping through walls),
## camera-relative movement, smooth turning, sprint, jump with coyote time and
## jump buffering, animation state from the character's AnimationPlayer.

signal landed

const WALK := 4.2
const RUN := 7.8
const JUMP := 6.4
const GRAVITY := 18.0
const MOUSE_SENS := 0.0025
const COYOTE := 0.12
const JUMP_BUFFER := 0.15

## Realistic CC0 humans from the shared CHoMU character pack (Quaternius base
## characters + Universal Animation Library clips, merged by tools/build_chars.py).
## Open World ships the male human only (keeps the template small); drop
## chomu_human_female.glb from the shared pack into assets/characters/ to enable C-swap.
const CHARACTERS := ["res://assets/characters/chomu_human_male.glb", "res://assets/characters/chomu_human_female.glb"]
## Pack clip names -> the states this controller uses. (Godot's importer strips
## the "_Loop" suffix from the glTF clip names and marks those clips as looping.)
const ANIMS := {"idle": "Idle", "walk": "Walk", "run": "Run", "sprint": "Sprint",
	"jump": "Jump_Start", "fall": "Jump", "land": "Jump_Land"}
const LOOPS := ["Idle", "Walk", "Run", "Sprint", "Jump", "Dance"]

@export_enum("Male", "Female") var character := 0

var touch: ChomuTouchControls
var cam_yaw := 0.0
var cam_pitch := -0.32
var model: Node3D
var anim: AnimationPlayer
var spring: SpringArm3D
var cam: Camera3D
var _coyote := 0.0
var _buffer := 0.0
var _air := false
var _air_started := false
var _step_t := 0.0
var _land_t := 0.0
var snd_step: AudioStreamPlayer
var snd_jump: AudioStreamPlayer

func _ready() -> void:
	collision_layer = 2
	collision_mask = 1
	floor_snap_length = 0.3
	floor_max_angle = deg_to_rad(50)
	var col := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.32
	cap.height = 1.75
	col.shape = cap
	col.position.y = 0.875
	add_child(col)
	_load_model()
	# camera rig: pivot -> spring arm -> camera
	var pivot := Node3D.new()
	pivot.name = "CamPivot"
	pivot.top_level = true
	add_child(pivot)
	spring = SpringArm3D.new()
	spring.spring_length = 4.2
	spring.margin = 0.2
	spring.collision_mask = 1
	var sph := SphereShape3D.new()
	sph.radius = 0.25
	spring.shape = sph
	spring.add_excluded_object(get_rid())
	pivot.add_child(spring)
	cam = Camera3D.new()
	cam.fov = 70.0
	cam.far = 500.0
	spring.add_child(cam)
	cam.current = true
	snd_step = _snd("res://assets/audio/step.wav", -12.0)
	snd_jump = _snd("res://assets/audio/jump.wav", -6.0)
	if not Chomu.is_touch():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _load_model() -> void:
	var yaw := 0.0
	if model:
		yaw = model.rotation.y
		model.queue_free()
	model = (load(CHARACTERS[character]) as PackedScene).instantiate()
	add_child(model)
	model.rotation.y = yaw
	ChomuFx.fit_height(model, 1.78 if character == 0 else 1.68)
	anim = ChomuFx.anim_player(model, LOOPS)
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	_land_t = 0.0
	_play("idle")

## Swap between the male and female character (key C / pause menu hook).
func swap_character() -> void:
	if not ResourceLoader.exists(CHARACTERS[1 - character]):
		return
	character = 1 - character
	_load_model()

func _snd(path: String, db: float) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.stream = load(path)
	p.volume_db = db
	add_child(p)
	return p

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_C:
		swap_character()
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and event.device != InputEvent.DEVICE_ID_EMULATION:
		cam_yaw -= event.relative.x * MOUSE_SENS
		cam_pitch = clampf(cam_pitch - event.relative.y * MOUSE_SENS, -1.2, 0.6)
	elif event is InputEventMouseButton and event.pressed and not Chomu.is_touch() and not get_tree().paused:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			spring.spring_length = maxf(spring.spring_length - 0.4, 1.8)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			spring.spring_length = minf(spring.spring_length + 0.4, 8.0)

func _physics_process(delta: float) -> void:
	if touch:
		var lk := touch.consume_look()
		cam_yaw -= deg_to_rad(lk.x)
		cam_pitch = clampf(cam_pitch - deg_to_rad(lk.y), -1.2, 0.6)
	# gamepad right stick
	var rs := Vector2(Input.get_joy_axis(0, JOY_AXIS_RIGHT_X), Input.get_joy_axis(0, JOY_AXIS_RIGHT_Y))
	if rs.length() > 0.15:
		cam_yaw -= rs.x * delta * 2.6
		cam_pitch = clampf(cam_pitch - rs.y * delta * 2.0, -1.2, 0.6)
	var pivot: Node3D = $CamPivot
	pivot.global_position = pivot.global_position.lerp(global_position + Vector3(0, 1.45, 0), clampf(delta * 14.0, 0, 1))
	pivot.rotation = Vector3(cam_pitch, cam_yaw, 0)

	var input := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var cam_basis := Basis(Vector3.UP, cam_yaw)
	var dir := cam_basis * Vector3(input.x, 0, input.y)
	var running := Input.is_action_pressed("sprint") or (touch != null and touch.joy_vector.length() > 0.92)
	var speed := RUN if running else WALK
	var target := dir * speed
	var accel := 10.0 if is_on_floor() else 4.0
	velocity.x = lerpf(velocity.x, target.x, accel * delta)
	velocity.z = lerpf(velocity.z, target.z, accel * delta)

	if is_on_floor():
		_coyote = COYOTE
	else:
		_coyote -= delta
		velocity.y -= GRAVITY * delta
	_buffer = JUMP_BUFFER if Input.is_action_just_pressed("jump") else _buffer - delta
	if _buffer > 0.0 and _coyote > 0.0:
		velocity.y = JUMP
		_buffer = 0.0
		_coyote = 0.0
		snd_jump.play()
	if Input.is_action_just_released("jump") and velocity.y > 0.0:
		velocity.y *= 0.55  # variable jump height
	move_and_slide()

	# face movement direction
	var hv := Vector2(velocity.x, velocity.z)
	if hv.length() > 0.3:
		var want := atan2(velocity.x, velocity.z)
		model.rotation.y = lerp_angle(model.rotation.y, want, clampf(delta * 12.0, 0, 1))
	# animation + footsteps
	if not is_on_floor():
		_air = true
		if velocity.y > 0.0 and anim and anim.current_animation == ANIMS["jump"]:
			pass  # let the take-off clip play, then fall into the loop
		elif velocity.y > 2.0 and not _air_started:
			_play("jump")
		else:
			_play("fall")
		_air_started = true
	else:
		_air_started = false
		if _air:
			_air = false
			landed.emit()
			if hv.length() < 0.4:
				_land_t = 0.25
				_play("land")
		_land_t -= delta
		if _land_t > 0.0:
			pass
		elif hv.length() > 6.5:
			_play("sprint")
		elif hv.length() > 4.6:
			_play("run")
		elif hv.length() > 0.4:
			_play("walk")
		else:
			_play("idle")
		if hv.length() > 0.4:
			_step_t -= delta * hv.length()
			if _step_t <= 0.0:
				_step_t = 1.7
				snd_step.pitch_scale = randf_range(0.85, 1.15)
				snd_step.play()
	if global_position.y < -20.0:
		global_position = Vector3(0, 2, 0)
		velocity = Vector3.ZERO

func _play(state: String) -> void:
	var n: String = ANIMS.get(state, state)
	if anim and anim.has_animation(n) and anim.current_animation != n:
		anim.play(n, 0.2)
		if state == "jump" or state == "land":
			anim.speed_scale = 1.6
		else:
			anim.speed_scale = 1.0
