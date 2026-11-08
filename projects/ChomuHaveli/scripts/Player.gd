extends CharacterBody3D
## First-person controller: walk / sprint (stamina) / crouch, head bob, per-surface footsteps,
## torch with battery + flicker, interact ray, hiding, jump-scare camera.

const WALK := 2.3
const SPRINT := 4.4
const CROUCH := 1.15
const ACCEL := 10.0
const FRICTION := 12.0
const STAND_H := 1.75
const CROUCH_H := 1.05
const RADIUS := 0.32
const EYE_STAND := 1.58
const EYE_CROUCH := 0.92

var head: Node3D
var cam: Camera3D
var torch: SpotLight3D
var ray: RayCast3D
var shape: CollisionShape3D
var capsule: CapsuleShape3D
var steps: AudioStreamPlayer
var breath: AudioStreamPlayer

var yaw := 0.0
var pitch := 0.0
var crouching := false
var sprinting := false
var stamina := 100.0
var exhausted := false
var battery := 55.0
var torch_on := false
var flicker_time := 0.0
var fear := 0.0               # 0..1, set by level from ghost distance
var sanity := 100.0           # drained by darkness / the ghost, restored by diyas
var hidden := false
var hide_spot: Node3D
var control_enabled := true
var caught := false
var shake := 0.0
var interact_target: Object = null
var surface := "stone"

var _bob_t := 0.0
var _step_acc := 0.0
var _regen_delay := 0.0
var _last_safe := Vector3.ZERO
var _safe_timer := 0.0
var _eye := EYE_STAND
var _base_fov := 72.0
var _flick_val := 1.0
var _flick_timer := 0.0
## test hook: world-space wish direction override (x,z)
var debug_wish := Vector2.ZERO
var debug_sprint := false
var fall_resets := 0

func _ready() -> void:
	collision_layer = Game.L_PLAYER
	collision_mask = Game.L_WORLD | Game.L_DOORS | Game.L_EXTERIOR
	safe_margin = 0.01
	floor_snap_length = 0.35
	floor_max_angle = deg_to_rad(50.0)
	floor_constant_speed = true
	floor_block_on_wall = true
	max_slides = 6
	wall_min_slide_angle = deg_to_rad(10.0)
	shape = CollisionShape3D.new()
	capsule = CapsuleShape3D.new()
	capsule.radius = RADIUS
	capsule.height = STAND_H
	shape.shape = capsule
	shape.position.y = STAND_H * 0.5
	add_child(shape)

	head = Node3D.new()
	head.name = "Head"
	head.position.y = EYE_STAND
	add_child(head)
	cam = Camera3D.new()
	cam.name = "Camera"
	cam.fov = _base_fov
	cam.near = 0.05
	cam.far = 60.0
	cam.current = true
	head.add_child(cam)

	torch = SpotLight3D.new()
	torch.name = "Torch"
	torch.light_color = Color(1.0, 0.93, 0.78)
	torch.light_energy = 0.0
	torch.spot_range = 17.0
	torch.spot_angle = 27.0
	torch.spot_angle_attenuation = 0.9
	torch.spot_attenuation = 1.2
	torch.light_specular = 0.4
	torch.light_projector = load("res://assets/tex/torch_cookie.png")
	torch.position = Vector3(0.12, -0.12, -0.05)
	torch.shadow_enabled = Game.quality >= 1
	torch.shadow_bias = 0.04
	torch.shadow_normal_bias = 1.5
	cam.add_child(torch)

	ray = RayCast3D.new()
	ray.target_position = Vector3(0, 0, -2.3)
	ray.collision_mask = Game.L_WORLD | Game.L_DOORS | Game.L_PICKUP
	ray.collide_with_areas = false
	ray.add_exception(self)
	cam.add_child(ray)

	steps = AudioStreamPlayer.new()
	steps.bus = "World"
	add_child(steps)
	breath = AudioStreamPlayer.new()
	breath.stream = Game.loop_stream("res://assets/audio/ghost_breath.ogg")
	breath.volume_db = -80.0
	breath.pitch_scale = 1.25
	breath.bus = "World"
	add_child(breath)
	_last_safe = global_position
	yaw = rotation.y
	rotation = Vector3.ZERO
	if not Game.is_mobile() and not Game.test_mode:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_look((event as InputEventMouseMotion).relative * 0.0025 * Game.sensitivity)

func _look(d: Vector2) -> void:
	if not control_enabled:
		return
	yaw -= d.x
	pitch = clampf(pitch - d.y, deg_to_rad(-85), deg_to_rad(85))

func _process(delta: float) -> void:
	if Game.look_delta != Vector2.ZERO:
		_look(Game.look_delta * 0.0042 * Game.sensitivity)
		Game.look_delta = Vector2.ZERO
	if not caught:
		head.rotation = Vector3(pitch, yaw, 0)
	_update_torch(delta)
	# camera shake
	shake = maxf(shake - delta * 1.5, 0.0)
	var s := shake * shake
	cam.h_offset = randf_range(-1, 1) * 0.06 * s
	cam.v_offset = randf_range(-1, 1) * 0.06 * s
	cam.rotation.z = randf_range(-1, 1) * 0.05 * s
	cam.fov = lerpf(cam.fov, _base_fov - fear * 6.0 + (4.0 if sprinting else 0.0), delta * 3.0)
	# exhausted / scared breathing
	var want := -80.0
	if exhausted or stamina < 25.0:
		want = -10.0
	elif fear > 0.5:
		want = -16.0
	breath.volume_db = lerpf(breath.volume_db, want, delta * 2.0)
	if want > -60.0 and not breath.playing:
		breath.play()
	elif breath.volume_db < -60.0 and breath.playing:
		breath.stop()

func _physics_process(delta: float) -> void:
	if hidden or caught:
		velocity = Vector3.ZERO
		return
	# ---- input ----
	var iv := Vector2.ZERO
	if control_enabled:
		iv = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
		if Game.move.length() > 0.05:
			iv = Game.move
		if iv.length() > 1.0:
			iv = iv.normalized()
	if sanity < 15.0 and iv.length() > 0.1:
		iv = iv.rotated(sin(Time.get_ticks_msec() * 0.0021) * 0.35)
	var wish := Vector3(iv.x, 0, iv.y).rotated(Vector3.UP, yaw)
	if debug_wish != Vector2.ZERO:
		wish = Vector3(debug_wish.x, 0, debug_wish.y)
	var want_sprint := (control_enabled and Input.is_action_pressed("sprint")) or debug_sprint
	if control_enabled and Input.is_action_just_pressed("crouch"):
		_set_crouch(not crouching)
	if want_sprint and crouching:
		_set_crouch(false)
	sprinting = want_sprint and not exhausted and not crouching and wish.length() > 0.1
	# ---- stamina ----
	if sprinting:
		stamina -= 20.0 * delta
		_regen_delay = 1.0
		if stamina <= 0.0:
			stamina = 0.0
			exhausted = true
			sprinting = false
	else:
		_regen_delay -= delta
		if _regen_delay <= 0.0:
			stamina = minf(stamina + 11.0 * delta, 100.0)
		if exhausted and stamina > 35.0:
			exhausted = false
	var spd := CROUCH if crouching else (SPRINT if sprinting else WALK)
	if exhausted:
		spd = minf(spd, 1.8)
	# ---- movement ----
	var hv := Vector3(velocity.x, 0, velocity.z)
	var target := wish * spd
	var rate := ACCEL if wish.length() > 0.05 else FRICTION
	hv = hv.move_toward(target, rate * spd * delta)
	velocity.x = hv.x
	velocity.z = hv.z
	if not is_on_floor():
		velocity.y -= 9.8 * delta
	else:
		velocity.y = maxf(velocity.y, -0.1)
	move_and_slide()
	# ---- fall-through safety net ----
	_safe_timer -= delta
	if is_on_floor() and _safe_timer <= 0.0:
		_last_safe = global_position
		_safe_timer = 0.5
	if global_position.y < -3.0:
		global_position = _last_safe + Vector3(0, 0.1, 0)
		velocity = Vector3.ZERO
		fall_resets += 1
	# ---- head bob + footsteps ----
	var speed := Vector2(velocity.x, velocity.z).length()
	_eye = lerpf(_eye, EYE_CROUCH if crouching else EYE_STAND, delta * 8.0)
	if is_on_floor() and speed > 0.3:
		var f := 1.6 if sprinting else (0.9 if crouching else 1.15)
		_bob_t += delta * speed * 2.6 * f / maxf(spd, 0.1) * 2.0
		_step_acc += speed * delta
		var stride := 0.85 if sprinting else (0.55 if crouching else 0.68)
		if _step_acc >= stride:
			_step_acc = 0.0
			_footstep()
	else:
		_bob_t = lerpf(_bob_t, roundf(_bob_t / PI) * PI, delta * 5.0)
	var amp := 0.06 if sprinting else (0.025 if crouching else 0.04)
	head.position = Vector3(cos(_bob_t) * amp * 0.5, _eye + sin(_bob_t * 2.0) * amp, 0)
	# ---- interact ----
	_update_interact()
	if control_enabled:
		if Input.is_action_just_pressed("torch"):
			toggle_torch()
		if Input.is_action_just_pressed("interact"):
			do_interact()
		if Input.is_action_just_pressed("hide"):
			if interact_target and interact_target.has_method("is_hide_spot"):
				do_interact()
			elif Game.hud:
				Game.hud.subtitle("Yahan chhupne ki jagah nahi hai", 1.5)

func _set_crouch(c: bool) -> void:
	if not c:
		# check headroom before standing up
		var q := PhysicsRayQueryParameters3D.create(global_position + Vector3(0, 0.5, 0), global_position + Vector3(0, STAND_H + 0.05, 0), Game.L_WORLD | Game.L_DOORS)
		q.exclude = [get_rid()]
		if not get_world_3d().direct_space_state.intersect_ray(q).is_empty():
			return
	crouching = c
	capsule.height = CROUCH_H if c else STAND_H
	shape.position.y = capsule.height * 0.5

func _footstep() -> void:
	var q := PhysicsRayQueryParameters3D.create(global_position + Vector3(0, 0.3, 0), global_position + Vector3(0, -0.6, 0), Game.L_WORLD | Game.L_DOORS | Game.L_EXTERIOR)
	q.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	surface = "stone"
	if not hit.is_empty() and hit.collider and hit.collider.has_meta("surface"):
		surface = hit.collider.get_meta("surface")
	var file := "concrete"
	match surface:
		"wood": file = "wood"
		"carpet": file = "carpet"
	steps.stream = Game.sfx("res://assets/audio/step_%s_%d.ogg" % [file, randi() % 4])
	steps.pitch_scale = randf_range(0.85, 1.05)
	steps.volume_db = -4.0 if sprinting else (-16.0 if crouching else -9.0)
	steps.play()
	if Game.ghost:
		var r := 12.0 if sprinting else (1.5 if crouching else 4.5)
		Game.ghost.hear(global_position, r)
	if sprinting:
		shake = maxf(shake, 0.15)

# ---------------- torch ----------------
func toggle_torch() -> void:
	torch_on = not torch_on
	Game.play_2d("res://assets/audio/torch_click.ogg", -6.0)
	if torch_on and battery <= 0.0 and Game.hud:
		Game.hud.subtitle("Battery khatam... battery dhoondo", 2.0)

func add_battery(v: float) -> void:
	battery = minf(battery + v, 100.0)

func flicker(t: float) -> void:
	flicker_time = maxf(flicker_time, t)

func _update_torch(delta: float) -> void:
	if torch_on and battery > 0.0 and not caught:
		battery = maxf(battery - 0.55 * delta, 0.0)
	flicker_time = maxf(flicker_time - delta, 0.0)
	var target := 0.0
	if torch_on and battery > 0.0:
		target = 4.6 * clampf(0.45 + battery / 60.0, 0.45, 1.0)
	var flick := flicker_time > 0.0 or battery < 15.0 or fear > 0.7
	if flick and target > 0.0:
		_flick_timer -= delta
		if _flick_timer <= 0.0:
			_flick_timer = randf_range(0.03, 0.14)
			_flick_val = 0.0 if randf() < (0.45 if flicker_time > 0.0 else 0.25) else randf_range(0.5, 1.0)
		target *= _flick_val
	torch.light_energy = lerpf(torch.light_energy, target, minf(delta * 30.0, 1.0))

# ---------------- interaction ----------------
func _find_interact(o: Object) -> Object:
	var n: Object = o
	while n != null:
		if n is Node and (n as Node).has_meta("interact"):
			return (n as Node).get_meta("interact")
		if n.has_method("interact"):
			return n
		n = (n as Node).get_parent() if n is Node else null
		if n == get_tree().current_scene:
			break
	return null

func _update_interact() -> void:
	interact_target = null
	if ray.is_colliding():
		interact_target = _find_interact(ray.get_collider())
	if Game.hud:
		Game.hud.set_prompt(interact_target.get_prompt() if interact_target and interact_target.has_method("get_prompt") else "")

func do_interact() -> void:
	if hidden:
		exit_hide()
		return
	if interact_target and is_instance_valid(interact_target):
		interact_target.interact(self)

# ---------------- hiding ----------------
func enter_hide(spot: Node3D) -> void:
	hidden = true
	hide_spot = spot
	shape.disabled = true
	global_position = spot.hide_position()
	var fwd: Vector3 = spot.forward_dir()
	yaw = atan2(-fwd.x, -fwd.z)
	pitch = 0.0
	_eye = EYE_CROUCH
	head.position = Vector3(0, 1.45, 0)
	torch_on = false
	Game.play_2d("res://assets/audio/hide_cloth.ogg", -4.0)
	Game.play_3d("res://assets/audio/creak_%d.ogg" % (randi() % 3 + 1), global_position, -6.0)
	if Game.hud:
		Game.hud.set_hidden(true)

func exit_hide() -> void:
	if not hidden or caught:
		return
	global_position = hide_spot.exit_position()
	hidden = false
	shape.disabled = false
	hide_spot = null
	Game.play_3d("res://assets/audio/creak_%d.ogg" % (randi() % 3 + 1), global_position, -4.0)
	if Game.hud:
		Game.hud.set_hidden(false)

# ---------------- caught / jump scare ----------------
func get_caught(ghost: Node3D) -> void:
	if caught:
		return
	caught = true
	control_enabled = false
	if hidden:
		global_position = hide_spot.exit_position()
		hidden = false
		shape.disabled = false
		if Game.hud:
			Game.hud.set_hidden(false)
	velocity = Vector3.ZERO
	torch_on = true
	battery = maxf(battery, 30.0)
	flicker_time = 1.4
	var eye := cam.global_position
	var look_dir := (ghost.global_position + Vector3(0, 1.6, 0) - eye)
	look_dir.y = 0
	if look_dir.length() < 0.1:
		look_dir = -head.global_transform.basis.z
	look_dir = look_dir.normalized()
	head.global_transform = head.global_transform.looking_at(head.global_position + look_dir, Vector3.UP)
	shake = 1.6
	cam.fov = 58.0
	Game.vibrate(600)
