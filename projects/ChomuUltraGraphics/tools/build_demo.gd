extends SceneTree
## Builds res://demo/demo.tscn and its resources (materials, noise textures, baked terrain + foliage meshes).
## godot --headless --path . -s tools/build_demo.gd      (run tools/gen_assets.gd + --import first)

const SH := "res://addons/chomu_ultra/shaders/"
const TERRAIN_SIZE := 150.0
const TERRAIN_RES := 160
const WATER_Y := 0.0

var noise := FastNoiseLite.new()
var rng := RandomNumberGenerator.new()

func _init() -> void:
	noise.seed = 7
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 0.012
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	noise.fractal_octaves = 5
	rng.seed = 1234
	for d in ["res://demo/materials", "res://demo/textures", "res://demo/meshes"]:
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(d))
	_build()
	quit()

# ----------------------------------------------------------------------------------------- terrain height
func height(x: float, z: float) -> float:
	var h := noise.get_noise_2d(x, z) * 7.0 + 2.5
	var lake := Vector2(x - 6.0, z - 4.0).length() / 24.0
	h -= 7.5 * exp(-lake * lake)
	var r := Vector2(x, z).length()
	h += smoothstep(40.0, 74.0, r) * 14.0
	return h

func normal_at(x: float, z: float) -> Vector3:
	var e := 0.5
	return Vector3(height(x - e, z) - height(x + e, z), 2.0 * e, height(x, z - e) - height(x, z + e)).normalized()

# ----------------------------------------------------------------------------------------- resources
func _noise_tex(path: String, size: int, freq: float, as_normal := false, bump := 8.0, seed := 1, cellular := false) -> NoiseTexture2D:
	var n := FastNoiseLite.new()
	n.seed = seed
	n.frequency = freq
	n.noise_type = FastNoiseLite.TYPE_CELLULAR if cellular else FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.fractal_type = FastNoiseLite.FRACTAL_FBM
	n.fractal_octaves = 4
	var t := NoiseTexture2D.new()
	t.width = size
	t.height = size
	t.seamless = true
	t.noise = n
	t.generate_mipmaps = true
	if as_normal:
		t.as_normal_map = true
		t.bump_strength = bump
	ResourceSaver.save(t, path)
	return load(path)

func _mat(path: String, shader: String, params: Dictionary) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load(SH + shader)
	for k in params:
		m.set_shader_parameter(k, params[k])
	ResourceSaver.save(m, path)
	return load(path)

func _own(n: Node, root: Node) -> void:
	n.owner = root
	for c in n.get_children():
		_own(c, root)

# ----------------------------------------------------------------------------------------- meshes
func _terrain_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := TERRAIN_RES
	var step := TERRAIN_SIZE / n
	for j in n + 1:
		for i in n + 1:
			var x := -TERRAIN_SIZE * 0.5 + i * step
			var z := -TERRAIN_SIZE * 0.5 + j * step
			st.set_uv(Vector2(float(i) / n, float(j) / n))
			st.set_normal(normal_at(x, z))
			st.add_vertex(Vector3(x, height(x, z), z))
	for j in n:
		for i in n:
			var a := j * (n + 1) + i
			var b := a + 1
			var c := a + (n + 1)
			var d := c + 1
			st.add_index(a); st.add_index(b); st.add_index(c)
			st.add_index(b); st.add_index(d); st.add_index(c)
	var m := st.commit()
	ResourceSaver.save(m, "res://demo/meshes/terrain.res")
	return load("res://demo/meshes/terrain.res")

func _card_mesh(w: float, h: float, cards: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in cards:
		var ang := PI * k / cards
		var d := Vector3(cos(ang), 0.0, sin(ang)) * w * 0.5
		var nrm := Vector3(-sin(ang), 0.0, cos(ang))
		var v := [Vector3(-d.x, h, -d.z), Vector3(d.x, h, d.z), Vector3(d.x, 0, d.z), Vector3(-d.x, 0, -d.z)]
		var uv := [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]
		for idx in [0, 1, 2, 0, 2, 3]:
			st.set_normal(nrm)
			st.set_uv(uv[idx])
			st.add_vertex(v[idx])
	return st.commit()

func _scatter(count: int, radius: float, hmin: float, hmax: float, min_up: float, smin: float, smax: float) -> PackedFloat32Array:
	var buf := PackedFloat32Array()
	var placed := 0
	var tries := 0
	while placed < count and tries < count * 40:
		tries += 1
		var a := rng.randf() * TAU
		var r := sqrt(rng.randf()) * radius
		var x := cos(a) * r
		var z := sin(a) * r
		var y := height(x, z)
		if y < hmin or y > hmax or normal_at(x, z).y < min_up:
			continue
		var s := rng.randf_range(smin, smax)
		var b := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * s)
		var o := Vector3(x, y - 0.03, z)
		# MultiMesh TRANSFORM_3D buffer layout: 3 rows of (basis row, origin component)
		buf.append_array([b.x.x, b.y.x, b.z.x, o.x, b.x.y, b.y.y, b.z.y, o.y, b.x.z, b.y.z, b.z.z, o.z])
		placed += 1
	return buf

func _foliage(name: String, mesh_path: String, mesh: ArrayMesh, buf: PackedFloat32Array, mat: Material) -> MultiMeshInstance3D:
	ResourceSaver.save(mesh, mesh_path)
	var mmi := MultiMeshInstance3D.new()
	mmi.name = name
	mmi.set_script(load("res://demo/foliage_scatter.gd"))
	mmi.set("mesh", load(mesh_path))
	mmi.set("transforms", buf)
	mmi.material_override = mat
	print(name, ": ", buf.size() / 12, " instances")
	return mmi

# ----------------------------------------------------------------------------------------- scene
func _build() -> void:
	var tex_alb := _noise_tex("res://demo/textures/noise_albedo.tres", 512, 0.02, false, 0, 11)
	var tex_nrm := _noise_tex("res://demo/textures/noise_normal.tres", 512, 0.03, true, 6.0, 12)
	var tex_detail := _noise_tex("res://demo/textures/noise_detail_normal.tres", 256, 0.12, true, 3.0, 13)
	var tex_rock_nrm := _noise_tex("res://demo/textures/noise_rock_normal.tres", 512, 0.025, true, 14.0, 14, true)
	var tex_water_a := _noise_tex("res://demo/textures/water_normal_a.tres", 512, 0.02, true, 5.0, 21)
	var tex_water_b := _noise_tex("res://demo/textures/water_normal_b.tres", 512, 0.035, true, 4.0, 22, true)
	var tex_foam := _noise_tex("res://demo/textures/foam_noise.tres", 256, 0.06, false, 0, 23, true)
	var tex_wind := _noise_tex("res://demo/textures/wind_noise.tres", 256, 0.015, false, 0, 31)
	var tex_cloud := _noise_tex("res://demo/textures/cloud_noise.tres", 512, 0.008, false, 0, 41)
	var tex_macro := _noise_tex("res://demo/textures/macro_noise.tres", 256, 0.01, false, 0, 51)
	var grass_tex: Texture2D = load("res://demo/textures/grass_blades.png")

	var m_terrain := _mat("res://demo/materials/terrain.tres", "terrain_triplanar.gdshader", {
		"grass_albedo": tex_alb, "grass_normal": tex_nrm, "rock_albedo": tex_alb, "rock_normal": tex_rock_nrm,
		"sand_albedo": tex_alb, "sand_normal": tex_detail, "macro_noise": tex_macro, "water_level": WATER_Y,
		"sand_height": 0.9})
	var m_water := _mat("res://demo/materials/water.tres", "water.gdshader", {
		"normal_a": tex_water_a, "normal_b": tex_water_b, "foam_tex": tex_foam})
	var m_grass := _mat("res://demo/materials/grass.tres", "foliage.gdshader", {
		"albedo_tex": grass_tex, "wind_noise": tex_wind})
	var m_reed := _mat("res://demo/materials/reeds.tres", "foliage.gdshader", {
		"albedo_tex": grass_tex, "wind_noise": tex_wind, "root_color": Color(0.20, 0.24, 0.10),
		"tip_color": Color(0.62, 0.58, 0.30), "wind_strength": 0.45, "subsurface": 0.8})
	var m_gold := _mat("res://demo/materials/hero_gold.tres", "hero_pbr.gdshader", {
		"albedo_color": Color(1.0, 0.78, 0.34), "metallic": 1.0, "roughness": 0.28, "detail_normal_tex": tex_detail,
		"detail_strength": 0.25, "detail_tiling": 6.0, "rim_strength": 0.15})
	var m_crate := _mat("res://demo/materials/hero_crate.tres", "hero_pbr.gdshader", {
		"albedo_tex": tex_alb, "albedo_color": Color(0.33, 0.45, 0.62), "roughness": 0.55, "normal_tex": tex_nrm,
		"normal_strength": 0.6, "detail_normal_tex": tex_detail, "detail_strength": 0.6, "detail_tiling": 4.0})
	var m_plaza := _mat("res://demo/materials/hero_plaza_wet.tres", "hero_pbr.gdshader", {
		"albedo_tex": tex_alb, "albedo_color": Color(0.55, 0.53, 0.5), "roughness": 0.8, "normal_tex": tex_rock_nrm,
		"normal_strength": 0.5, "detail_normal_tex": tex_detail, "detail_tiling": 6.0, "uv_scale": Vector2(3, 3),
		"puddle_noise": tex_macro, "puddle_amount": 0.5, "puddle_scale": 0.35})
	var m_ember := StandardMaterial3D.new()
	m_ember.albedo_color = Color(0.1, 0.05, 0.02)
	m_ember.emission_enabled = true
	m_ember.emission = Color(1.0, 0.45, 0.12)
	m_ember.emission_energy_multiplier = 4.0
	var m_haze := _mat("res://demo/materials/heat_haze.tres", "heat_haze.gdshader", {"distortion_noise": tex_water_a})
	var m_sky := _mat("res://demo/materials/sky.tres", "sky_atmosphere.gdshader", {"cloud_tex": tex_cloud})

	var root := Node3D.new()
	root.name = "Demo"
	root.set_script(load("res://demo/demo.gd"))
	root.set("wet_materials", [m_crate, m_plaza, m_gold] as Array[ShaderMaterial])
	root.set("terrain_material", m_terrain)

	# Environment + sky
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	sky.sky_material = m_sky
	sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.fog_enabled = true
	var we := WorldEnvironment.new()
	we.name = "WorldEnvironment"
	we.environment = env
	root.add_child(we)

	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = Vector3(-32.0, -135.0, 0.0)
	sun.light_energy = 1.4
	sun.light_color = Color(1.0, 0.95, 0.86)
	sun.shadow_enabled = true
	root.add_child(sun)

	var terrain := MeshInstance3D.new()
	terrain.name = "Terrain"
	terrain.mesh = _terrain_mesh()
	terrain.material_override = m_terrain
	root.add_child(terrain)

	var water := MeshInstance3D.new()
	water.name = "Water"
	var pm := PlaneMesh.new()
	pm.size = Vector2(TERRAIN_SIZE, TERRAIN_SIZE)
	pm.subdivide_width = 63
	pm.subdivide_depth = 63
	water.mesh = pm
	water.material_override = m_water
	water.position.y = WATER_Y
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(water)

	var foliage := Node3D.new()
	foliage.name = "Foliage"
	root.add_child(foliage)
	var grass := _foliage("Grass", "res://demo/meshes/grass_card.res", _card_mesh(0.9, 0.6, 3),
		_scatter(3000, 55.0, 0.5, 9.0, 0.86, 0.7, 1.4), m_grass)
	grass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF  # grass shadows are expensive on phones
	grass.visibility_range_end = 70.0
	foliage.add_child(grass)
	var reeds := _foliage("Reeds", "res://demo/meshes/reed_card.res", _card_mesh(1.2, 1.6, 3),
		_scatter(400, 50.0, -0.2, 0.7, 0.8, 0.8, 1.5), m_reed)
	foliage.add_child(reeds)

	# Hero spot: first point on a ring around the lake with height ~1.4 m
	var hero_pos := Vector3(0, 1.5, 22)
	for k in 64:
		var a := TAU * k / 64.0
		var p := Vector2(6.0, 4.0) + Vector2(cos(a), sin(a)) * 22.0
		var y := height(p.x, p.y)
		if y > 1.0 and y < 2.2 and normal_at(p.x, p.y).y > 0.9:
			hero_pos = Vector3(p.x, y, p.y)
			break
	var hero := Node3D.new()
	hero.name = "HeroProps"
	hero.position = hero_pos
	root.add_child(hero)
	var plaza := MeshInstance3D.new()
	plaza.name = "WetPlaza"
	var bm := BoxMesh.new()
	bm.size = Vector3(7, 0.6, 7)
	plaza.mesh = bm
	plaza.material_override = m_plaza
	plaza.position = Vector3(0, 0.05, 0)
	hero.add_child(plaza)
	var orb := MeshInstance3D.new()
	orb.name = "GoldOrb"
	var sm := SphereMesh.new()
	sm.radius = 1.0
	sm.height = 2.0
	sm.radial_segments = 48
	sm.rings = 24
	orb.mesh = sm
	orb.material_override = m_gold
	orb.position = Vector3(0, 1.4, 0)
	hero.add_child(orb)
	var ring := MeshInstance3D.new()
	ring.name = "GoldRing"
	var tm := TorusMesh.new()
	tm.inner_radius = 1.35
	tm.outer_radius = 1.55
	ring.mesh = tm
	ring.material_override = m_gold
	ring.position = Vector3(0, 1.4, 0)
	ring.rotation_degrees = Vector3(70, 0, 20)
	hero.add_child(ring)
	var crate := MeshInstance3D.new()
	crate.name = "Crate"
	var cm := BoxMesh.new()
	cm.size = Vector3(1.2, 1.2, 1.2)
	crate.mesh = cm
	crate.material_override = m_crate
	crate.position = Vector3(2.2, 0.95, 1.4)
	crate.rotation_degrees = Vector3(0, 25, 0)
	hero.add_child(crate)
	var ember := MeshInstance3D.new()
	ember.name = "Ember"
	var em := SphereMesh.new()
	em.radius = 0.25
	em.height = 0.5
	ember.mesh = em
	ember.material_override = m_ember
	ember.position = Vector3(-2.2, 0.55, 1.6)
	hero.add_child(ember)
	var fire_light := OmniLight3D.new()
	fire_light.name = "EmberLight"
	fire_light.light_color = Color(1.0, 0.55, 0.2)
	fire_light.light_energy = 2.0
	fire_light.omni_range = 5.0
	fire_light.position = Vector3(-2.2, 1.0, 1.6)
	hero.add_child(fire_light)
	var haze := MeshInstance3D.new()
	haze.name = "HeatHaze"
	var qm := QuadMesh.new()
	qm.size = Vector2(1.2, 2.0)
	haze.mesh = qm
	haze.material_override = m_haze
	haze.position = Vector3(-2.2, 1.6, 1.6)
	haze.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	hero.add_child(haze)
	var probe := ReflectionProbe.new()
	probe.name = "ReflectionProbe"
	probe.size = Vector3(24, 10, 24)
	probe.position = Vector3(0, 3, 0)
	probe.update_mode = ReflectionProbe.UPDATE_ONCE
	hero.add_child(probe)

	var cam := Camera3D.new()
	cam.name = "Camera"
	cam.set_script(load("res://demo/orbit_camera.gd"))
	cam.set("target", hero_pos + Vector3(0, 1.2, 0))
	cam.fov = 60.0
	cam.far = 400.0
	root.add_child(cam)

	var post := CanvasLayer.new()
	post.name = "ChomuPost"
	post.set_script(load("res://addons/chomu_ultra/post/chomu_post_layer.gd"))
	root.add_child(post)

	var ui_layer := CanvasLayer.new()
	ui_layer.name = "UI"
	ui_layer.layer = 110
	root.add_child(ui_layer)
	var overlay := Control.new()
	overlay.name = "Overlay"
	overlay.set_script(load("res://demo/demo_ui.gd"))
	ui_layer.add_child(overlay)

	# Own only the nodes we created (post-layer children are rebuilt at runtime).
	for n in [we, sun, terrain, water, foliage, grass, reeds, hero, cam, post, ui_layer, overlay]:
		n.owner = root
	for c in hero.get_children():
		c.owner = root
	var ps := PackedScene.new()
	var err := ps.pack(root)
	print("pack: ", err)
	print("save: ", ResourceSaver.save(ps, "res://demo/demo.tscn"))
	print("hero at ", hero_pos)
	root.free()
