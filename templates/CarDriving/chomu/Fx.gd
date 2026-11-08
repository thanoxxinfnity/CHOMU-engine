class_name ChomuFx
## Small reusable VFX helpers (GPU particles, flashes, camera shake, character fitting).

## One-shot spark / debris burst at a hit point.
static func burst(parent: Node, pos: Vector3, normal: Vector3, color := Color(1.0, 0.65, 0.25), amount := 24, speed := 6.0, size := 0.035, life := 0.45) -> void:
	var p := GPUParticles3D.new()
	p.one_shot = true
	p.amount = amount
	p.lifetime = life
	p.explosiveness = 0.95
	var m := ParticleProcessMaterial.new()
	m.direction = Vector3(0, 0, 1)
	m.spread = 55.0
	m.initial_velocity_min = speed * 0.4
	m.initial_velocity_max = speed
	m.gravity = Vector3(0, -9.8, 0)
	m.scale_min = 0.5
	m.scale_max = 1.2
	var g := Gradient.new()
	g.set_color(0, Color(color, 1.0))
	g.set_color(1, Color(color.darkened(0.6), 0.0))
	var gt := GradientTexture1D.new()
	gt.gradient = g
	m.color_ramp = gt
	p.process_material = m
	var q := QuadMesh.new()
	q.size = Vector2(size, size * 3.0)
	var sm := StandardMaterial3D.new()
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.vertex_color_use_as_albedo = true
	sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	sm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	sm.albedo_color = Color(color.r * 4.0, color.g * 4.0, color.b * 4.0)
	q.material = sm
	p.draw_pass_1 = q
	parent.add_child(p)
	p.global_position = pos + normal * 0.02
	if normal.abs().dot(Vector3.UP) < 0.99:
		p.look_at(p.global_position + normal, Vector3.UP)
	else:
		p.look_at(p.global_position + normal, Vector3.FORWARD)
	p.emitting = true
	p.get_tree().create_timer(life + 0.4).timeout.connect(p.queue_free)

## Short-lived point light flash (muzzle flash, explosion).
static func flash(parent: Node, pos: Vector3, color := Color(1, 0.7, 0.35), energy := 4.0, rng := 5.0, secs := 0.06) -> void:
	var l := OmniLight3D.new()
	l.light_color = color
	l.light_energy = energy
	l.omni_range = rng
	l.shadow_enabled = false
	parent.add_child(l)
	l.global_position = pos
	var tw := l.create_tween()
	tw.tween_property(l, "light_energy", 0.0, secs)
	tw.tween_callback(l.queue_free)

## Bullet-hole style decal.
static func decal(parent: Node, pos: Vector3, normal: Vector3, tex: Texture2D, size := 0.12, secs := 12.0) -> void:
	var d := Decal.new()
	d.texture_albedo = tex
	d.size = Vector3(size, 0.1, size)
	parent.add_child(d)
	d.global_position = pos
	var up := normal.normalized()
	var ref := Vector3.FORWARD if abs(up.dot(Vector3.FORWARD)) < 0.95 else Vector3.RIGHT
	var x := ref.cross(up).normalized()
	var z := x.cross(up).normalized()
	d.global_basis = Basis(x, up, z).rotated(up, randf() * TAU)
	d.get_tree().create_timer(secs).timeout.connect(d.queue_free)

## Trauma-style camera shake: call ChomuFx.shake(cam, 0.4) and keep camera h_offset/v_offset free.
static func shake(cam: Camera3D, amount := 0.3, secs := 0.35) -> void:
	if cam == null:
		return
	var tw := cam.create_tween()
	var steps := int(secs / 0.03)
	for i in steps:
		var k := amount * (1.0 - float(i) / steps)
		tw.tween_property(cam, "h_offset", randf_range(-k, k) * 0.25, 0.03)
		tw.parallel().tween_property(cam, "v_offset", randf_range(-k, k) * 0.25, 0.03)
	tw.tween_property(cam, "h_offset", 0.0, 0.05)
	tw.parallel().tween_property(cam, "v_offset", 0.0, 0.05)

## Scale an imported model so its height equals `height` and its feet sit at y=0.
static func fit_height(node: Node3D, height: float) -> void:
	var aabb := _aabb(node, Transform3D.IDENTITY)
	if aabb.size.y <= 0.0001:
		return
	var s := height / aabb.size.y
	node.scale = Vector3.ONE * s
	node.position.y -= aabb.position.y * s

static func _aabb(n: Node, xf: Transform3D) -> AABB:
	var out := AABB()
	var first := true
	var t := xf
	if n is Node3D:
		t = xf * (n as Node3D).transform
	if n is MeshInstance3D and (n as MeshInstance3D).mesh:
		var a: AABB = t * (n as MeshInstance3D).mesh.get_aabb()
		out = a
		first = false
	for c in n.get_children():
		var ca := _aabb(c, t)
		if ca.size != Vector3.ZERO:
			if first:
				out = ca
				first = false
			else:
				out = out.merge(ca)
	return out

## Find the first AnimationPlayer under a node and mark looping clips.
static func anim_player(n: Node, loops: Array = ["idle", "walk", "sprint", "fall", "drive", "holding-right", "holding-both"]) -> AnimationPlayer:
	var ap: AnimationPlayer = n.find_child("AnimationPlayer", true, false)
	if ap:
		for lib_name in ap.get_animation_library_list():
			var lib := ap.get_animation_library(lib_name)
			for an in lib.get_animation_list():
				if an in loops:
					lib.get_animation(an).loop_mode = Animation.LOOP_LINEAR
	return ap
