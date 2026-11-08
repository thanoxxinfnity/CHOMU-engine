extends Node3D
## FPS Shooter template: builds the arena, player, HUD and enemy waves in code
## so every part is easy to read and change. Swap the procedural blocks for
## your own scenes whenever you like.

const EnemyScript := preload("res://scripts/Enemy.gd")
const PlayerScript := preload("res://scripts/Player.gd")

var player: CharacterBody3D
var hud: ChomuHUD
var touch: ChomuTouchControls
var env: Environment
var sun: DirectionalLight3D
var wave := 0
var score := 0
var alive := 0
var spawn_points: Array[Vector3] = []

var _hp_bar: ProgressBar
var _hp_label: Label
var _ammo_label: Label
var _wave_label: Label
var _hitmarker: Control
var _hit_t := 0.0
var _dmg: ColorRect
var _over: PanelContainer
var _snd_hit: AudioStreamPlayer
var _snd_hurt: AudioStreamPlayer

var m_floor: StandardMaterial3D
var m_wall: StandardMaterial3D
var m_metal: StandardMaterial3D

func _ready() -> void:
	_build_world()
	_build_level()
	_spawn_player()
	_build_hud()
	_next_wave()

# ------------------------------------------------------------------ world
func _build_world() -> void:
	var we := WorldEnvironment.new()
	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = Chomu.hdri_sky("res://assets/sky/sky.hdr", 1.0)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.7
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	we.environment = env
	add_child(we)
	sun = DirectionalLight3D.new()
	# 1.5.1: azimuth measured from the HDRI (Industrial Sunset 02: sun at -36 deg yaw, 2 deg up; the old
	# -128 deg light came from the wrong side of the sky). Raised to 9 deg so the yard keeps long shadows.
	sun.rotation_degrees = Vector3(-9, -36, 0)
	sun.light_color = Color(1.0, 0.74, 0.5)
	sun.light_energy = 1.55
	add_child(sun)
	_apply_quality()
	Chomu.quality_changed.connect(func(_q): _apply_quality())

## Forward+ : SDFGI + SSAO/SSIL + SSR + volumetric fog + AgX (set in Chomu.apply_environment),
## tuned here for a sunset industrial yard. Mobile / Compatibility fall back to sky ambient,
## sky reflections, depth fog and ACES - same scene, no screen-space passes.
func _apply_quality() -> void:
	var fp := Chomu.is_forward_plus()
	Chomu.apply_environment(env, {"fog_color": Color(0.8, 0.64, 0.52), "fog_density": 0.0028, "fog_sky": 0.2,
		"vol_fog": 0.008, "vol_emission": Color(0.04, 0.025, 0.015), "glow": 0.45, "exposure": 0.86,
		"ssr": true, "sdfgi": true, "gi_energy": 0.9, "contrast": 1.06, "saturation": 1.02})
	if fp:
		env.ssao_radius = 1.0
		env.ssao_intensity = 2.0
		env.ssao_detail = 0.6
		env.ssr_fade_in = 0.15
		env.ssr_fade_out = 2.0
		env.ssr_depth_tolerance = 0.25
		env.sdfgi_read_sky_light = true
		env.sdfgi_bounce_feedback = 0.4
		env.sdfgi_min_cell_size = 0.2
		env.tonemap_white = 8.0
	else:
		env.ambient_light_energy = 1.25  # no GI bounce on Mobile / Compatibility: lift the fill a touch
	Chomu.apply_sun(sun, 90.0)
	for l in _lamps:
		l.shadow_enabled = Chomu.quality >= Chomu.Quality.HIGH

var _lamps: Array[OmniLight3D] = []
var m_container_g: StandardMaterial3D
var m_container_r: StandardMaterial3D
var m_container_r2: StandardMaterial3D
var m_frame: StandardMaterial3D
var m_line: StandardMaterial3D

const M := "res://assets/models/"

func _build_level() -> void:
	# --- materials (Poly Haven CC0, 2K PBR: albedo + normal + AO/rough/metal) ---
	m_floor = Chomu.pbr("res://assets/tex/concrete_floor_worn_001", 0.25, true)
	m_floor.albedo_color = Color(0.44, 0.43, 0.42)
	m_wall = Chomu.pbr("res://assets/tex/concrete_wall_007", 0.25, true)
	m_wall.albedo_color = Color(0.78, 0.77, 0.76)
	m_metal = Chomu.pbr("res://assets/tex/metal", 0.5, true)
	m_container_g = Chomu.pbr("res://assets/tex/container_side", 0.4, true)
	m_container_r = Chomu.pbr("res://assets/tex/rusty_painted_metal", 0.4, true)
	m_container_r2 = Chomu.pbr("res://assets/tex/rusty_painted_metal", 0.4, true)
	m_container_r2.albedo_color = Color(0.55, 0.62, 0.8)  # faded navy-brown variant
	m_frame = Chomu.pbr("res://assets/tex/metal_plate_02", 1.0, true)
	m_frame.albedo_color = Color(0.55, 0.55, 0.55)
	m_line = Chomu.pbr("res://assets/tex/concrete_floor_worn_001", 0.25, true)
	m_line.albedo_color = Color(0.85, 0.64, 0.1)  # worn safety-yellow paint over the same concrete

	# --- ground + perimeter (board-formed concrete yard walls) ---
	# 1.5.1: yard floor = worn concrete with patched asphalt areas, anti-tiling + colour variation
	var yard := Chomu.ground("res://assets/tex/concrete_floor_worn_001", 0.22, "res://assets/tex/asphalt_patch", 0.35, 0.18)
	yard.set_shader_parameter("tint", Color(0.62, 0.6, 0.58))
	yard.set_shader_parameter("tint_a", Color(0.88, 0.88, 0.9))
	yard.set_shader_parameter("tint_b", Color(1.08, 1.02, 0.94))
	_box(Vector3(0, -0.5, 0), Vector3(64, 1, 64), yard)
	for s in [-1, 1]:
		_box(Vector3(0, 3, s * 32), Vector3(64, 6, 1), m_wall)
		_box(Vector3(s * 32, 3, 0), Vector3(1, 6, 64), m_wall)
		_box(Vector3(0, 6.1, s * 32), Vector3(64.4, 0.2, 1.3), m_frame)   # steel coping
		_box(Vector3(s * 32, 6.1, 0), Vector3(1.3, 0.2, 64.4), m_frame)
	# painted lanes / bays on the slab (visual only)
	for z in [-24.0, 24.0]:
		_strip(Vector3(0, 0.004, z), Vector3(46, 0.01, 0.14))
	for x in [-24.0, 24.0]:
		_strip(Vector3(x, 0.004, 0), Vector3(0.14, 0.01, 46))
	for i in 6:
		_strip(Vector3(-27 + i * 3.2, 0.004, -28.5), Vector3(0.12, 0.01, 4.5))

	# --- shipping containers = main cover (6.06 x 2.59 x 2.44 m ISO 20ft) ---
	_container(Vector3(-8, 0, -6.9), 0.0, m_container_g)
	_container(Vector3(9.5, 0, 4), 90.0, m_container_r)
	_container(Vector3(-14.5, 0, 10), 90.0, m_container_r2)
	_container(Vector3(-14.5, 2.59, 10.4), 92.0, m_container_g)           # stacked
	_container(Vector3(16, 0, -14.5), 0.0, m_container_g)
	_container(Vector3(16.4, 2.59, -14.5), -3.0, m_container_r)          # stacked
	_container(Vector3(-27.5, 0, -15), 90.0, m_container_r)              # yard edge stacks
	_container(Vector3(-27.5, 2.59, -15), 90.0, m_container_r2)
	_container(Vector3(-24.6, 0, -15), 90.0, m_container_g)
	_container(Vector3(27.5, 0, -8), 90.0, m_container_r2)
	_container(Vector3(-27.5, 0, 6), 90.0, m_container_g)

	# --- Jersey barriers: low cover rows (Poly Haven concrete_road_barrier, 1.54 m each) ---
	for i in 6:
		_prop(M + "concrete_road_barrier/concrete_road_barrier.gltf", Vector3(-4.6 + i * 1.6, 0, 12), randf_range(-0.04, 0.04), 1.0)
	for i in 4:
		_prop(M + "concrete_road_barrier/concrete_road_barrier.gltf", Vector3(-20.4 + i * 1.6, 0, -18), PI + randf_range(-0.05, 0.05), 1.0)
	for p in [[Vector3(-4, 0, 4), 0.6], [Vector3(5, 0, -10), -0.3], [Vector3(-20, 0, 0), 1.4], [Vector3(20, 0, 8), 1.7]]:
		_prop(M + "concrete_road_barrier/concrete_road_barrier.gltf", p[0], p[1], 1.0)
	# --- loading dock (raised concrete pad + steel ramp) ---
	_box(Vector3(20, 0.75, 20), Vector3(10, 1.5, 10), m_wall)
	_box(Vector3(20, 1.52, 20), Vector3(10.1, 0.06, 10.1), m_metal)
	var ramp := _box(Vector3(20, 0.7, 12.2), Vector3(4, 0.3, 6.5), m_metal)
	ramp.rotation_degrees.x = 13

	# --- roller-shutter warehouse doors along the north wall (no collision: wall is solid) ---
	for x in [-18.0, -6.0, 6.0]:
		_prop(M + "rollershutter_door/rollershutter_door.gltf", Vector3(x, 0, -31.5), 0.0, 2.2, false)
	# --- props: barrels, drums, crates, tyres, gas, power ---
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var barrels := [M + "Barrel_01/Barrel_01.gltf", M + "Barrel_02/Barrel_02.gltf", M + "barrel_03/barrel_03_1k.gltf"]
	for c in [Vector3(-6, 0, -4.4), Vector3(11.6, 0, 1.0), Vector3(-25, 0, 24), Vector3(24, 0, -24), Vector3(-22, 0, -10), Vector3(3, 0, -18)]:
		for k in 3:
			var off := Vector3(cos(k * 2.1), 0, sin(k * 2.1)) * 0.62
			_prop(barrels[(k + int(c.x)) % 3], c + off, rng.randf() * TAU, 1.0)
	var crates := [M + "wooden_crate_01/wooden_crate_01_1k.gltf", M + "old_military_crate/old_military_crate_1k.gltf"]
	for p in [Vector3(-3.8, 0, -7.5), Vector3(3, 0, 13.3), Vector3(-2, 0, 13.4), Vector3(-12.4, 0, 6), Vector3(14, 0, -12.2),
			Vector3(6, 0, -3), Vector3(26, 0, 6), Vector3(12, 0, 22), Vector3(-8.5, 0, 22)]:
		_prop(crates[int(abs(p.x)) % 2], p, rng.randf() * TAU, 1.35)
	for p in [Vector3(-12.4, 0.0, 7.3), Vector3(22, 1.55, 17)]:   # crates stacked on crates / dock
		_prop(crates[0], p + Vector3(0, 0.46 if p.y == 0.0 else 0.0, 0), rng.randf() * TAU, 1.35)
	for p in [Vector3(7.6, 0, 8.2), Vector3(-17, 0, 14.8), Vector3(18.6, 0, -11.8)]:   # tyre stacks
		for k in 3:
			var t := _prop(M + "old_tyre/old_tyre.gltf", p + Vector3(rng.randf_range(-0.05, 0.05), 0.08 + k * 0.165, 0), 0.0, 1.0)
			t.rotation = Vector3(PI * 0.5, 0, rng.randf() * TAU)
	for p in [Vector3(-10.6, 0, -4.9), Vector3(-10.1, 0, -5.1), Vector3(13.3, 0, -13), Vector3(24.5, 1.55, 23.5)]:
		_prop(M + "propane_tank/propane_tank.gltf", p, rng.randf() * TAU, 1.0)
	_prop(M + "portable_generator/portable_generator.gltf", Vector3(18, 1.55, 23.6), 0.3, 1.0)
	_prop(M + "portable_generator/portable_generator.gltf", Vector3(-22.5, 0, 20), 2.0, 1.0)
	for p in [Vector3(31.3, 0, -8), Vector3(31.3, 0, -6.9), Vector3(-31.3, 0, 16)]:
		_prop(M + "utility_box_01/utility_box_01.gltf", p, -PI * 0.5 if p.x > 0 else PI * 0.5, 1.0, false)

	# --- street lamps with warm sodium lights (contrast with the cool shadows) ---
	for lp in [Vector3(-10, 0, -10), Vector3(12, 0, 10), Vector3(-16, 0, 16), Vector3(16, 0, -18), Vector3(0, 0, -26), Vector3(26, 0, 18)]:
		_prop(M + "street_lamp_01/street_lamp_01.gltf", lp, 0.0, 1.15)
		var l := OmniLight3D.new()
		l.position = lp + Vector3(0, 3.95, 0)
		l.light_color = Color(1.0, 0.64, 0.33)
		l.light_energy = 2.6
		l.omni_range = 13.0
		l.shadow_enabled = Chomu.quality >= Chomu.Quality.HIGH
		add_child(l)
		_lamps.append(l)
	spawn_points = [Vector3(-26, 0, -26), Vector3(26, 0, -26), Vector3(-26, 0, 26), Vector3(26, 0, 26),
		Vector3(0, 0, -28), Vector3(-28, 0, 0), Vector3(28, 0, 0)]

## A 20 ft ISO container: corrugated PBR body, steel corner posts + rails, door locking bars.
func _container(base: Vector3, rot_deg: float, mat: Material) -> void:
	var L := 6.06
	var H := 2.59
	var W := 2.44
	var sb := StaticBody3D.new()
	sb.position = base
	sb.rotation_degrees.y = rot_deg
	add_child(sb)
	var col := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = Vector3(L, H, W)
	col.shape = sh
	col.position.y = H * 0.5
	sb.add_child(col)
	_mesh(sb, Vector3(0, H * 0.5, 0), Vector3(L - 0.1, H - 0.12, W - 0.08), mat)
	for sx in [-1, 1]:
		for sz in [-1, 1]:
			_mesh(sb, Vector3(sx * (L * 0.5 - 0.08), H * 0.5, sz * (W * 0.5 - 0.08)), Vector3(0.17, H, 0.17), m_frame)
		_mesh(sb, Vector3(sx * (L * 0.5 - 0.08), H - 0.08, 0), Vector3(0.17, 0.16, W), m_frame)
		_mesh(sb, Vector3(sx * (L * 0.5 - 0.08), 0.08, 0), Vector3(0.17, 0.16, W), m_frame)
	for sz in [-1, 1]:
		_mesh(sb, Vector3(0, H - 0.07, sz * (W * 0.5 - 0.06)), Vector3(L, 0.14, 0.12), m_frame)
		_mesh(sb, Vector3(0, 0.07, sz * (W * 0.5 - 0.06)), Vector3(L, 0.14, 0.12), m_frame)
	for z in [-0.75, -0.35, 0.35, 0.75]:   # door-end locking bars
		_mesh(sb, Vector3(L * 0.5 + 0.03, H * 0.5, z), Vector3(0.04, H - 0.3, 0.04), m_frame)

func _mesh(parent: Node3D, pos: Vector3, size: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi

func _strip(pos: Vector3, size: Vector3) -> void:
	var mi := _mesh(self, pos, size, m_line)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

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
	var sh := BoxShape3D.new()
	sh.size = size
	col.shape = sh
	sb.add_child(col)
	add_child(sb)
	return sb

func _prop(path: String, pos: Vector3, rot: float, scale_mul: float, collide := true) -> Node3D:
	var scn: PackedScene = load(path)
	if scn == null:
		return Node3D.new()
	var sb := StaticBody3D.new()
	var inst: Node3D = scn.instantiate()
	sb.add_child(inst)
	inst.scale = Vector3.ONE * scale_mul
	add_child(sb)
	sb.position = pos
	sb.rotation.y = rot
	if collide:
		var aabb := ChomuFx._aabb(inst, inst.transform)
		var col := CollisionShape3D.new()
		var sh := BoxShape3D.new()
		sh.size = aabb.size
		col.shape = sh
		col.position = aabb.get_center()
		sb.add_child(col)
	return sb

# ------------------------------------------------------------------ player
func _spawn_player() -> void:
	player = PlayerScript.new()
	player.position = Vector3(0, 0.1, 4)
	add_child(player)
	player.god = Chomu.shots_prefix != ""
	touch = ChomuTouchControls.new()
	touch.buttons = [{"action": "fire", "label": "FIRE", "size": 1.35}, {"action": "jump", "label": "JUMP"},
		{"action": "reload", "label": "R"}, {"action": "aim", "label": "AIM"}, {"action": "crouch", "label": "C"}]
	add_child(touch)
	player.touch = touch
	player.hp_changed.connect(_on_hp)
	player.ammo_changed.connect(_on_ammo)
	player.hit_enemy.connect(_on_hit_enemy)
	player.died.connect(_on_player_died)

# ------------------------------------------------------------------ waves
func _next_wave() -> void:
	wave += 1
	var n := 2 + wave * 2
	for i in n:
		get_tree().create_timer(0.6 * i + 1.0).timeout.connect(_spawn_enemy)
	alive += n
	_update_labels()
	if hud:
		hud.toast("WAVE %d" % wave, 2.0)

func _spawn_enemy() -> void:
	if player.dead:
		return
	var e: CharacterBody3D = EnemyScript.new()
	e.speed = 2.8 + wave * 0.25
	e.player = player
	add_child(e)
	var sp: Vector3 = spawn_points[randi() % spawn_points.size()]
	e.global_position = sp + Vector3(randf_range(-2, 2), 1.7, randf_range(-2, 2))
	e.killed.connect(_on_enemy_killed)

func _on_enemy_killed(e: Node) -> void:
	alive -= 1
	score += 100
	_update_labels()
	# drop a pickup now and then
	if randf() < 0.35:
		_spawn_pickup(e.global_position)
	if alive <= 0:
		get_tree().create_timer(2.0).timeout.connect(_next_wave)

func _spawn_pickup(at: Vector3) -> void:
	var a := Area3D.new()
	a.collision_mask = 2
	var col := CollisionShape3D.new()
	var sh := SphereShape3D.new()
	sh.radius = 0.8
	col.shape = sh
	a.add_child(col)
	var is_ammo := randf() < 0.6
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.35, 0.25, 0.35)
	mi.mesh = bm
	var m := StandardMaterial3D.new()
	m.albedo_color = Chomu.ORANGE if is_ammo else Color(0.2, 0.9, 0.4)
	m.emission_enabled = true
	m.emission = m.albedo_color
	m.emission_energy_multiplier = 2.0
	mi.material_override = m
	mi.position.y = 0.4
	a.add_child(mi)
	add_child(a)
	a.global_position = Vector3(at.x, 0, at.z)
	var tw := mi.create_tween().set_loops()
	tw.tween_property(mi, "rotation:y", TAU, 2.0).from(0.0)
	a.body_entered.connect(func(b):
		if b == player:
			if is_ammo:
				player.add_ammo(30)
				hud.toast("+30 AMMO", 1.2)
			else:
				player.heal(35)
				hud.toast("+35 HEALTH", 1.2)
			a.queue_free())

# ------------------------------------------------------------------ HUD
func _build_hud() -> void:
	hud = ChomuHUD.new("FPS Shooter")
	hud.show_crosshair = true
	add_child(hud)
	var r := hud.root
	_dmg = ColorRect.new()
	_dmg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_dmg.color = Color(0.7, 0.0, 0.0, 0.0)
	_dmg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.add_child(_dmg)
	r.move_child(_dmg, 0)
	var box := PanelContainer.new()
	box.set_anchors_preset(Control.PRESET_TOP_LEFT)
	box.position = Vector2(16, 70)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var vb := VBoxContainer.new()
	box.add_child(vb)
	_hp_label = Chomu.label("HEALTH 100", 20)
	vb.add_child(_hp_label)
	_hp_bar = ProgressBar.new()
	_hp_bar.custom_minimum_size = Vector2(240, 16)
	_hp_bar.max_value = 100
	_hp_bar.value = 100
	_hp_bar.show_percentage = false
	vb.add_child(_hp_bar)
	_ammo_label = Chomu.label("30 / 120", 30, Chomu.ORANGE)
	vb.add_child(_ammo_label)
	r.add_child(box)
	_wave_label = Chomu.label("", 22)
	_wave_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_wave_label.position = Vector2(-200, 18)
	_wave_label.size = Vector2(400, 30)
	_wave_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	r.add_child(_wave_label)
	_hitmarker = Control.new()
	_hitmarker.set_anchors_preset(Control.PRESET_CENTER)
	_hitmarker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hitmarker.modulate.a = 0.0
	_hitmarker.draw.connect(func():
		for s in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			_hitmarker.draw_line(s * 7, s * 16, Color.WHITE, 3.0, true))
	r.add_child(_hitmarker)
	_snd_hit = AudioStreamPlayer.new()
	_snd_hit.stream = load("res://assets/audio/hit.wav")
	add_child(_snd_hit)
	_snd_hurt = AudioStreamPlayer.new()
	_snd_hurt.stream = load("res://assets/audio/hurt.wav")
	add_child(_snd_hurt)
	_build_game_over()
	_update_labels()

func _build_game_over() -> void:
	_over = PanelContainer.new()
	_over.set_anchors_preset(Control.PRESET_CENTER)
	_over.position = Vector2(-200, -110)
	_over.custom_minimum_size = Vector2(400, 0)
	_over.visible = false
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 14)
	_over.add_child(vb)
	var t := Chomu.label("YOU DIED", 40, Chomu.ORANGE, false)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(t)
	var s := Chomu.label("", 22, Chomu.TEXT, false)
	s.name = "Score"
	s.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(s)
	var b := Button.new()
	b.text = "Play again"
	b.custom_minimum_size = Vector2(0, 60)
	b.pressed.connect(func(): get_tree().reload_current_scene())
	vb.add_child(b)
	hud.root.add_child(_over)

func _update_labels() -> void:
	if _wave_label:
		_wave_label.text = "WAVE %d   |   ENEMIES %d   |   SCORE %d" % [wave, maxi(alive, 0), score]

func _on_hp(hp: int) -> void:
	_hp_bar.value = hp
	_hp_label.text = "HEALTH %d" % hp
	_dmg.color.a = 0.35
	_snd_hurt.play()

func _on_ammo(mag: int, reserve: int) -> void:
	_ammo_label.text = "%d / %d" % [mag, reserve]
	_ammo_label.add_theme_color_override("font_color", Chomu.ORANGE if mag > 5 else Color(1, 0.25, 0.2))

func _on_hit_enemy(killed: bool) -> void:
	_hit_t = 0.25
	_hitmarker.modulate = Color(1, 0.3, 0.2) if killed else Color.WHITE
	_hitmarker.queue_redraw()
	_snd_hit.play()

func _on_player_died() -> void:
	_over.visible = true
	(_over.find_child("Score", true, false) as Label).text = "Wave %d  -  Score %d" % [wave, score]
	touch.visible = false

func _process(delta: float) -> void:
	if _dmg:
		_dmg.color.a = move_toward(_dmg.color.a, 0.0, delta * 0.8)
	if _hit_t > 0.0:
		_hit_t -= delta
		_hitmarker.modulate.a = clampf(_hit_t / 0.25, 0, 1)

# ------------------------------------------------------------------ screenshots (CI)
func shot_count() -> int:
	return 2

func shot_pose(i: int) -> void:
	var enemies := get_children().filter(func(n): return n.get_script() == EnemyScript and not n.dead)
	if i == 0:
		player.global_position = Vector3(2, 0.05, 6)
		player.yaw = deg_to_rad(10)
		player.pitch = -0.05
		for k in enemies.size():
			var e = enemies[k]
			e.global_position = Vector3(-3 + k * 2.5, 1.5 + (k % 2) * 0.6, -6 - (k % 2) * 3)
			e.set_physics_process(false)
		Input.action_press("fire")
		for f in 6:
			await get_tree().physics_frame
		Input.action_release("fire")
		player._fire_cd = 999.0
		player.flash_hold = true
		player.show_flash(true)
	else:
		player.flash_hold = false
		player.show_flash(false)
		player.global_position = Vector3(18, 1.6, 22)
		player.yaw = deg_to_rad(40)
		player.pitch = -0.18
		# freeze a reload mid-way so the detachable magazine is seen dropping
		player.mag = 10
		player._fire_cd = 999.0
		player.reload()
		player.reload_hold = 0.34
		for e in enemies:
			e.set_physics_process(true)
	await get_tree().process_frame
