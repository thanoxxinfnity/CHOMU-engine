class_name ArenaSkills
extends Node
## The three signature effects. Each is a self-contained function you can copy into
## your own game. Particle counts drop automatically on Mobile / Compatibility.

var main: Node3D
var rich := true   # Forward+ (full counts, distortion) vs mobile fallback

func _init(m: Node3D) -> void:
	main = m
	rich = Chomu.is_forward_plus() and Chomu.quality >= Chomu.Quality.HIGH

func _n(full: int) -> int:
	return full if rich else maxi(full / 3, 8)

func _particles(amount: int, life: float, mat: ParticleProcessMaterial, mesh: Mesh, one_shot := true) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = _n(amount)
	p.lifetime = life
	p.one_shot = one_shot
	p.explosiveness = 0.9 if one_shot else 0.0
	p.process_material = mat
	p.draw_pass_1 = mesh
	p.local_coords = false
	return p

func _glow_quad(color: Color, size: float) -> QuadMesh:
	var q := QuadMesh.new()
	q.size = Vector2(size, size)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = _soft_dot()
	m.albedo_color = Color(color.r * 3.0, color.g * 3.0, color.b * 3.0, 1.0)
	q.material = m
	return q

var _dot_tex: Texture2D
func _soft_dot() -> Texture2D:
	if _dot_tex:
		return _dot_tex
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	for y in 64:
		for x in 64:
			var r := Vector2(x - 31.5, y - 31.5).length() / 32.0
			var a := clampf(1.0 - r, 0.0, 1.0)
			img.set_pixel(x, y, Color(1, 1, 1, a * a))
	img.generate_mipmaps()
	_dot_tex = ImageTexture.create_from_image(img)
	return _dot_tex

# ------------------------------------------------------------------ 1. AZURE ORB
## Charges a swirling blue orb in front of the caster, then fires it forward.
func azure_orb(origin: Vector3, forward: Vector3) -> void:
	var root := Node3D.new()
	main.add_child(root)
	root.global_position = origin + forward * 1.2 + Vector3(0, 1.3, 0)
	var shell := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.8
	sm.height = 1.6
	sm.radial_segments = 32
	sm.rings = 16
	shell.mesh = sm
	var om := ShaderMaterial.new()
	om.shader = load("res://shaders/energy_orb.gdshader")
	shell.material_override = om
	shell.scale = Vector3.ONE * 0.05
	root.add_child(shell)
	var light := OmniLight3D.new()
	light.light_color = Color(0.35, 0.65, 1.0)
	light.light_energy = 0.0
	light.omni_range = 9.0
	root.add_child(light)
	# inward-spiralling motes while charging
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 2.2
	pm.radial_accel_min = -14.0
	pm.radial_accel_max = -9.0
	pm.tangential_accel_min = 6.0
	pm.tangential_accel_max = 10.0
	pm.gravity = Vector3.ZERO
	pm.scale_min = 0.4
	pm.scale_max = 1.0
	var g := Gradient.new()
	g.set_color(0, Color(0.6, 0.85, 1.0, 0.0))
	g.add_point(0.3, Color(0.4, 0.7, 1.0, 1.0))
	g.set_color(g.get_point_count() - 1, Color(0.9, 0.95, 1.0, 0.0))
	var gt := GradientTexture1D.new()
	gt.gradient = g
	pm.color_ramp = gt
	var motes := _particles(220, 0.6, pm, _glow_quad(Color(0.4, 0.7, 1.0), 0.12), false)
	root.add_child(motes)
	motes.emitting = true
	main.play_sfx("res://assets/audio/charge.wav")
	var tw := root.create_tween()
	tw.tween_property(shell, "scale", Vector3.ONE * 1.0, 0.9).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(light, "light_energy", 6.0, 0.9)
	await tw.finished
	motes.emitting = false
	main.shake(0.25)
	main.play_sfx("res://assets/audio/whoosh.wav")
	# fly
	var trail_pm := ParticleProcessMaterial.new()
	trail_pm.direction = -forward
	trail_pm.spread = 25.0
	trail_pm.initial_velocity_min = 1.0
	trail_pm.initial_velocity_max = 3.0
	trail_pm.gravity = Vector3.ZERO
	trail_pm.color_ramp = gt
	var trail := _particles(160, 0.5, trail_pm, _glow_quad(Color(0.3, 0.6, 1.0), 0.25), false)
	root.add_child(trail)
	trail.emitting = true
	var start := root.global_position
	var dist := 26.0
	var t := 0.0
	while t < 1.0 and is_instance_valid(root):
		t += main.get_process_delta_time() / 0.9
		root.global_position = start + forward * dist * t
		shell.rotation.y += 0.3
		main.hit_dummies(root.global_position, 1.6, forward * 14.0 + Vector3.UP * 4.0, Color(0.4, 0.7, 1.0))
		await main.get_tree().process_frame
	# implosion burst
	var burst_pm := ParticleProcessMaterial.new()
	burst_pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	burst_pm.emission_sphere_radius = 0.3
	burst_pm.direction = Vector3.UP
	burst_pm.spread = 180.0
	burst_pm.initial_velocity_min = 6.0
	burst_pm.initial_velocity_max = 14.0
	burst_pm.damping_min = 6.0
	burst_pm.damping_max = 9.0
	burst_pm.gravity = Vector3.ZERO
	burst_pm.color_ramp = gt
	var burst := _particles(300, 0.9, burst_pm, _glow_quad(Color(0.5, 0.8, 1.0), 0.3))
	main.add_child(burst)
	burst.global_position = root.global_position
	burst.emitting = true
	main.flash_bloom(1.6, Color(0.7, 0.85, 1.0))
	main.shake(0.5)
	main.play_sfx("res://assets/audio/boom.wav")
	var tw2 := root.create_tween()
	tw2.tween_property(shell, "scale", Vector3.ONE * 3.0, 0.15)
	tw2.tween_property(shell, "scale", Vector3.ONE * 0.01, 0.2)
	tw2.parallel().tween_property(light, "light_energy", 0.0, 0.35)
	tw2.tween_callback(root.queue_free)
	main.get_tree().create_timer(1.5).timeout.connect(burst.queue_free)

# ------------------------------------------------------------------ 2. CRIMSON CLEAVE
## A rapid barrage of crescent slashes in front of the caster + red sparks.
func crimson_cleave(origin: Vector3, forward: Vector3) -> void:
	main.play_sfx("res://assets/audio/slash.wav")
	var right := forward.cross(Vector3.UP).normalized()
	for i in 6:
		var center := origin + forward * (2.5 + i * 0.9) + Vector3(0, 1.2 + randf_range(-0.4, 0.5), 0)
		var roll := randf_range(-1.2, 1.2)
		_one_slash(center, forward, right, roll, 2.4 + randf() * 1.2)
		main.hit_dummies(center, 2.2, forward * 8.0 + Vector3.UP * 2.0, Color(1.0, 0.15, 0.1))
		main.shake(0.12)
		if i % 2 == 0:
			main.play_sfx("res://assets/audio/slash.wav")
		await main.get_tree().create_timer(0.07).timeout
	main.flash_bloom(0.8, Color(1.0, 0.4, 0.3))

func _one_slash(center: Vector3, fwd: Vector3, right: Vector3, roll: float, radius: float) -> void:
	# crescent ribbon mesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var seg := 24
	var arc := deg_to_rad(150.0)
	var w := 0.85
	for s in seg:
		var a0 := -arc * 0.5 + arc * s / seg
		var a1 := -arc * 0.5 + arc * (s + 1) / seg
		var u0 := float(s) / seg
		var u1 := float(s + 1) / seg
		var t0 := sin(u0 * PI)   # thick in the middle, pointed tips
		var t1 := sin(u1 * PI)
		var o0 := Vector3(cos(a0), sin(a0), 0) * radius
		var o1 := Vector3(cos(a1), sin(a1), 0) * radius
		var i0 := Vector3(cos(a0), sin(a0), 0) * (radius - w * t0)
		var i1 := Vector3(cos(a1), sin(a1), 0) * (radius - w * t1)
		for v in [[o0, Vector2(u0, 0)], [o1, Vector2(u1, 0)], [i0, Vector2(u0, 1)], [o1, Vector2(u1, 0)], [i1, Vector2(u1, 1)], [i0, Vector2(u0, 1)]]:
			st.set_uv(v[1])
			st.add_vertex(v[0])
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/slash.gdshader")
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	main.add_child(mi)
	# arc lies in a plane facing the caster, rolled randomly
	var b := Basis(right, Vector3.UP, -fwd).rotated(fwd, roll)
	mi.global_transform = Transform3D(b, center - fwd * radius * 0.6)
	var tw := mi.create_tween()
	tw.tween_method(func(v: float): mat.set_shader_parameter("life", v), 0.0, 1.0, 0.32)
	tw.tween_callback(mi.queue_free)
	# sparks
	var pm := ParticleProcessMaterial.new()
	pm.direction = fwd
	pm.spread = 60.0
	pm.initial_velocity_min = 5.0
	pm.initial_velocity_max = 12.0
	pm.gravity = Vector3(0, -6, 0)
	var g := Gradient.new()
	g.set_color(0, Color(1, 0.8, 0.7))
	g.set_color(1, Color(1, 0.05, 0.02, 0.0))
	var gt := GradientTexture1D.new()
	gt.gradient = g
	pm.color_ramp = gt
	var sp := _particles(40, 0.4, pm, _glow_quad(Color(1, 0.2, 0.1), 0.08))
	main.add_child(sp)
	sp.global_position = center
	sp.emitting = true
	main.get_tree().create_timer(0.8).timeout.connect(sp.queue_free)

# ------------------------------------------------------------------ 3. SANCTUM FIELD (ultimate)
## An expanding sphere swallows the arena: void interior with rings and stars,
## heavy screen shake, bloom spike and colour grade change, then it collapses.
func sanctum_field(origin: Vector3) -> void:
	main.play_sfx("res://assets/audio/domain.wav")
	main.set_grade(true)
	var sphere := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 1.0
	sm.height = 2.0
	sm.radial_segments = 64 if rich else 32
	sm.rings = 32 if rich else 16
	sphere.mesh = sm
	var dm := ShaderMaterial.new()
	dm.shader = load("res://shaders/domain.gdshader")
	sphere.material_override = dm
	sphere.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	main.add_child(sphere)
	sphere.global_position = origin
	sphere.scale = Vector3.ONE * 0.1
	# shockwave ring on the ground
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.92
	tm.outer_radius = 1.0
	tm.rings = 64
	ring.mesh = tm
	var rm := StandardMaterial3D.new()
	rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rm.albedo_color = Color(4.0, 1.2, 0.5)
	ring.material_override = rm
	main.add_child(ring)
	ring.global_position = origin + Vector3(0, 0.05, 0)
	ring.scale = Vector3(0.1, 0.05, 0.1)
	# rising embers inside
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(14, 0.5, 14)
	pm.direction = Vector3.UP
	pm.spread = 10.0
	pm.initial_velocity_min = 1.0
	pm.initial_velocity_max = 3.0
	pm.gravity = Vector3(0, 0.5, 0)
	var g := Gradient.new()
	g.set_color(0, Color(1, 0.5, 0.2, 0.0))
	g.add_point(0.2, Color(1, 0.4, 0.15, 1.0))
	g.set_color(g.get_point_count() - 1, Color(1, 0.2, 0.05, 0.0))
	var gt := GradientTexture1D.new()
	gt.gradient = g
	pm.color_ramp = gt
	var embers := _particles(500, 3.0, pm, _glow_quad(Color(1, 0.4, 0.15), 0.12), false)
	main.add_child(embers)
	embers.global_position = origin
	embers.emitting = true
	var tw := sphere.create_tween()
	tw.tween_property(sphere, "scale", Vector3.ONE * 18.0, 0.7).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(ring, "scale", Vector3(20, 0.05, 20), 0.6).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	main.shake(1.0, 0.9)
	main.flash_bloom(3.0, Color(1.0, 0.6, 0.4))
	await tw.finished
	ring.queue_free()
	# everything inside gets hit repeatedly
	for k in 6:
		main.hit_dummies(origin, 17.0, Vector3.UP * 5.0, Color(1.0, 0.4, 0.15))
		main.shake(0.25)
		await main.get_tree().create_timer(0.45).timeout
	# collapse
	var tw2 := sphere.create_tween()
	tw2.tween_property(sphere, "scale", Vector3.ONE * 0.05, 0.45).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	await tw2.finished
	main.flash_bloom(2.0, Color(1, 1, 1))
	main.shake(0.6)
	main.play_sfx("res://assets/audio/boom.wav")
	sphere.queue_free()
	embers.emitting = false
	main.get_tree().create_timer(3.0).timeout.connect(embers.queue_free)
	main.set_grade(false)
