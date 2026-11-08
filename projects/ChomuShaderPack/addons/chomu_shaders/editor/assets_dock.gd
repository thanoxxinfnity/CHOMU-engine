@tool
extends VBoxContainer
## "CHoMU Assets" editor dock: Poly Haven browser (download -> res://assets/polyhaven/<type>/<id>/,
## auto-import, auto-apply to selection), Shaders catalog (apply to selected meshes) and Looks.

const CATALOG := "res://addons/chomu_shaders/catalog.json"
const REMOTE_SETTING := "chomu_shaders/catalog_remote_url"
const PRESET_DIR := "res://addons/chomu_shaders/looks/presets/"

var tabs: TabContainer
var ph_browser: ChomuPolyHavenBrowser
var looks_browser: ChomuShaderBrowser
var auto_apply: CheckButton
var status: Label
var _catalog: Array = []
var _shader_list: ItemList
var _shader_desc: Label
var _client: ChomuPolyHavenClient

func _ready() -> void:
	name = "CHoMU Assets"
	custom_minimum_size = Vector2(280, 400)
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	theme = ChomuTheme.get_theme()
	add_theme_constant_override("separation", 8)
	# CHoMU header: wordmark + auto-apply switch (tabs below are big, finger-sized)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	add_child(head)
	var hint := ChomuTheme.muted("CHoMU Shader Pack  -  Looks, Shaders, Poly Haven (CC0)", 14)
	hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hint.clip_text = true
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(hint)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sp)
	auto_apply = CheckButton.new()
	auto_apply.text = "Auto-apply"
	auto_apply.tooltip_text = "Apply downloaded assets / shaders to the selected node(s)"
	auto_apply.button_pressed = true
	auto_apply.custom_minimum_size = Vector2(0, 44)
	head.add_child(auto_apply)

	tabs = TabContainer.new()
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(tabs)

	looks_browser = load("res://addons/chomu_shaders/ui/shader_browser.tscn").instantiate()
	looks_browser.editor_mode = true
	looks_browser.show_close = false
	looks_browser.name = "Looks"
	tabs.add_child(looks_browser)
	looks_browser.look_selected.connect(apply_look_to_edited_scene)
	looks_browser.tweak_changed.connect(apply_tweak_to_edited_scene)

	tabs.add_child(_build_shaders_tab())

	ph_browser = load("res://addons/chomu_shaders/ui/polyhaven_browser.tscn").instantiate()
	ph_browser.editor_mode = true
	ph_browser.show_close = false
	ph_browser.name = "Poly Haven"
	tabs.add_child(ph_browser)
	ph_browser.asset_ready.connect(_on_asset_ready)

	status = Label.new()
	status.clip_text = true
	status.text = "Poly Haven assets are CC0. Downloads go to res://assets/polyhaven/"
	add_child(status)

	_client = ChomuPolyHavenClient.new()
	add_child(_client)
	if not ProjectSettings.has_setting(REMOTE_SETTING):
		ProjectSettings.set_setting(REMOTE_SETTING, "")
		ProjectSettings.set_initial_value(REMOTE_SETTING, "")
	load_catalog()
	if "--chomu-dock-selftest" in OS.get_cmdline_user_args():
		_selftest.call_deferred()

# ------------------------------------------------------------------ Poly Haven -> import -> apply

func _on_asset_ready(r: Dictionary) -> void:
	status.text = "Importing %s..." % r.get("name", r.get("id", ""))
	var main_path: String = r.get("main", "")
	var check: Array = []
	if main_path != "":
		check.append(main_path)
	for k in r.get("maps", {}):
		check.append(r["maps"][k])
	var ok := await wait_for_import(check)
	if not ok:
		status.text = "Import timed out - press the FileSystem refresh and try Apply again."
		return
	_write_credits_index(r)
	if auto_apply.button_pressed:
		apply_result(r)
	else:
		status.text = "Downloaded %s (CC0). Select a node and press Download & Apply again to apply." % r.get("name", "")

func wait_for_import(paths: Array, timeout_sec := 120.0) -> bool:
	var efs := EditorInterface.get_resource_filesystem()
	efs.scan()
	var t := 0.0
	while t < timeout_sec:
		await get_tree().create_timer(0.5).timeout
		t += 0.5
		if efs.is_scanning():
			continue
		var all_ok := true
		for p in paths:
			if not ResourceLoader.exists(p):
				all_ok = false
				break
		if all_ok:
			return true
	return false

func apply_result(r: Dictionary) -> void:
	var root := EditorInterface.get_edited_scene_root()
	var sel := EditorInterface.get_selection().get_selected_nodes()
	match str(r.get("type", "")):
		"hdris":
			var tex: Texture2D = load(r["main"])
			if root == null:
				status.text = "HDRI imported: %s (open a 3D scene to apply)" % r["main"]
				return
			var we: WorldEnvironment = null
			for n in sel:
				if n is WorldEnvironment:
					we = n
			if we == null:
				we = _find(root, "WorldEnvironment") as WorldEnvironment
			if we == null:
				we = WorldEnvironment.new()
				we.name = "WorldEnvironment"
				root.add_child(we)
				we.owner = root
			set_sky(we, tex)
			EditorInterface.mark_scene_as_unsaved()
			status.text = "Sky -> %s (CC0, Poly Haven)" % r.get("name", r["id"])
		"textures":
			var mat := ChomuAssetApply.make_material(r.get("maps", {}))
			var mpath: String = str(r.get("dir", "res://assets/polyhaven/textures/%s/" % r["id"])) + "%s_material.tres" % r["id"]
			if not r.get("bundled", false):
				ResourceSaver.save(mat, mpath)
				mat = load(mpath)
			var n_applied := 0
			for n in sel:
				if n is MeshInstance3D or n is CSGShape3D:
					n.set("material_override", mat)
					n_applied += 1
			if n_applied > 0:
				EditorInterface.mark_scene_as_unsaved()
			status.text = "Material %s -> %d selected mesh(es)%s" % [r.get("name", r["id"]), n_applied, "" if n_applied else " (select a MeshInstance3D to apply)"]
		"models":
			if root == null:
				status.text = "Model imported: " + str(r["main"])
				return
			var ps = load(r["main"])
			if not ps is PackedScene:
				status.text = "Model import failed: " + str(r["main"])
				return
			var inst: Node = (ps as PackedScene).instantiate(PackedScene.GEN_EDIT_STATE_INSTANCE)
			var parent: Node = sel[0] if sel.size() > 0 and sel[0] is Node3D else root
			parent.add_child(inst)
			inst.owner = root
			EditorInterface.mark_scene_as_unsaved()
			status.text = "Model %s added under %s" % [r.get("name", r["id"]), parent.name]

static func set_sky(we: WorldEnvironment, tex: Texture2D, energy := 1.0) -> void:
	var env: Environment = we.environment
	if env == null:
		env = Environment.new()
		env.tonemap_mode = Environment.TONE_MAPPER_AGX
		we.environment = env
	elif env.resource_path.begins_with("res://addons/"):
		env = env.duplicate()  # never overwrite the pack's preset files
		we.environment = env
	env.background_mode = Environment.BG_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	var sky := Sky.new()
	var pm := PanoramaSkyMaterial.new()
	pm.panorama = tex
	pm.energy_multiplier = energy
	sky.sky_material = pm
	env.sky = sky

func _write_credits_index(r: Dictionary) -> void:
	if r.get("bundled", false):
		return
	var path := "res://assets/polyhaven/CREDITS.txt"
	var line := "%s | %s | %s | https://polyhaven.com/a/%s | CC0\n" % [r.get("type", ""), r.get("name", r.get("id", "")),
		", ".join(PackedStringArray((r.get("authors", {}) as Dictionary).keys())), r.get("id", "")]
	var old := FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else "Poly Haven assets (CC0) downloaded with CHoMU Assets\n"
	if line in old:
		return
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f:
		f.store_string(old + line)
		f.close()

# ------------------------------------------------------------------ Looks

func apply_look_to_edited_scene(look: String) -> void:
	var root := EditorInterface.get_edited_scene_root()
	if root == null:
		status.text = "Open a 3D scene first."
		return
	var we := _find(root, "WorldEnvironment") as WorldEnvironment
	if we == null:
		we = WorldEnvironment.new()
		we.name = "WorldEnvironment"
		root.add_child(we)
		we.owner = root
	var tres := PRESET_DIR + look.to_lower() + ".tres"
	we.environment = load(tres) if ResourceLoader.exists(tres) else ChomuLookPresets.build_environment(look, "forward_plus")
	var p: Dictionary = ChomuLookPresets.all().get(look, {})
	var sun := _find(root, "DirectionalLight3D") as DirectionalLight3D
	if sun and p.has("sun"):
		sun.light_color = p.sun.get("color", Color.WHITE)
		sun.light_energy = p.sun.get("energy", 1.0)
		sun.rotation_degrees = p.sun.get("rot", Vector3(-45, -30, 0))
	EditorInterface.mark_scene_as_unsaved()
	status.text = "Look '%s' applied to WorldEnvironment (post FX/toon run in-game via ChomuLooks)." % look

func apply_tweak_to_edited_scene(key: String, value: float) -> void:
	var root := EditorInterface.get_edited_scene_root()
	if root == null:
		return
	var we := _find(root, "WorldEnvironment") as WorldEnvironment
	if we == null or we.environment == null:
		status.text = "Apply a look first (needs a WorldEnvironment)."
		return
	var env := we.environment
	if env.resource_path.begins_with("res://addons/"):
		env = env.duplicate(true)  # keep the pack's preset files untouched
		we.environment = env
	for t in ChomuLookPresets.TWEAKS:
		if t[0] != key:
			continue
		if t[5] == "env":
			env.set(t[6], value)
			if t[6] == "glow_intensity":
				env.glow_enabled = value > 0.0
			if t[6] == "fog_density":
				env.fog_enabled = value > 0.0
		elif t[5] == "sky" and env.sky and env.sky.sky_material:
			env.sky.sky_material.set(t[6], value)
	EditorInterface.mark_scene_as_unsaved()

# ------------------------------------------------------------------ Shaders catalog

func _build_shaders_tab() -> Control:
	var v := VBoxContainer.new()
	v.name = "Shaders"
	_shader_list = ItemList.new()
	_shader_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_shader_list.item_selected.connect(func(i):
		var e: Dictionary = _catalog[i]
		_shader_desc.text = "%s\nRenderers: %s\nMobile fallback: %s" % [e.get("desc", ""), ", ".join(PackedStringArray(e.get("renderers", []))), e.get("mobile_fallback", "-")])
	v.add_child(_shader_list)
	_shader_desc = Label.new()
	_shader_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_shader_desc.custom_minimum_size.y = 70
	v.add_child(_shader_desc)
	var h := HBoxContainer.new()
	v.add_child(h)
	var apply := Button.new()
	apply.text = "Apply to selected"
	apply.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	apply.pressed.connect(func():
		var s := _shader_list.get_selected_items()
		if s.size() > 0:
			apply_catalog_entry(_catalog[s[0]]))
	h.add_child(apply)
	var reload := Button.new()
	reload.text = "Reload catalog"
	reload.tooltip_text = "Reloads catalog.json and, if set, the remote catalog (Project Settings > chomu_shaders/catalog_remote_url)"
	reload.pressed.connect(func(): load_catalog(true))
	h.add_child(reload)
	return v

func load_catalog(include_remote := false) -> void:
	_catalog.clear()
	var data = JSON.parse_string(FileAccess.get_file_as_string(CATALOG))
	if data is Dictionary:
		_catalog.append_array(data.get("shaders", []))
	var url := str(ProjectSettings.get_setting(REMOTE_SETTING, ""))
	if include_remote and url != "":
		var r := await _client.request(url)
		var remote = JSON.parse_string((r.body as PackedByteArray).get_string_from_utf8()) if r.ok else null
		if remote is Dictionary:
			for e in remote.get("shaders", []):
				if e.has("url"):
					var local := "res://addons/chomu_shaders/remote/%s.gdshader" % str(e.get("id", "remote")).validate_filename()
					if not FileAccess.file_exists(local):
						await _client.request(e["url"], local)
					e["file"] = local
				e["name"] = "[remote] " + str(e.get("name", e.get("id", "")))
				_catalog.append(e)
			EditorInterface.get_resource_filesystem().scan()
		else:
			status.text = "Remote catalog unavailable: " + url
	_shader_list.clear()
	for e in _catalog:
		_shader_list.add_item(str(e.get("name", e.get("id", ""))))

func make_material_from_entry(e: Dictionary) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load(e["file"])
	for k in e.get("params", {}):
		var val = e.params[k]
		if val is Array and val.size() == 4:
			val = Color(val[0], val[1], val[2], val[3])
		elif val is Array and val.size() == 2:
			val = Vector2(val[0], val[1])
		elif val is Array and val.size() == 3:
			val = Vector3(val[0], val[1], val[2])
		m.set_shader_parameter(k, val)
	for k in e.get("textures", {}):
		if ResourceLoader.exists(e.textures[k]):
			m.set_shader_parameter(k, load(e.textures[k]))
	if e.has("next_pass"):
		var o := ShaderMaterial.new()
		o.shader = load(e["next_pass"])
		m.next_pass = o
	return m

func apply_catalog_entry(e: Dictionary) -> void:
	var root := EditorInterface.get_edited_scene_root()
	if root == null:
		status.text = "Open a scene first."
		return
	var m := make_material_from_entry(e)
	if e.get("kind", "") == "post":
		var layer := CanvasLayer.new()
		layer.name = "ChomuPostFX"
		layer.layer = 90
		root.add_child(layer)
		layer.owner = root
		var rect := ColorRect.new()
		rect.name = "PostFX"
		rect.set_anchors_preset(Control.PRESET_FULL_RECT)
		rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		rect.material = m
		layer.add_child(rect)
		rect.owner = root
		status.text = "Post FX layer added to scene."
	else:
		var n_applied := 0
		for n in EditorInterface.get_selection().get_selected_nodes():
			if n is GeometryInstance3D:
				n.material_override = m
				n_applied += 1
		status.text = "%s -> %d node(s)%s" % [e.get("name", ""), n_applied, "" if n_applied else " (select a mesh first)"]
	EditorInterface.mark_scene_as_unsaved()

static func _find(n: Node, t: String) -> Node:
	if n.is_class(t):
		return n
	for c in n.get_children():
		var f := _find(c, t)
		if f:
			return f
	return null

# ------------------------------------------------------------------ headless self test
# godot --headless --editor --path <project> -- --chomu-dock-selftest

func _selftest() -> void:
	print("[chomu selftest] dock ready, catalog entries: ", _catalog.size())
	for e in _catalog:
		var m := make_material_from_entry(e)
		print("[chomu selftest] catalog ", e["id"], " shader ok: ", m.shader != null)
	var r := await ph_browser.client.download_asset("hdris", "moonlit_golf", "1k", "res://assets/polyhaven/")
	print("[chomu selftest] hdri download ok=", r.ok, " main=", r.main, " err=", r.get("error", ""))
	var r2 := await ph_browser.client.download_asset("textures", "asphalt_01", "1k", "res://assets/polyhaven/")
	print("[chomu selftest] texture download ok=", r2.ok, " maps=", r2.maps.keys())
	var paths := [r.main]
	for k in r2.maps:
		paths.append(r2.maps[k])
	var imported := await wait_for_import(paths, 240.0)
	print("[chomu selftest] imported=", imported)
	var tex = load(r.main)
	var we := WorldEnvironment.new()
	set_sky(we, tex)
	print("[chomu selftest] sky panorama set: ", (we.environment.sky.sky_material as PanoramaSkyMaterial).panorama != null)
	var mat := ChomuAssetApply.make_material(r2.maps)
	print("[chomu selftest] material albedo: ", mat.albedo_texture, " normal: ", mat.normal_texture)
	we.free()
	print("[chomu selftest] DONE")
	get_tree().quit()
