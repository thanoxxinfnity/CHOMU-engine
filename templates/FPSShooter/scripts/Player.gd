extends CharacterBody3D
## First-person controller: mouse / touch look, walk / sprint / crouch / jump,
## hitscan rifle with recoil, muzzle flash, impact sparks + decals, reload.

signal died
signal hp_changed(hp: int)
signal ammo_changed(mag: int, reserve: int)
signal hit_enemy(killed: bool)

const WALK := 5.0
const SPRINT := 8.5
const CROUCH := 2.6
const JUMP := 5.2
const ACCEL := 12.0
const AIR_ACCEL := 3.0
const MOUSE_SENS := 0.0022
const MAG_SIZE := 30
const FIRE_RATE := 0.1
const DAMAGE := 34

var hp := 100
var mag := MAG_SIZE
var reserve := 120
var yaw := 0.0
var pitch := 0.0
var touch: ChomuTouchControls
var dead := false
var god := false  # invulnerable (used for screenshots / testing)

var _fire_cd := 0.0
var _reloading := 0.0
var _recoil := 0.0
var _bob := 0.0
var _step_t := 0.0
var _crouch := 0.0

@onready var head := Node3D.new()
@onready var cam := Camera3D.new()
@onready var gun := Node3D.new()
@onready var ray := RayCast3D.new()
var muzzle: Node3D
var flash_mesh: MeshInstance3D
var snd_shot: AudioStreamPlayer
var snd_reload: AudioStreamPlayer
var snd_step: AudioStreamPlayer
var snd_empty: AudioStreamPlayer
var hole_tex: Texture2D

func _ready() -> void:
	collision_layer = 2
	collision_mask = 1 | 4
	var col := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.35
	cap.height = 1.8
	col.shape = cap
	col.position.y = 0.9
	add_child(col)
	head.position.y = 1.62
	add_child(head)
	cam.fov = 75.0
	cam.near = 0.03
	cam.far = 400.0
	head.add_child(cam)
	cam.current = true
	ray.target_position = Vector3(0, 0, -200)
	ray.collision_mask = 1 | 4
	ray.add_exception(self)
	cam.add_child(ray)
	_build_gun()
	snd_shot = _snd("res://assets/audio/shot.wav", -4.0)
	snd_reload = _snd("res://assets/audio/reload.wav", -2.0)
	snd_step = _snd("res://assets/audio/step.wav", -10.0)
	snd_empty = _snd("res://assets/audio/click.wav", -4.0)
	hole_tex = _make_hole_tex()
	if not Chomu.is_touch():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _snd(path: String, db: float) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.stream = load(path)
	p.volume_db = db
	p.max_polyphony = 4
	add_child(p)
	return p

const GUN_MODEL := "res://assets/models/verzatile_ak/verzatile_ak.glb"
const GUN_REST := Vector3(0.2, -0.2, -0.3)
const RELOAD_TIME := 1.4
var flash_light: OmniLight3D
var mag_node: Node3D        # detachable magazine mesh (animated on reload)
var mag_rest := Vector3.ZERO
var reload_hold := -1.0     # >= 0 freezes the reload animation at this time (screenshots)

func _build_gun() -> void:
	# Realistic rifle: "Assault Rifle Mark1" AK by VerzatileDev (CC0, itch.io), converted
	# FBX -> glb with PBR materials (albedo / metallic-roughness / normal). The glb is
	# already in view-model space: barrel along -Z, origin at the pistol grip, 0.88 m long,
	# with a separate "Magazine" node whose origin sits at the magazine well.
	cam.add_child(gun)
	gun.position = GUN_REST
	var model: Node3D = (load(GUN_MODEL) as PackedScene).instantiate()
	model.position = Vector3(0, -0.005, -0.08)
	gun.add_child(model)
	gun.rotation_degrees.y = -2.5   # toe in slightly toward the crosshair
	_no_shadow(model)
	mag_node = model.find_child("Magazine", true, false) as Node3D
	if mag_node:
		mag_rest = mag_node.position
	muzzle = Node3D.new()
	muzzle.position = Vector3(0, 0.058, -0.665)   # barrel tip (glb muzzle z -0.5765 + model offset)
	gun.add_child(muzzle)
	flash_mesh = MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(0.26, 0.26)
	flash_mesh.mesh = q
	var fm := StandardMaterial3D.new()
	fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	fm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	fm.albedo_texture = _make_flash_tex()
	fm.albedo_color = Color(4.0, 2.4, 1.0)
	flash_mesh.material_override = fm
	flash_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	flash_mesh.visible = false
	muzzle.add_child(flash_mesh)
	# muzzle-flash light: lights the rifle, the floor and nearby walls for a frame or two
	flash_light = OmniLight3D.new()
	flash_light.light_color = Color(1.0, 0.68, 0.32)
	flash_light.light_energy = 0.0
	flash_light.omni_range = 7.0
	flash_light.omni_attenuation = 1.6
	flash_light.shadow_enabled = Chomu.is_forward_plus() and Chomu.quality >= Chomu.Quality.HIGH
	flash_light.visible = false
	muzzle.add_child(flash_light)

func _no_shadow(n: Node) -> void:
	if n is GeometryInstance3D:
		(n as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for c in n.get_children():
		_no_shadow(c)

var flash_hold := false  # keep the flash lit (screenshots)

func show_flash(on: bool, energy := 6.0) -> void:
	if not on and flash_hold:
		return
	flash_mesh.visible = on
	flash_light.visible = on
	flash_light.light_energy = energy if on else 0.0

func _make_flash_tex() -> Texture2D:
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	for y in 64:
		for x in 64:
			var d := Vector2(x - 31.5, y - 31.5)
			var a := atan2(d.y, d.x)
			var r := d.length() / 32.0
			var star: float = 0.55 + 0.45 * absf(cos(a * 3.0))
			var v := clampf(1.0 - r / star, 0.0, 1.0)
			img.set_pixel(x, y, Color(1, 0.8, 0.5, v * v))
	return ImageTexture.create_from_image(img)

func _make_hole_tex() -> Texture2D:
	var img := Image.create(32, 32, false, Image.FORMAT_RGBA8)
	for y in 32:
		for x in 32:
			var r := Vector2(x - 15.5, y - 15.5).length() / 16.0
			var a := clampf(1.0 - r, 0.0, 1.0)
			img.set_pixel(x, y, Color(0.02, 0.02, 0.02, pow(a, 0.6)))
	return ImageTexture.create_from_image(img)

func _unhandled_input(event: InputEvent) -> void:
	if dead:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and event.device != InputEvent.DEVICE_ID_EMULATION:
		yaw -= event.relative.x * MOUSE_SENS
		pitch = clampf(pitch - event.relative.y * MOUSE_SENS, -1.45, 1.45)
	elif event is InputEventMouseButton and event.pressed and not Chomu.is_touch() and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and not get_tree().paused:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _physics_process(delta: float) -> void:
	if dead:
		return
	if touch:
		var lk := touch.consume_look()
		yaw -= deg_to_rad(lk.x)
		pitch = clampf(pitch - deg_to_rad(lk.y), -1.45, 1.45)
	rotation.y = yaw
	head.rotation.x = pitch + _recoil
	_recoil = lerpf(_recoil, 0.0, delta * 10.0)

	var input := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var dir := (transform.basis * Vector3(input.x, 0, input.y))
	dir.y = 0
	var crouching := Input.is_action_pressed("crouch")
	_crouch = move_toward(_crouch, 1.0 if crouching else 0.0, delta * 6.0)
	head.position.y = lerpf(1.62, 1.0, _crouch)
	var speed := WALK
	if crouching:
		speed = CROUCH
	elif Input.is_action_pressed("sprint") and input.y < 0.0:
		speed = SPRINT
	if touch and touch.joy_vector.length() > 0.95 and not crouching:
		speed = SPRINT
	var target := dir * speed
	var a := ACCEL if is_on_floor() else AIR_ACCEL
	velocity.x = lerpf(velocity.x, target.x, a * delta)
	velocity.z = lerpf(velocity.z, target.z, a * delta)
	if not is_on_floor():
		velocity.y -= 9.8 * 1.6 * delta
	elif Input.is_action_just_pressed("jump"):
		velocity.y = JUMP
	move_and_slide()

	# head bob + footsteps + gun sway
	var hspeed := Vector2(velocity.x, velocity.z).length()
	if is_on_floor() and hspeed > 0.5:
		_bob += delta * hspeed * 1.6
		_step_t -= delta * hspeed
		if _step_t <= 0.0:
			_step_t = 2.2
			snd_step.pitch_scale = randf_range(0.85, 1.15)
			snd_step.play()
	cam.position.y = sin(_bob * 2.0) * 0.035 * clampf(hspeed / WALK, 0, 1.3)
	var reload_off := Vector3(-0.06, 0.05, 0.02) if _reloading > 0.0 else Vector3.ZERO
	gun.position = gun.position.lerp(GUN_REST + reload_off + Vector3(cos(_bob) * 0.012, sin(_bob * 2.0) * 0.008, _recoil * 0.4), delta * 14.0)

	# weapon
	_fire_cd -= delta
	if _reloading > 0.0:
		if reload_hold >= 0.0:
			_reloading = RELOAD_TIME - reload_hold
		else:
			_reloading -= delta
		# AK-style reload: cant the rifle and lift the mag well into view
		gun.rotation.x = lerpf(gun.rotation.x, -0.12, delta * 10.0)
		gun.rotation.z = lerpf(gun.rotation.z, 0.5, delta * 10.0)
		_animate_mag(RELOAD_TIME - _reloading)
		if _reloading <= 0.0:
			var need := MAG_SIZE - mag
			var take := mini(need, reserve)
			mag += take
			reserve -= take
			ammo_changed.emit(mag, reserve)
	else:
		gun.rotation.x = lerpf(gun.rotation.x, 0.0, delta * 10.0)
		gun.rotation.z = lerpf(gun.rotation.z, 0.0, delta * 10.0)
		_animate_mag(-1.0)
		if Input.is_action_pressed("fire") and _fire_cd <= 0.0:
			_shoot()
		if Input.is_action_just_pressed("reload"):
			reload()

func reload() -> void:
	if _reloading > 0.0 or mag == MAG_SIZE or reserve <= 0:
		return
	_reloading = RELOAD_TIME
	snd_reload.play()

## Magazine out / in: drops 0.15-0.45 s, stays out of view, rises back 0.8-1.15 s.
func _animate_mag(t: float) -> void:
	if mag_node == null:
		return
	var out := 0.0
	if t >= 0.0:
		if t < 0.15: out = 0.0
		elif t < 0.45: out = smoothstep(0.15, 0.45, t)
		elif t < 0.8: out = 1.0
		elif t < 1.15: out = 1.0 - smoothstep(0.8, 1.15, t)
	mag_node.position = mag_rest + Vector3(0, -0.24 * out, 0.05 * out)
	mag_node.rotation.x = -0.35 * out
	mag_node.visible = out < 0.999

func _shoot() -> void:
	if mag <= 0:
		_fire_cd = 0.25
		snd_empty.play()
		reload()
		return
	mag -= 1
	_fire_cd = FIRE_RATE
	ammo_changed.emit(mag, reserve)
	snd_shot.pitch_scale = randf_range(0.93, 1.07)
	snd_shot.play()
	_recoil += 0.018
	yaw += randf_range(-0.003, 0.003)
	show_flash(true, randf_range(5.0, 7.0))
	flash_mesh.rotation.z = randf() * TAU
	get_tree().create_timer(0.05).timeout.connect(func(): show_flash(false))
	# hitscan with a little spread
	var spread := 0.004 if Input.is_action_pressed("aim") else 0.012
	ray.target_position = Vector3(randf_range(-spread, spread) * 200, randf_range(-spread, spread) * 200, -200)
	ray.force_raycast_update()
	if ray.is_colliding():
		var p := ray.get_collision_point()
		var n := ray.get_collision_normal()
		var c := ray.get_collider()
		if c and c.has_method("take_damage"):
			var killed: bool = c.take_damage(DAMAGE, p)
			ChomuFx.burst(get_parent(), p, n, Color(1.0, 0.15, 0.1), 18, 4.0, 0.04, 0.35)
			hit_enemy.emit(killed)
		else:
			ChomuFx.burst(get_parent(), p, n, Color(1.0, 0.65, 0.25), 22, 6.0, 0.03, 0.4)
			ChomuFx.decal(get_parent(), p, n, hole_tex, 0.09)

func take_damage(amount: int, _from: Vector3 = Vector3.ZERO) -> bool:
	if dead or god:
		return false
	hp = maxi(hp - amount, 0)
	hp_changed.emit(hp)
	ChomuFx.shake(cam, 0.25, 0.2)
	if hp == 0:
		dead = true
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		var tw := create_tween()
		tw.tween_property(head, "position:y", 0.3, 0.6)
		tw.parallel().tween_property(head, "rotation:z", 0.6, 0.6)
		died.emit()
	return dead

func add_ammo(n: int) -> void:
	reserve += n
	ammo_changed.emit(mag, reserve)

func heal(n: int) -> void:
	hp = mini(hp + n, 100)
	hp_changed.emit(hp)
