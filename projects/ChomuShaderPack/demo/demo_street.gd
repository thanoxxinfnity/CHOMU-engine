extends Node3D
## CHoMU Shader Pack demo: a small street built from code (road, sidewalks, buildings with
## fake-interior windows, car-paint car proxy, water pool, Poly Haven street props).
## Buttons: "Shaders / Looks" (preset browser), "Poly Haven" (online assets), "Menu" (pause menu).
## Drag to orbit the camera.
## Command line (after --):  --selftest   |   --shots   (writes thumbs + screenshots, then quits)

const A := "res://addons/chomu_shaders/"
const TEX := A + "assets/textures/"
const WET_ROAD := preload("res://addons/chomu_shaders/shaders/wet_road.gdshader")
const TRIPLANAR := preload("res://addons/chomu_shaders/shaders/triplanar_pbr.gdshader")
const GLASS := preload("res://addons/chomu_shaders/shaders/glass_interior.gdshader")
const CAR := preload("res://addons/chomu_shaders/shaders/car_paint.gdshader")
const WATER := preload("res://addons/chomu_shaders/shaders/water.gdshader")
const WATER_MOBILE := preload("res://addons/chomu_shaders/shaders/water_mobile.gdshader")
const TOON := preload("res://addons/chomu_shaders/shaders/toon.gdshader")
const OUTLINE := preload("res://addons/chomu_shaders/shaders/toon_outline.gdshader")

var cam: Camera3D
var yaw := 0.6
var pitch := -0.22
var dist := 16.0
var auto_orbit := true
var lamps: Array[OmniLight3D] = []
var glass_mats: Array[ShaderMaterial] = []
var look_label: Label
var road_mat: ShaderMaterial
var pause_menu: Control

func _ready() -> void:
	_build_world()
	_build_ui()
	var looks := get_node_or_null("/root/ChomuLooks")
	if looks:
		looks.look_changed.connect(_on_look_changed)
	var args := OS.get_cmdline_user_args()
	if "--selftest" in args:
		_selftest.call_deferred()
	elif "--shots" in args:
		_shots.call_deferred()
	elif "--uishots" in args:
		_uishots.call_deferred()

# ------------------------------------------------------------------ world

func _tex(id: String, map: String) -> Texture2D:
	var p := "%s%s/%s_%s_1k.jpg" % [TEX, id, id, map]
	return load(p) if ResourceLoader.exists(p) else null

func _triplanar(id: String, scale := 0.33, tint := Color.WHITE) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = TRIPLANAR
	m.set_shader_parameter("albedo_tex", _tex(id, "diff"))
	m.set_shader_parameter("normal_tex", _tex(id, "nor_gl"))
	m.set_shader_parameter("roughness_tex", _tex(id, "rough"))
	m.set_shader_parameter("ao_tex", _tex(id, "ao"))
	m.set_shader_parameter("scale", scale)
	m.set_shader_parameter("tint", tint)
	return m

func _box(size: Vector3, pos: Vector3, mat: Material, parent: Node = self) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	mi.mesh = b
	mi.position = pos
	mi.material_override = mat
	parent.add_child(mi)
	return mi

func _build_world() -> void:
	var we := WorldEnvironment.new()
	we.name = "WorldEnvironment"
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.shadow_enabled = true
	sun.rotation_degrees = Vector3(-50, -35, 0)
	add_child(sun)

	# ground (grass)
	var g := MeshInstance3D.new()
	var gp := PlaneMesh.new()
	gp.size = Vector2(120, 120)
	g.mesh = gp
	g.position.y = -0.02
	g.material_override = _triplanar("leafy_grass", 0.25)
	add_child(g)

	# road with wet shader (asphalt_02)
	var road := MeshInstance3D.new()
	road.name = "Road"
	var rp := PlaneMesh.new()
	rp.size = Vector2(9, 70)
	rp.subdivide_depth = 4
	road.mesh = rp
	var rm := ShaderMaterial.new()
	rm.shader = WET_ROAD
	rm.set_shader_parameter("albedo_tex", _tex("asphalt_02", "diff"))
	rm.set_shader_parameter("normal_tex", _tex("asphalt_02", "nor_gl"))
	rm.set_shader_parameter("roughness_tex", _tex("asphalt_02", "rough"))
	road.material_override = rm
	road_mat = rm
	add_child(road)
	# lane markings
	var paint := StandardMaterial3D.new()
	paint.albedo_color = Color(0.92, 0.9, 0.82)
	paint.roughness = 0.6
	for i in range(-16, 17, 2):
		_box(Vector3(0.15, 0.01, 1.4), Vector3(0, 0.005, i * 2.0), paint)

	# sidewalks
	var walk := _triplanar("pavement_02", 0.5)
	_box(Vector3(3, 0.18, 70), Vector3(-6, 0.09, 0), walk)
	_box(Vector3(3, 0.18, 70), Vector3(6, 0.09, 0), walk)

	# buildings
	var mats := [_triplanar("red_brick_03", 0.4), _triplanar("beige_wall_001", 0.3), _triplanar("concrete_floor_worn_001", 0.25),
		_triplanar("red_brick_03", 0.4, Color(0.8, 0.85, 0.95))]
	var z := -28.0
	var i := 0
	while z < 28.0:
		for side in [-1, 1]:
			var w: float = 8.0 + float((i * 7) % 4)
			var h: float = 8.0 + float((i * 13 + (3 if side > 0 else 0)) % 14)
			var d := 8.0
			var x: float = side * (7.5 + d * 0.5)
			var b := _box(Vector3(d, h, w - 0.6), Vector3(x, h * 0.5, z + w * 0.5), mats[(i + (1 if side > 0 else 0)) % mats.size()])
			b.name = "Building_%d_%s" % [i, "L" if side < 0 else "R"]
			# window facade facing the road
			var q := MeshInstance3D.new()
			var qm := QuadMesh.new()
			qm.size = Vector2(w - 1.6, h - 3.0)
			q.mesh = qm
			q.position = Vector3(x - side * (d * 0.5 + 0.02), 1.5 + (h - 3.0) * 0.5 + 0.6, z + w * 0.5)
			q.rotation_degrees.y = -90.0 * side
			var gm := ShaderMaterial.new()
			gm.shader = GLASS
			gm.set_shader_parameter("windows", Vector2(round((w - 1.6) / 2.2), round((h - 3.0) / 3.0)))
			q.material_override = gm
			glass_mats.append(gm)
			add_child(q)
		z += 8.0 + float((i * 7) % 4)
		i += 1

	# car proxy with car paint
	var car := Node3D.new()
	car.name = "CarProxy"
	car.position = Vector3(2.0, 0, 3.0)
	add_child(car)
	var cp := ShaderMaterial.new()
	cp.shader = CAR
	var body := _box(Vector3(1.8, 0.7, 4.3), Vector3(0, 0.65, 0), cp, car)
	body.name = "Body"
	var cabin := _box(Vector3(1.6, 0.6, 2.2), Vector3(0, 1.3, -0.2), cp, car)
	cabin.name = "Cabin"
	var tyre := StandardMaterial3D.new()
	tyre.albedo_color = Color(0.05, 0.05, 0.05)
	tyre.roughness = 0.8
	for wx in [-0.9, 0.9]:
		for wz in [-1.4, 1.4]:
			var wheel := MeshInstance3D.new()
			var cy := CylinderMesh.new()
			cy.top_radius = 0.36
			cy.bottom_radius = 0.36
			cy.height = 0.28
			wheel.mesh = cy
			wheel.rotation_degrees.z = 90
			wheel.position = Vector3(wx, 0.36, wz)
			wheel.material_override = tyre
			car.add_child(wheel)
	# car-paint showcase sphere
	var sph := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.8
	sm.height = 1.6
	sph.mesh = sm
	sph.name = "PaintSphere"
	sph.position = Vector3(-2.2, 0.8, 6.0)
	var cp2 := ShaderMaterial.new()
	cp2.shader = CAR
	cp2.set_shader_parameter("paint_color", Color(0.05, 0.2, 0.75))
	cp2.set_shader_parameter("flip_color", Color(0.3, 0.05, 0.4))
	sph.material_override = cp2
	sph.add_to_group("chomu_ph_target")   # Poly Haven textures get applied here in-game
	add_child(sph)

	# toon character proxy
	var ch := MeshInstance3D.new()
	var cap := CapsuleMesh.new()
	cap.radius = 0.35
	cap.height = 1.7
	ch.mesh = cap
	ch.position = Vector3(-6.0, 1.05, 4.0)
	var tm := ShaderMaterial.new()
	tm.shader = TOON
	tm.set_shader_parameter("albedo", Color(1.0, 0.55, 0.6))
	var om := ShaderMaterial.new()
	om.shader = OUTLINE
	tm.next_pass = om
	ch.material_override = tm
	add_child(ch)

	# water pool on the left sidewalk side
	var rim := _triplanar("concrete_floor_worn_001", 0.5)
	_box(Vector3(0.4, 0.5, 6.4), Vector3(-10.2, 0.25, 10), rim)
	_box(Vector3(0.4, 0.5, 6.4), Vector3(-15.8, 0.25, 10), rim)
	_box(Vector3(6.0, 0.5, 0.4), Vector3(-13, 0.25, 7.0), rim)
	_box(Vector3(6.0, 0.5, 0.4), Vector3(-13, 0.25, 13.0), rim)
	_box(Vector3(5.6, 0.05, 5.6), Vector3(-13, -0.6, 10), rim)
	var water := MeshInstance3D.new()
	var wp := PlaneMesh.new()
	wp.size = Vector2(5.6, 5.6)
	wp.subdivide_width = 24
	wp.subdivide_depth = 24
	water.mesh = wp
	water.position = Vector3(-13, 0.35, 10)
	var wm := ShaderMaterial.new()
	wm.shader = WATER_MOBILE if RenderingServer.get_current_rendering_method() == "gl_compatibility" else WATER
	water.material_override = wm
	water.name = "Water"
	add_child(water)

	# Poly Haven props
	for zz in [-20.0, -6.0, 8.0, 22.0]:
		for side in [-1, 1]:
			var lamp := _spawn_model("street_lamp_01", Vector3(side * 4.9, 0.18, zz), 90.0 if side < 0 else -90.0)
			if lamp:
				var ol := OmniLight3D.new()
				ol.light_color = Color(1.0, 0.8, 0.55)
				ol.omni_range = 9.0
				ol.light_energy = 0.0
				ol.position = Vector3(side * 3.6, 5.2, zz)
				add_child(ol)
				lamps.append(ol)
	_spawn_model("concrete_road_barrier", Vector3(3.2, 0.0, -10.0), 0.0)
	_spawn_model("concrete_road_barrier", Vector3(1.0, 0.0, -10.0), 0.0)
	_spawn_model("fire_hydrant", Vector3(5.2, 0.18, 1.0), 0.0)

	cam = Camera3D.new()
	cam.name = "Camera"
	cam.far = 400.0
	add_child(cam)
	_update_cam()

func _spawn_model(id: String, pos: Vector3, rot_y: float) -> Node3D:
	var p := A + "assets/models/%s/%s_1k.gltf" % [id, id]
	if not ResourceLoader.exists(p):
		return null
	var n: Node3D = (load(p) as PackedScene).instantiate()
	n.position = pos
	n.rotation_degrees.y = rot_y
	add_child(n)
	return n

func _update_cam() -> void:
	var target := Vector3(0, 2.0, 4.0)
	var off := Vector3(sin(yaw) * cos(pitch), -sin(pitch), cos(yaw) * cos(pitch)) * dist
	cam.position = target + off
	cam.look_at(target)

func _process(delta: float) -> void:
	if auto_orbit and not get_tree().paused:
		yaw += delta * 0.08
		_update_cam()

func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventScreenDrag:
		auto_orbit = false
		yaw -= e.relative.x * 0.005
		pitch = clamp(pitch - e.relative.y * 0.004, -1.2, -0.05)
		_update_cam()
	elif e is InputEventMouseMotion and (e.button_mask & MOUSE_BUTTON_MASK_LEFT):
		auto_orbit = false
		yaw -= e.relative.x * 0.005
		pitch = clamp(pitch - e.relative.y * 0.004, -1.2, -0.05)
		_update_cam()

func _on_look_changed(look: String) -> void:
	var night := look in ["Night", "Horror", "Rainy"]
	for l in lamps:
		l.light_energy = 2.5 if look == "Night" else (1.2 if night else 0.0)
	for gm in glass_mats:
		gm.set_shader_parameter("interior_brightness", 2.5 if look == "Night" else (0.6 if look == "Horror" else 1.0))
		gm.set_shader_parameter("lights_on", 0.55 if night else 0.35)
	if road_mat:
		var wet := look in ["Rainy", "Night", "Horror"]
		road_mat.set_shader_parameter("wetness", 0.85 if wet else 0.25)
		road_mat.set_shader_parameter("puddle_amount", 0.5 if wet else 0.2)
	if look_label:
		look_label.text = "Look: " + look

# ------------------------------------------------------------------ UI

func _btn(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = "  " + text + "  "
	b.custom_minimum_size = Vector2(0, 64)
	b.add_theme_font_size_override("font_size", 22)
	b.pressed.connect(cb)
	return b

func _build_ui() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 50
	layer.name = "HUD"
	add_child(layer)
	var bar := HBoxContainer.new()
	bar.position = Vector2(16, 16)
	bar.add_theme_constant_override("separation", 10)
	layer.add_child(bar)
	bar.add_child(_btn("Shaders / Looks", _open_looks))
	bar.add_child(_btn("Poly Haven", _open_ph))
	bar.add_child(_btn("Menu", _toggle_menu))
	look_label = Label.new()
	look_label.add_theme_font_size_override("font_size", 22)
	look_label.add_theme_color_override("font_outline_color", Color.BLACK)
	look_label.add_theme_constant_override("outline_size", 6)
	bar.add_child(look_label)

	# simple pause menu (shows how to open the browser from a pause/settings menu)
	pause_menu = PanelContainer.new()
	pause_menu.process_mode = Node.PROCESS_MODE_ALWAYS
	pause_menu.set_anchors_preset(Control.PRESET_CENTER)
	pause_menu.position = Vector2(-160, -150)
	pause_menu.visible = false
	layer.add_child(pause_menu)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	pause_menu.add_child(v)
	var t := Label.new()
	t.text = "Paused"
	t.add_theme_font_size_override("font_size", 28)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	v.add_child(_btn("Shaders / Looks", _open_looks))
	v.add_child(_btn("Poly Haven Assets", _open_ph))
	v.add_child(_btn("Resume", _toggle_menu))

func _open_looks() -> void:
	var l := get_node_or_null("/root/ChomuLooks")
	if l:
		l.open_browser()

func _open_ph() -> void:
	var l := get_node_or_null("/root/ChomuLooks")
	if l:
		l.open_polyhaven()

func _toggle_menu() -> void:
	pause_menu.visible = not pause_menu.visible
	get_tree().paused = pause_menu.visible

# ------------------------------------------------------------------ automation

func _selftest() -> void:
	var looks := get_node("/root/ChomuLooks")
	print("[demo selftest] renderer=", looks.get_renderer())
	for look in looks.list_looks():
		var ok: bool = looks.apply_look(look, null, false)
		await get_tree().process_frame
		var we := get_node("WorldEnvironment") as WorldEnvironment
		print("[demo selftest] look ", look, " ok=", ok, " env=", we.environment != null, " sky=", we.environment.sky.sky_material.get_class())
	looks.apply_look("Realistic", null, false)
	var b: Control = looks.open_browser()
	print("[demo selftest] look browser open=", b != null)
	var ph: ChomuPolyHavenBrowser = looks.open_polyhaven()
	print("[demo selftest] poly haven browser open=", ph != null)
	var c := ph.client
	var cats := await c.get_categories("hdris")
	print("[demo selftest] api categories hdris=", cats.get("all", -1))
	var list := await c.get_assets("textures", "asphalt")
	print("[demo selftest] api textures/asphalt count=", list.size())
	var th := await c.get_thumbnail("asphalt_02", "")
	print("[demo selftest] thumbnail ok=", th != null, " size=", th.get_size() if th else Vector2.ZERO)
	var r := await c.download_asset("textures", "asphalt_02", "1k", "user://polyhaven_cache/")
	print("[demo selftest] runtime download ok=", r.ok, " maps=", r.maps.keys())
	var mat := ChomuAssetApply.make_material(r.maps)
	print("[demo selftest] runtime material albedo=", mat.albedo_texture != null)
	var hd := await c.download_asset("hdris", "moonlit_golf", "1k", "user://polyhaven_cache/")
	var htex := ChomuAssetApply.load_texture(hd.main, false)
	print("[demo selftest] runtime hdr load ok=", htex != null)
	var md := await c.download_asset("models", "fire_hydrant", "1k", "user://polyhaven_cache/")
	var node := ChomuAssetApply.load_model(md.main)
	print("[demo selftest] runtime gltf load ok=", node != null)
	if node:
		node.free()
	await get_tree().create_timer(0.5).timeout
	print("[demo selftest] DONE")
	get_tree().quit()

func _shots() -> void:
	var looks := get_node("/root/ChomuLooks")
	auto_orbit = false
	($HUD as CanvasLayer).visible = false
	yaw = 0.55
	pitch = -0.2
	dist = 15.0
	_update_cam()
	var dir := "res://addons/chomu_shaders/thumbs/"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	var shots := ProjectSettings.globalize_path("res://../ChomuShaderPack_shots/")
	DirAccess.make_dir_recursive_absolute(shots)
	for f in 6:
		await get_tree().process_frame  # let ChomuLooks finish its start-up auto-apply first
	if "--nopost" in OS.get_cmdline_user_args():
		looks.set_post_enabled(false)
	var only := []
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			only = a.substr(7).split(",")
	for look in looks.list_looks():
		if not only.is_empty() and not look in only:
			continue
		looks.apply_look(look, null, false)
		if "--notoon" in OS.get_cmdline_user_args():
			looks.toonify(self, false)
		for f in 12:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		img.save_png(shots.path_join(look.to_lower() + ".png"))
		var th := img.duplicate()
		th.resize(384, 216, Image.INTERPOLATE_LANCZOS)
		th.save_png(ProjectSettings.globalize_path(dir + look.to_lower() + ".png"))
		print("[shots] ", look)
	looks.toonify(self, false)
	get_tree().quit()

func _snap(name: String) -> void:
	for f in 8:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var shots := ProjectSettings.globalize_path("res://../ChomuShaderPack_shots/")
	DirAccess.make_dir_recursive_absolute(shots)
	img.save_png(shots.path_join(name + ".png"))
	print("[uishots] ", name)

func _dock_mode(c: Control, width: float) -> void:
	c.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	c.offset_left = -width
	c.offset_right = 0
	c.offset_top = 0
	c.offset_bottom = 0

func _uishots() -> void:
	var looks := get_node("/root/ChomuLooks")
	for f in 6:
		await get_tree().process_frame
	looks.apply_look("Realistic", null, false)
	for f in 10:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var b: ChomuShaderBrowser = looks.open_browser()
	await get_tree().process_frame
	b._select("Night", true)
	b._compare.split = 0.45
	await _snap("ui_looks_browser")
	b._on_cat("Stylized")
	b._select("Anime", true)
	await _snap("ui_looks_browser_stylized")
	b._on_cat("All")
	_dock_mode(b, 460)
	b._select("Sunset", true)
	await _snap("ui_looks_browser_narrow")
	b.visible = false
	var ph: ChomuPolyHavenBrowser = looks.open_polyhaven()
	for i in 40:
		await get_tree().create_timer(0.25).timeout
		if ph._grid.get_child_count() > 4:
			break
	await get_tree().create_timer(4.0).timeout
	var first := ph._grid.get_child(0) as Button
	if first:
		first.pressed.emit()
	await _snap("ui_polyhaven_browser")
	ph._select_type("textures")
	for i in 40:
		await get_tree().create_timer(0.25).timeout
		if ph._grid.get_child_count() > 4:
			break
	await get_tree().create_timer(4.0).timeout
	var c2 := ph._grid.get_child(1) as Button
	if c2:
		c2.pressed.emit()
	await _snap("ui_polyhaven_textures")
	_dock_mode(ph, 460)
	await get_tree().create_timer(1.0).timeout
	await _snap("ui_polyhaven_narrow")
	get_tree().quit()
