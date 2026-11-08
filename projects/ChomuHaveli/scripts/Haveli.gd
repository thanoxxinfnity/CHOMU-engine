extends Node3D
## Builds the haveli level procedurally, spawns player / ghost / HUD and runs the scripted scares.
##
## Layout (metres, x = east, z = south, y = up). Outer walls at +-14, corridor ring 5..8,
## open courtyard |x|,|z| < 5. Ground floor y=0, upper floor y=3.6, roof y=7.2.
##   North wing : Puja ghar (W) | Diwan-khana hall (C) | Rasoi kitchen (E)
##   South wing : Bhandar store (W) | Deorhi entrance + main gate (C) | Naukar room (E)
##   East wing  : Zenana bedroom (mirror)        West wing : stair room
##   Upper      : gallery ring, nursery (NW), Thakur's room (NE), landing (W)

const F2 := 3.6        # upper floor top
const C1 := 3.4        # ground ceiling underside
const C2 := 7.0        # upper ceiling underside
const ROOF := 7.2
const T_OUT := 0.5
const T_IN := 0.3

var kit: LevelKit
var nav: NavigationRegion3D
var player: CharacterBody3D
var ghost: CharacterBody3D
var hud: CanvasLayer
var env: Environment
var world_env: WorldEnvironment
var moon: SpotLight3D
var diyas: Array = []          # [{light, flame, base}]
var doors := {}
var amb_drone: AudioStreamPlayer
var wind: AudioStreamPlayer
var heart: AudioStreamPlayer
var chase: AudioStreamPlayer
var swing: Node3D
var cradle: Node3D
var mirror_ghost: MeshInstance3D
var apparition: Node3D
var dust: CPUParticles3D
var flags := {}
var _event_t := 20.0
var _teleport_t := 45.0
var _dormant_t := 150.0
var _sanity_t := 0.0
var _halluc_t := 20.0
var _swing_amp := 0.0
var _t := 0.0
var build_ms := 0
var _ended := false

func _ready() -> void:
	var t0 := Time.get_ticks_msec()
	Game.level = self
	Game.new_run()
	if not Game.restore.is_empty():
		Game.taken = Game.restore.taken.duplicate()
		Game.chapter = Game.restore.chapter
		Game.items = Game.restore.items.duplicate()
	_build_environment()
	nav = NavigationRegion3D.new()
	nav.name = "NavRegion"
	add_child(nav)
	kit = LevelKit.new(nav)
	_build_materials()
	_build_structure()
	_build_stairs()
	_build_props()
	var nmeshes := kit.commit()
	_build_doors()
	_build_lights()
	_build_pickups()
	_build_triggers()
	_bake_nav()
	_spawn_player()
	_spawn_ghost()
	_build_audio()
	hud = preload("res://scripts/HUD.gd").new()
	hud.name = "HUD"
	add_child(hud)
	hud.retry_pressed.connect(Game.restart_game)
	apply_quality()
	if not Game.restore.is_empty():
		_apply_restore()
	else:
		set_chapter(1, false)
	build_ms = Time.get_ticks_msec() - t0
	print("[Haveli] built in %d ms: %d boxes, %d collision shapes, %d merged meshes" % [build_ms, kit.box_count, kit.shape_count, nmeshes])
	if Game.chapter == 1 and Game.taken.is_empty():
		await get_tree().create_timer(1.5).timeout
		if is_instance_valid(hud):
			hud.chapter_card(Story.CHAPTERS[1].title, Story.CHAPTERS[1].sub)
		await get_tree().create_timer(4.0).timeout
		if is_instance_valid(hud):
			hud.subtitle("Vakil ne kaha tha - 'bas kaagaz sign karo aur haveli bech do'. Phir yeh gate andar se kaise band ho gaya?", 5.0)

# ======================================================================
# environment / materials
# ======================================================================
func _build_environment() -> void:
	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sm := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = """
shader_type sky;
float hash(vec3 p){ return fract(sin(dot(p, vec3(12.9898,78.233,45.164))) * 43758.5453); }
void sky(){
	vec3 d = EYEDIR;
	float h = clamp(d.y, -1.0, 1.0);
	vec3 col = mix(vec3(0.035,0.04,0.06), vec3(0.006,0.008,0.02), clamp(h*1.6, 0.0, 1.0));
	if (h < 0.0) col = vec3(0.01);
	vec3 g = floor(d * 260.0);
	float s = step(0.9975, hash(g)) * clamp(h * 3.0, 0.0, 1.0);
	col += vec3(s) * 0.7;
	vec3 md = normalize(vec3(0.35, 0.62, -0.7));
	float m = dot(d, md);
	col += vec3(0.75,0.8,0.9) * smoothstep(0.9993, 0.9996, m);
	col += vec3(0.12,0.14,0.2) * pow(max(m, 0.0), 60.0);
	COLOR = col;
}
"""
	sm.shader = sh
	sky.sky_material = sm
	sky.radiance_size = Sky.RADIANCE_SIZE_32
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.1, 0.11, 0.17)
	env.ambient_light_energy = 0.95
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.35
	env.fog_enabled = true
	env.fog_light_color = Color(0.045, 0.05, 0.075)
	env.fog_density = 0.035
	env.fog_sky_affect = 0.25
	env.adjustment_enabled = true
	env.adjustment_saturation = 0.78
	env.adjustment_contrast = 1.12
	world_env = WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)

func _tex(n: String) -> Texture2D:
	return load("res://assets/tex/%s.jpg" % n)

func _pbr(base: String, tint := Color.WHITE) -> ORMMaterial3D:
	var m := ORMMaterial3D.new()
	m.albedo_texture = _tex(base + "_diff")
	m.albedo_color = tint
	m.normal_enabled = true
	m.normal_texture = _tex(base + "_nor")
	m.normal_scale = 1.0
	m.orm_texture = _tex(base + "_arm")
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m

func _build_materials() -> void:
	kit.add_material("plaster", _pbr("wall", Color(0.82, 0.76, 0.66)), 2.6)
	kit.add_material("ceiling", _pbr("wall", Color(0.5, 0.46, 0.4)), 2.6)
	kit.add_material("sandstone", _pbr("sandstone", Color(0.9, 0.78, 0.72)), 2.2)
	kit.add_material("floor", _pbr("floor", Color(0.75, 0.68, 0.62)), 2.0)
	kit.add_material("court", _pbr("court", Color(0.7, 0.66, 0.66)), 3.0)
	kit.add_material("wood", _pbr("wood", Color(0.7, 0.62, 0.55)), 2.0)
	kit.add_material("planks", _pbr("planks", Color(0.7, 0.6, 0.52)), 1.6)
	var rug := StandardMaterial3D.new()
	rug.albedo_color = Color(0.32, 0.05, 0.05)
	rug.roughness = 1.0
	kit.add_material("rug", rug, 1.0)
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.08, 0.07, 0.065)
	dark.roughness = 0.9
	kit.add_material("dark", dark, 1.0)

# ======================================================================
# structure
# ======================================================================
func _floor(x0: float, x1: float, z0: float, z1: float, top: float, mat: String, surface := "stone", thick := 0.2) -> void:
	kit.box(Vector3((x0 + x1) * 0.5, top - thick * 0.5, (z0 + z1) * 0.5), Vector3(x1 - x0, thick, z1 - z0), mat, true, surface)

func _op(c: float, w: float, h: float, arch := false) -> Dictionary:
	return {"c": c, "w": w, "h": h, "arch": arch}

func _build_structure() -> void:
	# ---------- ground floors ----------
	_floor(-5, 5, -5, 5, 0.0, "court")
	_floor(-8, 8, -8, -5, 0.0, "floor")
	_floor(-8, 8, 5, 8, 0.0, "floor")
	_floor(-8, -5, -5, 5, 0.0, "floor")
	_floor(5, 8, -5, 5, 0.0, "floor")
	_floor(-14, -5, -14, -8, 0.0, "floor")       # puja
	_floor(-5, -2, -14, -8, 0.0, "floor")        # hall (left of rug)
	_floor(2, 5, -14, -8, 0.0, "floor")          # hall (right of rug)
	_floor(-2, 2, -14, -8, 0.0, "floor", "carpet")  # hall rug zone
	kit.box(Vector3(0, 0.006, -11), Vector3(3.6, 0.012, 5.2), "rug", false)
	_floor(5, 14, -14, -8, 0.0, "floor")         # kitchen
	_floor(-14, -5, 8, 14, 0.0, "floor")         # store
	_floor(-5, 5, 8, 14, 0.0, "floor")           # deorhi
	_floor(5, 14, 8, 14, 0.0, "floor")           # servants
	_floor(8, 14, -8, 8, 0.0, "wood", "wood")    # zenana (wooden floor)
	_floor(-14, -8, -8, 8, 0.0, "floor")         # stair room
	# ---------- upper floor slabs (also the ground ceiling) ----------
	_floor(-14, 14, -14, -8, F2, "wood", "wood")           # north upper rooms
	_floor(-8, 8, -8, -5, F2, "wood", "wood")              # gallery N
	_floor(-8, 8, 5, 8, F2, "wood", "wood")                # gallery S
	_floor(-8, -5, -5, 5, F2, "wood", "wood")              # gallery W
	_floor(5, 8, -5, 5, F2, "wood", "wood")                # gallery E
	_floor(-12.0, -8, -8, 8, F2, "wood", "wood")           # west landing
	_floor(-14, -12.0, -8, -1, F2, "wood", "wood")
	_floor(-14, -12.0, 6, 8, F2, "wood", "wood")
	_floor(8, 14, -8, 8, F2, "ceiling")                    # east (closed upstairs)
	_floor(-14, 14, 8, 14, F2, "ceiling")                  # south (closed upstairs)
	# roof
	_floor(-14.5, 14.5, -14.5, -5, ROOF, "ceiling", "stone", 0.2)
	_floor(-14.5, 14.5, 5, 14.5, ROOF, "ceiling", "stone", 0.2)
	_floor(-14.5, -5, -5, 5, ROOF, "ceiling", "stone", 0.2)
	_floor(5, 14.5, -5, 5, ROOF, "ceiling", "stone", 0.2)
	# ---------- outer walls (full height) ----------
	var o := 14.0 + T_OUT * 0.5
	kit.wall(0, -o, -14.5, 14.5, 0.0, ROOF + 0.6, T_OUT, "sandstone")
	kit.wall(0, o, -14.5, 14.5, 0.0, ROOF + 0.6, T_OUT, "sandstone", [_op(0.0, 2.4, 3.2, true)])
	kit.wall(1, -o, -14.0, 14.0, 0.0, ROOF + 0.6, T_OUT, "sandstone")
	kit.wall(1, o, -14.0, 14.0, 0.0, ROOF + 0.6, T_OUT, "sandstone")
	# ---------- ground inner walls ----------
	var g1 := C1 + 0.0
	# corridor ring outer walls (|8|)
	kit.wall(0, -8, -14.0, 14.0, 0.0, g1, T_IN, "plaster", [_op(-11.0, 1.1, 2.3), _op(-6.5, 1.2, 2.4), _op(0.0, 1.8, 2.9, true), _op(6.5, 1.2, 2.4)])
	kit.wall(0, 8, -14.0, 14.0, 0.0, g1, T_IN, "plaster", [_op(-11.0, 1.1, 2.3), _op(-6.5, 1.2, 2.4), _op(0.0, 2.2, 3.0, true), _op(6.5, 1.2, 2.4)])
	kit.wall(1, -8, -7.85, 7.85, 0.0, g1, T_IN, "plaster", [_op(0.0, 1.3, 2.4)])
	kit.wall(1, 8, -7.85, 7.85, 0.0, g1, T_IN, "plaster", [_op(-3.0, 1.3, 2.4)])
	# room dividers
	kit.wall(1, -5, -13.85, -8.15, 0.0, g1, T_IN, "plaster", [_op(-11.0, 1.6, 2.6, true)])  # puja | hall (open arch)
	kit.wall(1, 5, -13.85, -8.15, 0.0, g1, T_IN, "plaster")                                  # hall | kitchen
	kit.wall(1, -5, 8.15, 13.85, 0.0, g1, T_IN, "plaster")                                   # store | deorhi
	kit.wall(1, 5, 8.15, 13.85, 0.0, g1, T_IN, "plaster", [_op(11.0, 1.1, 2.3)])            # deorhi | servants
	# ---------- arcade around the courtyard ----------
	var posts := [-5.0, -2.5, 0.0, 2.5, 5.0]
	for i in posts.size():
		for side in [-5.0, 5.0]:
			_pillar(Vector3(posts[i], 0, side), 0.0, C1)
			_pillar(Vector3(posts[i], F2, side), F2, C2)
			if i > 0 and i < posts.size() - 1:
				_pillar(Vector3(side, 0, posts[i]), 0.0, C1)
				_pillar(Vector3(side, F2, posts[i]), F2, C2)
	for i in range(posts.size() - 1):
		var c: float = (posts[i] + posts[i + 1]) * 0.5
		for side in [-5.0, 5.0]:
			kit.arch_panel(0, side, c, 2.0, 2.4, C1, 0.42, "sandstone")
			kit.arch_panel(1, side, c, 2.0, 2.4, C1, 0.42, "sandstone")
			kit.arch_panel(0, side, c, 2.0, 6.0, C2, 0.42, "sandstone")
			kit.arch_panel(1, side, c, 2.0, 6.0, C2, 0.42, "sandstone")
			# upper parapet / jharokha railing between posts (collision taller than visual)
			kit.box(Vector3(c, F2 + 0.5, side), Vector3(2.0, 1.0, 0.25), "sandstone", false)
			kit.box(Vector3(side, F2 + 0.5, c), Vector3(0.25, 1.0, 2.0), "sandstone", false)
			kit.box(Vector3(c, F2 + 0.8, side), Vector3(2.0, 1.6, 0.25), "sandstone", true, "stone", 1, false, false)
			kit.box(Vector3(side, F2 + 0.8, c), Vector3(0.25, 1.6, 2.0), "sandstone", true, "stone", 1, false, false)
			# railing cap
			kit.box(Vector3(c, F2 + 1.04, side), Vector3(2.0, 0.08, 0.36), "sandstone", false)
			kit.box(Vector3(side, F2 + 1.04, c), Vector3(0.36, 0.08, 2.0), "sandstone", false)
	# beams / chhajja (eaves) over the courtyard edges
	for side in [-5.0, 5.0]:
		kit.box(Vector3(0, C1 + 0.1, side), Vector3(10.5, 0.4, 0.5), "sandstone", false)
		kit.box(Vector3(side, C1 + 0.1, 0), Vector3(0.5, 0.4, 10.5), "sandstone", false)
		kit.box(Vector3(0, ROOF - 0.05, side * 0.93), Vector3(10.6, 0.12, 1.0), "planks", false)
		kit.box(Vector3(side * 0.93, ROOF - 0.05, 0), Vector3(1.0, 0.12, 10.6), "planks", false)
	# jharokha balcony on the north side of the courtyard (decorative)
	kit.box(Vector3(0, F2 - 0.1, -4.55), Vector3(2.2, 0.25, 0.7), "sandstone", false)
	kit.box(Vector3(0, F2 + 1.9, -4.55), Vector3(2.2, 0.25, 0.7), "sandstone", false)
	for x in [-1.0, 1.0]:
		kit.box(Vector3(x, F2 + 0.9, -4.3), Vector3(0.15, 1.8, 0.15), "sandstone", false)
	kit.arch_panel(0, -4.25, 0.0, 1.8, F2 + 1.0, F2 + 1.8, 0.1, "sandstone")
	# ---------- upper walls ----------
	kit.wall(0, -8, -14.0, 14.0, F2, C2, T_IN, "plaster", [_op(-4.0, 1.2, 2.4), _op(4.0, 1.2, 2.4)])
	kit.wall(0, 8, -14.0, 14.0, F2, C2, T_IN, "plaster")
	kit.wall(1, -8, -7.85, 7.85, F2, C2, T_IN, "plaster", [_op(-3.0, 1.3, 2.4)])
	kit.wall(1, 8, -7.85, 7.85, F2, C2, T_IN, "plaster")
	kit.wall(1, 0, -13.85, -8.15, F2, C2, T_IN, "plaster")                      # nursery | thakur
	# stairwell railing on the landing
	kit.box(Vector3(-12.0, F2 + 0.5, 2.5), Vector3(0.12, 1.0, 7.0), "planks", false)
	kit.box(Vector3(-12.0, F2 + 0.8, 2.5), Vector3(0.14, 1.6, 7.0), "planks", true, "wood", 1, false, false)
	kit.box(Vector3(-13.0, F2 + 0.5, 6.0), Vector3(2.0, 1.0, 0.12), "planks", false)
	kit.box(Vector3(-13.0, F2 + 0.8, 6.0), Vector3(2.0, 1.6, 0.14), "planks", true, "wood", 1, false, false)
	# fake jammed doors upstairs (east / south galleries)
	for d in [[Vector3(8 - 0.16, F2, 0), 1], [Vector3(0, F2, 8 - 0.16), 0]]:
		var p: Vector3 = d[0]
		var sz := Vector3(0.05, 2.3, 1.2) if d[1] == 1 else Vector3(1.2, 2.3, 0.05)
		kit.box(p + Vector3(0, 1.15, 0), sz, "planks", false)

func _pillar(base: Vector3, y0: float, y1: float) -> void:
	var h := y1 - y0
	kit.box(Vector3(base.x, y0 + h * 0.5, base.z), Vector3(0.5, h, 0.5), "sandstone", true, "stone", 1, false)
	kit.box(Vector3(base.x, y0 + 0.15, base.z), Vector3(0.68, 0.3, 0.68), "sandstone", false)
	kit.box(Vector3(base.x, y1 - 0.12, base.z), Vector3(0.64, 0.24, 0.64), "sandstone", false)

func _build_stairs() -> void:
	# 18 steps along -z from z=6 (ground) to z=-1 (landing at F2), x in [-13.7, -12.1]
	var x0 := -13.7
	var x1 := -12.1
	var xm := (x0 + x1) * 0.5
	var w := x1 - x0
	var n := 18
	var run := 7.0 / n
	var rise := F2 / n
	for i in n:
		var top := rise * (i + 1)
		var zc := 6.0 - run * (i + 0.5)
		kit.box(Vector3(xm, top * 0.5, zc), Vector3(w, top, run), "wood", false)
		# side collision under the ramp so the stairs are solid from the side
		var ct := top - 0.3
		if ct > 0.2:
			kit.box(Vector3(xm, ct * 0.5, zc), Vector3(w, ct, run), "wood", true, "wood", 1, false, false)
	var ang := atan2(F2, 7.0)
	var length := sqrt(7.0 * 7.0 + F2 * F2)
	var b := Basis(Vector3.RIGHT, ang)
	var normal := b * Vector3.UP
	var center := Vector3(xm, F2 * 0.5, 2.5) - normal * 0.1
	kit.ramp(Transform3D(b, center), Vector3(w, 0.2, length + 0.1), "wood")
	# banister on the open side
	var rb := Basis(Vector3.RIGHT, ang)
	var rail := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.08, 0.08, length)
	rail.mesh = bm
	rail.material_override = kit.mats["planks"]
	rail.transform = Transform3D(rb, Vector3(x1 - 0.05, F2 * 0.5 + 0.95, 2.5))
	nav.add_child(rail)

# ======================================================================
# props
# ======================================================================
func _aabb_of(n: Node, xf: Transform3D, acc: Array) -> void:
	var t := xf
	if n is Node3D:
		t = xf * (n as Node3D).transform
	if n is MeshInstance3D and (n as MeshInstance3D).mesh:
		var a: AABB = t * (n as MeshInstance3D).mesh.get_aabb()
		if acc.is_empty():
			acc.append(a)
		else:
			acc[0] = (acc[0] as AABB).merge(a)
	for c in n.get_children():
		_aabb_of(c, t, acc)

## Instances a Poly Haven model, scaled to `height`, bottom-centred at pos.
func model(name: String, pos: Vector3, rot_y := 0.0, height := 1.0, collide := true, parent: Node = null, fit := Vector3.ZERO) -> Node3D:
	var ps: PackedScene = load("res://assets/models/%s/%s.gltf" % [name, name])
	var inst: Node3D = ps.instantiate()
	var acc: Array = []
	_aabb_of(inst, Transform3D.IDENTITY, acc)
	var ab: AABB = acc[0] if not acc.is_empty() else AABB(Vector3(-0.5, 0, -0.5), Vector3.ONE)
	var sc := Vector3.ONE * (height / maxf(ab.size.y, 0.01))
	if fit != Vector3.ZERO:
		sc = fit / ab.size
	var wrap := Node3D.new()
	wrap.name = name
	wrap.position = pos
	wrap.rotation.y = deg_to_rad(rot_y)
	inst.scale = sc
	var c := ab.get_center()
	inst.position = Vector3(-c.x * sc.x, -ab.position.y * sc.y, -c.z * sc.z)
	wrap.add_child(inst)
	(parent if parent else nav).add_child(wrap)
	if collide:
		var sb := StaticBody3D.new()
		sb.collision_layer = Game.L_WORLD
		sb.collision_mask = 0
		sb.set_meta("surface", "wood")
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = ab.size * sc
		cs.shape = bs
		cs.position.y = ab.size.y * sc.y * 0.5
		sb.add_child(cs)
		wrap.add_child(sb)
		var rot_ab := AABB(-bs.size * 0.5, bs.size)
		rot_ab = Transform3D(Basis(Vector3.UP, wrap.rotation.y), pos + Vector3(0, bs.size.y * 0.5, 0)) * rot_ab
		kit.solids.append(rot_ab)
	for mi in inst.find_children("*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).gi_mode = GeometryInstance3D.GI_MODE_STATIC
	return wrap

func almirah(pos: Vector3, rot_y: float) -> Node3D:
	var hs: StaticBody3D = preload("res://scripts/HideSpot.gd").new()
	hs.size = Vector3(1.1, 1.95, 0.6)
	hs.position = pos
	hs.rotation.y = deg_to_rad(rot_y)
	nav.add_child(hs)
	model("painted_wooden_cabinet", Vector3.ZERO, 180.0, 1.95, false, hs, Vector3(1.1, 1.95, 0.6))
	var rot_ab := Transform3D(Basis(Vector3.UP, hs.rotation.y), pos + Vector3(0, 0.975, 0)) * AABB(-hs.size * 0.5, hs.size)
	kit.solids.append(rot_ab)
	return hs

func cobweb(pos: Vector3, rot: Vector3, s := 1.3) -> void:
	var mi := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(s, s)
	mi.mesh = q
	if not kit.mats.has("_web"):
		var m := StandardMaterial3D.new()
		m.albedo_texture = load("res://assets/tex/cobweb.png")
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		m.alpha_scissor_threshold = 0.25
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.albedo_color = Color(0.85, 0.85, 0.85)
		m.roughness = 1.0
		kit.mats["_web"] = m
	mi.material_override = kit.mats["_web"]
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = pos
	mi.rotation_degrees = rot
	nav.add_child(mi)

func _corner_webs(x0: float, x1: float, z0: float, z1: float, top: float) -> void:
	var y := top - 0.45
	# quad lies in XY by default; the texture's dense corner is at the quad's top-left
	cobweb(Vector3(x0 + 0.45, y, z0 + 0.02), Vector3(0, 0, 0))
	cobweb(Vector3(x1 - 0.02, y, z1 - 0.45), Vector3(0, -90, 0))
	cobweb(Vector3(x1 - 0.45, y, z0 + 0.02), Vector3(0, 0, 0), 1.0)

func _build_props() -> void:
	# --- Deorhi (entrance) ---
	kit.box(Vector3(-3.6, 0.25, 11), Vector3(1.4, 0.5, 4.0), "sandstone")     # raised platform (chabutra)
	kit.box(Vector3(3.6, 0.25, 11), Vector3(1.4, 0.5, 4.0), "sandstone")
	model("brass_pot_01", Vector3(-3.6, 0.5, 9.8), 20, 0.35, false)
	model("painted_wooden_chair_01", Vector3(3.4, 0.0, 9.0), 0, 0.95).rotation_degrees = Vector3(0, 30, 82)
	# --- Courtyard ---
	kit.box(Vector3(0, 0.45, 0), Vector3(1.3, 0.9, 1.3), "sandstone")          # tulsi chaura
	kit.box(Vector3(0, 0.95, 0), Vector3(1.5, 0.1, 1.5), "sandstone", false)
	kit.box(Vector3(0, 1.05, 0), Vector3(0.6, 0.2, 0.6), "dark", false)
	for i in 5:
		var stick := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.008
		cm.bottom_radius = 0.02
		cm.height = 0.6 + randf() * 0.3
		stick.mesh = cm
		stick.material_override = kit.mats["dark"]
		stick.position = Vector3(randf_range(-0.12, 0.12), 1.4, randf_range(-0.12, 0.12))
		stick.rotation_degrees = Vector3(randf_range(-25, 25), 0, randf_range(-25, 25))
		nav.add_child(stick)
	model("brass_pot_01", Vector3(2.8, 0.0, 3.2), 0, 0.4)
	model("brass_pot_01", Vector3(3.3, 0.0, 2.7), 70, 0.3, false).rotation_degrees.z = 95
	_build_swing(Vector3(-2.6, 0, -2.4))
	# --- Diwan-khana (hall) ---
	model("vintage_day_bed", Vector3(0, 0, -13.2), 0, 1.1)
	model("painted_wooden_table", Vector3(-3.4, 0, -10.6), 90, 0.8)
	model("painted_wooden_chair_01", Vector3(-2.5, 0, -10.0), 200, 0.95)
	model("painted_wooden_chair_01", Vector3(3.0, 0, -9.4), 0, 0.95).rotation_degrees = Vector3(85, 140, 0)
	almirah(Vector3(4.25, 0, -12.6), 90)
	kit.box(Vector3(2.5, 0.08, -12.0), Vector3(2.6, 0.16, 0.3), "planks", false)   # fallen beam
	# --- Puja ghar ---
	kit.box(Vector3(-13.3, 0.5, -11), Vector3(1.2, 1.0, 2.4), "sandstone")       # altar
	kit.box(Vector3(-13.75, 2.0, -11), Vector3(0.3, 2.0, 1.6), "dark", false)    # dark niche frame
	model("wooden_candlestick", Vector3(-13.2, 1.0, -11.8), 0, 0.25, false)
	model("wooden_candlestick", Vector3(-13.2, 1.0, -10.2), 0, 0.25, false)
	model("brass_pot_01", Vector3(-13.1, 1.0, -11.0), 0, 0.22, false)
	# --- Rasoi (kitchen) ---
	kit.box(Vector3(13.2, 0.45, -11), Vector3(1.4, 0.9, 3.4), "dark")             # chulha platform
	kit.box(Vector3(13.2, 0.95, -11.8), Vector3(0.6, 0.12, 0.6), "dark", false)
	model("painted_wooden_table", Vector3(9.5, 0, -11.5), 0, 0.8)
	model("brass_pot_01", Vector3(13.0, 0.9, -10.2), 0, 0.3, false)
	model("brass_pot_01", Vector3(12.9, 0.9, -11.0), 45, 0.25, false)
	model("brass_pot_01", Vector3(7.0, 0, -13.2), 0, 0.45)
	almirah(Vector3(6.0, 0, -9.0), -90)
	# --- Zenana ---
	model("vintage_day_bed", Vector3(12.9, 0, 5.0), -90, 1.1)
	model("painted_wooden_table", Vector3(13.25, 0, -3.0), -90, 0.78, true, null, Vector3(1.4, 0.78, 0.6))   # dressing table
	almirah(Vector3(9.0, 0, 7.4), 0)
	model("painted_wooden_chair_01", Vector3(11.8, 0, -1.0), 70, 0.95).rotation_degrees = Vector3(0, 70, -84)
	# mirror on the east wall above the dressing table
	var mir := model("ornate_mirror_01", Vector3(13.93, 1.05, -3.0), -90, 1.15, false)
	var glass := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(0.55, 0.78)
	glass.mesh = q
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.05, 0.06, 0.07)
	gm.metallic = 1.0
	gm.roughness = 0.08
	glass.material_override = gm
	glass.position = Vector3(13.9, 1.62, -3.0)
	glass.rotation_degrees.y = -90
	nav.add_child(glass)
	mirror_ghost = MeshInstance3D.new()
	var fq := QuadMesh.new()
	fq.size = Vector2(0.4, 0.5)
	mirror_ghost.mesh = fq
	var fm := StandardMaterial3D.new()
	fm.albedo_texture = load("res://assets/tex/ghost_face.png")
	fm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fm.albedo_color = Color(0.85, 0.85, 0.85, 0.0)
	mirror_ghost.material_override = fm
	mirror_ghost.position = Vector3(13.88, 1.62, -3.0)
	mirror_ghost.rotation_degrees.y = -90
	mirror_ghost.visible = false
	nav.add_child(mirror_ghost)
	mir.name = "Mirror"
	# --- Stair room ---
	almirah(Vector3(-9.0, 0, -6.9), 180)
	model("painted_wooden_chair_01", Vector3(-10.0, 0, 6.6), 160, 0.95)
	kit.box(Vector3(-9.2, 0.35, 2.5), Vector3(0.7, 0.7, 0.7), "planks")             # crates
	kit.box(Vector3(-9.3, 0.95, 2.6), Vector3(0.5, 0.5, 0.5), "planks")
	# --- Store (bhandar) ---
	for i in 4:
		kit.box(Vector3(-13.3, 0.4 + (i % 2) * 0.8, 9 + i * 1.1), Vector3(0.8, 0.8, 0.9), "planks")
	kit.box(Vector3(-9.0, 0.3, 13.3), Vector3(2.0, 0.6, 0.8), "planks")
	model("brass_pot_01", Vector3(-10.5, 0, 9.4), 0, 0.5)
	# --- Servants room ---
	model("vintage_day_bed", Vector3(12.9, 0, 11.0), -90, 1.05)
	almirah(Vector3(7.0, 0, 13.4), 0)
	# --- Upper: nursery (cradle) & Thakur room ---
	_build_cradle(Vector3(-4.0, F2, -12.0))
	almirah(Vector3(-13.3, F2, -9.6), -90)
	model("painted_wooden_chair_01", Vector3(-10.0, F2, -12.5), 30, 0.95)
	model("vintage_day_bed", Vector3(10.5, F2, -13.3), 0, 1.1)
	model("painted_wooden_table", Vector3(4.0, F2, -12.8), 0, 0.8)
	almirah(Vector3(13.35, F2, -9.6), 90)
	model("painted_wooden_chair_01", Vector3(5.6, F2, -12.6), 300, 0.95)
	# landing debris
	kit.box(Vector3(-9.0, F2 + 0.3, -6.0), Vector3(0.6, 0.6, 0.6), "planks")
	# --- cobwebs ---
	_corner_webs(-14, -5, -14, -8, C1)
	_corner_webs(-5, 5, -14, -8, C1)
	_corner_webs(5, 14, -14, -8, C1)
	_corner_webs(8, 14, -8, 8, C1)
	_corner_webs(-14, -8, -8, 8, C1)
	_corner_webs(-14, -5, 8, 14, C1)
	_corner_webs(5, 14, 8, 14, C1)
	_corner_webs(-14, 0, -14, -8, C2)
	_corner_webs(0, 14, -14, -8, C2)
	for z in [-7.0, 7.0]:
		cobweb(Vector3(-7.6, C1 - 0.4, z), Vector3(0, 90, 0), 1.0)
		cobweb(Vector3(7.6, C1 - 0.4, z), Vector3(0, -90, 0), 1.0)
	# hanging lanterns
	for p in [Vector3(0, C1, -6.5), Vector3(-6.5, C1, 0), Vector3(6.5, C1, 6.5), Vector3(0, C2, 6.5)]:
		model("brass_diya_lantern", p - Vector3(0, 0.75, 0), randf() * 90.0, 0.75, false)

func _build_swing(base: Vector3) -> void:
	for x in [-0.9, 0.9]:
		kit.box(base + Vector3(x, 1.4, 0), Vector3(0.14, 2.8, 0.14), "planks")
	kit.box(base + Vector3(0, 2.85, 0), Vector3(2.0, 0.14, 0.14), "planks", false)
	swing = Node3D.new()
	swing.position = base + Vector3(0, 2.8, 0)
	nav.add_child(swing)
	var rope_m := StandardMaterial3D.new()
	rope_m.albedo_color = Color(0.35, 0.3, 0.22)
	for x in [-0.4, 0.4]:
		var r := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.012
		cm.bottom_radius = 0.012
		cm.height = 2.2
		r.mesh = cm
		r.material_override = rope_m
		r.position = Vector3(x, -1.1, 0)
		swing.add_child(r)
	var seat := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(1.0, 0.05, 0.4)
	seat.mesh = bm
	seat.material_override = kit.mats["planks"]
	seat.position = Vector3(0, -2.2, 0)
	swing.add_child(seat)

func _build_cradle(base: Vector3) -> void:
	for x in [-0.7, 0.7]:
		kit.box(base + Vector3(x, 0.6, 0), Vector3(0.08, 1.2, 0.5), "planks")
	kit.box(base + Vector3(0, 1.2, 0), Vector3(1.5, 0.08, 0.08), "planks", false)
	cradle = Node3D.new()
	cradle.position = base + Vector3(0, 1.2, 0)
	nav.add_child(cradle)
	var b := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(1.0, 0.3, 0.5)
	b.mesh = bm
	b.material_override = kit.mats["planks"]
	b.position = Vector3(0, -0.75, 0)
	cradle.add_child(b)
	var cloth := MeshInstance3D.new()
	var cm := BoxMesh.new()
	cm.size = Vector3(0.9, 0.05, 0.42)
	cloth.mesh = cm
	var wm := StandardMaterial3D.new()
	wm.albedo_color = Color(0.7, 0.68, 0.62)
	cloth.material_override = wm
	cloth.position = Vector3(0, -0.58, 0)
	cradle.add_child(cloth)

# ======================================================================
# doors
# ======================================================================
func _door(id: String, hinge: Vector3, rot_y: float, w := 1.2, h := 2.4, locked := false) -> Node3D:
	var d: Node3D = preload("res://scripts/Door.gd").new()
	d.name = "Door_" + id
	d.width = w
	d.height = h
	d.locked = locked
	d.mat = kit.mats["planks"]
	d.position = hinge
	d.rotation_degrees.y = rot_y
	add_child(d)
	doors[id] = d
	return d

func _has(id: String) -> bool:
	return Game.has_item(id)

func _build_doors() -> void:
	# Doors along x-axis walls: hinge at left edge (x = c - w/2), leaf spans +x.
	_door("puja_stair", Vector3(-11.55, 0, -8), 0, 1.1, 2.3)
	_door("puja", Vector3(-7.1, 0, -8), 0, 1.2, 2.4)
	_door("kitchen", Vector3(5.9, 0, -8), 0, 1.2, 2.4)
	_door("store_stair", Vector3(-11.55, 0, 8), 0, 1.1, 2.3, true)
	_door("store", Vector3(-7.1, 0, 8), 0, 1.2, 2.4)
	_door("servant", Vector3(5.9, 0, 8), 0, 1.2, 2.4)
	# Doors along z-axis walls: rot -90 so the leaf spans +z from the hinge.
	_door("stair", Vector3(-8, 0, -0.65), -90, 1.3, 2.4, true)
	_door("zenana", Vector3(8, 0, -3.65), -90, 1.3, 2.4)
	_door("deorhi_servant", Vector3(5, 0, 10.45), -90, 1.1, 2.3)
	# upstairs
	_door("nursery", Vector3(-4.6, F2, -8), 0, 1.2, 2.4)
	_door("thakur", Vector3(3.4, F2, -8), 0, 1.2, 2.4, true)
	_door("landing", Vector3(-8, F2, -3.65), -90, 1.3, 2.4)
	# locks: the puja->stair-room door is the only other way up, the store->stair door is rusted shut
	doors["stair"].locked_msg = "Seedhi wale kamre par taala hai. Chaabi kahin rasoi mein hogi..."
	doors["stair"].unlock_check = _has.bind("stair_key")
	doors["puja_stair"].locked = true
	doors["puja_stair"].locked_msg = "Yeh darwaza bhi seedhi wale kamre ka hai. Wahi chaabi lagegi."
	doors["puja_stair"].unlock_check = _has.bind("stair_key")
	doors["store_stair"].locked_msg = "Zang lagi kundi... yeh kabhi nahi khulega."
	doors["thakur"].locked_msg = "THAKUR RAGHUVEER SINGH - is kamre ki chaabi puja ghar ki tijori mein hai."
	doors["thakur"].unlock_check = _has.bind("thakur_key")
	doors["thakur"].on_opened = _on_thakur_door
	# main gate: two leaves, locked until the deorhi key is found
	var gl := _door("gate_l", Vector3(-1.2, 0, 14.0), 0, 1.2, 3.1, true)
	var gr := _door("gate_r", Vector3(1.2, 0, 14.0), 180, 1.2, 3.1, true)
	for g in [gl, gr]:
		g.thickness = 0.14
		g.locked_msg = "Main darwaza bahar se nahi, andar se band hai. Deorhi ki badi chaabi chahiye."
		g.unlock_check = _has.bind("gate_key")
	gl.on_opened = _gate_opened
	gr.on_opened = _gate_opened
	for p in [Vector3(8 - 0.2, F2 + 1.2, 0), Vector3(0, F2 + 1.2, 8 - 0.2)]:
		var sb := StaticBody3D.new()
		sb.collision_layer = Game.L_PICKUP
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = Vector3(0.3, 2.2, 1.2) if p.x > 1 else Vector3(1.2, 2.2, 0.3)
		cs.shape = bs
		sb.add_child(cs)
		sb.position = p
		sb.set_script(preload("res://scripts/JammedDoor.gd"))
		add_child(sb)

func _gate_opened() -> void:
	if flags.has("gate"):
		return
	flags["gate"] = true
	for g in [doors["gate_l"], doors["gate_r"]]:
		g.locked = false
		if not g.is_open:
			g.open_from(Vector3(0, 0, 12), 1.6, false)
	Game.play_3d("res://assets/audio/door_slam.ogg", Vector3(0, 1.5, 14), 0.0, 0.6)
	hud.subtitle("Gate khul gaya... bahar ki hawa. Bhaago - ya peeche mud kar uska kaam poora karo.", 4.0)
	ghost.hear(Vector3(0, 0, 13), 80.0)

# ======================================================================
# lights
# ======================================================================
func _diya(pos: Vector3, energy := 1.1, rng := 4.5, important := false, col := Color(1.0, 0.55, 0.22)) -> void:
	var l := OmniLight3D.new()
	l.light_color = col
	l.light_energy = energy
	l.omni_range = rng
	l.omni_attenuation = 1.4
	l.shadow_enabled = false
	l.light_specular = 0.2
	l.position = pos + Vector3(0, 0.25, 0)
	add_child(l)
	var flame := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.025
	sm.height = 0.07
	flame.mesh = sm
	var fm := StandardMaterial3D.new()
	fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fm.albedo_color = Color(1.0, 0.75, 0.35)
	flame.material_override = fm
	flame.position = pos + Vector3(0, 0.07, 0)
	add_child(flame)
	var bowl := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.06
	cm.bottom_radius = 0.035
	cm.height = 0.04
	bowl.mesh = cm
	var bmm := StandardMaterial3D.new()
	bmm.albedo_color = Color(0.45, 0.25, 0.15)
	bowl.material_override = bmm
	bowl.position = pos + Vector3(0, 0.02, 0)
	add_child(bowl)
	diyas.append({"light": l, "flame": flame, "base": energy, "on": true, "important": important, "phase": randf() * 10.0})

func _build_lights() -> void:
	moon = SpotLight3D.new()
	moon.light_color = Color(0.55, 0.65, 0.95)
	moon.light_energy = 2.6
	moon.spot_range = 32.0
	moon.spot_angle = 17.0
	moon.spot_attenuation = 0.3
	moon.position = Vector3(1.5, 24, -2.0)
	moon.rotation_degrees = Vector3(-90, 0, 0)
	add_child(moon)
	_diya(Vector3(-13.1, 1.0, -11.4), 1.3, 4.0, true)       # puja
	_diya(Vector3(-13.1, 1.0, -10.6), 1.0, 3.5)
	_diya(Vector3(0, 1.0, 0), 0.9, 4.5, true)               # tulsi
	_diya(Vector3(-3.6, 0.5, 12.2), 1.0, 4.5, true)         # deorhi
	_diya(Vector3(-3.4, 0.8, -10.6), 1.0, 4.5, true)        # hall table
	_diya(Vector3(1.0, 0.0, -13.5), 0.8, 3.5)               # hall floor
	_diya(Vector3(13.2, 0.95, -11.8), 0.7, 3.0, false, Color(1.0, 0.25, 0.08))   # chulha embers
	_diya(Vector3(13.25, 0.78, -2.4), 0.9, 3.5, true)        # zenana dressing table
	_diya(Vector3(0, F2 + 1.1, 5.0), 0.8, 4.0)               # upper gallery railing
	_diya(Vector3(4.0, F2 + 0.8, -12.8), 0.9, 4.0, true)     # thakur room table

func set_diyas(on: bool, only_room := Vector3.INF, radius := 1e9) -> void:
	for d in diyas:
		var l: OmniLight3D = d.light
		if only_room != Vector3.INF and l.global_position.distance_to(only_room) > radius:
			continue
		d.on = on
		(d.flame as Node3D).visible = on
		if not on:
			l.light_energy = 0.0

func _trigger(id: String, pos: Vector3, size: Vector3, cb: Callable) -> void:
	var a := Area3D.new()
	a.name = "Trigger_" + id
	a.collision_layer = 0
	a.collision_mask = Game.L_PLAYER
	a.monitorable = false
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	a.add_child(cs)
	a.position = pos
	add_child(a)
	a.body_entered.connect(func(b):
		if b == player and not flags.has(id):
			flags[id] = true
			cb.call())

func _build_triggers() -> void:
	_trigger("corridor", Vector3(0, 1, 6.5), Vector3(6, 2, 2), _scare_wail)
	_trigger("hall", Vector3(0, 1, -10.5), Vector3(4, 2, 3), _scare_hall_diyas)
	_trigger("courtyard", Vector3(0, 1, 0), Vector3(9, 2, 9), _scare_swing)
	_trigger("nursery", Vector3(-4.5, F2 + 1, -10.5), Vector3(6, 2, 4), _scare_cradle)
	_trigger("east_corr", Vector3(6.5, 1, 4.0), Vector3(3, 2, 3), _scare_apparition)
	_trigger("exit", Vector3(0, 1, 15.8), Vector3(4, 2, 1.2), _win)
	# exterior strip beyond the gate (not part of the ghost navmesh)
	kit.box(Vector3(0, -0.1, 17.0), Vector3(8, 0.2, 5.5), "court", true, "stone", Game.L_EXTERIOR)
	kit.box(Vector3(-4.2, 1.5, 17.0), Vector3(0.4, 3.0, 5.5), "sandstone", true, "stone", Game.L_EXTERIOR)
	kit.box(Vector3(4.2, 1.5, 17.0), Vector3(0.4, 3.0, 5.5), "sandstone", true, "stone", Game.L_EXTERIOR)
	kit.box(Vector3(0, 1.5, 19.9), Vector3(8.8, 3.0, 0.4), "sandstone", true, "stone", Game.L_EXTERIOR)
	kit.commit()

func _scare_wail() -> void:
	Game.play_3d("res://assets/audio/distant_wail.ogg", Vector3(-10, 5, -12), 2.0, 1.0, 60.0)
	await get_tree().create_timer(2.5).timeout
	hud.subtitle("Kaun hai wahan...?", 3.0)

func _scare_hall_diyas() -> void:
	Game.play_3d("res://assets/audio/whisper_1.ogg", player.global_position + player.head.global_transform.basis.z * 1.5 + Vector3(0, 1.6, 0), 0.0)
	for d in diyas:
		var l: OmniLight3D = d.light
		if l.global_position.distance_to(Vector3(0, 0.5, -11.5)) < 5.0:
			await get_tree().create_timer(0.7).timeout
			d.on = false
			(d.flame as Node3D).visible = false
			l.light_energy = 0.0
	player.flicker(1.5)

func _scare_swing() -> void:
	if Game.chapter < 2:
		flags.erase("courtyard")
		return
	_swing_amp = 0.5
	Game.play_3d("res://assets/audio/creak_2.ogg", swing.global_position, 0.0)

func _scare_cradle() -> void:
	Game.play_3d("res://assets/audio/creak_1.ogg", cradle.global_position, 2.0, 0.8)
	Game.play_3d("res://assets/audio/whisper_5.ogg", cradle.global_position, 0.0, 0.8)

func _scare_apparition() -> void:
	if Game.chapter < 3:
		flags.erase("east_corr")
		return
	apparition = GhostVisual.build()
	add_child(apparition)
	apparition.position = Vector3(6.5, 0.05, -6.6)
	apparition.rotation.y = PI
	Game.play_2d("res://assets/audio/sting_ambient.ogg", -4.0)
	player.flicker(1.6)
	await get_tree().create_timer(1.5).timeout
	if is_instance_valid(apparition):
		apparition.queue_free()

# ======================================================================
# quest: chapters, pickups, puzzles, shrines, ritual, checkpoints
# ======================================================================
const AGGRO := [0.0, 0.0, 0.6, 1.0, 1.4, 2.2]
var pickups := {}          # id -> node
var tijori_open := false
var tijori_wrong := 0
var tijori_lid: Node3D
var ritual_running := false

func _pickup(id: String, kind: String, pos: Vector3, title := "", text := "", item_id := "") -> StaticBody3D:
	if Game.taken.has(id):
		return null
	var p: StaticBody3D = preload("res://scripts/Pickup.gd").new()
	p.id = id
	p.kind = kind
	p.title = title
	p.text = text
	p.item_id = item_id
	p.position = pos
	add_child(p)
	pickups[id] = p
	return p

func _note(id: String, pos: Vector3) -> void:
	var n: Array = Story.NOTES[id]
	var p := _pickup(id, "note", pos, n[0], n[1])
	if p and id == "n_diary":
		p.on_picked = _on_diary

func _build_pickups() -> void:
	_note("n_munshi", Vector3(0.8, 0.0, 12.6))
	_note("n_rasoi", Vector3(10.4, 0.8, -11.2))
	_note("n_hall", Vector3(-3.4, 0.8, -11.2))
	_note("n_palna", Vector3(-3.3, F2, -11.6))
	_note("n_zenana", Vector3(9.2, 0.0, -4.5))
	_note("n_diary", Vector3(4.4, F2 + 0.8, -12.7))
	var k1 := _pickup("stair_key", "key", Vector3(9.0, 0.8, -11.6), "Seedhi wale kamre ki chaabi", "", "stair_key")
	if k1:
		k1.on_picked = _on_stair_key
	var gk := _pickup("gate_key", "key", Vector3(3.5, F2 + 0.8, -12.9), "Deorhi ki badi chaabi", "", "gate_key")
	if gk:
		gk.on_picked = _on_item
	var it := [["sindoor", Vector3(13.2, 0.78, -3.3), "Rukmini ki sindoor-dibbi"],
		["mangalsutra", Vector3(-13.3, 1.62, 10.1), "Toota mangalsutra"],
		["kangan", Vector3(11.4, 0.0, 12.9), "Lalla ka chaandi ka kangan"]]
	for i in it:
		var p := _pickup(i[0], "item", i[1], i[2], "", i[0])
		if p:
			p.on_picked = _on_item
	_pickup("bat1", "battery", Vector3(-9.3, 1.2, 2.6))
	_pickup("bat2", "battery", Vector3(-9.0, 0.6, 13.3))
	_pickup("bat3", "battery", Vector3(-6.5, F2, 6.5))
	_pickup("bat4", "battery", Vector3(12.0, 0.0, 9.5))
	_build_tijori()
	_build_shrines()
	_build_tulsi()

# ---------------- chapters ----------------
func set_chapter(n: int, announce := true) -> void:
	Game.chapter = n
	ghost.aggression = AGGRO[n]
	if hud:
		hud.set_objective(Story.CHAPTERS[n].title, Story.CHAPTERS[n].obj)
		if announce:
			hud.chapter_card(Story.CHAPTERS[n].title, Story.CHAPTERS[n].sub)

func _on_stair_key() -> void:
	set_chapter(2)
	await get_tree().create_timer(0.8).timeout
	doors["kitchen"].slam()
	player.shake = 0.6
	player.flicker(1.2)
	await get_tree().create_timer(1.5).timeout
	hud.voice(Story.VOICE.wake)
	for i in 7:
		Game.play_3d("res://assets/audio/step_above.ogg", Vector3(6.0 - i * 1.4, F2 + 0.3, -11.0), 2.0, randf_range(0.85, 0.95), 30.0)
		await get_tree().create_timer(0.62).timeout
	_activate_ghost(Vector3(-6.0, F2, -11.0))

func _on_thakur_door() -> void:
	if Game.chapter < 4:
		set_chapter(4)
		hud.voice(Story.VOICE.thakur)
		ghost.teleport_near_player(8.0, 14.0)

func _on_diary() -> void:
	set_chapter(5)
	await get_tree().create_timer(0.5).timeout
	set_diyas(false)
	player.flicker(3.0)
	Game.play_2d("res://assets/audio/sting_ambient.ogg", 0.0)
	await get_tree().create_timer(2.0).timeout
	hud.voice("Ab tum jaante ho, Thakur ke vaaris...")
	if ghost.state == ghost.S.DORMANT:
		_activate_ghost(Vector3(6.5, F2, -6.5))
	ghost.last_seen = player.global_position
	ghost.hear(player.global_position, 99.0)
	await get_tree().create_timer(8.0).timeout
	set_diyas(true, Vector3(0, 0.5, 0), 30.0)

func _on_item() -> void:
	var n := 0
	for i in ["sindoor", "mangalsutra", "kangan"]:
		if Game.has_item(i):
			n += 1
	if n == 1:
		hud.voice(Story.VOICE.items)
	if n == 3:
		hud.subtitle("Teeno cheezein mil gayi. Tulsi ke chaure par chalo...", 4.0)
	if Game.chapter >= 5 and n > 0:
		ghost.hear(player.global_position, 10.0 + n * 6.0)

# ---------------- tijori (code puzzle) ----------------
func _build_tijori() -> void:
	var base := Vector3(-13.35, 0, -8.9)
	kit.box(base + Vector3(0, 0.35, 0), Vector3(0.7, 0.7, 0.6), "dark")
	kit.commit()
	tijori_lid = Node3D.new()
	tijori_lid.position = base + Vector3(0.35, 0.05, 0.32)
	add_child(tijori_lid)
	var lid := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.6, 0.6, 0.04)
	lid.mesh = bm
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.2, 0.17, 0.12)
	m.metallic = 0.8
	m.roughness = 0.45
	lid.material_override = m
	lid.position = Vector3(-0.35, 0.3, 0)
	tijori_lid.add_child(lid)
	var dial := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.06
	cm.bottom_radius = 0.06
	cm.height = 0.03
	dial.mesh = cm
	var dm := StandardMaterial3D.new()
	dm.albedo_color = Color(0.75, 0.6, 0.25)
	dm.metallic = 1.0
	dial.material_override = dm
	dial.rotation_degrees.x = 90
	dial.position = Vector3(-0.35, 0.35, 0.03)
	tijori_lid.add_child(dial)
	var it: StaticBody3D = preload("res://scripts/Interactable.gd").new()
	it.size = Vector3(0.8, 0.8, 0.75)
	it.position = base
	it.prompt_fn = func(): return "" if tijori_open else "Tijori (4 ank ka code)"
	it.action_fn = _tijori_use
	add_child(it)
	if Game.chapter >= 3 or Game.has_item("thakur_key") or Game.taken.has("thakur_key"):
		_tijori_set_open(false)

func _tijori_use(_p) -> void:
	if tijori_open:
		return
	player.control_enabled = false
	hud.show_keypad(_tijori_submit)

func _tijori_submit(code: String) -> void:
	player.control_enabled = true
	if code == "":
		return
	if code == Story.CODE:
		Game.play_3d("res://assets/audio/locked.ogg", tijori_lid.global_position, 2.0, 0.6)
		_tijori_set_open(true)
		hud.voice(Story.VOICE.tijori)
	else:
		tijori_wrong += 1
		Game.play_3d("res://assets/audio/door_slam.ogg", tijori_lid.global_position, 0.0, 1.6, 40.0)
		Game.play_2d("res://assets/audio/whisper_3.ogg", -2.0)
		player.sanity = maxf(player.sanity - 15.0, 0.0)
		player.shake = 0.5
		hud.voice(Story.VOICE.code_wrong)
		if ghost.state != ghost.S.DORMANT:
			ghost.hear(tijori_lid.global_position, 25.0 + tijori_wrong * 10.0)
			if tijori_wrong >= 3:
				ghost.teleport_near_player(6.0, 12.0)

func _tijori_set_open(spawn: bool) -> void:
	tijori_open = true
	var tw := create_tween()
	tw.tween_property(tijori_lid, "rotation_degrees:y", 110.0, 1.2 if spawn else 0.01)
	if spawn and not Game.taken.has("thakur_key"):
		var k := _pickup("thakur_key", "key", Vector3(-13.35, 0.1, -8.9), "Thakur ke kamre ki chaabi", "", "thakur_key")
		k.on_picked = func(): set_chapter(3)

# ---------------- shrines (limited saves) ----------------
func _build_shrines() -> void:
	for s in [["shrine_deorhi", Vector3(-3.6, 0.5, 12.2)], ["shrine_landing", Vector3(-9.2, F2, -7.4)], ["shrine_puja", Vector3(-13.1, 1.0, -11.0)]]:
		if s[0] == "shrine_landing":
			kit.box(s[1] + Vector3(0, 0.4, 0), Vector3(0.5, 0.8, 0.5), "sandstone")
			kit.commit()
			_diya(s[1] + Vector3(0, 0.8, 0), 1.0, 4.0, true)
		var it: StaticBody3D = preload("res://scripts/Interactable.gd").new()
		var top: Vector3 = s[1] + (Vector3(0, 0.8, 0) if s[0] == "shrine_landing" else Vector3.ZERO)
		it.size = Vector3(0.5, 0.4, 0.5)
		it.position = top
		it.prompt_fn = _shrine_prompt
		it.action_fn = _shrine_use.bind(s[0])
		add_child(it)

func _shrine_prompt() -> String:
	if Game.saves_left <= 0:
		return "Akhand diya (ab aur praarthna nahi)"
	return "Akhand diya: praarthna karo = SAVE  (%d bachi)" % Game.saves_left

func _shrine_use(_p, sid: String) -> void:
	if Game.saves_left <= 0:
		hud.subtitle("Diya ab tumhari nahi sunta.", 2.0)
		return
	if ghost.state == ghost.S.CHASE:
		hud.subtitle("Woh peeche hai! Abhi praarthna nahi ho sakti.", 2.0)
		return
	Game.saves_left -= 1
	Game.write_checkpoint(_capture_state())
	Game.play_2d("res://assets/audio/pickup_key.ogg", -6.0, 0.5)
	player.sanity = 100.0
	hud.subtitle("Diya ki lau tez hui... (SAVE ho gaya - %d bachi)" % Game.saves_left, 3.0)

func _capture_state() -> Dictionary:
	var unlocked := []
	for id in doors:
		if not doors[id].locked:
			unlocked.append(id)
	return {"chapter": Game.chapter, "items": Game.items.duplicate(), "taken": Game.taken.duplicate(),
		"notes": Game.notes_read.duplicate(), "flags": flags.duplicate(), "unlocked": unlocked,
		"pos": player.global_position, "yaw": player.yaw, "battery": player.battery,
		"sanity": player.sanity, "time": Game.run_time, "saves_left": Game.saves_left,
		"tijori": tijori_open}

func _apply_restore() -> void:
	var r: Dictionary = Game.restore
	Game.chapter = r.chapter
	Game.items = r.items.duplicate()
	Game.taken = r.taken.duplicate()
	Game.notes_read = r.notes.duplicate()
	Game.run_time = r.time
	Game.saves_left = r.saves_left
	flags = r.flags.duplicate()
	flags.erase("gate")
	for id in r.unlocked:
		if doors.has(id):
			doors[id].locked = false
	for id in Game.taken:
		if pickups.has(id) and is_instance_valid(pickups[id]):
			pickups[id].queue_free()
	if r.get("tijori", false) and not tijori_open:
		_tijori_set_open(not Game.taken.has("thakur_key"))
	player.global_position = r.pos
	player.yaw = r.yaw
	player.battery = r.battery
	player.sanity = maxf(r.sanity, 60.0)
	set_chapter(Game.chapter, false)
	if Game.chapter >= 2:
		var far := Vector3(6.5, 0, 6.5) if player.global_position.distance_to(Vector3(6.5, 0, 6.5)) > 12.0 else Vector3(-6.5, F2, -6.5)
		_activate_ghost(far)
	Game.restore = {}
	hud.subtitle("Diya ki roshni mein aankh khuli...", 3.0)

# ---------------- tulsi ritual (good ending) ----------------
func _build_tulsi() -> void:
	var it: StaticBody3D = preload("res://scripts/Interactable.gd").new()
	it.size = Vector3(1.7, 1.3, 1.7)
	it.position = Vector3(0, 0, 0)
	it.prompt_fn = _tulsi_prompt
	it.action_fn = _tulsi_use
	add_child(it)

func _ritual_count() -> int:
	var n := 0
	for i in ["sindoor", "mangalsutra", "kangan"]:
		if Game.has_item(i):
			n += 1
	return n

func _tulsi_prompt() -> String:
	if Game.chapter < 5:
		return "Tulsi ka chaura... mitti taazi khudi hui lagti hai"
	if _ritual_count() < 3:
		return "Tulsi chaura - mukti ke liye cheezein: %d/3" % _ritual_count()
	return "MUKTI KI PUJA KARO (8 sec, hilna mat)"

func _tulsi_use(_p) -> void:
	if Game.chapter < 5 or _ritual_count() < 3 or ritual_running:
		hud.subtitle(_tulsi_prompt(), 2.5)
		return
	ritual_running = true
	player.control_enabled = false
	player.torch_on = false
	hud.voice(Story.VOICE.ritual)
	ghost.aggression = 2.6
	ghost.hear(Vector3(0, 0, 0), 99.0)
	var t := 0.0
	while t < 8.0:
		if _ended:
			return
		t += get_process_delta_time()
		hud.set_progress(t / 8.0, "Mukti ki puja...")
		if randf() < 0.02:
			player.flicker(0.4)
			Game.play_3d("res://assets/audio/whisper_%d.ogg" % [1, 3, 5][randi() % 3], player.global_position + Vector3(randf_range(-2, 2), 1.6, randf_range(-2, 2)), 0.0)
		await get_tree().process_frame
	hud.set_progress(-1.0, "")
	_end("good")

# ---------------- scares kept from the original pass ----------------
func _scare_mirror() -> void:
	mirror_ghost.visible = true
	var m: StandardMaterial3D = mirror_ghost.material_override
	Game.play_2d("res://assets/audio/scare_sting.ogg", -3.0)
	player.shake = 0.8
	player.flicker(1.0)
	player.sanity = maxf(player.sanity - 20.0, 0.0)
	var tw := create_tween()
	tw.tween_property(m, "albedo_color:a", 0.9, 0.12)
	tw.tween_interval(0.5)
	tw.tween_property(m, "albedo_color:a", 0.0, 0.25)
	tw.tween_callback(func(): mirror_ghost.visible = false)
	await get_tree().create_timer(1.3).timeout
	hud.subtitle("Aaine mein... koi tha. Peeche mat dekho.", 3.0)

func _activate_ghost(at: Vector3) -> void:
	if ghost.state != ghost.S.DORMANT:
		return
	ghost.activate(at)

# ---------------- endings ----------------
func _win() -> void:
	_end("bad")

func _end(kind: String) -> void:
	if _ended or Game.over:
		return
	_ended = true
	player.control_enabled = false
	chase.stop()
	if kind == "good":
		ghost.set_dormant(true)
		set_diyas(true)
		env.ambient_light_energy = 2.0
		Game.play_2d("res://assets/audio/amb_heartpiano.ogg", -6.0, 1.2)
		Game.clear_save()
	elif kind == "bad":
		ghost.set_dormant(true)
		Game.play_2d("res://assets/audio/wind_loop.ogg", -6.0)
		await get_tree().create_timer(2.5).timeout
		Game.play_2d("res://assets/audio/whisper_5.ogg", 2.0, 0.8)
		Game.clear_save()
	hud.show_ending(kind)

func _on_caught() -> void:
	if _ended:
		return
	_ended = true
	ritual_running = false
	hud.set_prompt("")
	hud.set_progress(-1.0, "")
	hud.hide_controls()
	player.get_caught(ghost)
	ghost.do_jump_scare(player.cam)
	chase.stop()
	heart.stop()
	Game.play_2d("res://assets/audio/scare_scream.ogg", 6.0)
	Game.play_2d("res://assets/audio/scare_sting.ogg", 2.0)
	await get_tree().create_timer(1.7).timeout
	hud.flash_black(0.1)
	ghost.visible = false
	hud.show_ending("dead")

# ======================================================================
# navigation / actors / audio
# ======================================================================
func _bake_nav() -> void:
	var nm := NavigationMesh.new()
	nm.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nm.geometry_collision_mask = Game.L_WORLD
	nm.cell_size = 0.2
	nm.cell_height = 0.1
	nm.agent_radius = 0.2
	nm.agent_height = 1.8
	nm.agent_max_climb = 0.3
	nm.agent_max_slope = 45.0
	nm.region_min_size = 4.0
	nm.filter_baking_aabb = AABB(Vector3(-14.2, -0.5, -14.2), Vector3(28.4, 7.0, 28.4))
	nav.navigation_mesh = nm
	var t0 := Time.get_ticks_msec()
	nav.bake_navigation_mesh(false)
	print("[Haveli] navmesh baked in %d ms, polygons: %d" % [Time.get_ticks_msec() - t0, nm.get_polygon_count()])

func _spawn_player() -> void:
	player = preload("res://scripts/Player.gd").new()
	player.name = "Player"
	player.position = Vector3(0, 0.05, 12.4)
	add_child(player)
	Game.player = player

func _spawn_ghost() -> void:
	ghost = preload("res://scripts/Ghost.gd").new()
	ghost.name = "Ghost"
	ghost.level = self
	add_child(ghost)
	ghost.position = Vector3(0, -50, 0)
	Game.ghost = ghost
	var wps: Array[Vector3] = [
		Vector3(-6.5, 0, -6.5), Vector3(0, 0, -11), Vector3(6.5, 0, -6.5), Vector3(11.5, 0, -9.5),
		Vector3(6.5, 0, 0), Vector3(11, 0, 1), Vector3(6.5, 0, 6.5), Vector3(10, 0, 11),
		Vector3(0, 0, 10.5), Vector3(-6.5, 0, 6.5), Vector3(-10, 0, 11), Vector3(-6.5, 0, 0),
		Vector3(-10.5, 0, -3), Vector3(-10, 0, -11), Vector3(2.5, 0, 2.5), Vector3(-2.5, 0, -2.5),
		Vector3(-10, F2, -5), Vector3(-6.5, F2, -6.5), Vector3(-6, F2, -11), Vector3(6.5, F2, -6.5),
		Vector3(8, F2, -11.5), Vector3(6.5, F2, 6.5), Vector3(-6.5, F2, 6.5),
	]
	ghost.waypoints = wps
	ghost.caught_player.connect(_on_caught)

func _amb(path: String, vol: float, bus := "Ambience") -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.stream = Game.loop_stream(path)
	p.volume_db = vol
	p.bus = bus
	add_child(p)
	p.play()
	return p

func _build_audio() -> void:
	amb_drone = _amb("res://assets/audio/amb_drone.ogg", -11.0)
	wind = _amb("res://assets/audio/wind_loop.ogg", -18.0)
	heart = _amb("res://assets/audio/heartbeat.ogg", -60.0)
	chase = _amb("res://assets/audio/chase_drone.ogg", -60.0)

func apply_quality() -> void:
	Game.apply_quality(get_viewport())
	var q := Game.quality
	if player:
		player.torch.shadow_enabled = q >= 1
	moon.shadow_enabled = q >= 2
	env.glow_enabled = q >= 2
	env.glow_intensity = 0.6
	env.glow_bloom = 0.05
	var i := 0
	for d in diyas:
		var l: OmniLight3D = d.light
		l.visible = q >= 1 or d.important
		i += 1
	if q >= 1 and dust == null:
		dust = CPUParticles3D.new()
		dust.amount = 60 if q == 2 else 30
		dust.lifetime = 6.0
		dust.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
		dust.emission_box_extents = Vector3(3, 1.5, 3)
		dust.gravity = Vector3(0, -0.02, 0)
		dust.initial_velocity_min = 0.02
		dust.initial_velocity_max = 0.08
		dust.direction = Vector3(0, 1, 0)
		dust.spread = 180.0
		var qm := QuadMesh.new()
		qm.size = Vector2(0.012, 0.012)
		var dm := StandardMaterial3D.new()
		dm.albedo_color = Color(0.8, 0.75, 0.65, 0.6)
		dm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		dm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		qm.material = dm
		dust.mesh = qm
		dust.local_coords = false
		add_child(dust)
	elif q == 0 and dust:
		dust.queue_free()
		dust = null

# ======================================================================
# per-frame
# ======================================================================
func _process(delta: float) -> void:
	_t += delta
	# diya flicker
	for d in diyas:
		if d.on:
			var l: OmniLight3D = d.light
			var ph: float = d.phase
			var f := 0.82 + 0.1 * sin(_t * 7.3 + ph) + 0.08 * sin(_t * 13.1 + ph * 2.0) + randf_range(-0.05, 0.05)
			l.light_energy = d.base * f
	# swing & cradle
	if swing:
		_swing_amp = maxf(_swing_amp - delta * 0.01, 0.0)
		swing.rotation.x = sin(_t * 1.9) * _swing_amp
	if cradle:
		cradle.rotation.x = sin(_t * 1.6) * 0.18
	if player == null or Game.over:
		return
	var pp := player.global_position
	# mirror scare when looking at the mirror up close
	if not flags.has("mirror") and pp.distance_to(Vector3(13.0, 0, -3.0)) < 3.2:
		var fwd: Vector3 = -player.cam.global_transform.basis.z
		var to: Vector3 = (Vector3(13.9, 1.6, -3.0) - player.cam.global_position).normalized()
		if fwd.dot(to) > 0.88:
			flags["mirror"] = true
			_scare_mirror()
	# fear from ghost distance
	var fear := 0.0
	if ghost.visible and ghost.state != ghost.S.DORMANT:
		var d := ghost.global_position.distance_to(pp)
		fear = clampf(1.0 - (d - 2.0) / 12.0, 0.0, 1.0)
		if ghost.state == ghost.S.CHASE:
			fear = maxf(fear, 0.65)
	player.fear = lerpf(player.fear, fear, delta * 2.0)
	var f: float = player.fear
	heart.volume_db = lerpf(-50.0, 2.0, clampf(f * 1.4, 0.0, 1.0)) if f > 0.05 else -60.0
	heart.pitch_scale = 0.8 + f * 0.75
	chase.volume_db = lerpf(chase.volume_db, -4.0 if ghost.state == ghost.S.CHASE else -60.0, delta * 1.5)
	# wind louder in the open courtyard
	var in_court := absf(pp.x) < 5.2 and absf(pp.z) < 5.2
	wind.volume_db = lerpf(wind.volume_db, -7.0 if in_court else -19.0, delta * 1.5)
	if dust:
		dust.global_position = pp + Vector3(0, 1.4, 0)
	# random ambience events
	_event_t -= delta
	if _event_t <= 0.0:
		_event_t = randf_range(14.0, 32.0)
		_random_event(pp)
	_update_sanity(delta, pp)
	# ghost wakes on its own if the player dawdles
	if ghost.state == ghost.S.DORMANT:
		_dormant_t -= delta
		if _dormant_t <= 0.0:
			_activate_ghost(Vector3(-6.5, F2, -6.5) if pp.y < 2.0 else Vector3(6.5, 0, 6.5))
	else:
		_teleport_t -= delta
		if _teleport_t <= 0.0:
			_teleport_t = 42.0 - ghost.aggression * 8.0
			if ghost.state == ghost.S.PATROL and ghost.global_position.distance_to(pp) > 14.0:
				ghost.teleport_near_player(8.0, 14.0)

## Sanity: drains in darkness and near / when seeing the ghost, recovers by lit diyas.
func _update_sanity(delta: float, pp: Vector3) -> void:
	var near_light := false
	for d in diyas:
		if d.on and (d.light as OmniLight3D).visible and (d.light as OmniLight3D).global_position.distance_to(pp + Vector3(0, 1, 0)) < 3.5:
			near_light = true
			break
	var lit: bool = player.torch_on and player.battery > 0.0
	var rate := 0.0
	if near_light:
		rate = 5.0
	elif not lit:
		rate = -1.6 - Game.chapter * 0.25
	else:
		rate = -0.15
	if ghost.visible and ghost.state != ghost.S.DORMANT:
		var gd := ghost.global_position.distance_to(pp)
		if gd < 12.0:
			var to: Vector3 = (ghost.global_position + Vector3(0, 1.5, 0) - player.cam.global_position).normalized()
			if (-player.cam.global_transform.basis.z).dot(to) > 0.75:
				rate -= 9.0 * (1.0 - gd / 12.0) + 2.0
		if ghost.state == ghost.S.CHASE:
			rate -= 2.5
	if player.hidden:
		rate = minf(rate, 0.0) - 0.8
	player.sanity = clampf(player.sanity + rate * delta, 0.0, 100.0)
	var insanity: float = 1.0 - player.sanity / 100.0
	hud.set_insanity(insanity)
	# hallucinations below 55%
	if player.sanity < 55.0:
		_halluc_t -= delta * (1.0 + insanity * 2.0)
		if _halluc_t <= 0.0:
			_halluc_t = randf_range(8.0, 16.0)
			_hallucinate(pp)
	# breakdown: at 0 she always knows where you are
	if player.sanity <= 0.5:
		_sanity_t -= delta
		if _sanity_t <= 0.0:
			_sanity_t = 9.0
			hud.voice(Story.VOICE.sanity)
			if ghost.state == ghost.S.DORMANT:
				_activate_ghost(Vector3(6.5, 0, 6.5) if pp.distance_to(Vector3(6.5, 0, 6.5)) > 10.0 else Vector3(-6.5, 0, -6.5))
			ghost.hear(pp, 99.0)

func _hallucinate(pp: Vector3) -> void:
	var r := randi() % 4
	var fwd: Vector3 = -player.cam.global_transform.basis.z
	fwd.y = 0
	fwd = fwd.normalized()
	match r:
		0:
			# phantom figure at the edge of the torch beam, gone in a blink
			var ph := GhostVisual.build()
			add_child(ph)
			var side := fwd.rotated(Vector3.UP, deg_to_rad(randf_range(-35, 35)))
			ph.global_position = Vector3(pp.x, pp.y, pp.z) + side * randf_range(5.0, 8.0)
			ph.look_at(Vector3(pp.x, ph.global_position.y, pp.z), Vector3.UP)
			player.flicker(0.5)
			await get_tree().create_timer(0.35).timeout
			ph.queue_free()
		1:
			Game.play_3d("res://assets/audio/ghost_breath.ogg", pp - fwd * 0.8 + Vector3(0, 1.7, 0), 0.0, 0.8, 6.0)
		2:
			hud.voice(["Peeche...", "Lalla ko jagana mat...", "Thakur...", "Tum bhi usi ke ho..."][randi() % 4])
		3:
			for i in 4:
				Game.play_3d("res://assets/audio/step_concrete_%d.ogg" % (i % 4), pp - fwd * (4.0 - i * 0.8) + Vector3(0, 0.2, 0), -4.0, 0.7)
				await get_tree().create_timer(0.45).timeout

func _random_event(pp: Vector3) -> void:
	var r := randi() % 5
	var behind: Vector3 = pp + player.head.global_transform.basis.z * randf_range(2.0, 4.0) + Vector3(0, 1.6, 0)
	match r:
		0:
			Game.play_3d("res://assets/audio/creak_%d.ogg" % (randi() % 3 + 1), pp + Vector3(randf_range(-6, 6), 2.5, randf_range(-6, 6)), -2.0, randf_range(0.7, 1.0))
		1:
			if not player.torch_on or player.fear > 0.3:
				Game.play_3d("res://assets/audio/whisper_%d.ogg" % [1, 3, 5][randi() % 3], behind, -4.0, randf_range(0.8, 1.0))
		2:
			Game.play_3d("res://assets/audio/distant_wail.ogg", pp + Vector3(randf_range(-15, 15), 3, randf_range(-15, 15)), -6.0, randf_range(0.85, 1.05), 50.0)
		3:
			if pp.y < 2.0:
				var x := randf_range(-8, 8)
				for i in 5:
					Game.play_3d("res://assets/audio/step_above.ogg", Vector3(x + i * 1.2, F2 + 0.3, pp.z + randf_range(-2, 2)), -2.0, 0.9, 25.0)
					await get_tree().create_timer(0.65).timeout
		4:
			player.flicker(0.8)
			Game.play_3d("res://assets/audio/creak_3.ogg", behind, -6.0, 0.6)
