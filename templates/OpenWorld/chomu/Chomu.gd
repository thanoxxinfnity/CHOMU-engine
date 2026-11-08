extends Node
## CHoMU template core (autoload "Chomu").
## - registers keyboard/mouse/gamepad input actions in code (no project.godot noise)
## - graphics quality presets that adapt to the renderer (Forward+ / Mobile / Compatibility)
## - CHoMU brand colours + UI theme
## - screenshot driver for CI (run with: -- --chomu-shots=/abs/dir/prefix)
##
## Part of the CHoMU Engine templates. MIT licensed (see LICENSE in the template).

const ORANGE := Color("ff5a36")
const ORANGE_DARK := Color("c23e20")
const SLATE := Color("1e232b")
const SLATE_LIGHT := Color("2c333d")
const TEXT := Color("eef1f5")

enum Quality { LOW, MEDIUM, HIGH, ULTRA }

signal quality_changed(q: int)

var quality: int = Quality.HIGH
var force_touch := false          # show touch UI on desktop (debug / screenshots)
var shots_prefix := ""            # set by --chomu-shots=...
var _theme: Theme

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_register_inputs()
	var rm := renderer()
	quality = Quality.HIGH if rm == "forward_plus" else Quality.MEDIUM
	if OS.has_feature("mobile") and rm != "forward_plus":
		quality = Quality.MEDIUM
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--chomu-shots="):
			shots_prefix = a.substr(14)
			force_touch = true
		elif a == "--chomu-touch":
			force_touch = true
		elif a.begins_with("--chomu-quality="):
			quality = clampi(int(a.substr(16)), 0, 3)
	if shots_prefix != "":
		_run_shots.call_deferred()

# ------------------------------------------------------------------ renderer
func renderer() -> String:
	return RenderingServer.get_current_rendering_method()  # forward_plus | mobile | gl_compatibility

func is_forward_plus() -> bool:
	return renderer() == "forward_plus"

func is_touch() -> bool:
	return force_touch or DisplayServer.is_touchscreen_available()

func set_quality(q: int) -> void:
	quality = clampi(q, 0, 3)
	quality_changed.emit(quality)

func quality_name(q: int = -1) -> String:
	if q < 0:
		q = quality
	return ["Low", "Medium", "High", "Ultra"][q]

## Configure an Environment for "special grade" visuals on Forward+ and a cheap,
## good-looking fallback on Mobile / Compatibility.
## opts: {"fog_color":Color, "fog_density":float, "vol_fog":float, "ssr":bool,
##        "sdfgi":bool, "glow":float, "exposure":float, "indoor":bool}
func apply_environment(env: Environment, opts: Dictionary = {}) -> void:
	var fp := is_forward_plus()
	var q := quality
	env.tonemap_mode = Environment.TONE_MAPPER_AGX if fp else Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = opts.get("exposure", 1.0)
	env.tonemap_white = 6.0
	# glow / bloom works on every renderer
	env.glow_enabled = q >= Quality.MEDIUM or opts.has("force_glow")
	env.glow_intensity = opts.get("glow", 0.6)
	env.glow_strength = 1.0
	env.glow_bloom = opts.get("bloom", 0.05)
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT if not opts.get("additive_glow", false) else Environment.GLOW_BLEND_MODE_ADDITIVE
	env.glow_hdr_threshold = opts.get("glow_threshold", 1.0)
	# screen-space effects (Forward+ only; ignored elsewhere)
	env.ssao_enabled = fp and q >= Quality.MEDIUM
	env.ssao_radius = 1.2
	env.ssao_intensity = 1.6
	env.ssil_enabled = fp and q >= Quality.HIGH
	env.ssr_enabled = fp and q >= Quality.HIGH and opts.get("ssr", true)
	env.ssr_max_steps = 48 if q == Quality.HIGH else 96
	env.sdfgi_enabled = fp and q >= Quality.HIGH and opts.get("sdfgi", true)
	env.sdfgi_use_occlusion = true
	env.sdfgi_cascades = 4 if q == Quality.HIGH else 6
	env.sdfgi_energy = opts.get("gi_energy", 1.0)
	# fog: volumetric on Forward+, classic depth fog elsewhere
	var fog_col: Color = opts.get("fog_color", Color(0.62, 0.7, 0.8))
	var vol: float = opts.get("vol_fog", 0.0)
	env.volumetric_fog_enabled = fp and q >= Quality.HIGH and vol > 0.0
	env.volumetric_fog_density = vol
	env.volumetric_fog_albedo = fog_col
	env.volumetric_fog_emission = opts.get("vol_emission", Color(0, 0, 0))
	env.volumetric_fog_length = opts.get("vol_length", 64.0)
	env.volumetric_fog_anisotropy = 0.4
	env.volumetric_fog_sky_affect = opts.get("vol_sky", 0.3)
	var dens: float = opts.get("fog_density", 0.0)
	env.fog_enabled = dens > 0.0 and not env.volumetric_fog_enabled or opts.get("fog_always", false)
	env.fog_light_color = fog_col
	env.fog_density = dens
	env.fog_aerial_perspective = 0.4 if not opts.get("indoor", false) else 0.0
	env.fog_sky_affect = opts.get("fog_sky", 0.4)
	# grading
	env.adjustment_enabled = true
	env.adjustment_contrast = opts.get("contrast", 1.05)
	env.adjustment_saturation = opts.get("saturation", 1.05)
	var vp := get_viewport()
	if vp:
		vp.msaa_3d = Viewport.MSAA_DISABLED
		vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if q >= Quality.MEDIUM else Viewport.SCREEN_SPACE_AA_DISABLED
		vp.use_taa = fp and q >= Quality.HIGH
		vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
		vp.scaling_3d_scale = 1.0 if q >= Quality.HIGH else (0.85 if q == Quality.MEDIUM else 0.7)
		if fp and q == Quality.HIGH and OS.has_feature("mobile"):
			vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR2
			vp.scaling_3d_scale = 0.77

## Sun shadow settings per quality.
func apply_sun(sun: DirectionalLight3D, max_dist := 120.0) -> void:
	sun.shadow_enabled = quality >= Quality.LOW
	sun.directional_shadow_max_distance = max_dist if quality >= Quality.HIGH else max_dist * 0.5
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS if quality >= Quality.HIGH else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.shadow_blur = 1.0
	sun.light_angular_distance = 0.6 if is_forward_plus() else 0.0

## Equirect HDRI sky (Poly Haven .hdr imported as texture).
func hdri_sky(path: String, energy := 1.0) -> Sky:
	var sky := Sky.new()
	var mat := PanoramaSkyMaterial.new()
	mat.panorama = load(path)
	mat.energy_multiplier = energy
	sky.sky_material = mat
	sky.radiance_size = Sky.RADIANCE_SIZE_256 if quality >= Quality.HIGH else Sky.RADIANCE_SIZE_64
	return sky

## PBR material from a Poly Haven set (diff / nor_gl / arm).
func pbr(base: String, uv_scale := 1.0, triplanar := false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = load(base + "_diff.jpg")
	if ResourceLoader.exists(base + "_nor.jpg"):
		m.normal_enabled = true
		m.normal_texture = load(base + "_nor.jpg")
	if ResourceLoader.exists(base + "_arm.jpg"):
		var arm: Texture2D = load(base + "_arm.jpg")
		m.ao_enabled = true
		m.ao_texture = arm
		m.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
		m.roughness_texture = arm
		m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
		m.metallic_texture = arm
		m.metallic_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_BLUE
		m.metallic = 1.0
		m.roughness = 1.0
	m.uv1_scale = Vector3(uv_scale, uv_scale, uv_scale)
	if triplanar:
		m.uv1_triplanar = true
		m.uv1_world_triplanar = true
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m

# ------------------------------------------------------------------ realism helpers (CHoMU 1.5.1)
## Photoscanned ground material (chomu/ChomuGround.gdshader): noise anti-tiling, large-scale colour
## variation, distance detail fade. `base` / `base2` = Poly Haven set prefix (<base>_diff/_nor/_arm.jpg).
func ground(base: String, uv_scale := 0.12, base2 := "", layer2 := 0.3, uv2_scale := 0.2) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://chomu/ChomuGround.gdshader")
	m.set_shader_parameter("albedo_tex", load(base + "_diff.jpg"))
	m.set_shader_parameter("normal_tex", load(base + "_nor.jpg"))
	m.set_shader_parameter("arm_tex", load(base + "_arm.jpg"))
	m.set_shader_parameter("uv_scale", uv_scale)
	if base2 != "":
		m.set_shader_parameter("use_layer2", true)
		m.set_shader_parameter("albedo2_tex", load(base2 + "_diff.jpg"))
		m.set_shader_parameter("normal2_tex", load(base2 + "_nor.jpg"))
		m.set_shader_parameter("arm2_tex", load(base2 + "_arm.jpg"))
		m.set_shader_parameter("layer2_amount", layer2)
		m.set_shader_parameter("uv2_scale", uv2_scale)
	return m

## Copy of a foliage mesh whose materials take the MultiMesh per-instance colour (natural colour variation).
func varied(mesh: Mesh) -> Mesh:
	var m := mesh.duplicate() as Mesh
	for s in m.get_surface_count():
		var mat := m.surface_get_material(s)
		if mat is BaseMaterial3D:
			var c := (mat as BaseMaterial3D).duplicate() as BaseMaterial3D
			c.vertex_color_use_as_albedo = true
			m.surface_set_material(s, c)
	return m

## Natural foliage tint for an instance at world position p: lush and dry patches plus per-plant jitter.
func foliage_tint(p: Vector3, rng: RandomNumberGenerator, dry := Color(1.12, 1.02, 0.72), lush := Color(0.82, 1.0, 0.78)) -> Color:
	var patch := 0.5 + 0.5 * sin(p.x * 0.071 + 1.3) * cos(p.z * 0.059 - 0.4)
	var c := lush.lerp(dry, clampf(patch + rng.randf_range(-0.2, 0.2), 0.0, 1.0))
	var b := rng.randf_range(0.82, 1.08)
	return Color(c.r * b, c.g * b, c.b * b)

# ------------------------------------------------------------------ input
func _register_inputs() -> void:
	_key("move_forward", [KEY_W, KEY_UP], [], JOY_AXIS_LEFT_Y, -1.0)
	_key("move_back", [KEY_S, KEY_DOWN], [], JOY_AXIS_LEFT_Y, 1.0)
	_key("move_left", [KEY_A, KEY_LEFT], [], JOY_AXIS_LEFT_X, -1.0)
	_key("move_right", [KEY_D, KEY_RIGHT], [], JOY_AXIS_LEFT_X, 1.0)
	_key("jump", [KEY_SPACE], [JOY_BUTTON_A])
	_key("sprint", [KEY_SHIFT], [JOY_BUTTON_LEFT_STICK])
	_key("crouch", [KEY_CTRL, KEY_C], [JOY_BUTTON_B])
	_key("interact", [KEY_E, KEY_F], [JOY_BUTTON_X])
	_key("reload", [KEY_R], [JOY_BUTTON_Y])
	_key("flashlight", [KEY_Q], [JOY_BUTTON_RIGHT_SHOULDER])
	_key("brake", [KEY_SPACE], [JOY_BUTTON_A])
	_key("camera", [KEY_V], [JOY_BUTTON_BACK])
	_key("skill_1", [KEY_1], [JOY_BUTTON_X])
	_key("skill_2", [KEY_2], [JOY_BUTTON_Y])
	_key("skill_3", [KEY_3], [JOY_BUTTON_RIGHT_SHOULDER])
	_key("pause", [KEY_ESCAPE, KEY_P], [JOY_BUTTON_START])
	_key("chat", [KEY_T, KEY_ENTER], [])
	_key("tool", [KEY_TAB], [])
	if not InputMap.has_action("fire"):
		InputMap.add_action("fire")
		var mb := InputEventMouseButton.new()
		mb.button_index = MOUSE_BUTTON_LEFT
		InputMap.action_add_event("fire", mb)
		var ja := InputEventJoypadMotion.new()
		ja.axis = JOY_AXIS_TRIGGER_RIGHT
		ja.axis_value = 1.0
		InputMap.action_add_event("fire", ja)
	if not InputMap.has_action("aim"):
		InputMap.add_action("aim")
		var mb2 := InputEventMouseButton.new()
		mb2.button_index = MOUSE_BUTTON_RIGHT
		InputMap.action_add_event("aim", mb2)

func _key(action: String, keys: Array, buttons: Array, axis := -1, axis_val := 0.0) -> void:
	if InputMap.has_action(action):
		return
	InputMap.add_action(action, 0.2)
	for k in keys:
		var e := InputEventKey.new()
		e.physical_keycode = k
		InputMap.action_add_event(action, e)
	for b in buttons:
		var j := InputEventJoypadButton.new()
		j.button_index = b
		InputMap.action_add_event(action, j)
	if axis >= 0:
		var m := InputEventJoypadMotion.new()
		m.axis = axis
		m.axis_value = axis_val
		InputMap.action_add_event(action, m)

# ------------------------------------------------------------------ theme
func theme() -> Theme:
	if _theme:
		return _theme
	var t := Theme.new()
	t.default_font_size = 22
	var panel := StyleBoxFlat.new()
	panel.bg_color = Color(SLATE, 0.88)
	panel.border_color = ORANGE
	panel.set_border_width_all(0)
	panel.border_width_left = 4
	panel.set_corner_radius_all(10)
	panel.set_content_margin_all(14)
	t.set_stylebox("panel", "PanelContainer", panel)
	t.set_stylebox("panel", "Panel", panel)
	var btn := StyleBoxFlat.new()
	btn.bg_color = SLATE_LIGHT
	btn.border_color = ORANGE
	btn.set_border_width_all(2)
	btn.set_corner_radius_all(12)
	btn.set_content_margin_all(12)
	var btn_h := btn.duplicate()
	btn_h.bg_color = ORANGE
	var btn_p := btn.duplicate()
	btn_p.bg_color = ORANGE_DARK
	t.set_stylebox("normal", "Button", btn)
	t.set_stylebox("hover", "Button", btn_h)
	t.set_stylebox("pressed", "Button", btn_p)
	t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	t.set_color("font_color", "Button", TEXT)
	t.set_color("font_hover_color", "Button", Color.WHITE)
	t.set_color("font_color", "Label", TEXT)
	var bar_bg := StyleBoxFlat.new()
	bar_bg.bg_color = Color(0, 0, 0, 0.55)
	bar_bg.set_corner_radius_all(6)
	var bar_fg := StyleBoxFlat.new()
	bar_fg.bg_color = ORANGE
	bar_fg.set_corner_radius_all(6)
	t.set_stylebox("background", "ProgressBar", bar_bg)
	t.set_stylebox("fill", "ProgressBar", bar_fg)
	t.set_color("font_color", "ProgressBar", Color(0, 0, 0, 0))
	var le := StyleBoxFlat.new()
	le.bg_color = Color(0.08, 0.09, 0.11, 0.95)
	le.border_color = ORANGE
	le.set_border_width_all(2)
	le.set_corner_radius_all(10)
	le.set_content_margin_all(10)
	t.set_stylebox("normal", "LineEdit", le)
	t.set_stylebox("focus", "LineEdit", le)
	t.set_color("font_color", "LineEdit", TEXT)
	_theme = t
	return t

func label(text: String, size := 22, color := TEXT, outline := true) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if outline:
		l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
		l.add_theme_constant_override("outline_size", 6)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

# ------------------------------------------------------------------ screenshots
func _run_shots() -> void:
	# Scenes may implement shot_count() -> int and shot_pose(i) (may be a coroutine).
	await get_tree().process_frame
	var scene := get_tree().current_scene
	# scenes may shorten the warm-up with shot_warmup() -> int (slow software GL)
	var warm := 120
	if scene and scene.has_method("shot_warmup"):
		warm = scene.shot_warmup()
	for i in warm:
		await get_tree().process_frame
	scene = get_tree().current_scene
	var n := 1
	if scene and scene.has_method("shot_count"):
		n = scene.shot_count()
	for i in n:
		if scene and scene.has_method("shot_pose"):
			await scene.shot_pose(i)
		var wait := 45
		if scene and scene.has_method("shot_wait"):
			wait = scene.shot_wait()
		for f in wait:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		var p := "%s_%d.png" % [shots_prefix, i + 1]
		img.save_png(p)
		print("[chomu-shot] ", p)
	get_tree().quit()
