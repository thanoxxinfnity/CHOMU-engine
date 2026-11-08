extends Node
## ChomuLooks autoload - apply a full "look" (sky + Environment + sun + post FX [+ toon]) with one call:
##     ChomuLooks.apply_look("Horror")
## Also: ChomuLooks.open_browser() shows the touch-friendly Look browser,
##       ChomuLooks.open_polyhaven() shows the online Poly Haven asset browser.
## Project settings (auto-created):
##   chomu_shaders/default_look          = "Realistic"
##   chomu_shaders/auto_apply_on_start   = true   (applies the saved/default look when a scene starts)

signal look_changed(look_name: String)

const POST_SHADER := preload("res://addons/chomu_shaders/post/post_fx.gdshader")
const TOON_SHADER := preload("res://addons/chomu_shaders/shaders/toon.gdshader")
const OUTLINE_SHADER := preload("res://addons/chomu_shaders/shaders/toon_outline.gdshader")
const OUTLINE_MAX_SIZE := 12.0
const BROWSER_SCENE := "res://addons/chomu_shaders/ui/shader_browser.tscn"
const PH_BROWSER_SCENE := "res://addons/chomu_shaders/ui/polyhaven_browser.tscn"
const SAVE_PATH := "user://chomu_looks.cfg"

var current_look: String = ""
var post_enabled := true
var _post_layer: CanvasLayer
var _post_rect: ColorRect
var _post_mat: ShaderMaterial
var _env_cache := {}
var _toon_applied := false
var _ui_layer: CanvasLayer
var _world_env: WorldEnvironment
var _post_values := {}
## Screenshot of the game taken right before a browser opens (the "Before" image).
var before_texture: Texture2D

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if not ProjectSettings.has_setting("chomu_shaders/default_look"):
		ProjectSettings.set_setting("chomu_shaders/default_look", ChomuLookPresets.DEFAULT_LOOK)
	if not ProjectSettings.has_setting("chomu_shaders/auto_apply_on_start"):
		ProjectSettings.set_setting("chomu_shaders/auto_apply_on_start", true)
	_build_post()
	if Engine.is_editor_hint():
		return
	if ProjectSettings.get_setting("chomu_shaders/auto_apply_on_start", true):
		await get_tree().process_frame
		apply_look(get_saved_look())

# ---------------------------------------------------------------- public API

func list_looks() -> PackedStringArray:
	return ChomuLookPresets.order()

func get_look_info(look: String) -> Dictionary:
	var p: Dictionary = ChomuLookPresets.all().get(look, {})
	var info := {
		"name": look, "desc": p.get("desc", ""), "support": p.get("support", "all"),
		"swatch": p.get("swatch", [Color.GRAY, Color.DIM_GRAY]),
		"thumbnail": "res://addons/chomu_shaders/thumbs/%s.png" % look.to_lower(),
		"forward_extras": (p.get("forward", {}) as Dictionary).keys(),
	}
	return info

func get_renderer() -> String:
	return str(RenderingServer.get_current_rendering_method())

func get_saved_look() -> String:
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) == OK:
		var l := str(cfg.get_value("look", "name", ""))
		if ChomuLookPresets.all().has(l):
			return l
	return str(ProjectSettings.get_setting("chomu_shaders/default_look", ChomuLookPresets.DEFAULT_LOOK))

## Apply a look to the current scene. Returns false if the name is unknown.
func apply_look(look: String, world_env: WorldEnvironment = null, save := true) -> bool:
	var presets := ChomuLookPresets.all()
	if not presets.has(look):
		push_warning("ChomuLooks: unknown look '%s'" % look)
		return false
	var p: Dictionary = presets[look]
	var renderer := get_renderer()
	if world_env == null:
		world_env = find_world_environment(true)
	if world_env:
		var key := look + "|" + renderer
		if not _env_cache.has(key):
			_env_cache[key] = ChomuLookPresets.build_environment(look, renderer)
		world_env.environment = (_env_cache[key] as Environment).duplicate(true)
		_world_env = world_env
	_apply_sun(p.get("sun", {}))
	_apply_post(p.get("post", {}))
	var want_toon: bool = p.get("toon", false)
	if want_toon != _toon_applied and get_tree().current_scene:
		toonify(get_tree().current_scene, want_toon)
	current_look = look
	if save:
		var cfg := ConfigFile.new()
		cfg.set_value("look", "name", look)
		cfg.save(SAVE_PATH)
	look_changed.emit(look)
	return true

## Swap only the sky to any equirect HDRI (e.g. one downloaded from Poly Haven).
func set_sky_texture(tex: Texture2D, energy := 1.0, world_env: WorldEnvironment = null) -> void:
	if world_env == null:
		world_env = find_world_environment(true)
	if world_env == null:
		return
	var env: Environment = world_env.environment.duplicate() if world_env.environment else Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var pm := PanoramaSkyMaterial.new()
	pm.panorama = tex
	pm.energy_multiplier = energy
	sky.sky_material = pm
	sky.radiance_size = Sky.RADIANCE_SIZE_256 if get_renderer() == "forward_plus" else Sky.RADIANCE_SIZE_64
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	world_env.environment = env

func set_post_enabled(on: bool) -> void:
	post_enabled = on
	if _post_rect:
		_post_rect.visible = on and _post_rect.get_meta("has_fx", false)

func find_world_environment(create_if_missing := false) -> WorldEnvironment:
	var root := get_tree().current_scene
	if root == null:
		return null
	var found := _find_type(root, "WorldEnvironment")
	if found:
		return found as WorldEnvironment
	if create_if_missing:
		var we := WorldEnvironment.new()
		we.name = "ChomuWorldEnvironment"
		root.add_child(we)
		return we
	return null

## Open the Look browser on top of everything (pause menu friendly: works while paused).
func open_browser() -> Control:
	capture_before()
	return _open_ui(BROWSER_SCENE)

## Open the online Poly Haven asset browser.
func open_polyhaven() -> Control:
	return _open_ui(PH_BROWSER_SCENE)

## Convert every mesh under root to toon + outline (enable=true) or restore originals.
func toonify(root: Node, enable: bool) -> void:
	_toon_applied = enable
	for mi in _all_meshes(root):
		if enable:
			if mi.has_meta("chomu_orig_mats") or mi.mesh == null:
				continue
			var orig := []
			for s in mi.mesh.get_surface_count():
				orig.append(mi.get_surface_override_material(s))
			mi.set_meta("chomu_orig_mats", orig)
			mi.set_meta("chomu_orig_override", mi.material_override)
			var src: Material = mi.material_override
			if src is ShaderMaterial and (_is_skip_shader(src) or (src as ShaderMaterial).shader == null or (src as ShaderMaterial).shader.get_mode() != Shader.MODE_SPATIAL):
				mi.remove_meta("chomu_orig_mats")
				mi.remove_meta("chomu_orig_override")
				continue
			# Outlines only on props / characters / vehicles. Inverted-hull outlines on big
			# buildings or ground can swallow the camera, so anything larger than ~12 m is skipped.
			var world_size: float = (mi.global_transform.basis * mi.get_aabb().size).length()
			var big: bool = mi.mesh is PlaneMesh or mi.mesh is QuadMesh or world_size > OUTLINE_MAX_SIZE
			for s in mi.mesh.get_surface_count():
				var m: Material = src if src else mi.get_active_material(s)
				if m is ShaderMaterial and (m as ShaderMaterial).shader and (m as ShaderMaterial).shader.get_mode() != Shader.MODE_SPATIAL:
					continue
				if m is ShaderMaterial and _is_skip_shader(m):
					continue
				mi.set_surface_override_material(s, _make_toon_from(m, not big))
			mi.material_override = null
		else:
			if not mi.has_meta("chomu_orig_mats"):
				continue
			var orig: Array = mi.get_meta("chomu_orig_mats")
			for s in orig.size():
				mi.set_surface_override_material(s, orig[s])
			mi.material_override = mi.get_meta("chomu_orig_override")
			mi.remove_meta("chomu_orig_mats")
			mi.remove_meta("chomu_orig_override")

## Live tweak by key from ChomuLookPresets.TWEAKS (exposure, bloom, fog, sky, saturation, ...).
func set_tweak(key: String, value: float) -> void:
	for t in ChomuLookPresets.TWEAKS:
		if t[0] != key:
			continue
		match str(t[5]):
			"env":
				var env := _current_env()
				if env:
					env.set(t[6], value)
					if t[6] == "glow_intensity":
						env.glow_enabled = value > 0.0
					if t[6] == "fog_density":
						env.fog_enabled = value > 0.0
			"sky":
				var env := _current_env()
				if env and env.sky and env.sky.sky_material:
					env.sky.sky_material.set(t[6], value)
			"post":
				_post_values[t[6]] = value
				_post_mat.set_shader_parameter(t[6], value)
				_post_rect.set_meta("has_fx", true)
				_post_rect.visible = post_enabled

func get_tweak(key: String) -> float:
	for t in ChomuLookPresets.TWEAKS:
		if t[0] != key:
			continue
		match str(t[5]):
			"env":
				var env := _current_env()
				return float(env.get(t[6])) if env else 1.0
			"sky":
				var env := _current_env()
				if env and env.sky and env.sky.sky_material:
					return float(env.sky.sky_material.get(t[6]))
				return 1.0
			"post":
				return float(_post_values.get(t[6], ChomuLookPresets.post_defaults().get(t[6], 0.0)))
	return 0.0

## Grabs the current frame as the "Before" image for the browser's before/after preview.
func capture_before() -> Texture2D:
	var vp := get_viewport()
	if vp == null or DisplayServer.get_name() == "headless":
		return before_texture
	var img := vp.get_texture().get_image()
	if img and not img.is_empty():
		img.resize(480, int(480.0 * img.get_height() / max(1, img.get_width())), Image.INTERPOLATE_BILINEAR)
		before_texture = ImageTexture.create_from_image(img)
	return before_texture

func _current_env() -> Environment:
	if not is_instance_valid(_world_env):
		_world_env = find_world_environment(false)
	return _world_env.environment if _world_env else null

# ---------------------------------------------------------------- internals

func _build_post() -> void:
	_post_layer = CanvasLayer.new()
	_post_layer.layer = 90
	_post_layer.name = "ChomuPostFX"
	add_child(_post_layer)
	_post_rect = ColorRect.new()
	_post_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_post_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_post_mat = ShaderMaterial.new()
	_post_mat.shader = POST_SHADER
	_post_rect.material = _post_mat
	_post_rect.visible = false
	_post_layer.add_child(_post_rect)

func _apply_post(params: Dictionary) -> void:
	var d := ChomuLookPresets.post_defaults()
	for k in params:
		d[k] = params[k]
	_post_values = d.duplicate()
	for k in d:
		var v = d[k]
		if v is Color:
			v = Vector3(v.r, v.g, v.b)
		_post_mat.set_shader_parameter(k, v)
	_post_rect.set_meta("has_fx", not params.is_empty())
	_post_rect.visible = post_enabled and not params.is_empty()

func _apply_sun(s: Dictionary) -> void:
	if s.is_empty() or get_tree().current_scene == null:
		return
	var sun := _find_type(get_tree().current_scene, "DirectionalLight3D") as DirectionalLight3D
	if sun == null:
		sun = DirectionalLight3D.new()
		sun.name = "ChomuSun"
		get_tree().current_scene.add_child(sun)
	sun.light_color = s.get("color", Color.WHITE)
	sun.light_energy = s.get("energy", 1.0)
	var r: Vector3 = s.get("rot", Vector3(-45, -30, 0))
	sun.rotation_degrees = r
	sun.shadow_enabled = s.get("shadows", true)

func _open_ui(path: String) -> Control:
	if _ui_layer == null:
		_ui_layer = CanvasLayer.new()
		_ui_layer.layer = 100
		_ui_layer.name = "ChomuUI"
		add_child(_ui_layer)
	for c in _ui_layer.get_children():
		if c.scene_file_path == path:
			c.visible = true
			return c
	var ui: Control = load(path).instantiate()
	_ui_layer.add_child(ui)
	return ui

func _find_type(n: Node, type_name: String) -> Node:
	if n.is_class(type_name):
		return n
	for c in n.get_children():
		var f := _find_type(c, type_name)
		if f:
			return f
	return null

func _all_meshes(n: Node, out: Array = []) -> Array:
	if n is MeshInstance3D:
		out.append(n)
	for c in n.get_children():
		_all_meshes(c, out)
	return out

func _is_skip_shader(m: ShaderMaterial) -> bool:
	if m.shader == null:
		return false
	var p := m.shader.resource_path
	return p.ends_with("water.gdshader") or p.ends_with("water_mobile.gdshader") or p.ends_with("glass_interior.gdshader") or p.ends_with("toon.gdshader")

func _make_toon_from(m: Material, outline := true) -> ShaderMaterial:
	var t := ShaderMaterial.new()
	t.shader = TOON_SHADER
	var col := Color(0.85, 0.85, 0.85)
	var tex: Texture2D = null
	if m is BaseMaterial3D:
		col = (m as BaseMaterial3D).albedo_color
		tex = (m as BaseMaterial3D).albedo_texture
	elif m is ShaderMaterial:
		var sm := m as ShaderMaterial
		for pname in ["albedo_tex", "albedo_texture"]:
			var v = sm.get_shader_parameter(pname)
			if v is Texture2D:
				tex = v
		var sp: String = sm.shader.resource_path if sm.shader else ""
		if sp.ends_with("triplanar_pbr.gdshader") or sp.ends_with("wet_road.gdshader"):
			t.set_shader_parameter("use_triplanar", true)
			var sc = sm.get_shader_parameter("uv_scale" if sp.ends_with("wet_road.gdshader") else "scale")
			t.set_shader_parameter("triplanar_scale", float(sc) if sc != null else 0.33)
		for pname in ["paint_color", "albedo", "tint"]:
			var c = sm.get_shader_parameter(pname)
			if c == null and sm.shader:
				c = RenderingServer.shader_get_parameter_default(sm.shader.get_rid(), pname)
			if c is Color:
				col = c
				break
	# flatten to bright anime colours
	col = col.lightened(0.15)
	t.set_shader_parameter("albedo", col)
	t.set_shader_parameter("shade_color", col.darkened(0.45).lerp(Color(0.45, 0.4, 0.7), 0.35))
	if tex:
		t.set_shader_parameter("albedo_texture", tex)
		t.set_shader_parameter("use_texture", true)
	if outline:
		var o := ShaderMaterial.new()
		o.shader = OUTLINE_SHADER
		t.next_pass = o
	return t
