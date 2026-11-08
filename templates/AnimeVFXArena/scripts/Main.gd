extends Node3D
## Anime VFX Arena: toon-shaded hero in a stylised arena with three signature
## effects (Azure Orb, Crimson Cleave, Sanctum Field) and training dummies.
## Original designs; all VFX are GPU particles + shaders made in this project.

const PlayerScript := preload("res://scripts/Player.gd")

var player: CharacterBody3D
var hud: ChomuHUD
var touch: ChomuTouchControls
var env: Environment
var sun: DirectionalLight3D
var rim: DirectionalLight3D
var skills: ArenaSkills
var dummies: Array[Node3D] = []
var _cd := {"skill_1": 0.0, "skill_2": 0.0, "skill_3": 0.0}
const COOLDOWN := {"skill_1": 2.5, "skill_2": 1.5, "skill_3": 9.0}
var _shake := 0.0
var _shake_t := 0.0
var _base_glow := 0.8
var _cd_labels := {}
var _sfx: Array[AudioStreamPlayer] = []
var _toon_mat: ShaderMaterial

func _ready() -> void:
	_build_world()
	_build_arena()
	player = PlayerScript.new()
	add_child(player)
	player.global_position = Vector3(0, 0.1, 8)
	_toonify(player.model)
	skills = ArenaSkills.new(self)
	add_child(skills)
	for i in 6:
		_spawn_dummy(Vector3(cos(i * TAU / 6.0) * 7.0, 0, sin(i * TAU / 6.0) * 7.0 - 4.0))
	touch = ChomuTouchControls.new()
	touch.buttons = [{"action": "skill_2", "label": "SLASH", "size": 1.3}, {"action": "jump", "label": "JUMP"},
		{"action": "skill_1", "label": "ORB", "size": 1.1}, {"action": "skill_3", "label": "FIELD", "size": 1.1}]
	add_child(touch)
	player.touch = touch
	for i in 4:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_sfx.append(p)
	_build_hud()

func _build_world() -> void:
	var we := WorldEnvironment.new()
	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sm := ShaderMaterial.new()
	sm.shader = load("res://shaders/sky_anime.gdshader")
	sky.sky_material = sm
	sky.radiance_size = Sky.RADIANCE_SIZE_64
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.45, 0.6, 0.85)
	env.ambient_light_energy = 0.5
	we.environment = env
	add_child(we)
	sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-30, 150, 0)
	sun.light_color = Color(1.0, 0.8, 0.58)   # warm orange key
	sun.light_energy = 1.3
	sun.shadow_enabled = true
	add_child(sun)
	# cool teal rim / back light: no shadows, catches silhouettes from behind (drives the toon rim term)
	rim = DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-18, -25, 0)
	rim.light_color = Color(0.55, 0.95, 1.0)
	rim.light_energy = 0.9
	rim.light_specular = 0.2
	rim.shadow_enabled = false
	add_child(rim)
	_apply_quality()
	Chomu.quality_changed.connect(func(_q): _apply_quality())

func _apply_quality() -> void:
	Chomu.apply_environment(env, {"glow": 0.8, "bloom": 0.08, "glow_threshold": 0.9, "additive_glow": true,
		"force_glow": true, "sdfgi": false, "ssr": false, "fog_density": 0.004, "fog_color": Color(0.7, 0.85, 1.0),
		"exposure": 1.0, "saturation": 1.2, "contrast": 1.08})
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	_base_glow = env.glow_intensity
	Chomu.apply_sun(sun, 60.0)

# ------------------------------------------------------------------ toon look
func _toon_material(tex: Texture2D, tint := Color.WHITE) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/toon.gdshader")
	m.set_shader_parameter("albedo_tex", tex)
	m.set_shader_parameter("tint", tint)
	var ol := ShaderMaterial.new()
	ol.shader = load("res://shaders/outline.gdshader")
	m.next_pass = ol
	return m

## Anime look for the imported character: each surface keeps its own albedo texture but
## goes through the toon shader; outfit and hair are gradient-mapped to the arena palette
## (blue / teal / orange / white), skin and eyes keep their texture colours.
const PALETTE := {
	"MI_Peasant": [Color(0.06, 0.16, 0.42), Color(0.92, 0.96, 1.0)],   # navy -> white outfit
	"MI_Hair_2": [Color(0.02, 0.22, 0.3), Color(0.35, 0.95, 0.9)],     # deep teal -> bright teal
}
func _toonify(n: Node) -> void:
	for node in n.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.mesh == null:
			continue
		var outline := not (mi.name.begins_with("Eye"))
		for s in mi.mesh.get_surface_count():
			var src := mi.mesh.surface_get_material(s)
			var tex: Texture2D = null
			var mname := ""
			if src is BaseMaterial3D:
				tex = (src as BaseMaterial3D).albedo_texture
				mname = src.resource_name
			if tex == null:
				tex = _flat_tex(Color.WHITE)
			var m := _toon_material(tex)
			m.set_shader_parameter("rim_color", Chomu.ORANGE.lerp(Color.WHITE, 0.25))
			m.set_shader_parameter("rim_amount", 0.62)
			m.set_shader_parameter("specular_amount", 0.15)
			if PALETTE.has(mname):
				m.set_shader_parameter("ramp_mix", 1.0)
				m.set_shader_parameter("ramp_dark", PALETTE[mname][0])
				m.set_shader_parameter("ramp_light", PALETTE[mname][1])
			if outline:
				(m.next_pass as ShaderMaterial).set_shader_parameter("width", 0.008)
			else:
				m.next_pass = null
			mi.set_surface_override_material(s, m)
		if _toon_mat == null:
			_toon_mat = mi.get_surface_override_material(0)

func _flat_tex(c: Color) -> Texture2D:
	var img := Image.create(4, 4, false, Image.FORMAT_RGB8)
	img.fill(c)
	return ImageTexture.create_from_image(img)

func _build_arena() -> void:
	# stone floor: radial flagstones with painted orange + teal rings (toon shaded)
	var ground := StaticBody3D.new()
	var gm := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 22.0
	cyl.bottom_radius = 23.0
	cyl.height = 1.0
	cyl.radial_segments = 64
	gm.mesh = cyl
	var floor_img := Image.create(512, 512, false, Image.FORMAT_RGB8)
	for y in 512:
		for x in 512:
			var p := Vector2(x - 255.5, y - 255.5) / 256.0
			var r := p.length()
			var ang := atan2(p.y, p.x) / TAU + 0.5
			var ring_i := int(r * 8.0)
			var seg := int(ang * float(8 + ring_i * 6) + ring_i * 0.37)
			var c := Color(0.62, 0.62, 0.64).darkened(0.07 * float((seg + ring_i) % 3))
			var fr := fmod(r * 8.0, 1.0)
			var fa := fmod(ang * float(8 + ring_i * 6) + ring_i * 0.37, 1.0)
			if fr < 0.03 or fa < 0.03:
				c = Color(0.36, 0.37, 0.42)   # mortar
			if absf(r - 0.42) < 0.012:
				c = Color(1.0, 0.55, 0.2)   # orange inner ring
			elif absf(r - 0.7) < 0.008:
				c = Color(0.3, 0.9, 0.9)    # teal outer ring
			floor_img.set_pixel(x, y, c)
	floor_img.generate_mipmaps()
	var fm := _toon_material(ImageTexture.create_from_image(floor_img))
	fm.next_pass = null
	fm.set_shader_parameter("detail_tex", load("res://assets/tex/stone_grain.jpg"))
	fm.set_shader_parameter("detail_strength", 0.6)
	fm.set_shader_parameter("detail_world", true)
	fm.set_shader_parameter("detail_scale", 4.0)  # one grain tile per 4 m
	fm.set_shader_parameter("specular_amount", 0.0)
	fm.set_shader_parameter("rim_amount", 2.0)
	gm.material_override = fm
	ground.add_child(gm)
	var col := CollisionShape3D.new()
	var cs := CylinderShape3D.new()
	cs.radius = 22.0
	cs.height = 1.0
	col.shape = cs
	ground.add_child(col)
	add_child(ground)
	ground.position.y = -0.5
	var stone := _toon_material(_flat_tex(Color(0.7, 0.72, 0.76)))
	stone.set_shader_parameter("specular_amount", 0.0)
	stone.set_shader_parameter("detail_tex", load("res://assets/tex/stone_grain.jpg"))
	stone.set_shader_parameter("detail_strength", 0.55)
	stone.set_shader_parameter("detail_world", true)
	stone.set_shader_parameter("detail_scale", 3.0)
	stone.set_shader_parameter("rim_color", Color(0.6, 0.95, 1.0))
	# raised stone ring around the fighting area (two stepped torus curbs, trimesh collision)
	for ring in [[19.6, 21.4, 0.55], [20.4, 22.2, 0.3]]:
		var rb := StaticBody3D.new()
		var rmi := MeshInstance3D.new()
		var tor := TorusMesh.new()
		tor.inner_radius = ring[0]
		tor.outer_radius = ring[1]
		tor.rings = 96
		tor.ring_segments = 10
		rmi.mesh = tor
		rmi.material_override = stone
		rmi.scale = Vector3(1, ring[2], 1)
		rb.add_child(rmi)
		var rc := CollisionShape3D.new()
		rc.shape = tor.create_trimesh_shape()
		rc.scale = rmi.scale
		rb.add_child(rc)
		add_child(rb)
	# six stone pillars on the ring, each with a base, capital and a glowing rune
	var rune_cols := [Color(0.4, 2.6, 2.6), Color(3.0, 1.3, 0.35)]
	for i in 6:
		var a := TAU * i / 6.0 + TAU / 12.0
		var sb := StaticBody3D.new()
		sb.position = Vector3(cos(a) * 17.0, 0, sin(a) * 17.0)
		add_child(sb)
		for part in [[0.0, 0.6, 1.25, 1.35], [0.6, 6.4, 0.7, 0.85], [7.0, 0.7, 1.2, 0.95]]:
			var mi := MeshInstance3D.new()
			var pm := CylinderMesh.new()
			pm.height = part[1]
			pm.top_radius = part[2]
			pm.bottom_radius = part[3]
			pm.radial_segments = 8 if part[1] < 1.0 else 12
			mi.mesh = pm
			mi.material_override = stone
			mi.position.y = part[0] + part[1] * 0.5
			sb.add_child(mi)
		var pc := CollisionShape3D.new()
		var ps := CylinderShape3D.new()
		ps.radius = 0.9
		ps.height = 7.7
		pc.shape = ps
		pc.position.y = 3.85
		sb.add_child(pc)
		var rune := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.25, 1.4, 0.05)
		rune.mesh = bm
		var rm := StandardMaterial3D.new()
		rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		rm.albedo_color = rune_cols[i % 2]
		rune.material_override = rm
		sb.add_child(rune)
		rune.global_position = sb.global_position + (-sb.global_position.normalized()) * 0.74 + Vector3(0, 3.2, 0)
		rune.look_at(Vector3(0, 3.2, 0), Vector3.UP)

func _spawn_dummy(pos: Vector3) -> void:
	var d := RigidBody3D.new()
	d.mass = 40.0
	d.position = pos
	var mi := MeshInstance3D.new()
	var cap := CapsuleMesh.new()
	cap.radius = 0.45
	cap.height = 1.8
	mi.mesh = cap
	mi.position.y = 0.9
	var m := _toon_material(_flat_tex(Color(0.95, 0.85, 0.6)))
	mi.material_override = m
	d.add_child(mi)
	var head := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.32
	sm.height = 0.64
	head.mesh = sm
	head.position.y = 2.05
	head.material_override = m
	d.add_child(head)
	var col := CollisionShape3D.new()
	var cs := CapsuleShape3D.new()
	cs.radius = 0.45
	cs.height = 1.8
	col.shape = cs
	col.position.y = 0.9
	d.add_child(col)
	var col2 := CollisionShape3D.new()
	var ss := SphereShape3D.new()
	ss.radius = 0.32
	col2.shape = ss
	col2.position.y = 2.05
	d.add_child(col2)
	d.set_meta("home", pos)
	d.set_meta("mat", m)
	add_child(d)
	dummies.append(d)

func hit_dummies(at: Vector3, radius: float, impulse: Vector3, color: Color) -> void:
	for d in dummies:
		if not is_instance_valid(d):
			continue
		var c: Vector3 = d.global_position + Vector3(0, 1, 0)
		if c.distance_to(at) < radius:
			var rb := d as RigidBody3D
			if rb.get_meta("last_hit", 0.0) + 0.15 > Time.get_ticks_msec() / 1000.0:
				continue
			rb.set_meta("last_hit", Time.get_ticks_msec() / 1000.0)
			rb.apply_central_impulse(impulse * rb.mass * 0.15)
			rb.apply_torque_impulse(Vector3(randf_range(-1, 1), 0, randf_range(-1, 1)) * 30.0)
			var m: ShaderMaterial = rb.get_meta("mat")
			m.set_shader_parameter("emission_boost", 3.0)
			m.set_shader_parameter("tint", Color(color.r + 0.5, color.g + 0.5, color.b + 0.5))
			get_tree().create_timer(0.12).timeout.connect(func():
				m.set_shader_parameter("emission_boost", 0.0)
				m.set_shader_parameter("tint", Color.WHITE))
			ChomuFx.burst(self, c, (c - at).normalized(), color, 20, 6.0, 0.06, 0.4)
			play_sfx("res://assets/audio/hit.wav", -6.0)

# ------------------------------------------------------------------ feedback helpers
func play_sfx(path: String, db := 0.0) -> void:
	for p in _sfx:
		if not p.playing:
			p.stream = load(path)
			p.volume_db = db
			p.play()
			return

func shake(amount: float, secs := 0.35) -> void:
	_shake = maxf(_shake, amount)
	_shake_t = maxf(_shake_t, secs)

func flash_bloom(strength: float, _tint: Color) -> void:
	env.glow_intensity = _base_glow + strength
	env.adjustment_brightness = 1.0 + strength * 0.15

func set_grade(domain: bool) -> void:
	var tw := create_tween()
	tw.tween_property(env, "adjustment_saturation", 0.55 if domain else 1.2, 0.4)
	tw.parallel().tween_property(env, "adjustment_contrast", 1.35 if domain else 1.08, 0.4)
	tw.parallel().tween_property(sun, "light_energy", 0.35 if domain else 1.3, 0.4)

func _process(delta: float) -> void:
	env.glow_intensity = lerpf(env.glow_intensity, _base_glow, delta * 4.0)
	env.adjustment_brightness = lerpf(env.adjustment_brightness, 1.0, delta * 4.0)
	if _shake_t > 0.0:
		_shake_t -= delta
		var k := _shake * clampf(_shake_t / 0.35, 0.0, 1.0)
		player.cam.h_offset = randf_range(-k, k) * 0.3
		player.cam.v_offset = randf_range(-k, k) * 0.3
	else:
		player.cam.h_offset = 0.0
		player.cam.v_offset = 0.0
	for k in _cd:
		_cd[k] = maxf(_cd[k] - delta, 0.0)
		if _cd_labels.has(k):
			_cd_labels[k].text = ("%s  %.1fs" % [_cd_labels[k].get_meta("name"), _cd[k]]) if _cd[k] > 0.0 else ("%s  READY" % _cd_labels[k].get_meta("name"))
	for key in ["skill_1", "skill_2", "skill_3"]:
		if Input.is_action_just_pressed(key):
			cast(key)
	# dummies slowly walk back home and stand up
	for d in dummies:
		var rb := d as RigidBody3D
		if rb.global_position.y < -5.0:
			rb.global_position = rb.get_meta("home") + Vector3(0, 2, 0)
			rb.linear_velocity = Vector3.ZERO

## Fire a skill by action name (also used by the screenshot driver).
func cast(key: String) -> void:
	if _cd[key] > 0.0:
		return
	_cd[key] = COOLDOWN[key]
	_cast_anim()
	var fwd: Vector3 = player.model.global_basis.z
	fwd.y = 0
	fwd = fwd.normalized()
	match key:
		"skill_1":
			skills.azure_orb(player.global_position, fwd)
		"skill_2":
			skills.crimson_cleave(player.global_position, fwd)
		"skill_3":
			skills.sanctum_field(player.global_position)

func _cast_anim() -> void:
	player.attack()

func _build_hud() -> void:
	hud = ChomuHUD.new("Anime VFX Arena")
	add_child(hud)
	var p := PanelContainer.new()
	p.position = Vector2(16, 70)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var vb := VBoxContainer.new()
	p.add_child(vb)
	for pair in [["skill_1", "[1] AZURE ORB", Color(0.5, 0.75, 1.0)], ["skill_2", "[2] CRIMSON CLEAVE", Color(1.0, 0.4, 0.35)], ["skill_3", "[3] SANCTUM FIELD", Chomu.ORANGE]]:
		var l := Chomu.label(pair[1], 18, pair[2])
		l.set_meta("name", pair[1])
		vb.add_child(l)
		_cd_labels[pair[0]] = l
	hud.root.add_child(p)

# ------------------------------------------------------------------ screenshots (CI)
func shot_count() -> int:
	return 2

func shot_wait() -> int:
	return 2

func shot_pose(i: int) -> void:
	Engine.time_scale = 1.0
	player.global_position = Vector3(0, 0.1, 9)
	player.model.rotation.y = PI
	player.cam_yaw = deg_to_rad(-25)
	player.cam_pitch = -0.2
	player.spring.spring_length = 4.2
	_cd = {"skill_1": 0.0, "skill_2": 0.0, "skill_3": 0.0}
	# shot 1: Azure Orb charging next to the hero; shot 2: Sanctum Field over the arena
	var key: String = ["skill_1", "skill_3"][i]
	var hold: float = [0.8, 0.9][i]
	if i == 1:
		player.cam_pitch = -0.32
		player.spring.spring_length = 7.5
	await get_tree().create_timer(0.3).timeout
	cast(key)
	await get_tree().create_timer(hold).timeout
	Engine.time_scale = 0.02   # freeze the effect for the capture
