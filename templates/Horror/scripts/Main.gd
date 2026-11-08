extends Node3D
## Horror template: a dark abandoned house. Find the key, unlock the front door,
## and don't let the ghost catch you. Hide in wardrobes. One scripted jump scare.
## Level is built from simple wall/floor helpers so you can redraw the floor plan in minutes.

const PlayerScript := preload("res://scripts/Player.gd")
const GhostScript := preload("res://scripts/Ghost.gd")
const H := 3.0          # wall height
const DOOR := 1.5       # doorway width

var player: CharacterBody3D
var ghost: CharacterBody3D
var hud: ChomuHUD
var touch: ChomuTouchControls
var env: Environment
var nav := NavigationRegion3D.new()
var has_key := false
var over := false
var m_wall: StandardMaterial3D
var m_floor: StandardMaterial3D
var m_ceil: StandardMaterial3D
var _prompt: Label
var _objective: Label
var _battery: ProgressBar
var _stamina: ProgressBar
var _vignette: ColorRect
var _flash: ColorRect
var _grain: ColorRect
var _end: PanelContainer
var _end_title: Label
var _hall_light: OmniLight3D
var _bulb_mat: StandardMaterial3D
var _scare_done := false
var _amb := AudioStreamPlayer.new()
var _chase := AudioStreamPlayer.new()
var _heart := AudioStreamPlayer.new()
var _sfx := AudioStreamPlayer.new()
var _key_node: Node3D

func _ready() -> void:
	_build_env()
	add_child(nav)
	_build_house()
	_bake_nav()
	player = PlayerScript.new()
	player.position = Vector3(-10, 0.05, 0)
	player.yaw = deg_to_rad(-90)
	add_child(player)
	ghost = GhostScript.new()
	ghost.player = player
	ghost.waypoints.assign([Vector3(6, 0, 0), Vector3(9.8, 0, 3.6), Vector3(0, 0, 5.5), Vector3(-8, 0, 5.5), Vector3(-6, 0, 0),
		Vector3(-7, 0, -5), Vector3(5, 0, -5), Vector3(9, 0, -6)])
	add_child(ghost)
	ghost.global_position = Vector3(8, 0.05, -6)
	ghost.caught_player.connect(_on_caught)
	if Chomu.shots_prefix != "":
		ghost.active = false  # screenshot runs: software GL is slow, keep the ghost posed
	touch = ChomuTouchControls.new()
	touch.buttons = [{"action": "interact", "label": "USE", "size": 1.3}, {"action": "flashlight", "label": "LIGHT"},
		{"action": "sprint", "label": "RUN"}, {"action": "crouch", "label": "CROUCH"}]
	add_child(touch)
	player.touch = touch
	_build_hud()
	player.prompt_changed.connect(func(t): _prompt.text = t)
	_audio()
	_apply_quality()  # again, now that lights, torch and grain exist

# ------------------------------------------------------------------ environment
func _build_env() -> void:
	var we := WorldEnvironment.new()
	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = Chomu.hdri_sky("res://assets/sky/sky.hdr", 0.25)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.25, 0.3, 0.42)
	env.ambient_light_energy = 0.06
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	we.environment = env
	add_child(we)
	var moon := DirectionalLight3D.new()
	moon.rotation_degrees = Vector3(-35, 30, 0)
	moon.light_color = Color(0.55, 0.65, 0.9)
	moon.light_energy = 0.12
	moon.shadow_enabled = true
	add_child(moon)
	_apply_quality()
	Chomu.quality_changed.connect(func(_q): _apply_quality())

func _apply_quality() -> void:
	# Forward+: volumetric fog (torch beam), SSAO + SSIL, SDFGI, AgX, soft torch shadows, film grain.
	# Mobile / Compatibility fallback: dense depth fog, ACES, hard shadows on the torch only, lighter grain.
	Chomu.apply_environment(env, {"fog_color": Color(0.05, 0.06, 0.08), "fog_density": 0.09, "fog_sky": 0.9,
		"vol_fog": 0.05, "vol_length": 32.0, "vol_emission": Color(0.0, 0.0, 0.0), "vol_sky": 0.0,
		"glow": 0.4, "exposure": 1.15, "indoor": true, "contrast": 1.12, "saturation": 0.72, "gi_energy": 0.6})
	env.ssr_enabled = false
	var fp := Chomu.is_forward_plus()
	if fp:
		env.ssao_radius = 0.8
		env.ssao_intensity = 2.4
		env.ssao_power = 1.6
		env.ssao_detail = 0.7
		env.ssao_light_affect = 0.15
		env.ssil_radius = 3.0
		env.volumetric_fog_anisotropy = 0.6
		env.volumetric_fog_gi_inject = 0.4
	for l in _lights:
		l.shadow_enabled = fp or Chomu.quality >= Chomu.Quality.HIGH and Chomu.renderer() == "mobile"
		l.light_size = 0.12 if fp else 0.0
	if player:
		player.torch.light_size = 0.04 if fp else 0.0          # PCSS soft torch shadows on Forward+
		player.torch.shadow_blur = 1.5 if fp else 1.0
		player.torch.shadow_normal_bias = 1.2
	if _grain:
		var g := 0.075 if fp else (0.05 if Chomu.renderer() == "mobile" else 0.045)
		(_grain.material as ShaderMaterial).set_shader_parameter("amount", g if Chomu.quality >= Chomu.Quality.MEDIUM else 0.0)

# ------------------------------------------------------------------ house
## Realistic pass (v1.4): Poly Haven CC0 2K PBR sets (decrepit wallpaper, worn wood floor,
## interior ceiling, dark-wood wainscot / door casings, rough pine doors, dirty carpet) and
## CC0 Poly Haven furniture. The floor plan and gameplay layout are unchanged.
const MODELS := "res://assets/models/%s/%s.gltf"
var m_wood: StandardMaterial3D
var m_door: StandardMaterial3D
var m_rug: StandardMaterial3D
var _lights: Array[Light3D] = []

func _build_house() -> void:
	m_wall = Chomu.pbr("res://assets/tex/decrepit_wallpaper", 0.45, true)
	m_wall.albedo_color = Color(0.82, 0.8, 0.74)
	m_floor = Chomu.pbr("res://assets/tex/wood_floor_worn", 0.4, true)
	m_ceil = Chomu.pbr("res://assets/tex/ceiling_interior", 0.3, true)
	m_ceil.albedo_color = Color(0.62, 0.6, 0.56)
	m_wood = Chomu.pbr("res://assets/tex/dark_wood", 0.6, true)
	m_wood.albedo_color = Color(0.7, 0.62, 0.55)
	m_door = Chomu.pbr("res://assets/tex/rough_pine_door")
	m_door.uv1_scale = Vector3(3, 2, 1)  # BoxMesh packs faces in a 3x2 atlas: one full door per face
	m_door.albedo_color = Color(0.62, 0.55, 0.5)
	m_rug = Chomu.pbr("res://assets/tex/dirty_carpet", 0.5, true)
	m_rug.albedo_color = Color(0.8, 0.7, 0.66)
	# floor + ceiling
	_box(Vector3(0, -0.1, 0), Vector3(25, 0.2, 19), m_floor)
	_box(Vector3(0, H + 0.1, 0), Vector3(25, 0.2, 19), m_ceil)
	# outer walls (front door gap at east end of hall)
	_wall_x(-9.0, -12.0, 12.0, [])
	_wall_x(9.0, -12.0, 12.0, [])
	_wall_z(-12.0, -9.0, 9.0, [])
	_wall_z(12.0, -9.0, 9.0, [0.0])
	# hall walls with doorways into rooms
	_wall_x(1.5, -12.0, 12.0, [-8.0, 0.0, 8.0])
	_wall_x(-1.5, -12.0, 12.0, [-7.0, 6.0])
	# room dividers
	_wall_z(-4.0, 1.5, 9.0, [])
	_wall_z(4.0, 1.5, 9.0, [5.0])
	_wall_z(-2.0, -9.0, -1.5, [-5.5])
	# interior doors, left open against the wall (rough pine leaves)
	_open_door(Vector3(-8.75, 0, 1.5), 1, true)
	_open_door(Vector3(-0.75, 0, 1.5), 1, true)
	_open_door(Vector3(7.25, 0, 1.5), 1, true)
	_open_door(Vector3(-7.75, 0, -1.5), -1, true)
	_open_door(Vector3(5.25, 0, -1.5), -1, true)
	_open_door(Vector3(4.0, 0, 4.25), 1, false)
	_open_door(Vector3(-2.0, 0, -4.75), 1, false)
	# front door (locked)
	var door := StaticBody3D.new()
	door.set_script(preload("res://scripts/Door.gd"))
	door.main = self
	add_child(door)
	door.global_position = Vector3(11.9, 0, 0)
	# wardrobes (hide spots)
	_wardrobe(Vector3(-11.45, 0, 7.5), -90.0)
	_wardrobe(Vector3(11.45, 0, -7.0), 90.0)
	_wardrobe(Vector3(-0.5, 0, 8.45), 180.0)
	_furnish()
	# key on the dining table in the north-east room
	_key_node = Area3D.new()
	_key_node.set_script(preload("res://scripts/Key.gd"))
	_key_node.main = self
	add_child(_key_node)
	_key_node.global_position = Vector3(7.3, 1.02, 5.4)
	# flickering hall chandelier
	_hall_light = OmniLight3D.new()
	_hall_light.position = Vector3(-2, H - 0.75, 0)
	_hall_light.light_color = Color(1.0, 0.72, 0.42)
	_hall_light.light_energy = 1.4
	_hall_light.omni_range = 7.5
	_hall_light.omni_attenuation = 1.4
	_hall_light.shadow_enabled = true
	_hall_light.light_size = 0.15
	add_child(_hall_light)
	_lights.append(_hall_light)
	_bulb_mat = StandardMaterial3D.new()
	_bulb_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_bulb_mat.albedo_color = Color(1, 0.75, 0.45)
	_bulb_mat.emission_enabled = true
	_bulb_mat.emission = Color(1, 0.7, 0.4)
	_bulb_mat.emission_energy_multiplier = 6.0
	var bulb := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.045
	sm.height = 0.09
	bulb.mesh = sm
	bulb.material_override = _bulb_mat
	bulb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	bulb.position = _hall_light.position
	add_child(bulb)
	_prop("lantern_chandelier_01", Vector3(-2, H, 0), 0.0, false)
	# a weak candle glow over the key table so the first goal reads in the dark
	var candle := OmniLight3D.new()
	candle.position = Vector3(7.0, 1.35, 5.5)
	candle.light_color = Color(1.0, 0.6, 0.3)
	candle.light_energy = 0.55
	candle.omni_range = 3.5
	candle.shadow_enabled = true
	add_child(candle)
	_lights.append(candle)
	# jump-scare trigger at the doorway of the middle north room
	var a := Area3D.new()
	a.collision_mask = 2
	var col2 := CollisionShape3D.new()
	var bs2 := BoxShape3D.new()
	bs2.size = Vector3(1.6, 2, 1.0)
	col2.shape = bs2
	a.add_child(col2)
	add_child(a)
	a.global_position = Vector3(0, 1, 2.2)
	a.body_entered.connect(func(b):
		if b == player and not _scare_done:
			_jump_scare())

## Furniture and props (all Poly Haven CC0, 1K glTF). Yaw: model front (+Z) faces into the room.
## Against north wall: 180, south: 0, west: 90, east: -90.
func _furnish() -> void:
	# --- hall: runner rug, portraits, mirror by the front door
	_rug(Vector3(0, 0, 0), Vector2(20.0, 1.3))
	_prop("fancy_picture_frame_01", Vector3(-4.5, 1.65, 1.39), 180.0, false, true)
	_prop("fancy_picture_frame_01", Vector3(3.6, 1.6, -1.39), 0.0, false, true)
	_prop("ornate_mirror_01", Vector3(10.6, 1.75, 1.39), 180.0, false, true)
	_prop("ClassicNightstand_01", Vector3(-11.67, 0, 0.9), 90.0)
	_prop("marble_bust_01", Vector3(-11.67, 0.7, 0.9), 90.0, false)
	# --- north-west bedroom
	_rug(Vector3(-8, 0, 5.2), Vector2(3.2, 2.4))
	_prop("GothicBed_01", Vector3(-6.6, 0, 7.85), 180.0)
	_prop("ClassicNightstand_01", Vector3(-5.1, 0, 8.65), 180.0)
	_prop("Rockingchair_01", Vector3(-10.4, 0, 3.1), 50.0)
	_prop("ornate_mirror_01", Vector3(-4.11, 1.6, 4.0), -90.0, false, true)
	# --- north-middle room (scare room): the empty wheelchair faces the doorway
	_prop("wheelchair_01", Vector3(2.4, 0, 7.6), 200.0)
	_prop("vintage_grandfather_clock_01", Vector3(-3.68, 0, 6.6), 90.0)
	_prop("Sofa_01", Vector3(-3.55, 0, 3.6), 90.0)
	_prop("fancy_picture_frame_01", Vector3(1.8, 1.7, 8.89), 180.0, false, true)
	# --- north-east dining room (key)
	_rug(Vector3(7, 0, 5.5), Vector2(4.0, 2.6))
	_prop("painted_wooden_table", Vector3(7, 0, 5.5), 0.0)
	_prop("WoodenChair_01", Vector3(5.35, 0, 5.5), 90.0)
	_prop("WoodenChair_01", Vector3(8.65, 0, 5.5), -90.0)
	_prop("lantern_chandelier_01", Vector3(7, H, 5.5), 0.0, false)
	_prop("wooden_bookshelf_worn", Vector3(10.2, 0, 8.6), 180.0)
	# --- south-west living room
	_rug(Vector3(-7, 0, -5.4), Vector2(3.6, 2.6))
	_prop("painted_wooden_table", Vector3(-8, 0, -6.6), 0.0)
	_prop("ArmChair_01", Vector3(-10.9, 0, -2.9), 135.0)
	_prop("Sofa_01", Vector3(-4.6, 0, -8.55), 0.0)
	_prop("wooden_bookshelf_worn", Vector3(-11.6, 0, -6.6), 90.0)
	_prop("fancy_picture_frame_01", Vector3(-4.6, 1.7, -8.89), 0.0, false, true)
	# --- south-east room
	_prop("painted_wooden_table", Vector3(3, 0, -4.2), 90.0)
	_prop("WoodenChair_01", Vector3(3.0, 0, -6.0), 0.0)
	var fallen := _prop("WoodenChair_01", Vector3(0.9, 0.0, -6.4), 30.0, false)
	fallen.rotation_degrees.x = -90.0   # knocked-over chair
	fallen.position.y = 0.36
	_prop("ArmChair_01", Vector3(0.2, 0, -8.35), 0.0)
	_prop("wooden_bookshelf_worn", Vector3(8.0, 0, -8.6), 0.0)
	_prop("ornate_mirror_01", Vector3(11.89, 1.6, -4.0), -90.0, false, true)

## Instance a Poly Haven glTF at floor height. collide=true adds a box collider (and the navmesh
## routes around it). on_wall=true hangs it: pos.y is the centre height, no floor snap.
func _prop(id: String, pos: Vector3, yaw_deg: float, collide := true, on_wall := false) -> Node3D:
	var scn: PackedScene = load(MODELS % [id, id])
	var holder: Node3D = StaticBody3D.new() if collide else Node3D.new()
	var v: Node3D = scn.instantiate()
	holder.add_child(v)
	var ab := ChomuFx._aabb(v, Transform3D.IDENTITY)
	if on_wall:
		v.position = -ab.get_center() + Vector3(0, 0, ab.size.z * 0.5)
	elif id == "lantern_chandelier_01":
		v.position.y = -ab.end.y
	else:
		v.position.y = -ab.position.y
	if collide:
		var col := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = ab.size
		col.shape = bs
		col.position = ab.get_center() + v.position
		holder.add_child(col)
		nav.add_child(holder)
	else:
		add_child(holder)
	holder.position = pos
	holder.rotation_degrees.y = yaw_deg
	return holder

func _rug(pos: Vector3, size: Vector2) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(size.x, 0.012, size.y)
	mi.mesh = bm
	mi.material_override = m_rug
	mi.position = pos + Vector3(0, 0.006, 0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)

## An interior door leaf standing open flat against the wall. hinge = door-gap edge on the wall line.
## side = which side of the wall the leaf rests on (+1 = +Z / +X side). along_x: wall runs along X.
func _open_door(hinge: Vector3, side: int, along_x: bool) -> void:
	var sb := StaticBody3D.new()
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(1.38, H - 0.62, 0.05)
	mi.mesh = bm
	mi.material_override = m_door
	sb.add_child(mi)
	var knob := MeshInstance3D.new()
	var km := SphereMesh.new()
	km.radius = 0.035
	km.height = 0.07
	knob.mesh = km
	var brass := StandardMaterial3D.new()
	brass.albedo_color = Color(0.55, 0.42, 0.25)
	brass.metallic = 1.0
	brass.roughness = 0.45
	knob.material_override = brass
	knob.position = Vector3(-0.58, -0.25, 0.05 * side)
	sb.add_child(knob)
	var col := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = bm.size
	col.shape = bs
	sb.add_child(col)
	nav.add_child(sb)
	var hy := (H - 0.62) * 0.5 + 0.01
	if along_x:
		sb.position = Vector3(hinge.x - 0.69, hy, hinge.z + side * 0.14)
	else:
		sb.position = Vector3(hinge.x + side * 0.14, hy, hinge.z - 0.69)
		sb.rotation_degrees.y = 90.0

## Dark-wood wainscot, chair rail and crown on both faces of a wall segment (visual only).
func _trim(pos: Vector3, length: float, along_x: bool) -> void:
	for t in [[0.5, 1.0, 0.24], [1.03, 0.06, 0.27], [H - 0.06, 0.12, 0.26], [0.06, 0.12, 0.25]]:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(length, t[1], t[2]) if along_x else Vector3(t[2], t[1], length)
		mi.mesh = bm
		mi.material_override = m_wood
		mi.position = Vector3(pos.x, t[0], pos.z)
		add_child(mi)

## Dark-wood casing around a doorway.
func _casing(c: Vector3, along_x: bool) -> void:
	var dh := H - 0.6
	for p in [[-DOOR * 0.5, dh * 0.5, 0.1, dh], [DOOR * 0.5, dh * 0.5, 0.1, dh], [0.0, dh + 0.05, DOOR + 0.2, 0.12]]:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(p[2], p[3], 0.28) if along_x else Vector3(0.28, p[3], p[2])
		mi.mesh = bm
		mi.material_override = m_wood
		mi.position = Vector3(c.x + (p[0] if along_x else 0.0), p[1], c.z + (0.0 if along_x else p[0]))
		add_child(mi)

func _box(pos: Vector3, size: Vector3, mat: Material) -> StaticBody3D:
	var sb := StaticBody3D.new()
	sb.position = pos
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
	nav.add_child(sb)
	return sb

## Wall along X at z, from x0 to x1, with door gaps centred at the given x values.
func _wall_x(z: float, x0: float, x1: float, gaps: Array) -> void:
	var cuts := [x0]
	for g in gaps:
		cuts.append(g - DOOR * 0.5)
		cuts.append(g + DOOR * 0.5)
	cuts.append(x1)
	for i in range(0, cuts.size(), 2):
		var a: float = cuts[i]
		var b: float = cuts[i + 1]
		if b - a > 0.01:
			_box(Vector3((a + b) * 0.5, H * 0.5, z), Vector3(b - a, H, 0.2), m_wall)
			_trim(Vector3((a + b) * 0.5, 0, z), b - a, true)
	for g in gaps:  # lintel above doorways
		_box(Vector3(g, H - 0.3, z), Vector3(DOOR, 0.6, 0.2), m_wall)
		_casing(Vector3(g, 0, z), true)

func _wall_z(x: float, z0: float, z1: float, gaps: Array) -> void:
	var cuts := [z0]
	for g in gaps:
		cuts.append(g - DOOR * 0.5)
		cuts.append(g + DOOR * 0.5)
	cuts.append(z1)
	for i in range(0, cuts.size(), 2):
		var a: float = cuts[i]
		var b: float = cuts[i + 1]
		if b - a > 0.01:
			_box(Vector3(x, H * 0.5, (a + b) * 0.5), Vector3(0.2, H, b - a), m_wall)
			_trim(Vector3(x, 0, (a + b) * 0.5), b - a, false)
	for g in gaps:
		_box(Vector3(x, H - 0.3, g), Vector3(0.2, 0.6, DOOR), m_wall)
		_casing(Vector3(x, 0, g), false)

func _wardrobe(pos: Vector3, yaw_deg: float) -> void:
	var w := StaticBody3D.new()
	w.set_script(preload("res://scripts/HideSpot.gd"))
	w.main = self
	nav.add_child(w)
	w.global_position = pos
	w.rotation_degrees.y = yaw_deg

func _bake_nav() -> void:
	var nm := NavigationMesh.new()
	nm.agent_radius = 0.4
	nm.agent_height = 1.8
	nm.agent_max_climb = 0.3
	nm.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nm.geometry_collision_mask = 1
	nav.navigation_mesh = nm
	nav.bake_navigation_mesh(false)

# ------------------------------------------------------------------ events
func pick_key() -> void:
	has_key = true
	_sfx.stream = load("res://assets/audio/pickup_key.ogg")
	_sfx.play()
	_objective.text = "Unlock the front door (east end of the hall)"
	hud.toast("You found the KEY", 2.0)

func play_sfx(path: String) -> void:
	_sfx.stream = load(path)
	_sfx.play()

func on_player_hid(spot: Node3D) -> void:
	ghost.player_hid(spot)

func escaped() -> void:
	if over:
		return
	over = true
	ghost.active = false
	player.frozen = true
	_end_title.text = "YOU ESCAPED"
	_end.visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _jump_scare() -> void:
	_scare_done = true
	# the ghost appears at the far end of the dark room, lights die, sting, then it vanishes
	var vis := GhostVisual.build()
	add_child(vis)
	vis.global_position = Vector3(0, 0, 7.6)
	vis.look_at(Vector3(player.global_position.x, 0, player.global_position.z), Vector3.UP)
	vis.rotate_y(PI)
	play_sfx("res://assets/audio/scare_sting.ogg")
	ChomuFx.shake(player.cam, 0.5, 0.5)
	_hall_light.visible = false
	_flash.color = Color(1, 1, 1, 0.25)
	await get_tree().create_timer(0.9).timeout
	vis.queue_free()
	await get_tree().create_timer(0.6).timeout
	_hall_light.visible = true

func _on_caught() -> void:
	if over:
		return
	over = true
	player.frozen = true
	if player.hidden_in:
		player.exit_hide()
	# face-to-face jump scare
	var vis := GhostVisual.build()
	player.cam.add_child(vis)
	vis.position = Vector3(0, -1.55, -0.75)
	vis.rotation.y = 0.0
	play_sfx("res://assets/audio/scare_scream.ogg")
	ChomuFx.shake(player.cam, 1.0, 0.8)
	_flash.color = Color(0.6, 0.0, 0.0, 0.55)
	ghost.visible = false
	await get_tree().create_timer(1.3).timeout
	_end_title.text = "IT CAUGHT YOU"
	_end.visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

# ------------------------------------------------------------------ HUD + audio
func _build_hud() -> void:
	hud = ChomuHUD.new("Horror")
	add_child(hud)
	var r := hud.root
	_vignette = ColorRect.new()
	_vignette.set_anchors_preset(Control.PRESET_FULL_RECT)
	_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var vs := ShaderMaterial.new()
	vs.shader = Shader.new()
	vs.shader.code = """
shader_type canvas_item;
uniform float strength = 0.75;
uniform float fear = 0.0;
void fragment() {
	float d = distance(UV, vec2(0.5));
	float v = smoothstep(0.3, 0.85, d) * strength;
	COLOR = vec4(mix(vec3(0.0), vec3(0.35, 0.0, 0.0), fear), v + fear * 0.25 * smoothstep(0.2, 0.7, d));
}
"""
	_vignette.material = vs
	r.add_child(_vignette)
	r.move_child(_vignette, 0)
	_grain = ColorRect.new()
	_grain.set_anchors_preset(Control.PRESET_FULL_RECT)
	_grain.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var gs := ShaderMaterial.new()
	gs.shader = Shader.new()
	gs.shader.code = """
shader_type canvas_item;
// Animated film grain + faint scanline flicker. Luminance-neutral (soft-light style overlay).
uniform float amount = 0.07;
float h(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
void fragment() {
	vec2 px = floor(FRAGCOORD.xy / 1.5);
	float t = floor(TIME * 24.0);
	float n = h(px + vec2(t * 13.1, t * 7.7)) + h(px * 1.7 + t) - 1.0;
	float flick = 1.0 + 0.15 * sin(TIME * 53.0);
	COLOR = vec4(vec3(step(0.0, n)), abs(n) * amount * flick);
}
"""
	_grain.material = gs
	r.add_child(_grain)
	r.move_child(_grain, 1)
	_flash = ColorRect.new()
	_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_flash.color = Color(1, 1, 1, 0)
	r.add_child(_flash)
	_objective = Chomu.label("Find the key to the front door", 20, Color(0.92, 0.88, 0.8))
	_objective.position = Vector2(18, 70)
	r.add_child(_objective)
	_prompt = Chomu.label("", 26, Color(1, 0.92, 0.8))
	_prompt.set_anchors_preset(Control.PRESET_CENTER)
	_prompt.position = Vector2(-300, 40)
	_prompt.size = Vector2(600, 40)
	_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	r.add_child(_prompt)
	var bars := VBoxContainer.new()
	bars.position = Vector2(18, 104)
	bars.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for pair in [["TORCH", "_battery"], ["STAMINA", "_stamina"]]:
		var l := Chomu.label(pair[0], 14, Color(1, 1, 1, 0.7))
		bars.add_child(l)
		var pb := ProgressBar.new()
		pb.custom_minimum_size = Vector2(180, 10)
		pb.show_percentage = false
		pb.value = 100
		bars.add_child(pb)
		set(pair[1], pb)
	r.add_child(bars)
	_end = PanelContainer.new()
	_end.set_anchors_preset(Control.PRESET_CENTER)
	_end.position = Vector2(-210, -100)
	_end.custom_minimum_size = Vector2(420, 0)
	_end.visible = false
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 14)
	_end.add_child(vb)
	_end_title = Chomu.label("", 38, Chomu.ORANGE, false)
	_end_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(_end_title)
	var b := Button.new()
	b.text = "Try again"
	b.custom_minimum_size = Vector2(0, 60)
	b.pressed.connect(func(): get_tree().reload_current_scene())
	vb.add_child(b)
	r.add_child(_end)

func _audio() -> void:
	for pair in [[_amb, "res://assets/audio/amb_drone.ogg", -10.0], [_chase, "res://assets/audio/chase_drone.ogg", -80.0], [_heart, "res://assets/audio/heartbeat.ogg", -80.0]]:
		var p: AudioStreamPlayer = pair[0]
		var s: AudioStreamOggVorbis = (load(pair[1]) as AudioStreamOggVorbis).duplicate()
		s.loop = true
		p.stream = s
		p.volume_db = pair[2]
		add_child(p)
		p.play()
	add_child(_sfx)

func _process(delta: float) -> void:
	if player == null:
		return
	_battery.value = player.battery
	_stamina.value = player.stamina
	_flash.color.a = move_toward(_flash.color.a, 0.0, delta * 0.7)
	var d: float = ghost.global_position.distance_to(player.global_position)
	var fear := clampf(1.0 - (d - 2.0) / 10.0, 0.0, 1.0)
	if ghost.state == GhostScript.State.CHASE:
		fear = maxf(fear, 0.6)
	(_vignette.material as ShaderMaterial).set_shader_parameter("fear", fear)
	_chase.volume_db = lerpf(_chase.volume_db, -6.0 if ghost.state == GhostScript.State.CHASE else -60.0, delta * 2.0)
	_heart.volume_db = lerpf(-50.0, -2.0, fear)
	_heart.pitch_scale = 1.0 + fear * 0.5
	# hall bulb flicker
	if randf() < 0.04:
		var on := randf() > 0.3
		_hall_light.light_energy = 1.2 if on else 0.1
		_bulb_mat.emission_energy_multiplier = 6.0 if on else 0.3

# ------------------------------------------------------------------ screenshots (CI)
func shot_count() -> int:
	return 2

func shot_pose(i: int) -> void:
	ghost.active = false
	if i == 0:
		player.global_position = Vector3(-6, 0.05, 0)
		player.yaw = deg_to_rad(-90)
		player.pitch = -0.05
		ghost.global_position = Vector3(3.5, 0.05, 0.2)
		ghost.look_at(Vector3(-6, 0.05, 0), Vector3.UP)
	else:
		player.global_position = Vector3(5.5, 0.05, 3.2)
		player.yaw = deg_to_rad(-141)
		player.pitch = -0.08
		ghost.global_position = Vector3(9, 0.05, 7.5)
		ghost.look_at(Vector3(5.5, 0.05, 3.2), Vector3.UP)
	for f in 10:
		await get_tree().physics_frame
