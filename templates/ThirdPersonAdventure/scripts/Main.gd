extends Node3D
## Third-Person Adventure template: hilly meadow with ancient ruins, an animated
## hero with spring-arm camera and glowing collectibles. Built in code so each
## piece is easy to find; replace any block with your own scenes.

const PlayerScript := preload("res://scripts/Player.gd")
const TOTAL_GEMS := 12

var player: CharacterBody3D
var terrain: ChomuTerrain
var hud: ChomuHUD
var touch: ChomuTouchControls
var env: Environment
var sun: DirectionalLight3D
var collected := 0
var m_brick: StandardMaterial3D
var _gem_label: Label
var _win: PanelContainer
var _snd_pick: AudioStreamPlayer
var _gems: Array[Node3D] = []
var _time := 0.0

func _ready() -> void:
	_build_world()
	terrain = ChomuTerrain.new()
	terrain.size = 160.0
	terrain.resolution = 128
	terrain.height_scale = 10.0
	terrain.flat_radius = 26.0
	terrain.material = ChomuTerrain.make_material("res://assets/tex/grass", "res://assets/tex/dirt", "res://assets/tex/rock", 0.22)
	terrain.material.set_shader_parameter("grass_tint", Color(0.66, 0.8, 0.46))
	terrain.material.set_shader_parameter("macro_strength", 0.55)
	terrain.material.set_shader_parameter("dry_tint", Color(1.04, 0.98, 0.82))
	add_child(terrain)
	_build_ruins()
	_scatter()
	_spawn_gems()
	player = PlayerScript.new()
	player.position = Vector3(0, 0.5, 14)
	add_child(player)
	touch = ChomuTouchControls.new()
	touch.buttons = [{"action": "jump", "label": "JUMP", "size": 1.35}, {"action": "sprint", "label": "RUN"},
		{"action": "interact", "label": "USE"}]
	add_child(touch)
	player.touch = touch
	_build_hud()

func _build_world() -> void:
	var we := WorldEnvironment.new()
	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = Chomu.hdri_sky("res://assets/sky/sky.hdr", 1.0)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.6
	env.ambient_light_sky_contribution = 1.0
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	we.environment = env
	add_child(we)
	sun = DirectionalLight3D.new()
	# 1.5.1: sun direction + colour measured from the HDRI (Kloofendal 48d: elevation 48 deg)
	sun.rotation_degrees = Vector3(-47.9, -34.3, 0)
	sun.light_color = Color(1.0, 0.96, 0.88)
	sun.light_energy = 1.35
	add_child(sun)
	_apply_quality()
	Chomu.quality_changed.connect(func(_q): _apply_quality())

## Forward+: AgX tonemapping, SDFGI, SSAO + SSIL, SSR, volumetric fog, TAA.
## Mobile / Compatibility: ACES/AgX + classic depth fog + glow (the screen-space
## and GI features are switched off by Chomu.apply_environment automatically).
func _apply_quality() -> void:
	Chomu.apply_environment(env, {"fog_color": Color(0.66, 0.74, 0.86), "fog_density": 0.0016,
		"vol_fog": 0.008, "vol_length": 140.0, "vol_sky": 0.15, "fog_sky": 0.15, "glow": 0.35, "exposure": 0.92,
		"saturation": 1.08, "contrast": 1.1, "sdfgi": true, "ssr": true, "gi_energy": 1.1})
	if Chomu.is_forward_plus():
		env.sdfgi_min_cell_size = 0.25
		env.sdfgi_y_scale = Environment.SDFGI_Y_SCALE_75_PERCENT
		env.ssao_detail = 0.6
		env.ssr_fade_in = 0.15
		env.ssr_depth_tolerance = 0.3
	else:
		# Mobile fallback: brighter ambient instead of GI, cheaper fog
		env.ambient_light_energy = 1.25
		env.fog_density = 0.002
	Chomu.apply_sun(sun, 140.0)

# ------------------------------------------------------------------ level
func _build_ruins() -> void:
	m_brick = Chomu.pbr("res://assets/tex/brick", 1.0, true)
	m_brick.uv1_scale = Vector3(0.35, 0.35, 0.35)
	# central temple: base, steps, columns, broken roof
	_block(Vector3(0, 0.4, -6), Vector3(16, 0.8, 12))
	for i in 3:
		_block(Vector3(0, 0.13 + i * 0.27, 0.6 + 0.5 * (2 - i) + 0.1), Vector3(6, 0.27, 0.5 + 0.5 * (2 - i) * 0.0))
	for x in [-6.5, -2.2, 2.2, 6.5]:
		for z in [-10.5, -1.5]:
			var h := 5.0 if randf() > 0.25 else randf_range(1.5, 3.5)  # some columns are broken
			_block(Vector3(x, 0.8 + h * 0.5, z), Vector3(1.0, h, 1.0))
	_block(Vector3(-3, 6.1, -6), Vector3(9, 0.6, 11))
	# jumping path: stepping blocks up to a high ledge
	var steps := [Vector3(9, 0.6, -2), Vector3(11.5, 1.4, -4.5), Vector3(13.5, 2.3, -7.5), Vector3(13.5, 3.2, -11), Vector3(10.5, 4.1, -13.5), Vector3(7, 4.9, -13.5)]
	for s in steps:
		_block(s, Vector3(2.0, 0.5, 2.0))
	_block(Vector3(2.5, 5.2, -13.5), Vector3(7, 0.5, 3))
	# crumbled walls around the plaza
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	for i in 10:
		var a := TAU * i / 10.0 + rng.randf_range(-0.15, 0.15)
		var r := 21.0
		var len := rng.randf_range(3, 6)
		var h := rng.randf_range(1.0, 3.2)
		var w := _block(Vector3(cos(a) * r, h * 0.5, sin(a) * r), Vector3(len, h, 0.8))
		w.rotation.y = -a + PI * 0.5
	# arch gateway
	_block(Vector3(-2.2, 2.0, 22), Vector3(1.2, 4.0, 1.2))
	_block(Vector3(2.2, 2.0, 22), Vector3(1.2, 4.0, 1.2))
	_block(Vector3(0, 4.3, 22), Vector3(5.6, 0.7, 1.4))

func _block(pos: Vector3, size: Vector3) -> StaticBody3D:
	var sb := StaticBody3D.new()
	sb.position = pos
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = m_brick
	sb.add_child(mi)
	var col := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = size
	col.shape = sh
	sb.add_child(col)
	add_child(sb)
	return sb

## Collect individual meshes from a multi-object glTF (e.g. a rock set).
func _meshes(path: String) -> Array[Mesh]:
	var out: Array[Mesh] = []
	var inst: Node = (load(path) as PackedScene).instantiate()
	for mi in inst.find_children("*", "MeshInstance3D", true, false):
		out.append((mi as MeshInstance3D).mesh)
	inst.free()
	return out

func _scatter() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	var rocks := _meshes("res://assets/models/rock_moss_set_01/rock_moss_set_01_1k.gltf")
	for i in 40:
		var p := Vector2(rng.randf_range(-70, 70), rng.randf_range(-70, 70))
		if p.length() < 24.0:
			continue
		var mesh: Mesh = rocks[rng.randi() % rocks.size()]
		var sb := StaticBody3D.new()
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		sb.add_child(mi)
		var s := rng.randf_range(1.0, 3.0)
		sb.scale = Vector3.ONE * s
		sb.rotation.y = rng.randf() * TAU
		var col := CollisionShape3D.new()
		col.shape = mesh.create_convex_shape(true, true)
		sb.add_child(col)
		add_child(sb)
		sb.position = Vector3(p.x, terrain.height_at(p.x, p.y) - 0.2 * s, p.y)
	_scatter_trees(rng)
	_scatter_boulders(rng)
	_scatter_grass(rng)
	# ferns via MultiMesh (one draw call per fern variant)
	var ferns := _meshes("res://assets/models/fern_02/fern_02_1k.gltf")
	var count := 500 if Chomu.quality >= Chomu.Quality.HIGH else 200
	for fi in ferns.size():
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = ferns[fi]
		mm.instance_count = count / ferns.size()
		for i in mm.instance_count:
			var p := Vector2(rng.randf_range(-75, 75), rng.randf_range(-75, 75))
			if p.length() < 9.0:
				p = p.normalized() * rng.randf_range(10, 30)
			var t := Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * rng.randf_range(1.2, 2.6)),
				Vector3(p.x, terrain.height_at(p.x, p.y) - 0.05, p.y))
			mm.set_instance_transform(i, t)
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if Chomu.quality >= Chomu.Quality.HIGH else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.visibility_range_end = 70.0
		add_child(mmi)

## Poly Haven island trees (CC0), decimated with gltfpack. One MeshInstance3D
## per tree so Godot's automatic mesh LODs and visibility ranges work per tree,
## plus a cheap cylinder collider per trunk.
func _scatter_trees(rng: RandomNumberGenerator) -> void:
	var variants := [_meshes("res://assets/models/trees/island_tree_01.glb")[0],
		_meshes("res://assets/models/trees/island_tree_02.glb")[0]]
	var count := 44 if Chomu.quality >= Chomu.Quality.HIGH else 24
	var placed: Array[Vector2] = []
	var tries := 0
	while placed.size() < count and tries < 2000:
		tries += 1
		var p := Vector2(rng.randf_range(-72, 72), rng.randf_range(-72, 72))
		if p.length() < 30.0 or abs(p.x) < 4.0 and p.y > 20.0:  # keep plaza + gate path clear
			continue
		var ok := true
		for q in placed:
			if q.distance_to(p) < 7.0:
				ok = false
				break
		if not ok:
			continue
		placed.append(p)
		var s := rng.randf_range(1.5, 2.4)
		var y := terrain.height_at(p.x, p.y) - 0.15
		var sb := StaticBody3D.new()
		var mi := MeshInstance3D.new()
		mi.mesh = variants[rng.randi() % 2]
		mi.scale = Vector3.ONE * s
		mi.rotation.y = rng.randf() * TAU
		mi.visibility_range_end = 150.0
		# auto-LOD thins individual leaves quickly, so bias it towards detail
		mi.lod_bias = 4.0 if Chomu.quality >= Chomu.Quality.HIGH else 2.5
		sb.add_child(mi)
		var col := CollisionShape3D.new()
		var cyl := CylinderShape3D.new()
		cyl.radius = 0.28 * s
		cyl.height = 3.0 * s
		col.shape = cyl
		col.position.y = cyl.height * 0.5
		sb.add_child(col)
		add_child(sb)
		sb.position = Vector3(p.x, y, p.y)

func _scatter_boulders(rng: RandomNumberGenerator) -> void:
	var mesh: Mesh = _meshes("res://assets/models/rocks/boulder_01.glb")[0]
	var shape := mesh.create_convex_shape(true, true)
	for i in 14:
		var a := rng.randf() * TAU
		var r := rng.randf_range(28.0, 62.0)
		var p := Vector2(cos(a), sin(a)) * r
		var s := rng.randf_range(1.2, 3.2)
		var sb := StaticBody3D.new()
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		sb.add_child(mi)
		var col := CollisionShape3D.new()
		col.shape = shape
		sb.add_child(col)
		add_child(sb)
		sb.scale = Vector3.ONE * s
		sb.rotation = Vector3(rng.randf_range(-0.2, 0.2), rng.randf() * TAU, rng.randf_range(-0.2, 0.2))
		sb.position = Vector3(p.x, terrain.height_at(p.x, p.y) - 0.25 * s, p.y)

## Poly Haven grass clumps (CC0) as MultiMeshes in 20 m cells, so whole cells
## are culled by the camera and faded out with distance.
func _scatter_grass(rng: RandomNumberGenerator) -> void:
	var clumps := _meshes("res://assets/models/grass/grass_medium_01.glb")
	# keep the mid-density clumps: tiny ones vanish at third-person distance,
	# the large ones (4-6k tris) are too heavy to scatter by the hundred
	var use: Array[Mesh] = []
	for m in clumps:
		var tris := m.get_faces().size() / 3
		if tris >= 250 and tris <= 1500:
			use.append(m)
	use.sort_custom(func(a: Mesh, b: Mesh): return a.get_faces().size() > b.get_faces().size())
	use = use.slice(0, 4)
	if use.is_empty():
		use = clumps
	var per_cell := 26 if Chomu.quality >= Chomu.Quality.HIGH else 14  # per variant, per 20 m cell (1.5.1: denser)
	for vi in use.size():
		use[vi] = Chomu.varied(use[vi])
	var cell := 20.0
	for cx in range(-3, 3):
		for cz in range(-3, 3):
			for vi in use.size():
				var mm := MultiMesh.new()
				mm.transform_format = MultiMesh.TRANSFORM_3D
				mm.mesh = use[vi]
				mm.use_colors = true
				var xf: Array[Transform3D] = []
				for i in per_cell:
					var p := Vector2((cx + rng.randf()) * cell, (cz + rng.randf()) * cell)
					if p.length() < 7.0 or (abs(p.x) < 9.0 and p.y < 1.0 and p.y > -13.0):  # not on the temple
						continue
					xf.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * rng.randf_range(0.9, 1.5)),
						Vector3(p.x, terrain.height_at(p.x, p.y) - 0.03, p.y)))
				mm.instance_count = xf.size()
				for i in xf.size():
					mm.set_instance_transform(i, xf[i])
					mm.set_instance_color(i, Chomu.foliage_tint(xf[i].origin, rng))
				var mmi := MultiMeshInstance3D.new()
				mmi.multimesh = mm
				mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				mmi.lod_bias = 12.0  # 1.5.1: auto-LOD collapsed the clumps to black specks
				mmi.visibility_range_end = 50.0 if Chomu.quality >= Chomu.Quality.HIGH else 34.0
				mmi.visibility_range_end_margin = 8.0
				mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
				add_child(mmi)

# ------------------------------------------------------------------ gems
func _spawn_gems() -> void:
	var spots := [Vector3(0, 1.8, -6), Vector3(7, 6.0, -13.5), Vector3(-3, 7.2, -6), Vector3(0, 5.6, 22),
		Vector3(13.5, 4.2, -11), Vector3(-18, 0, 8), Vector3(18, 0, 10), Vector3(-25, 0, -20),
		Vector3(30, 0, -18), Vector3(-8, 0, 32), Vector3(26, 0, 26), Vector3(-34, 0, 4)]
	var gem_mat := StandardMaterial3D.new()
	gem_mat.albedo_color = Chomu.ORANGE
	gem_mat.metallic = 0.6
	gem_mat.roughness = 0.15
	gem_mat.emission_enabled = true
	gem_mat.emission = Chomu.ORANGE
	gem_mat.emission_energy_multiplier = 3.0
	for s in spots:
		var pos: Vector3 = s
		if pos.y == 0.0:
			pos.y = terrain.height_at(pos.x, pos.z) + 1.0
		var a := Area3D.new()
		a.collision_mask = 2
		var col := CollisionShape3D.new()
		var sh := SphereShape3D.new()
		sh.radius = 0.9
		col.shape = sh
		a.add_child(col)
		var mi := MeshInstance3D.new()
		var pm := PrismMesh.new()  # two prisms = a diamond
		pm.size = Vector3(0.5, 0.45, 0.5)
		mi.mesh = pm
		mi.material_override = gem_mat
		mi.position.y = 0.22
		a.add_child(mi)
		var mi2 := MeshInstance3D.new()
		mi2.mesh = pm
		mi2.material_override = gem_mat
		mi2.rotation_degrees.x = 180
		mi2.position.y = -0.22
		a.add_child(mi2)
		var l := OmniLight3D.new()
		l.light_color = Chomu.ORANGE
		l.light_energy = 1.2
		l.omni_range = 3.0
		a.add_child(l)
		add_child(a)
		a.position = pos
		a.set_meta("base_y", pos.y)
		a.body_entered.connect(_on_gem.bind(a))
		_gems.append(a)

func _on_gem(body: Node, gem: Area3D) -> void:
	if body != player or not is_instance_valid(gem) or gem.is_queued_for_deletion():
		return
	collected += 1
	_snd_pick.play()
	ChomuFx.burst(self, gem.global_position, Vector3.UP, Chomu.ORANGE, 40, 4.0, 0.06, 0.6)
	_gems.erase(gem)
	gem.queue_free()
	_gem_label.text = "GEMS  %d / %d" % [collected, TOTAL_GEMS]
	if collected >= TOTAL_GEMS:
		_win.visible = true
	else:
		hud.toast("+1 gem", 1.0)

func _process(delta: float) -> void:
	_time += delta
	for g in _gems:
		g.rotation.y += delta * 1.6
		g.position.y = g.get_meta("base_y") + sin(_time * 2.0 + g.position.x) * 0.15

# ------------------------------------------------------------------ HUD
func _build_hud() -> void:
	hud = ChomuHUD.new("Third-Person Adventure")
	add_child(hud)
	var p := PanelContainer.new()
	p.position = Vector2(16, 70)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_gem_label = Chomu.label("GEMS  0 / %d" % TOTAL_GEMS, 26, Chomu.ORANGE)
	p.add_child(_gem_label)
	hud.root.add_child(p)
	var hint := Chomu.label("WASD / stick: move   Shift: run   Space: jump   C: swap character   Mouse / drag: camera", 16, Color(1, 1, 1, 0.7))
	hint.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	hint.position = Vector2(-400, -36)
	hint.visible = not Chomu.is_touch()
	hud.root.add_child(hint)
	_win = PanelContainer.new()
	_win.set_anchors_preset(Control.PRESET_CENTER)
	_win.position = Vector2(-220, -100)
	_win.custom_minimum_size = Vector2(440, 0)
	_win.visible = false
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	_win.add_child(vb)
	var t := Chomu.label("ALL GEMS FOUND!", 36, Chomu.ORANGE, false)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(t)
	var b := Button.new()
	b.text = "Play again"
	b.custom_minimum_size = Vector2(0, 60)
	b.pressed.connect(func(): get_tree().reload_current_scene())
	vb.add_child(b)
	hud.root.add_child(_win)
	_snd_pick = AudioStreamPlayer.new()
	_snd_pick.stream = load("res://assets/audio/pickup.wav")
	add_child(_snd_pick)

# ------------------------------------------------------------------ screenshots (CI)
func shot_count() -> int:
	return 2

func shot_wait() -> int:
	return 24

func shot_pose(i: int) -> void:
	if i == 0:
		# male hero, front three-quarter view with the sun behind the camera
		var x := -6.0
		var z := -30.0
		player.global_position = Vector3(x, terrain.height_at(x, z) + 0.6, z)
		player.velocity = Vector3.ZERO
		player.cam_yaw = 0.3
		player.cam_pitch = -0.12
		player.spring.spring_length = 3.4
		for f in 30:
			await get_tree().physics_frame
		player.model.rotation.y = player.cam_yaw + 0.55
	else:
		# swap to the female hero and jump off the high ledge
		player.swap_character()
		player.global_position = Vector3(10.5, 4.5, -13.5)
		player.velocity = Vector3.ZERO
		player.cam_yaw = deg_to_rad(120)
		player.cam_pitch = -0.4
		player.spring.spring_length = 6.0
		Input.action_press("jump")
		await get_tree().physics_frame
		Input.action_release("jump")
		for f in 8:
			await get_tree().physics_frame
