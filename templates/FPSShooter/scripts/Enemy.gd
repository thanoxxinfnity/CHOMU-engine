extends CharacterBody3D
## Combat drone enemy: hovers, chases and strafes around the player, fires when it
## has line of sight, sparks + wobbles when hit and crashes when destroyed.
## Built from primitives + PBR so it needs no model file; swap `_build_body()` for your own model.

signal killed(enemy: Node)

@export var speed := 3.2
@export var max_hp := 100
@export var hover_height := 1.7

var hp := 100
var player: Node3D
var dead := false
var _shoot_cd := 1.5
var _strafe := 1.0
var _strafe_t := 0.0
var _t := 0.0
var _body: Node3D
var _ring: MeshInstance3D
var _eye_mat: StandardMaterial3D
var _eye_light: OmniLight3D
var _hp_bar: MeshInstance3D
var _snd_shot: AudioStreamPlayer3D
var _los := RayCast3D.new()
var _wobble := 0.0

func _ready() -> void:
	hp = max_hp
	_t = randf() * 10.0
	collision_layer = 4
	collision_mask = 1 | 2 | 4
	motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	var col := CollisionShape3D.new()
	var sh := SphereShape3D.new()
	sh.radius = 0.55
	col.shape = sh
	add_child(col)
	_build_body()
	_hp_bar = MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(0.9, 0.07)
	_hp_bar.mesh = q
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.albedo_color = Chomu.ORANGE
	m.no_depth_test = true
	_hp_bar.material_override = m
	_hp_bar.position.y = 0.95
	_hp_bar.visible = false
	add_child(_hp_bar)
	_snd_shot = AudioStreamPlayer3D.new()
	_snd_shot.stream = load("res://assets/audio/enemy_shot.wav")
	_snd_shot.unit_size = 8.0
	add_child(_snd_shot)
	_los.collision_mask = 1 | 2
	_los.add_exception(self)
	add_child(_los)
	_strafe = 1.0 if randf() < 0.5 else -1.0

func _build_body() -> void:
	_body = Node3D.new()
	add_child(_body)
	# Metallic PBR: Poly Haven "Metal Plate 02" (CC0) panelled steel, object-space triplanar,
	# gunmetal tint + clearcoat for the shell, a brighter machined variant for the ring / guns.
	var shell := _metal_mat(Color(0.42, 0.45, 0.5), 1.0)
	shell.clearcoat_enabled = true
	shell.clearcoat = 0.5
	shell.clearcoat_roughness = 0.25
	var trim := _metal_mat(Color(0.95, 0.95, 0.97), 0.55)
	trim.uv1_scale = Vector3(4, 4, 4)
	var core := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.42
	sm.height = 0.84
	core.mesh = sm
	core.material_override = shell
	_body.add_child(core)
	_ring = MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.5
	tm.outer_radius = 0.6
	_ring.mesh = tm
	_ring.material_override = trim
	_body.add_child(_ring)
	# armour pods, rotor housings and an antenna (same metal set)
	for s in [-1, 1]:
		var pod := MeshInstance3D.new()
		var pm := BoxMesh.new()
		pm.size = Vector3(0.16, 0.26, 0.46)
		pod.mesh = pm
		pod.material_override = shell
		pod.position = Vector3(s * 0.38, 0.02, 0.0)
		_body.add_child(pod)
		var rotor := MeshInstance3D.new()
		var rm := CylinderMesh.new()
		rm.top_radius = 0.17
		rm.bottom_radius = 0.19
		rm.height = 0.07
		rotor.mesh = rm
		rotor.material_override = trim
		rotor.position = Vector3(s * 0.62, 0.16, 0.18)
		_body.add_child(rotor)
	var ant := MeshInstance3D.new()
	var am := CylinderMesh.new()
	am.top_radius = 0.006
	am.bottom_radius = 0.014
	am.height = 0.32
	ant.mesh = am
	ant.material_override = trim
	ant.position = Vector3(0.12, 0.52, 0.12)
	_body.add_child(ant)
	# eye
	_eye_mat = StandardMaterial3D.new()
	_eye_mat.albedo_color = Color(0.05, 0.02, 0.0)
	_eye_mat.emission_enabled = true
	_eye_mat.emission = Chomu.ORANGE
	_eye_mat.emission_energy_multiplier = 6.0
	var eye := MeshInstance3D.new()
	var es := SphereMesh.new()
	es.radius = 0.13
	es.height = 0.26
	eye.mesh = es
	eye.material_override = _eye_mat
	eye.position = Vector3(0, 0.04, -0.36)
	_body.add_child(eye)
	_eye_light = OmniLight3D.new()
	_eye_light.light_color = Chomu.ORANGE
	_eye_light.light_energy = 1.2
	_eye_light.omni_range = 2.5
	_eye_light.position = Vector3(0, 0.04, -0.6)
	_body.add_child(_eye_light)
	# side guns
	for s in [-1, 1]:
		var g := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.05
		cm.bottom_radius = 0.06
		cm.height = 0.5
		g.mesh = cm
		g.material_override = trim
		g.rotation_degrees.x = 90
		g.position = Vector3(s * 0.45, -0.12, -0.2)
		_body.add_child(g)
	# thruster glow underneath
	var th := MeshInstance3D.new()
	var thm := CylinderMesh.new()
	thm.top_radius = 0.16
	thm.bottom_radius = 0.0
	thm.height = 0.35
	th.mesh = thm
	var thmat := StandardMaterial3D.new()
	thmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	thmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	thmat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	thmat.albedo_color = Color(0.4, 0.7, 1.6, 0.6)
	th.material_override = thmat
	th.position.y = -0.55
	_body.add_child(th)

static var _mats := {}

## Shared per-tint metal material (built once, reused by every drone).
func _metal_mat(tint: Color, rough: float) -> StandardMaterial3D:
	var key := "%s_%s" % [tint.to_html(), rough]
	if _mats.has(key):
		return _mats[key]
	var m := Chomu.pbr("res://assets/tex/metal_plate_02", 2.0, false)
	m.uv1_triplanar = true
	m.uv1_world_triplanar = false
	m.albedo_color = tint
	m.metallic = 1.0
	m.roughness = rough
	m.metallic_specular = 0.6
	_mats[key] = m
	return m

func _physics_process(delta: float) -> void:
	_t += delta
	if dead:
		velocity.y -= 9.8 * delta
		velocity.x *= 0.98
		velocity.z *= 0.98
		_body.rotation.z += delta * 6.0
		var c := move_and_collide(velocity * delta)
		if c:
			_crash()
		return
	if player == null:
		return
	var target := player.global_position + Vector3(0, 1.4, 0)
	var to := target - global_position
	var flat := Vector3(to.x, 0, to.z)
	var dist := flat.length()
	var fwd := flat.normalized() if dist > 0.01 else -global_basis.z
	look_at(global_position + fwd, Vector3.UP)
	_strafe_t -= delta
	if _strafe_t <= 0.0:
		_strafe_t = randf_range(1.5, 3.5)
		_strafe = -_strafe
	var move := Vector3.ZERO
	if dist > 10.0:
		move = fwd
	elif dist < 5.0:
		move = -fwd * 0.7
	move += fwd.cross(Vector3.UP) * _strafe * 0.6
	var v := move.normalized() * speed if move.length() > 0.01 else Vector3.ZERO
	var hy := hover_height + sin(_t * 1.7) * 0.25 - global_position.y
	velocity.x = lerpf(velocity.x, v.x, delta * 4.0)
	velocity.z = lerpf(velocity.z, v.z, delta * 4.0)
	velocity.y = lerpf(velocity.y, hy * 3.0, delta * 4.0)
	move_and_slide()
	# visuals
	_ring.rotation.y += delta * 3.0
	_wobble = move_toward(_wobble, 0.0, delta * 3.0)
	_body.rotation.z = sin(_t * 30.0) * _wobble * 0.5 - velocity.dot(global_basis.x) * 0.06
	_body.rotation.x = velocity.dot(-global_basis.z) * 0.05
	# line of sight + shooting
	_los.target_position = _los.to_local(target)
	_los.force_raycast_update()
	var sees := _los.is_colliding() and _los.get_collider() == player
	_shoot_cd -= delta
	_eye_mat.emission_energy_multiplier = lerpf(_eye_mat.emission_energy_multiplier, 6.0, delta * 5.0)
	if sees and dist < 30.0 and _shoot_cd <= 0.0:
		_shoot_cd = randf_range(0.9, 1.8)
		_eye_mat.emission_energy_multiplier = 18.0
		_snd_shot.play()
		ChomuFx.flash(get_parent(), global_position + fwd * 0.7, Chomu.ORANGE, 2.5, 4.0, 0.06)
		_tracer(global_position + fwd * 0.6, target + Vector3(randf_range(-0.6, 0.6), randf_range(-0.4, 0.4), 0))
		var hit_chance := clampf(0.75 - dist * 0.02, 0.2, 0.7)
		if randf() < hit_chance and player.has_method("take_damage"):
			player.take_damage(randi_range(6, 11), global_position)

func _tracer(a: Vector3, b: Vector3) -> void:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.015
	cm.bottom_radius = 0.015
	cm.height = a.distance_to(b)
	mi.mesh = cm
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(3.0, 1.2, 0.5)
	mi.material_override = m
	get_parent().add_child(mi)
	mi.global_position = (a + b) * 0.5
	var dir := (b - a).normalized()
	var up := Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.99 else Vector3.RIGHT
	mi.global_basis = Basis.looking_at(dir, up) * Basis(Vector3.RIGHT, PI * 0.5)
	get_tree().create_timer(0.05).timeout.connect(mi.queue_free)

func take_damage(amount: int, _at: Vector3 = Vector3.ZERO) -> bool:
	if dead:
		return false
	hp -= amount
	_wobble = 1.0
	_hp_bar.visible = true
	_hp_bar.scale.x = maxf(hp, 0) / float(max_hp)
	_shoot_cd += 0.25
	if hp <= 0:
		_die()
		return true
	return false

func _die() -> void:
	dead = true
	_hp_bar.visible = false
	collision_layer = 0
	collision_mask = 1
	_eye_mat.emission_energy_multiplier = 0.0
	_eye_light.visible = false
	velocity += Vector3(randf_range(-1, 1), 2.0, randf_range(-1, 1))
	ChomuFx.burst(get_parent(), global_position, Vector3.UP, Color(1.0, 0.55, 0.2), 40, 7.0, 0.05, 0.6)
	killed.emit(self)
	get_tree().create_timer(4.0).timeout.connect(_crash)

func _crash() -> void:
	if not is_inside_tree() or is_queued_for_deletion():
		return
	ChomuFx.burst(get_parent(), global_position, Vector3.UP, Color(1.0, 0.45, 0.15), 60, 9.0, 0.07, 0.8)
	ChomuFx.flash(get_parent(), global_position, Color(1, 0.5, 0.2), 8.0, 8.0, 0.35)
	queue_free()
