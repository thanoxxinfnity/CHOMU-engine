extends Node3D
## Open World template (CHoMU 1.4, "realistic" pass).
## - Terrain3D (MIT, TokisanGames) 512 m terrain with four photoreal Poly Haven 2K
##   materials (grass, rocky ground, forest dirt, cliff) blended through a generated
##   control map; pure-GDScript ChomuTerrain fallback when the extension is missing.
## - Poly Haven fir + broadleaf trees, shrubs and rocks scattered with MultiMesh in
##   32 m cells, each with a full-detail LOD0 and a low-poly LOD1 cross-faded by
##   visibility ranges (plus Godot's automatic mesh LODs inside each range).
## - Poly Haven HDRI sky with a matching sun; Forward+ gets SDFGI, volumetric fog,
##   AgX and soft (PCSS) shadows, Mobile/Compatibility a cheaper fallback.

const PlayerScript := preload("res://scripts/Player.gd")
const WORLD := 512.0          # metres (Terrain3D: 2x2 regions of 256)
const CELL := 32.0            # scatter cell size (one MultiMesh per cell, mesh and LOD)
## Direction towards the sun in sky.hdr (kloofendal_48d_partly_cloudy_puresky):
## brightest texel at u=0.595, 48 deg elevation, mapped with Godot's panorama convention.
const HDRI_SUN := Vector3(-0.377, 0.742, 0.554)  # 1.5.1: was mirrored; measured from the HDRI + checked in a render
## Terrain3D texture slots (also the control-map ids).
enum Ground { GRASS, ROCKY, DIRT, CLIFF }

var terrain: Node3D           # Terrain3D or ChomuTerrain
var using_terrain3d := false
var player: CharacterBody3D
var hud: ChomuHUD
var touch: ChomuTouchControls
var env: Environment
var sun := DirectionalLight3D.new()
var sky_yaw := 180.0           # degrees; the SUN button turns sky + sun together
var _noise := FastNoiseLite.new()
var _patch := FastNoiseLite.new()   # rocky / dirt patches
var _trail := FastNoiseLite.new()   # winding dirt trails
var _forest := FastNoiseLite.new()  # forest mask
var _h := PackedFloat32Array()      # 513 x 513 heights, 1 m spacing (fast lookups)
var _grass_mmi: MultiMeshInstance3D
var _grass_center := Vector3(INF, 0, INF)
var _scatter_root: Node3D
var _info: Label
var _tool_mode := ""
var _tool_label: Label

func _ready() -> void:
	_noise.seed = 2026
	_noise.frequency = 0.0035
	_noise.fractal_octaves = 5
	_patch.seed = 41
	_patch.frequency = 0.02
	_patch.fractal_octaves = 3
	_trail.seed = 9
	_trail.frequency = 0.006
	_trail.fractal_octaves = 2
	_forest.seed = 77
	_forest.frequency = 0.009
	_forest.fractal_octaves = 3
	_bake_heights()
	_build_sky()
	_build_terrain()
	_scatter_root = Node3D.new()
	_scatter_root.name = "Scatter"
	add_child(_scatter_root)
	_scatter_all()
	_build_grass()
	player = PlayerScript.new()
	add_child(player)
	player.global_position = Vector3(0, height_at(0, 6) + 1.0, 6)
	touch = ChomuTouchControls.new()
	touch.buttons = [{"action": "jump", "label": "JUMP", "size": 1.35}, {"action": "sprint", "label": "RUN"},
		{"action": "skill_1", "label": "SUN"}, {"action": "tool", "label": "TOOL"}]
	add_child(touch)
	player.touch = touch
	_build_hud()

# ------------------------------------------------------------------ height + ground classes
func height_fn(x: float, z: float) -> float:
	var h := _noise.get_noise_2d(x, z) * 38.0
	h += pow(maxf(_noise.get_noise_2d(x * 0.4 + 300.0, z * 0.4), 0.0), 1.5) * 90.0   # mountains
	var spawn := clampf(Vector2(x, z).length() / 60.0, 0.0, 1.0)                   # flatten spawn meadow
	return lerpf(h * 0.15, h, spawn * spawn * (3.0 - 2.0 * spawn))

func _bake_heights() -> void:
	var n := int(WORLD) + 1
	_h.resize(n * n)
	for z in n:
		for x in n:
			_h[z * n + x] = height_fn(x - WORLD * 0.5, z - WORLD * 0.5)

func _hgrid(x: float, z: float) -> float:
	var n := int(WORLD) + 1
	var fx := clampf(x + WORLD * 0.5, 0.0, WORLD - 0.001)
	var fz := clampf(z + WORLD * 0.5, 0.0, WORLD - 0.001)
	var ix := int(fx)
	var iz := int(fz)
	var tx := fx - ix
	var tz := fz - iz
	var a := lerpf(_h[iz * n + ix], _h[iz * n + ix + 1], tx)
	var b := lerpf(_h[(iz + 1) * n + ix], _h[(iz + 1) * n + ix + 1], tx)
	return lerpf(a, b, tz)

func height_at(x: float, z: float) -> float:
	if using_terrain3d or terrain == null:
		return _hgrid(x, z)
	return (terrain as ChomuTerrain).height_at(x, z)

func slope_at(x: float, z: float) -> float:
	var e := 1.5
	var n := Vector3(height_at(x - e, z) - height_at(x + e, z), 2.0 * e, height_at(x, z - e) - height_at(x, z + e)).normalized()
	return 1.0 - n.y

## Weights of the four ground materials at a point: [grass, rocky, dirt, cliff].
func ground_weights(x: float, z: float, h: float, s: float) -> PackedFloat32Array:
	var cliff := smoothstep(0.22, 0.42, s)
	var rocky := clampf(smoothstep(0.1, 0.24, s) + smoothstep(38.0, 62.0, h) + smoothstep(0.35, 0.6, _patch.get_noise_2d(x, z)), 0.0, 1.0)
	var trail := 1.0 - smoothstep(0.025, 0.06, absf(_trail.get_noise_2d(x, z)))
	var forest_floor := smoothstep(0.05, 0.35, _forest.get_noise_2d(x, z)) * 0.65
	var dirt := clampf(maxf(trail, forest_floor) + smoothstep(0.3, 0.55, -_patch.get_noise_2d(x * 1.7, z * 1.7)) * 0.6, 0.0, 1.0)
	rocky *= 1.0 - cliff
	dirt *= (1.0 - cliff) * (1.0 - rocky * 0.7)
	var grass := maxf(1.0 - cliff - rocky - dirt, 0.0)
	return PackedFloat32Array([grass, rocky, dirt, cliff])

func is_grassy(x: float, z: float) -> bool:
	var h := height_at(x, z)
	var w := ground_weights(x, z, h, slope_at(x, z))
	return w[0] > 0.45

# ------------------------------------------------------------------ terrain
func _build_terrain() -> void:
	if ClassDB.class_exists("Terrain3D") and not "--chomu-no-terrain3d" in OS.get_cmdline_user_args():
		using_terrain3d = _build_terrain3d()
	if not using_terrain3d:
		var t := ChomuTerrain.new()
		t.size = 256.0
		t.resolution = 128
		t.height_scale = 1.0
		t.heights.resize(129 * 129)
		t.paint.resize(129 * 129)
		for z in 129:
			for x in 129:
				var wx := -128.0 + x * 2.0
				var wz := -128.0 + z * 2.0
				var h := _hgrid(wx, wz)
				var w := ground_weights(wx, wz, h, slope_at(wx, wz))
				t.heights[z * 129 + x] = h
				t.paint[z * 129 + x] = Color(w[2], maxf(w[1], w[3]), 0, 1)   # r = dirt, g = rock
		var m := ChomuTerrain.make_material("res://assets/tex/grass", "res://assets/tex/dirt", "res://assets/tex/cliff", 0.12)
		for l in [["grass", "grass"], ["dirt", "dirt"], ["rock", "cliff"]]:
			m.set_shader_parameter(l[0] + "_albedo", load("res://assets/tex/%s_albedo_height.webp" % l[1]))
			m.set_shader_parameter(l[0] + "_normal", load("res://assets/tex/%s_normal_rough.webp" % l[1]))
			m.set_shader_parameter(l[0] + "_arm", null)
		t.material = m
		add_child(t)
		terrain = t

func _build_terrain3d() -> bool:
	var t: Node3D = ClassDB.instantiate("Terrain3D")
	if t == null:
		return false
	t.name = "Terrain3D"
	if "free_editor_textures" in t:
		t.set("free_editor_textures", false)
	add_child(t)
	# four Poly Haven 2K materials, packed albedo+height / normal+roughness
	var assets: Resource = ClassDB.instantiate("Terrain3DAssets")
	var layers := [["grass", 0.1], ["rocky", 0.12], ["dirt", 0.14], ["cliff", 0.05]]
	for i in layers.size():
		var ta: Resource = ClassDB.instantiate("Terrain3DTextureAsset")
		ta.name = layers[i][0]
		ta.id = i
		ta.albedo_texture = load("res://assets/tex/%s_albedo_height.webp" % layers[i][0])
		ta.normal_texture = load("res://assets/tex/%s_normal_rough.webp" % layers[i][0])
		ta.uv_scale = layers[i][1]
		ta.detiling_rotation = 0.25
		if "detiling_shift" in ta:
			ta.set("detiling_shift", 0.2)
		if i == Ground.GRASS:
			ta.albedo_color = Color(0.9, 0.95, 0.85)
		assets.set_texture_asset(i, ta)
	t.assets = assets
	t.material.auto_shader_enabled = false
	t.material.world_background = 0
	t.material.set_shader_param("blend_sharpness", 0.85)
	t.material.set_shader_param("enable_macro_variation", true)
	t.material.set_shader_param("macro_variation1", Color(0.92, 0.95, 0.88))
	t.material.set_shader_param("macro_variation2", Color(1.0, 0.97, 0.92))
	# heightmap + control map (base / overlay / blend per texel), imported in one go
	var n := int(WORLD)
	var hn := n + 1
	var hb := PackedFloat32Array()
	hb.resize(n * n)
	var cb := PackedByteArray()
	cb.resize(n * n * 4)
	for z in n:
		for x in n:
			var hh := _h[z * hn + x]
			hb[z * n + x] = hh
			var nx := _h[z * hn + maxi(x - 1, 0)] - _h[z * hn + mini(x + 1, n)]
			var nz := _h[maxi(z - 1, 0) * hn + x] - _h[mini(z + 1, n) * hn + x]
			var s := 1.0 - Vector3(nx, 2.0, nz).normalized().y
			var w := ground_weights(x - n * 0.5, z - n * 0.5, hh, s)
			var b0 := 0
			for k in 4:
				if w[k] > w[b0]:
					b0 = k
			var b1 := 0 if b0 != 0 else 1
			for k in 4:
				if k != b0 and w[k] > w[b1]:
					b1 = k
			var bl := int(clampf(w[b1] / maxf(w[b0] + w[b1], 0.001), 0.0, 1.0) * 255.0)
			# Terrain3D control: base id bits 31-27, overlay id 26-22, blend 21-14
			var ctrl := (b0 << 27) | (b1 << 22) | (bl << 14)
			cb.encode_u32((z * n + x) * 4, ctrl)
	var himg := Image.create_from_data(n, n, false, Image.FORMAT_RF, hb.to_byte_array())
	var cimg := Image.create_from_data(n, n, false, Image.FORMAT_RF, cb)
	t.data.import_images([himg, cimg, null], Vector3(-n * 0.5, 0, -n * 0.5), 0.0, 1.0)
	terrain = t
	return true

# ------------------------------------------------------------------ scatter (MultiMesh + LOD)
## Meshes of a glTF scene, one per mesh node (variants of a Poly Haven set).
func _meshes(path: String) -> Array[Mesh]:
	var out: Array[Mesh] = []
	var inst: Node = (load(path) as PackedScene).instantiate()
	for mi in inst.find_children("*", "MeshInstance3D", true, false):
		out.append((mi as MeshInstance3D).mesh)
	inst.free()
	return out

## LOD1 glTFs ship without textures: give their surfaces the LOD0 materials by name.
func _share_materials(lo: Mesh, hi: Mesh) -> void:
	for i in lo.get_surface_count():
		var want := lo.surface_get_material(i).resource_name if lo.surface_get_material(i) else ""
		for j in hi.get_surface_count():
			var m := hi.surface_get_material(j)
			if m and (m.resource_name == want or hi.get_surface_count() == 1):
				lo.surface_set_material(i, m)
				break

func _lod_ranges() -> Vector2:
	# x = LOD0 -> LOD1 switch distance, y = LOD1 end
	match Chomu.quality:
		Chomu.Quality.ULTRA: return Vector2(110, 500)
		Chomu.Quality.HIGH: return Vector2(80, 420)
		Chomu.Quality.MEDIUM: return Vector2(48, 280)
		_: return Vector2(30, 190)

## One MultiMeshInstance3D per (cell, mesh, LOD) so the camera culls whole cells,
## LOD0 fades into LOD1 at ranges.x and LOD1 fades out at ranges.y.
func _emit_cells(cells: Dictionary, meshes: Array, lods: Array, ranges: Vector2, shadows: bool) -> void:
	for key in cells:
		var per_mesh: Dictionary = cells[key]
		for mi in per_mesh:
			var xfs: Array = per_mesh[mi]
			for lod in (2 if lods[mi] != null else 1):
				var mm := MultiMesh.new()
				mm.transform_format = MultiMesh.TRANSFORM_3D
				mm.mesh = meshes[mi] if lod == 0 else lods[mi]
				mm.instance_count = xfs.size()
				for i in xfs.size():
					mm.set_instance_transform(i, xfs[i])
				var mmi := MultiMeshInstance3D.new()
				mmi.multimesh = mm
				mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
				if lod == 0:
					mmi.visibility_range_end = ranges.x if lods[mi] != null else ranges.y
					mmi.visibility_range_end_margin = 8.0
					mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				else:
					mmi.visibility_range_begin = ranges.x
					mmi.visibility_range_begin_margin = 8.0
					mmi.visibility_range_end = ranges.y
					mmi.visibility_range_end_margin = 20.0
					mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows and Chomu.quality >= Chomu.Quality.HIGH else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				_scatter_root.add_child(mmi)

func _add(cells: Dictionary, mi: int, t: Transform3D) -> void:
	var key := Vector2i(floori(t.origin.x / CELL), floori(t.origin.z / CELL))
	if not cells.has(key):
		cells[key] = {}
	if not cells[key].has(mi):
		cells[key][mi] = []
	cells[key][mi].append(t)

func _scatter_all() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var half := (WORLD if using_terrain3d else 256.0) * 0.5 - 6.0
	var q := Chomu.quality
	var r := _lod_ranges()
	# --- trees: 3 fir variants (conifers, higher up) + broadleaf island tree (valleys)
	var firs := _meshes("res://assets/models/trees/fir_sapling.glb")
	var fir_lo := _meshes("res://assets/models/trees/fir_sapling_lod1.glb")
	var broad := _meshes("res://assets/models/trees/island_tree_01.glb")
	var broad_lo := _meshes("res://assets/models/trees/island_tree_01_lod1.glb")
	var tree_meshes: Array = []
	var tree_lods: Array = []
	for i in firs.size():
		tree_meshes.append(firs[i])
		var lo: Mesh = fir_lo[i] if i < fir_lo.size() else null
		if lo:
			_share_materials(lo, firs[i])
		tree_lods.append(lo)
	tree_meshes.append(broad[0])
	_share_materials(broad_lo[0], broad[0])
	tree_lods.append(broad_lo[0])
	var fir_h := firs[0].get_aabb().size.y          # ~1.3 m sapling, scaled into a tree
	var broad_h := broad[0].get_aabb().size.y
	var cells := {}
	var colliders: Array[Transform3D] = []
	var target: int = {0: 600, 1: 1000, 2: 1500, 3: 1900}[q] if using_terrain3d else 450
	var tries := 0
	var placed := 0
	while placed < target and tries < target * 8:
		tries += 1
		var x := rng.randf_range(-half, half)
		var z := rng.randf_range(-half, half)
		if Vector2(x, z).length() < 22.0:
			continue
		var f := _forest.get_noise_2d(x, z)
		if f < -0.05 and rng.randf() > 0.06:   # mostly forests, a few lone trees in meadows
			continue
		var h := height_at(x, z)
		var s := slope_at(x, z)
		if s > 0.2 or h > 70.0:
			continue
		if 1.0 - smoothstep(0.025, 0.06, absf(_trail.get_noise_2d(x, z))) > 0.5:
			continue   # keep trails open
		var conifer := h > 18.0 or rng.randf() < 0.55
		var mi := rng.randi() % firs.size() if conifer else firs.size()
		var height := rng.randf_range(7.0, 12.5) if conifer else rng.randf_range(7.5, 11.0)
		var sc := height / (fir_h if conifer else broad_h)
		var t := Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(sc, sc * rng.randf_range(0.9, 1.1), sc)),
			Vector3(x, h - 0.15, z))
		_add(cells, mi, t)
		placed += 1
		if Vector2(x, z).length() < 140.0:
			colliders.append(t)
	_emit_cells(cells, tree_meshes, tree_lods, r, true)
	var col_body := StaticBody3D.new()
	col_body.name = "TreeTrunks"
	add_child(col_body)
	for t in colliders:
		var cs := CollisionShape3D.new()
		var cyl := CylinderShape3D.new()
		cyl.radius = 0.3
		cyl.height = 5.0
		cs.shape = cyl
		cs.position = t.origin + Vector3(0, 2.5, 0)
		col_body.add_child(cs)
	# --- bushes: Poly Haven shrubs along forest edges and meadows
	var bushes: Array = []
	for p in ["shrub_02", "shrub_03", "shrub_04"]:
		bushes.append_array(_meshes("res://assets/models/bushes/%s.glb" % p))
	var bush_lods := []
	bush_lods.resize(bushes.size())
	cells = {}
	var bush_n: int = {0: 700, 1: 1400, 2: 2600, 3: 3600}[q]
	for i in bush_n:
		var x := rng.randf_range(-half, half)
		var z := rng.randf_range(-half, half)
		var f := _forest.get_noise_2d(x, z)
		if f < -0.25 or Vector2(x, z).length() < 8.0:
			continue
		var h := height_at(x, z)
		if slope_at(x, z) > 0.25 or h > 65.0:
			continue
		var sc := rng.randf_range(1.0, 2.2)
		_add(cells, rng.randi() % bushes.size(), Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * sc), Vector3(x, h - 0.05, z)))
	_emit_cells(cells, bushes, bush_lods, Vector2(0, 70.0 if q >= Chomu.Quality.HIGH else 42.0), q >= Chomu.Quality.HIGH)
	# --- rocks: small Poly Haven rocks on rocky ground + boulders (with collision near spawn)
	var rocks: Array = _meshes("res://assets/models/rocks/rock_07.glb") + _meshes("res://assets/models/rocks/rock_09.glb")
	var rock_lods := []
	rock_lods.resize(rocks.size())
	cells = {}
	for i in {0: 500, 1: 900, 2: 1500, 3: 2000}[q]:
		var x := rng.randf_range(-half, half)
		var z := rng.randf_range(-half, half)
		var h := height_at(x, z)
		var s := slope_at(x, z)
		var w := ground_weights(x, z, h, s)
		if w[1] + w[3] < 0.35 and rng.randf() > 0.08:
			continue
		var sc := rng.randf_range(0.6, 2.4)
		var b := Basis(Vector3.UP, rng.randf() * TAU).rotated(Vector3.RIGHT, rng.randf_range(-0.3, 0.3)).scaled(Vector3.ONE * sc)
		_add(cells, rng.randi() % rocks.size(), Transform3D(b, Vector3(x, h - 0.15 * sc, z)))
	_emit_cells(cells, rocks, rock_lods, Vector2(0, 160.0 if q >= Chomu.Quality.HIGH else 100.0), true)
	var boulder: Mesh = _meshes("res://assets/models/rocks/boulder_01.glb")[0]
	var bshape := boulder.create_convex_shape(true, true)
	var bcells := {}
	var bxf: Array[Transform3D] = []
	for i in 160:
		var x := rng.randf_range(-half, half)
		var z := rng.randf_range(-half, half)
		if Vector2(x, z).length() < 12.0:
			continue
		var h := height_at(x, z)
		var s := slope_at(x, z)
		if s < 0.06 and rng.randf() > 0.3:
			continue
		var sc := rng.randf_range(1.2, 3.6)
		var t := Transform3D(Basis(Vector3.UP, rng.randf() * TAU).rotated(Vector3.FORWARD, rng.randf_range(-0.2, 0.2)).scaled(Vector3.ONE * sc),
			Vector3(x, h - 0.3 * sc, z))
		_add(bcells, 0, t)
		if Vector2(x, z).length() < 160.0:
			bxf.append(t)
	_emit_cells(bcells, [boulder], [null], Vector2(0, 300.0 if q >= Chomu.Quality.HIGH else 200.0), true)
	var rb := StaticBody3D.new()
	rb.name = "BoulderColliders"
	add_child(rb)
	for t in bxf:
		var cs := CollisionShape3D.new()
		cs.shape = bshape
		cs.transform = t
		rb.add_child(cs)

func _build_grass() -> void:
	# 1.5.1: denser, shorter, natural tufts - 7 blades of varied height / lean / width per instance
	# (was 3 tall spiky blades), instanced in a patch that follows the player (grass ground only)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var brng := RandomNumberGenerator.new()
	brng.seed = 77
	for k in 7:
		var a := brng.randf() * TAU
		var off := Vector3(brng.randf_range(-0.07, 0.07), 0, brng.randf_range(-0.07, 0.07))
		var w := brng.randf_range(0.022, 0.04)
		var hgt := brng.randf_range(0.16, 0.36)
		var dx := Vector3(cos(a), 0, sin(a)) * w
		var lean := Vector3(-sin(a), 0, cos(a)) * brng.randf_range(0.03, 0.12)
		var verts := [[off - dx, 0.0], [off + dx, 0.0], [off + lean * 0.4 - dx * 0.6, 0.5], [off + lean * 0.4 + dx * 0.6, 0.5], [off + lean, 1.0]]
		var tris := [[0, 1, 2], [1, 3, 2], [2, 3, 4]]
		for tri in tris:
			for vi in tri:
				var v: Array = verts[vi]
				st.set_uv(Vector2(0.5, 1.0 - v[1]))
				st.set_normal(Vector3.UP)
				st.add_vertex(v[0] + Vector3(0, v[1] * hgt, 0))
	var blade := st.commit()
	var gm := ShaderMaterial.new()
	gm.shader = load("res://scripts/grass.gdshader")
	blade.surface_set_material(0, gm)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = blade
	mm.instance_count = {0: 5000, 1: 12000, 2: 20000, 3: 30000}[Chomu.quality]
	_grass_mmi = MultiMeshInstance3D.new()
	_grass_mmi.multimesh = mm
	_grass_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_grass_mmi)

func _refresh_grass(center: Vector3) -> void:
	_grass_center = center
	var mm := _grass_mmi.multimesh
	var rng := RandomNumberGenerator.new()
	rng.seed = int(center.x) * 73856093 ^ int(center.z) * 19349663
	var r := 24.0
	var i := 0
	var tries := 0
	while i < mm.instance_count and tries < mm.instance_count * 3:
		tries += 1
		var x := center.x + rng.randf_range(-r, r)
		var z := center.z + rng.randf_range(-r, r)
		if not is_grassy(x, z):
			continue
		# shrink towards the patch edge so the moving patch has no visible border
		var edge := clampf((r - maxf(absf(x - center.x), absf(z - center.z))) / 7.0, 0.25, 1.0)
		var s := rng.randf_range(0.8, 1.3) * edge
		mm.set_instance_transform(i, Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s * rng.randf_range(0.8, 1.4), s)), Vector3(x, height_at(x, z) - 0.02, z)))
		i += 1
	mm.visible_instance_count = i

# ------------------------------------------------------------------ sky / sun / quality
func _build_sky() -> void:
	var we := WorldEnvironment.new()
	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = Chomu.hdri_sky("res://assets/sky/sky.hdr", 1.0)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 1.0
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	we.environment = env
	add_child(we)
	sun.light_color = Color(1.0, 0.95, 0.87)
	sun.light_energy = 1.35
	sun.shadow_enabled = true
	add_child(sun)
	_apply_quality()
	Chomu.quality_changed.connect(func(_q): _apply_quality())
	_update_sun()

## Forward+: AgX, SDFGI, SSAO + SSIL, volumetric fog, PCSS soft sun shadows, TAA.
## Mobile / Compatibility: ACES, sky ambient instead of GI, depth fog, filtered shadows.
func _apply_quality() -> void:
	Chomu.apply_environment(env, {"fog_color": Color(0.74, 0.8, 0.88), "fog_density": 0.0016, "fog_sky": 0.08,
		"vol_fog": 0.0045, "vol_length": 200.0, "vol_sky": 0.05, "glow": 0.4, "exposure": 0.9,
		"saturation": 1.04, "contrast": 1.05, "sdfgi": true, "ssr": false, "gi_energy": 0.9})
	Chomu.apply_sun(sun, 220.0)
	if Chomu.is_forward_plus():
		env.sdfgi_min_cell_size = 0.4
		env.sdfgi_y_scale = Environment.SDFGI_Y_SCALE_50_PERCENT
		env.sdfgi_bounce_feedback = 0.5
		env.ambient_light_energy = 0.55
		env.volumetric_fog_anisotropy = 0.6
		env.volumetric_fog_gi_inject = 0.6
		sun.light_angular_distance = 0.5        # PCSS: contact-hardening soft shadows
		sun.shadow_blur = 1.5
		sun.light_volumetric_fog_energy = 1.4
	else:
		env.ambient_light_energy = 1.25         # no GI: lift the sky ambient
		env.fog_density = 0.0019
		env.fog_aerial_perspective = 0.6
		sun.light_angular_distance = 0.0
		sun.shadow_blur = 2.0                   # wide PCF blur stands in for PCSS
	sun.shadow_bias = 0.04
	sun.shadow_normal_bias = 1.2

func _update_sun() -> void:
	env.sky_rotation = Vector3(0, deg_to_rad(sky_yaw), 0)
	var sdir := Basis(Vector3.UP, deg_to_rad(sky_yaw)) * HDRI_SUN.normalized()
	sun.look_at_from_position(Vector3.ZERO, -sdir, Vector3.UP)
	if _info:
		_info.text = "Sun %d°" % int(fposmod(rad_to_deg(atan2(sdir.x, -sdir.z)), 360.0))

func _process(delta: float) -> void:
	if Input.is_action_just_pressed("skill_1"):
		sky_yaw = fposmod(sky_yaw + 45.0, 360.0)
		_update_sun()
	if player and player.global_position.distance_to(_grass_center) > 12.0:
		_refresh_grass(player.global_position)
	if Input.is_action_just_pressed("tool"):
		_cycle_tool()
	if _tool_mode != "" and not using_terrain3d and Input.is_action_pressed("interact"):
		var p: Vector3 = player.global_position + player.model.global_basis.z * 4.0
		(terrain as ChomuTerrain).brush(p, 4.0, delta * (3.0 if _tool_mode in ["raise", "lower"] else 1.5), _tool_mode)

func _cycle_tool() -> void:
	if using_terrain3d:
		hud.toast("Terrain3D: sculpt, paint & foliage in the editor (Terrain3D tools panel)", 3.0)
		return
	var modes := ["", "raise", "lower", "smooth", "dirt", "rock", "grass"]
	_tool_mode = modes[(modes.find(_tool_mode) + 1) % modes.size()]
	_tool_label.text = "" if _tool_mode == "" else "TOOL: %s  (hold E / USE in front of you)" % _tool_mode.to_upper()

# ------------------------------------------------------------------ HUD
func _build_hud() -> void:
	hud = ChomuHUD.new("Open World")
	add_child(hud)
	var p := PanelContainer.new()
	p.position = Vector2(16, 70)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var vb := VBoxContainer.new()
	p.add_child(vb)
	_info = Chomu.label("", 22, Chomu.ORANGE)
	vb.add_child(_info)
	var tl := Chomu.label("Terrain: " + ("Terrain3D" if using_terrain3d else "CHoMU heightmap"), 14, Color(1, 1, 1, 0.7))
	vb.add_child(tl)
	hud.root.add_child(p)
	_tool_label = Chomu.label("", 20, Chomu.TEXT)
	_tool_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_tool_label.position = Vector2(-260, -60)
	hud.root.add_child(_tool_label)
	if not using_terrain3d:
		touch.set_buttons(touch.buttons + [{"action": "interact", "label": "USE"}])
	_update_sun()

# ------------------------------------------------------------------ screenshots (CI)
func shot_count() -> int:
	return 2

func shot_warmup() -> int:
	return 24

func shot_wait() -> int:
	return 14

func shot_pose(i: int) -> void:
	if i == 0:
		# meadow at spawn, looking past the hero towards forest and mountains
		player.cam_yaw = deg_to_rad(160)
		player.cam_pitch = -0.1
		player.model.rotation.y = deg_to_rad(-20)
	else:
		# vantage point on a ridge above the valley
		var best := Vector3(0, -INF, 0)
		for a in 24:
			var p := Vector2.from_angle(TAU * a / 24.0) * 70.0
			var h := height_at(p.x, p.y)
			if h > best.y and h < 40.0 and slope_at(p.x, p.y) < 0.15:
				best = Vector3(p.x, h, p.y)
		if best.y == -INF:
			best = Vector3(0, height_at(0, 0), 0)
		player.global_position = best + Vector3(0, 1.0, 0)
		player.velocity = Vector3.ZERO
		player.cam_yaw = atan2(best.x, best.z)    # look back over the valley
		player.cam_pitch = -0.16
		player.spring.spring_length = 6.5
		_refresh_grass(player.global_position)
	for f in 6:
		await get_tree().physics_frame
