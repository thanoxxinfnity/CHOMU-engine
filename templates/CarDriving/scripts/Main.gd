extends Node3D
## Car Driving template: procedural race track (closed Catmull-Rom loop with kerbs)
## in an open grass area, VehicleBody3D car, smooth chase camera, speedometer and
## lap timer. Edit TRACK_POINTS to reshape the circuit.
## v1.4 realism: Khronos Car Concept body, Poly Haven asphalt with painted road
## markings and wet patches (RoadAsphalt.gdshader), Poly Haven trees / rocks /
## concrete barriers / grass, HDRI sky. Forward+: SSR wet-road reflections, SDFGI,
## AgX, shadowed headlights, speed FOV. Mobile / Compatibility: same scene, cheaper.

const CarScript := preload("res://scripts/Car.gd")
const ROAD_W := 12.0
const TRACK_POINTS := [
	Vector3(0, 0, 0), Vector3(0, 0, 90), Vector3(20, 0, 140), Vector3(70, 0, 150), Vector3(110, 0, 120),
	Vector3(105, 0, 70), Vector3(70, 0, 45), Vector3(80, 0, 0), Vector3(120, 0, -40), Vector3(100, 0, -95),
	Vector3(45, 0, -110), Vector3(5, 0, -75)]

var car: VehicleBody3D
var cam: Camera3D
var env: Environment
var sun: DirectionalLight3D
var hud: ChomuHUD
var touch: ChomuTouchControls
var curve := Curve3D.new()
var cam_mode := 0
var _gauge: Control
var _lap_label: Label
var _best := INF
var _lap_t := 0.0
var _lap := 0
var _half_passed := false
var _shot_mode := false
var _shot_cam := false
var _shake := 0.0
var road_mat: ShaderMaterial
## 0 = dry, 1 = soaked. Wet patches turn glossy (SSR picks them up on Forward+).
@export var road_wetness := 0.55

func _ready() -> void:
	_shot_mode = Chomu.shots_prefix != ""
	_build_world()
	_build_track()
	car = CarScript.new()
	add_child(car)
	var start := curve.sample_baked(4.0)
	var ahead := curve.sample_baked(10.0)
	car.global_transform = Transform3D(Basis.looking_at(start - ahead, Vector3.UP), start + Vector3(0, 0.6, 0))
	cam = Camera3D.new()
	cam.fov = 68.0
	cam.far = 1200.0
	add_child(cam)
	cam.current = true
	cam.global_position = car.global_position + car.global_basis.z * -7.0 + Vector3.UP * 3.0
	touch = ChomuTouchControls.new()
	touch.look_enabled = false
	touch.buttons = [{"action": "move_forward", "label": "GAS", "size": 1.4}, {"action": "move_back", "label": "BRAKE", "size": 1.1},
		{"action": "brake", "label": "DRIFT"}, {"action": "camera", "label": "CAM"}, {"action": "interact", "label": "RESET"}]
	add_child(touch)
	car.touch = touch
	_build_hud()

func _build_world() -> void:
	var we := WorldEnvironment.new()
	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = Chomu.hdri_sky("res://assets/sky/sky.hdr", 1.0)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.8
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	we.environment = env
	add_child(we)
	sun = DirectionalLight3D.new()
	# 1.5.1: sun azimuth measured from the HDRI (Zwartkops sunset sun sits at -36 deg yaw); raised from
	# 1 deg to 11 deg elevation so the road still gets readable shadows. Warm golden-hour colour.
	sun.rotation_degrees = Vector3(-11, -36.1, 0)
	sun.light_color = Color(1.0, 0.8, 0.6)
	sun.light_energy = 1.7
	sun.shadow_bias = 0.03
	add_child(sun)
	_apply_quality()
	Chomu.quality_changed.connect(func(_q): _apply_quality())

func _apply_quality() -> void:
	var fp := Chomu.is_forward_plus()
	Chomu.apply_environment(env, {"fog_color": Color(0.86, 0.74, 0.62), "fog_density": 0.0011,
		"vol_fog": 0.003, "vol_length": 220.0, "glow": 0.35, "exposure": 0.85 if fp else 0.9,
		"ssr": true, "sdfgi": true, "gi_energy": 0.9, "contrast": 1.06, "saturation": 1.0})
	Chomu.apply_sun(sun, 160.0)
	if fp:
		# SSR tuned for a wet road seen from a low chase camera
		env.ssr_enabled = Chomu.quality >= Chomu.Quality.MEDIUM
		env.ssr_max_steps = 64 if Chomu.quality <= Chomu.Quality.HIGH else 128
		env.ssr_fade_in = 0.1
		env.ssr_fade_out = 2.5
		env.ssr_depth_tolerance = 0.4
		env.sdfgi_enabled = Chomu.quality >= Chomu.Quality.HIGH
		env.sdfgi_min_cell_size = 0.4
		env.sdfgi_cascades = 4 if Chomu.quality == Chomu.Quality.HIGH else 6
		env.sdfgi_y_scale = Environment.SDFGI_Y_SCALE_50_PERCENT
		env.tonemap_mode = Environment.TONE_MAPPER_AGX
		env.ambient_light_energy = 0.7
	else:
		# Mobile / Compatibility fallback: no SSR / SDFGI, a little more sky light instead
		env.ambient_light_energy = 0.9
		env.fog_enabled = true
		env.fog_density = 0.0013
	if road_mat:
		# the wet sheen comes from the sky reflection everywhere; keep it a bit drier off Forward+
		road_mat.set_shader_parameter("wetness", road_wetness if fp else road_wetness * 0.8)
	if car:
		car.apply_quality()

# ------------------------------------------------------------------ track
func _build_track() -> void:
	var n := TRACK_POINTS.size()
	for i in n:
		var p0: Vector3 = TRACK_POINTS[(i - 1 + n) % n]
		var p1: Vector3 = TRACK_POINTS[i]
		var p2: Vector3 = TRACK_POINTS[(i + 1) % n]
		var tan := (p2 - p0) * 0.25  # Catmull-Rom style handles
		curve.add_point(p1, -tan, tan)
	curve.add_point(TRACK_POINTS[0], -(TRACK_POINTS[1] - TRACK_POINTS[n - 1]) * 0.25, (TRACK_POINTS[1] - TRACK_POINTS[n - 1]) * 0.25)
	curve.bake_interval = 2.0
	# ground
	# 1.5.1: photoscanned grass with rocky dry patches (aerial_grass_rock), anti-tiling + colour variation
	var grass := Chomu.ground("res://assets/tex/grass", 0.16, "res://assets/tex/verge", 0.38, 0.09)
	grass.set_shader_parameter("tint", Color(0.8, 0.88, 0.62))
	_ground(grass)
	# asphalt (Poly Haven asphalt_track 2K) with painted edge / centre lines and wet patches
	road_mat = ShaderMaterial.new()
	road_mat.shader = load("res://scripts/RoadAsphalt.gdshader")
	road_mat.set_shader_parameter("albedo_tex", load("res://assets/tex/asphalt_diff.jpg"))
	road_mat.set_shader_parameter("normal_tex", load("res://assets/tex/asphalt_nor.jpg"))
	road_mat.set_shader_parameter("arm_tex", load("res://assets/tex/asphalt_arm.jpg"))
	road_mat.set_shader_parameter("road_width", ROAD_W)
	road_mat.set_shader_parameter("wetness", road_wetness)
	var road := _ribbon(-ROAD_W * 0.5, ROAD_W * 0.5, 0.03, road_mat, ROAD_W)
	_add_static(road, true)
	var curb := ShaderMaterial.new()
	curb.shader = _curb_shader()
	curb.set_shader_parameter("normal_tex", load("res://assets/tex/asphalt_nor.jpg"))
	_add_static(_ribbon(ROAD_W * 0.5, ROAD_W * 0.5 + 1.2, 0.06, curb, 1.0), true)
	_add_static(_ribbon(-ROAD_W * 0.5 - 1.2, -ROAD_W * 0.5, 0.06, curb, 1.0), true)
	# start / finish
	var sf := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(ROAD_W, 2.0)
	sf.mesh = pm
	var chk := StandardMaterial3D.new()
	chk.albedo_texture = _checker()
	chk.uv1_scale = Vector3(6, 1, 1)
	chk.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	sf.material_override = chk
	add_child(sf)
	var p := curve.sample_baked(0.5)
	var f := curve.sample_baked(3.0) - p
	sf.global_transform = Transform3D(Basis.looking_at(f, Vector3.UP), p + Vector3(0, 0.045, 0))
	# gantry
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Chomu.SLATE
	gm.metallic = 0.7
	gm.roughness = 0.3
	var side := f.normalized().cross(Vector3.UP)
	for sx in [-1, 1]:
		_box_static(p + side * sx * (ROAD_W * 0.5 + 2.0) + Vector3(0, 3, 0), Vector3(0.6, 6, 0.6), gm, Basis.looking_at(f, Vector3.UP))
	var banner := _box_static(p + Vector3(0, 6.2, 0), Vector3(ROAD_W + 5, 1.2, 0.4), gm, Basis.looking_at(f, Vector3.UP))
	var lbl := Label3D.new()
	lbl.text = "CHoMU  CIRCUIT"
	lbl.font_size = 96
	lbl.modulate = Chomu.ORANGE
	lbl.outline_size = 0
	lbl.position = Vector3(0, 0, 0.21)
	lbl.rotation_degrees.y = 180
	banner.add_child(lbl)
	var lbl2 := lbl.duplicate()
	lbl2.position = Vector3(0, 0, -0.21)
	lbl2.rotation_degrees.y = 0
	banner.add_child(lbl2)
	# lap trigger + halfway checkpoint
	_trigger(curve.sample_baked(1.0), f, func(): _cross_start())
	var half := curve.get_baked_length() * 0.5
	_trigger(curve.sample_baked(half), curve.sample_baked(half + 2.0) - curve.sample_baked(half), func(): _half_passed = true)
	# Poly Haven concrete barriers on the outside of corners
	_barriers()
	_scenery()

func _ground(mat: Material) -> void:
	var sb := StaticBody3D.new()
	var mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(900, 900)
	pm.subdivide_width = 8
	pm.subdivide_depth = 8
	mi.mesh = pm
	mi.material_override = mat
	sb.add_child(mi)
	var col := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(900, 1, 900)
	col.shape = bs
	col.position.y = -0.5
	sb.add_child(col)
	sb.position = Vector3(50, 0, 20)
	add_child(sb)

## Build a ribbon along the curve between lateral offsets a..b (metres from centre).
func _ribbon(a: float, b: float, y: float, mat: Material, v_scale: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var L := curve.get_baked_length()
	var step := 2.0
	var count := int(L / step)
	var prev_l := Vector3.ZERO
	var prev_r := Vector3.ZERO
	var prev_v := 0.0
	for i in count + 1:
		var d := fmod(i * step, L)
		var p := curve.sample_baked(d)
		var t := (curve.sample_baked(fmod(d + 1.0, L)) - curve.sample_baked(fmod(d - 1.0 + L, L))).normalized()
		var side := t.cross(Vector3.UP).normalized()
		var l := p + side * a + Vector3(0, y, 0)
		var r := p + side * b + Vector3(0, y, 0)
		var v := i * step / v_scale
		if i > 0:
			for q in [[prev_l, Vector2(0, prev_v)], [l, Vector2(0, v)], [prev_r, Vector2(1, prev_v)],
					[prev_r, Vector2(1, prev_v)], [l, Vector2(0, v)], [r, Vector2(1, v)]]:
				st.set_normal(Vector3.UP)
				st.set_uv(q[1])
				st.add_vertex(q[0])
		prev_l = l
		prev_r = r
		prev_v = v
	st.generate_tangents()
	var m := st.commit()
	m.surface_set_material(0, mat)
	return m

func _add_static(mesh: ArrayMesh, collide: bool) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	if collide:
		var sb := StaticBody3D.new()
		sb.add_child(mi)
		var col := CollisionShape3D.new()
		var tri := mesh.create_trimesh_shape()
		tri.backface_collision = true
		col.shape = tri
		sb.add_child(col)
		add_child(sb)
	else:
		add_child(mi)

func _box_static(pos: Vector3, size: Vector3, mat: Material, basis := Basis()) -> StaticBody3D:
	var sb := StaticBody3D.new()
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	sb.add_child(mi)
	var col := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	col.shape = bs
	sb.add_child(col)
	add_child(sb)
	sb.global_transform = Transform3D(basis, pos)
	return sb

func _trigger(pos: Vector3, fwd: Vector3, cb: Callable) -> void:
	var a := Area3D.new()
	a.collision_mask = 2
	var col := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(ROAD_W + 4, 4, 2)
	col.shape = bs
	a.add_child(col)
	add_child(a)
	a.global_transform = Transform3D(Basis.looking_at(fwd, Vector3.UP), pos + Vector3(0, 1, 0))
	a.body_entered.connect(func(b):
		if b == car:
			cb.call())

func _meshes(path: String) -> Array[Mesh]:
	var out: Array[Mesh] = []
	var inst: Node = (load(path) as PackedScene).instantiate()
	for mi in inst.find_children("*", "MeshInstance3D", true, false):
		out.append((mi as MeshInstance3D).mesh)
	inst.free()
	return out

func _dist_to_track(p: Vector3) -> float:
	var q := curve.get_closest_point(Vector3(p.x, 0, p.z))
	return Vector2(q.x - p.x, q.z - p.z).length()

func _barriers() -> void:
	var mesh: Mesh = _meshes("res://assets/models/concrete_road_barrier/concrete_road_barrier.glb")[0]
	var xf: Array[Transform3D] = []
	var L := curve.get_baked_length()
	var seg := 1.6   # barrier length 1.55 m
	var d := 0.0
	var shape := BoxShape3D.new()
	shape.size = Vector3(1.55, 0.82, 0.62)
	var sb := StaticBody3D.new()
	add_child(sb)
	while d < L:
		var a := curve.sample_baked(fmod(d, L))
		var b := curve.sample_baked(fmod(d + 6.0, L))
		var c := curve.sample_baked(fmod(d + 12.0, L))
		var turn := (b - a).normalized().cross((c - b).normalized()).y
		if absf(turn) > 0.035 and d > 20.0:
			var t := (curve.sample_baked(fmod(d + 0.8, L)) - curve.sample_baked(fmod(d - 0.8 + L, L))).normalized()
			var out := t.cross(Vector3.UP).normalized() * signf(turn)
			var p := a + out * (ROAD_W * 0.5 + 4.5)
			var basis := Basis(t, Vector3.UP, t.cross(Vector3.UP).normalized())
			if _dist_to_track(p) > ROAD_W * 0.5 + 3.5:
				var tr := Transform3D(basis.orthonormalized(), p)
				xf.append(tr)
				var col := CollisionShape3D.new()
				col.shape = shape
				col.transform = tr.translated_local(Vector3(0, 0.41, 0))
				sb.add_child(col)
		d += seg
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xf.size()
	for i in xf.size():
		mm.set_instance_transform(i, xf[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	add_child(mmi)

func _scenery() -> void:
	# grandstand beside the main straight, concrete textured
	# reuse the Poly Haven concrete barrier textures (embedded in its GLB)
	var bmat := _meshes("res://assets/models/concrete_road_barrier/concrete_road_barrier.glb")[0].surface_get_material(0) as BaseMaterial3D
	var stand := StandardMaterial3D.new()
	stand.albedo_texture = bmat.albedo_texture
	stand.normal_enabled = true
	stand.normal_texture = bmat.normal_texture
	stand.roughness = 0.85
	stand.uv1_triplanar = true
	stand.uv1_world_triplanar = true
	stand.uv1_scale = Vector3(0.6, 0.6, 0.6)
	for i in 4:
		_box_static(Vector3(-16 - i * 1.6, 0.6 + i * 0.6, 45), Vector3(1.6, 1.2 + i * 1.2, 60), stand)
	var roof := StandardMaterial3D.new()
	roof.albedo_color = Color(0.62, 0.64, 0.66)  # 1.5.1: galvanised steel roof (was brand orange)
	roof.metallic = 0.6
	roof.roughness = 0.35
	_box_static(Vector3(-19, 6.5, 45), Vector3(9, 0.3, 62), roof)
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	_scatter_trees(rng)
	_scatter_boulders(rng)
	_scatter_grass(rng)

## Poly Haven island trees (CC0, gltfpack-decimated). One MeshInstance3D per tree
## so automatic mesh LOD + visibility ranges work, cylinder collider per trunk.
func _scatter_trees(rng: RandomNumberGenerator) -> void:
	var variants := [_meshes("res://assets/models/trees/island_tree_01.glb")[0],
		_meshes("res://assets/models/trees/island_tree_02.glb")[0]]
	var count := 90 if Chomu.quality >= Chomu.Quality.HIGH else 50
	var placed: Array[Vector2] = []
	var tries := 0
	while placed.size() < count and tries < 4000:
		tries += 1
		var p := Vector3(rng.randf_range(-150, 250), 0, rng.randf_range(-200, 260))
		var dt := _dist_to_track(p)
		if dt < ROAD_W + 12.0 or dt > 110.0 or (p.x < -8 and p.x > -30 and p.z > 10 and p.z < 80):
			continue
		var ok := true
		for q in placed:
			if q.distance_to(Vector2(p.x, p.z)) < 9.0:
				ok = false
				break
		if not ok:
			continue
		placed.append(Vector2(p.x, p.z))
		var s := rng.randf_range(1.6, 2.6)
		var sb := StaticBody3D.new()
		var mi := MeshInstance3D.new()
		mi.mesh = variants[rng.randi() % 2]
		mi.scale = Vector3.ONE * s
		mi.rotation.y = rng.randf() * TAU
		mi.visibility_range_end = 260.0
		mi.lod_bias = 1.0 if Chomu.quality >= Chomu.Quality.HIGH else 0.5
		sb.add_child(mi)
		var col := CollisionShape3D.new()
		var cyl := CylinderShape3D.new()
		cyl.radius = 0.3 * s
		cyl.height = 3.0 * s
		col.shape = cyl
		col.position.y = cyl.height * 0.5
		sb.add_child(col)
		add_child(sb)
		sb.position = Vector3(p.x, -0.1, p.z)

func _scatter_boulders(rng: RandomNumberGenerator) -> void:
	var mesh: Mesh = _meshes("res://assets/models/rocks/boulder_01.glb")[0]
	var shape := mesh.create_convex_shape(true, true)
	var n := 0
	var tries := 0
	while n < 26 and tries < 600:
		tries += 1
		var p := Vector3(rng.randf_range(-120, 220), 0, rng.randf_range(-170, 230))
		var dt := _dist_to_track(p)
		if dt < ROAD_W * 0.5 + 9.0 or dt > 60.0:
			continue
		n += 1
		var s := rng.randf_range(0.8, 2.4)
		var sb := StaticBody3D.new()
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.visibility_range_end = 220.0
		sb.add_child(mi)
		var col := CollisionShape3D.new()
		col.shape = shape
		sb.add_child(col)
		add_child(sb)
		sb.scale = Vector3.ONE * s
		sb.rotation = Vector3(rng.randf_range(-0.2, 0.2), rng.randf() * TAU, rng.randf_range(-0.2, 0.2))
		sb.position = Vector3(p.x, -0.25 * s, p.z)

## Poly Haven grass clumps as MultiMeshes in 40 m cells along the track (whole
## cells are culled / faded with distance).
func _scatter_grass(rng: RandomNumberGenerator) -> void:
	var clumps := _meshes("res://assets/models/grass/grass_medium_01.glb")
	var use: Array[Mesh] = []
	for m in clumps:
		var tris := m.get_faces().size() / 3
		if tris >= 250 and tris <= 1500:
			use.append(m)
	use.sort_custom(func(a: Mesh, b: Mesh): return a.get_faces().size() > b.get_faces().size())
	use = use.slice(0, 3)
	if use.is_empty():
		use = clumps
	var per_cell := 120 if Chomu.quality >= Chomu.Quality.HIGH else 60  # 1.5.1: denser verges
	for vi in use.size():
		use[vi] = Chomu.varied(use[vi])
	var cell := 40.0
	for cx in range(-4, 7):
		for cz in range(-5, 7):
			var centre := Vector3((cx + 0.5) * cell, 0, (cz + 0.5) * cell)
			if _dist_to_track(centre) > cell:
				continue
			for vi in use.size():
				var xf: Array[Transform3D] = []
				for i in per_cell:
					var p := Vector3((cx + rng.randf()) * cell, 0, (cz + rng.randf()) * cell)
					var dt := _dist_to_track(p)
					if dt < ROAD_W * 0.5 + 2.2 or dt > 22.0:
						continue
					xf.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * rng.randf_range(0.9, 1.6)),
						Vector3(p.x, -0.03, p.z)))
				if xf.is_empty():
					continue
				var mm := MultiMesh.new()
				mm.transform_format = MultiMesh.TRANSFORM_3D
				mm.mesh = use[vi]
				mm.use_colors = true
				mm.instance_count = xf.size()
				for i in xf.size():
					mm.set_instance_transform(i, xf[i])
					mm.set_instance_color(i, Chomu.foliage_tint(xf[i].origin, rng))
				var mmi := MultiMeshInstance3D.new()
				mmi.multimesh = mm
				mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				mmi.lod_bias = 12.0  # 1.5.1: auto-LOD collapsed the clumps to black specks
				mmi.visibility_range_end = 70.0 if Chomu.quality >= Chomu.Quality.HIGH else 45.0
				mmi.visibility_range_end_margin = 10.0
				mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
				add_child(mmi)

func _curb_shader() -> Shader:
	var s := Shader.new()
	s.code = """
shader_type spatial;
render_mode cull_disabled;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic;
void fragment() {
	float stripe = step(0.5, fract(UV.y * 0.5));
	vec3 col = mix(vec3(0.62, 0.05, 0.03), vec3(0.85), stripe);
	ALBEDO = col * (0.9 + 0.1 * fract(sin(dot(floor(UV * vec2(8.0, 16.0)), vec2(12.9898, 78.233))) * 43758.5453));
	NORMAL_MAP = texture(normal_tex, UV * vec2(0.3, 0.3)).rgb;
	NORMAL_MAP_DEPTH = 0.6;
	ROUGHNESS = 0.5;
}
"""
	return s

func _checker() -> Texture2D:
	var img := Image.create(8, 2, false, Image.FORMAT_RGB8)
	for y in 2:
		for x in 8:
			img.set_pixel(x, y, Color.WHITE if (x + y) % 2 == 0 else Color(0.05, 0.05, 0.05))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

# ------------------------------------------------------------------ lap timing
func _cross_start() -> void:
	if _lap == 0:
		_lap = 1
		_lap_t = 0.0
		_half_passed = false
		hud.toast("GO!", 1.2)
		return
	if not _half_passed:
		return
	if _lap_t < _best:
		_best = _lap_t
		hud.toast("NEW BEST  %s" % _fmt(_lap_t), 2.5)
	else:
		hud.toast("LAP  %s" % _fmt(_lap_t), 2.0)
	_lap += 1
	_lap_t = 0.0
	_half_passed = false

func _fmt(t: float) -> String:
	if t == INF:
		return "--:--.--"
	return "%d:%05.2f" % [int(t) / 60, fmod(t, 60.0)]

# ------------------------------------------------------------------ camera + HUD
func _physics_process(delta: float) -> void:
	if car == null:
		return
	if Input.is_action_just_pressed("camera"):
		cam_mode = (cam_mode + 1) % 3
	if Input.is_action_just_pressed("interact"):
		car.reset_upright()
	if _shot_cam:
		return
	var vel := car.linear_velocity
	var fwd := car.global_basis.z
	var spd := vel.length()
	var k := clampf(car.speed_kmh / 220.0, 0, 1)
	var dist := 6.8 + spd * 0.035
	var height := 2.2
	if cam_mode == 1:
		dist = 11.0
		height = 4.0
	var flat_fwd := Vector3(fwd.x, 0, fwd.z).normalized()
	if cam_mode == 2:  # bonnet camera
		cam.global_position = car.global_position + car.global_basis * Vector3(0, 1.2, 0.9)
		cam.look_at(cam.global_position + fwd * 10.0 + Vector3(0, -0.4, 0), Vector3.UP)
	else:
		var target := car.global_position - flat_fwd * dist + Vector3.UP * height
		cam.global_position = cam.global_position.lerp(target, clampf(delta * 5.0, 0, 1))
		cam.look_at(car.global_position + Vector3.UP * 0.9 + flat_fwd * 3.0 + vel * 0.06, Vector3.UP)
	# motion-style camera: FOV opens with speed and kicks with acceleration,
	# plus a little high-speed shake (scaled down on the bonnet camera)
	var kick := clampf(car.accel / 9.0, -0.6, 1.0) * 5.0
	var fov_target := 64.0 + k * 20.0 + kick
	cam.fov = lerpf(cam.fov, fov_target, clampf(delta * 3.0, 0, 1))
	_shake = lerpf(_shake, k * k * (0.35 if cam_mode == 2 else 1.0), delta * 2.0)
	if _shake > 0.01 and not _shot_mode:
		var t := Time.get_ticks_msec() * 0.001
		cam.rotate_object_local(Vector3.RIGHT, sin(t * 31.0) * 0.0025 * _shake)
		cam.rotate_object_local(Vector3.UP, sin(t * 23.0 + 1.3) * 0.002 * _shake)

func _process(delta: float) -> void:
	if _lap > 0:
		_lap_t += delta
	if _lap_label:
		_lap_label.text = "LAP %d    TIME %s    BEST %s" % [maxi(_lap, 1), _fmt(_lap_t if _lap > 0 else INF), _fmt(_best)]
	if _gauge:
		_gauge.queue_redraw()

func _build_hud() -> void:
	hud = ChomuHUD.new("Car Driving")
	add_child(hud)
	_lap_label = Chomu.label("", 22)
	_lap_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_lap_label.position = Vector2(-260, 20)
	_lap_label.size = Vector2(520, 30)
	_lap_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hud.root.add_child(_lap_label)
	_gauge = Control.new()
	_gauge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_gauge.custom_minimum_size = Vector2(230, 230)
	_gauge.size = Vector2(230, 230)
	# touch: gauge top-left under the chip; desktop: bottom-right
	if Chomu.is_touch():
		_gauge.position = Vector2(20, 70)
		_gauge.scale = Vector2(0.8, 0.8)
	else:
		_gauge.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
		_gauge.position = Vector2(-260, -260)
	_gauge.draw.connect(_draw_gauge)
	hud.root.add_child(_gauge)

func _draw_gauge() -> void:
	var c := Vector2(115, 115)
	var r := 100.0
	var a0 := deg_to_rad(135)
	var a1 := deg_to_rad(405)
	_gauge.draw_circle(c, r + 8, Color(Chomu.SLATE, 0.82))
	_gauge.draw_arc(c, r, a0, a1, 64, Color(1, 1, 1, 0.18), 10.0, true)
	var k := clampf(car.speed_kmh / 240.0, 0, 1)
	_gauge.draw_arc(c, r, a0, lerpf(a0, a1, k), 64, Chomu.ORANGE, 10.0, true)
	var font := ThemeDB.fallback_font
	for i in 13:
		var a := lerpf(a0, a1, i / 12.0)
		var dir := Vector2(cos(a), sin(a))
		_gauge.draw_line(c + dir * (r - 18), c + dir * (r - 8), Color(1, 1, 1, 0.7), 2.0, true)
		if i % 2 == 0:
			var t := str(i * 20)
			var w := font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
			_gauge.draw_string(font, c + dir * (r - 32) - Vector2(w * 0.5, -5), t, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(1, 1, 1, 0.75))
	var na := lerpf(a0, a1, k)
	_gauge.draw_line(c, c + Vector2(cos(na), sin(na)) * (r - 14), Color.WHITE, 3.0, true)
	_gauge.draw_circle(c, 7, Chomu.ORANGE)
	var sp := str(int(car.speed_kmh))
	var sw := font.get_string_size(sp, HORIZONTAL_ALIGNMENT_LEFT, -1, 40).x
	_gauge.draw_string(font, c + Vector2(-sw * 0.5, 52), sp, HORIZONTAL_ALIGNMENT_LEFT, -1, 40, Color.WHITE)
	_gauge.draw_string(font, c + Vector2(-17, 72), "km/h", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(1, 1, 1, 0.7))
	_gauge.draw_string(font, c + Vector2(-8, -30), str(car.gear), HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Chomu.ORANGE)
	# rpm bar
	_gauge.draw_arc(c, r - 46, a0, lerpf(a0, a1, car.rpm), 48, Color(1, 1, 1, 0.5), 4.0, true)

# ------------------------------------------------------------------ screenshots (CI)
func shot_count() -> int:
	return 2

func shot_wait() -> int:
	return 20

## Shot 1: chase camera on the main straight at speed (wet asphalt, markings, trees).
## Shot 2: front three-quarter view of the car parked on the track.
func shot_pose(i: int) -> void:
	if i == 0:
		Input.action_press("move_forward")
		for f in 150:
			await get_tree().physics_frame
		Input.action_release("move_forward")
		return
	_shot_cam = true
	Input.action_press("move_back")
	for f in 120:
		await get_tree().physics_frame
		if car.speed_kmh < 3.0:
			break
	Input.action_release("move_back")
	for f in 40:
		await get_tree().physics_frame
	var b := car.global_basis
	cam.fov = 50.0
	cam.global_position = car.global_position + b * Vector3(3.6, 1.15, 5.2)
	cam.look_at(car.global_position + Vector3(0, 0.6, 0.3), Vector3.UP)
