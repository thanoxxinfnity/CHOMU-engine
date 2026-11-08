extends VehicleBody3D
## Drivable car built on VehicleBody3D + 4 VehicleWheel3D.
## Throttle / brake / steering from InputMap actions (keyboard, gamepad, touch joystick).
## Visual: Khronos "Car Concept" glTF (CC-BY 4.0, see CREDITS.md). The four wheel
## nodes of the model are moved under VehicleWheel3D nodes; the materials are
## rebuilt as car paint / glass / chrome / rubber / emissive lights so they look
## the same on Forward+, Mobile and Compatibility.

@export var model_path := "res://assets/models/car/CarConcept.glb"
@export var paint_color := Color(0.78, 0.2, 0.03)   # deep CHoMU orange, metallic
@export var max_engine_force := 8600.0
@export var max_brake := 110.0
@export var max_steer := 0.5
@export var top_speed_kmh := 230.0

const WHEELS := ["WheelFrontL", "WheelFrontR", "WheelRearL", "WheelRearR"]

var touch: ChomuTouchControls
var speed_kmh := 0.0
var accel := 0.0          # forward acceleration in m/s^2 (camera uses it)
var rpm := 0.0
var gear := 1
var wheels: Array[VehicleWheel3D] = []
var headlights: Array[SpotLight3D] = []
var _steer := 0.0
var _last_speed := 0.0
var _engine: AudioStreamPlayer3D
var _skid: AudioStreamPlayer3D
var _impact: AudioStreamPlayer3D
var _brake_mat: StandardMaterial3D

func _ready() -> void:
	mass = 1450.0
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0, 0.38, 0.05)
	collision_layer = 2
	collision_mask = 1 | 4
	contact_monitor = true
	max_contacts_reported = 4
	body_entered.connect(_on_hit)
	_build_model()
	_build_collision()
	_build_lights()
	_build_audio()
	apply_quality()
	Chomu.quality_changed.connect(func(_q): apply_quality())

# ------------------------------------------------------------------ model
func _build_model() -> void:
	var model: Node3D = (load(model_path) as PackedScene).instantiate()
	model.name = "Body"
	add_child(model)
	# body basis of the model (Z-up source -> Y-up), used for the wheel visuals
	var body_node: Node3D = model.find_child("BodyUnderside", true, false)
	var body_basis := (global_transform.affine_inverse() * body_node.global_transform).basis if body_node else Basis()
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		_restyle(mi as MeshInstance3D)
	for wn in WHEELS:
		var src: Node3D = model.find_child(wn, true, false)
		if src == null:
			continue
		var local := global_transform.affine_inverse() * src.global_transform
		var front: bool = wn.begins_with("WheelFront")
		var w := VehicleWheel3D.new()
		w.name = wn
		w.position = local.origin + Vector3(0, 0.1, 0)
		w.use_as_steering = front
		w.use_as_traction = not front   # rear-wheel drive
		w.wheel_radius = 0.384
		w.wheel_rest_length = 0.16
		w.suspension_travel = 0.2
		w.suspension_stiffness = 40.0
		w.suspension_max_force = 12000.0
		w.damping_compression = 2.0
		w.damping_relaxation = 2.6
		w.wheel_friction_slip = 3.2 if front else 2.9
		w.wheel_roll_influence = 0.06
		add_child(w)
		src.get_parent().remove_child(src)
		# drop the source pose (front wheels are modelled steered 30 deg); keep the axle along X
		src.transform = Transform3D(body_basis, Vector3.ZERO)
		w.add_child(src)
		wheels.append(w)

## Material overrides by glTF material name.
func _restyle(mi: MeshInstance3D) -> void:
	if mi.mesh == null:
		return
	for s in mi.mesh.get_surface_count():
		var src := mi.mesh.surface_get_material(s)
		var n := src.resource_name if src else ""
		var m: StandardMaterial3D = null
		if src is StandardMaterial3D:
			m = (src as StandardMaterial3D).duplicate()
		else:
			m = StandardMaterial3D.new()
		match n:
			"Glass":
				m = StandardMaterial3D.new()
				m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				m.albedo_color = Color(0.03, 0.04, 0.05, 0.42)
				m.metallic = 0.0
				m.roughness = 0.03
				m.metallic_specular = 0.9
				m.cull_mode = BaseMaterial3D.CULL_BACK
			"Paint 1 Carmine":
				m.albedo_color = paint_color
				m.metallic = 0.65
				m.roughness = 0.32
				m.clearcoat_enabled = true
				m.clearcoat = 1.0
				m.clearcoat_roughness = 0.04
				m.ao_light_affect = 0.0
			"Paint 2 Carmine":
				m.albedo_color = Color(0.035, 0.035, 0.038)
				m.metallic = 0.7
				m.roughness = 0.3
				m.clearcoat_enabled = true
				m.clearcoat = 1.0
				m.clearcoat_roughness = 0.05
			"Rim2", "Mirror", "Hardware":   # chrome / polished metal
				m.albedo_color = Color(0.92, 0.92, 0.94) if n != "Hardware" else Color(0.55, 0.56, 0.58)
				m.metallic = 1.0
				m.roughness = 0.06 if n != "Hardware" else 0.3
			"Tireside", "Tiretread":        # rubber
				m.metallic = 0.0
				m.roughness = 0.88
				m.metallic_specular = 0.3
				if m.albedo_texture == null:
					m.albedo_color = Color(0.03, 0.03, 0.03)
			"Headlight":
				m.albedo_color = Color(0.9, 0.9, 0.9)
				m.emission_enabled = true
				m.emission = Color(1.0, 0.96, 0.9)
				m.emission_energy_multiplier = 5.0
			"Brakelight":
				m.albedo_color = Color(0.25, 0.0, 0.0)
				m.emission_enabled = true
				m.emission = Color(1.0, 0.04, 0.02)
				m.emission_energy_multiplier = 0.6
				_brake_mat = m
			"Signallight":
				m.albedo_color = Color(0.3, 0.12, 0.0)
				m.emission_enabled = true
				m.emission = Color(1.0, 0.45, 0.05)
				m.emission_energy_multiplier = 0.3
			"Brake":
				m.albedo_color = Chomu.ORANGE
				m.roughness = 0.35
			_:
				m = null
		if m:
			mi.set_surface_override_material(s, m)

func _build_collision() -> void:
	# low box for the body + a narrower one for the cabin (car is ~2.2 x 1.25 x 4.5 m)
	var col := CollisionShape3D.new()
	var bx := BoxShape3D.new()
	bx.size = Vector3(1.95, 0.5, 4.3)
	col.shape = bx
	col.position = Vector3(0, 0.5, 0.1)
	add_child(col)
	var col2 := CollisionShape3D.new()
	var bx2 := BoxShape3D.new()
	bx2.size = Vector3(1.45, 0.4, 2.0)
	col2.shape = bx2
	col2.position = Vector3(0, 0.95, -0.15)
	add_child(col2)

func _build_lights() -> void:
	for sx in [-0.66, 0.66]:
		var hl := SpotLight3D.new()
		hl.position = Vector3(sx, 0.68, 2.2)
		hl.rotation_degrees = Vector3(-5, 180, 0)
		hl.spot_range = 55.0
		hl.spot_angle = 30.0
		hl.spot_angle_attenuation = 0.6
		hl.light_energy = 6.0
		hl.light_color = Color(1, 0.95, 0.86)
		hl.light_size = 0.05
		hl.shadow_bias = 0.04
		add_child(hl)
		headlights.append(hl)
	if _brake_mat == null:   # model without a Brakelight material: small emissive bars
		_brake_mat = StandardMaterial3D.new()
		_brake_mat.albedo_color = Color(0.3, 0.0, 0.0)
		_brake_mat.emission_enabled = true
		_brake_mat.emission = Color(1, 0.05, 0.02)

## Headlight shadows on Forward+ (Medium and up); off on Mobile / Compatibility.
func apply_quality() -> void:
	var fp := Chomu.is_forward_plus()
	for i in headlights.size():
		var hl := headlights[i]
		hl.shadow_enabled = fp and Chomu.quality >= Chomu.Quality.MEDIUM
		hl.light_energy = 6.0 if fp else 3.5
		# Mobile has a per-object light limit: keep only one headlight casting there
		hl.visible = fp or i == 0 or Chomu.renderer() == "gl_compatibility"

func _build_audio() -> void:
	_engine = AudioStreamPlayer3D.new()
	var st: AudioStreamWAV = (load("res://assets/audio/engine.wav") as AudioStreamWAV).duplicate()
	st.loop_mode = AudioStreamWAV.LOOP_FORWARD
	st.loop_begin = 0
	st.loop_end = int(st.get_length() * st.mix_rate)
	_engine.stream = st
	_engine.volume_db = -6.0
	_engine.unit_size = 10.0
	add_child(_engine)
	_engine.play()
	_skid = AudioStreamPlayer3D.new()
	var sk: AudioStreamWAV = (load("res://assets/audio/skid.wav") as AudioStreamWAV).duplicate()
	sk.loop_mode = AudioStreamWAV.LOOP_FORWARD
	sk.loop_end = int(sk.get_length() * sk.mix_rate)
	_skid.stream = sk
	_skid.volume_db = -80.0
	add_child(_skid)
	_skid.play()
	_impact = AudioStreamPlayer3D.new()
	_impact.stream = load("res://assets/audio/impact.wav")
	add_child(_impact)

# ------------------------------------------------------------------ driving
func _physics_process(delta: float) -> void:
	var fwd_speed := linear_velocity.dot(global_basis.z)
	speed_kmh = absf(fwd_speed) * 3.6
	accel = lerpf(accel, (fwd_speed - _last_speed) / maxf(delta, 0.001), clampf(delta * 4.0, 0, 1))
	_last_speed = fwd_speed
	var throttle := Input.get_action_strength("move_forward")
	var reverse := Input.get_action_strength("move_back")
	var steer_in := Input.get_action_strength("move_left") - Input.get_action_strength("move_right")
	var handbrake := Input.is_action_pressed("brake")
	# steering gets tighter at speed
	var steer_limit := max_steer * lerpf(1.0, 0.32, clampf(speed_kmh / 170.0, 0, 1))
	_steer = move_toward(_steer, steer_in * steer_limit, delta * 2.6)
	steering = _steer
	var force := 0.0
	var brk := 0.0
	if throttle > 0.05:
		if fwd_speed < -1.0:
			brk = max_brake * throttle
		elif speed_kmh < top_speed_kmh:
			force = max_engine_force * throttle * lerpf(1.0, 0.45, speed_kmh / top_speed_kmh)
	if reverse > 0.05:
		if fwd_speed > 1.0:
			brk = max_brake * reverse
		elif speed_kmh < 40.0:
			force = -max_engine_force * 0.5 * reverse
	for w in wheels:
		if not w.use_as_steering:
			w.brake = max_brake * 1.5 if handbrake else 0.0
			w.wheel_friction_slip = 1.4 if handbrake else 2.9
	engine_force = force
	brake = brk if not handbrake else 0.0
	if throttle < 0.05 and reverse < 0.05 and not handbrake:
		brake = 2.0  # engine braking
	_brake_mat.emission_energy_multiplier = 6.0 if (brk > 0.0 or handbrake) else 0.6
	# fake gearbox for RPM / sound
	var ratios := [0.0, 45.0, 80.0, 118.0, 158.0, 195.0, 999.0]
	gear = 1
	while gear < 6 and speed_kmh > ratios[gear]:
		gear += 1
	var lo: float = ratios[gear - 1]
	var hi: float = minf(ratios[gear], top_speed_kmh)
	rpm = lerpf(rpm, clampf(0.25 + 0.75 * (speed_kmh - lo) / maxf(hi - lo, 1.0), 0.2, 1.0) if throttle > 0.05 else 0.2 + speed_kmh / top_speed_kmh * 0.4, delta * 6.0)
	_engine.pitch_scale = 0.7 + rpm * 1.6
	# skid sound from lateral slip
	var lateral := absf(linear_velocity.dot(global_basis.x))
	var slip := clampf((lateral - 3.0) / 8.0, 0.0, 1.0)
	if handbrake and speed_kmh > 20.0:
		slip = maxf(slip, 0.7)
	_skid.volume_db = lerpf(-60.0, -6.0, slip)

func _on_hit(_b: Node) -> void:
	if linear_velocity.length() > 6.0 and not _impact.playing:
		_impact.play()

func reset_upright() -> void:
	var y := global_rotation.y
	global_transform = Transform3D(Basis(Vector3.UP, y), global_position + Vector3(0, 1.5, 0))
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
