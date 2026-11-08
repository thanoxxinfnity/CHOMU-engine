extends SceneTree
## Headless verification for CHoMU Ultra. What it CAN check without a GPU:
##  - every .gd script compiles (GDScript parser + analyzer)
##  - every .gdshader passes Godot's shader-language front end (the dummy renderer parses shaders)
##  - every Environment / DirectionalLight3D / Viewport property and project-setting key used by the presets exists
##  - device-tier heuristic gives expected tiers for sample GPUs
##  - demo.tscn loads, instantiates, runs frames, and ChomuUltra.apply() works for every preset
## What it CANNOT check: GPU compilation of shaders (SPIR-V / GLSL ES), visuals, performance.
## godot --headless --path . -s tools/verify.gd

const Presets = preload("res://addons/chomu_ultra/presets.gd")
const DeviceTier = preload("res://addons/chomu_ultra/device_tier.gd")

var fails: Array[String] = []
var frame := 0
var demo: Node

func ok(cond: bool, what: String) -> void:
	if cond:
		print("  PASS ", what)
	else:
		print("  FAIL ", what)
		fails.append(what)

func _files(dir: String, ext: String, out: Array[String]) -> void:
	var d := DirAccess.open(dir)
	if d == null:
		return
	for f in d.get_files():
		if f.ends_with(ext):
			out.append(dir.path_join(f))
	for sub in d.get_directories():
		if not sub.begins_with("."):
			_files(dir.path_join(sub), ext, out)

func _initialize() -> void:
	print("== 1. GDScript compile")
	var scripts: Array[String] = []
	_files("res://addons", ".gd", scripts)
	_files("res://demo", ".gd", scripts)
	for p in scripts:
		var s := load(p) as GDScript
		ok(s != null and s.can_instantiate(), "script " + p)
	print("== 2. Shader front-end parse")
	var shaders: Array[String] = []
	_files("res://addons", ".gdshader", shaders)
	for p in shaders:
		var sh := load(p) as Shader
		ok(sh != null and sh.get_shader_uniform_list().size() > 0, "shader %s (%d uniforms)" % [p, sh.get_shader_uniform_list().size() if sh else 0])
	print("== 3. Preset keys exist in this Godot build")
	var env := Environment.new()
	var sun := DirectionalLight3D.new()
	var vp := SubViewport.new()
	for p in Presets.ORDER:
		var bad: Array[String] = []
		for r in ["forward_plus", "mobile", "gl_compatibility"]:
			for k in Presets.env_for(p, r):
				if not (k in env):
					bad.append("env." + k)
			for k in Presets.sun_for(p, r):
				if not (k in sun):
					bad.append("sun." + k)
			for k in Presets.viewport_for(p, r):
				if not (k in vp):
					bad.append("viewport." + k)
		for k in Presets.project_settings_for(p):
			var base := str(k).split(".")[0] if str(k).ends_with(".mobile") else str(k)
			if not ProjectSettings.has_setting(base):
				bad.append("setting " + k)
		ok(bad.is_empty(), "%s keys valid %s" % [p, "" if bad.is_empty() else str(bad)])
	sun.free()
	vp.free()
	print("== 4. Device tier heuristic")
	var cases := [
		["Android", "Adreno (TM) 619", 6.0, "mobile", 8, "Medium"],
		["Android", "Adreno (TM) 710", 8.0, "mobile", 8, "Mobile Ultra"],
		["Android", "Mali-G57 MC2", 6.0, "mobile", 8, "Medium"],
		["Android", "Mali-G615 MC2", 8.0, "mobile", 8, "Mobile Ultra"],
		["Android", "Mali-G615 MC2", 4.0, "mobile", 8, "Medium"],
		["Android", "Mali-G52 MC2", 4.0, "mobile", 8, "Low"],
		["Android", "PowerVR Rogue GE8320", 3.0, "gl_compatibility", 8, "Low"],
		["Windows", "NVIDIA GeForce RTX 3060", 16.0, "forward_plus", 12, "PC Cinematic"],
		["Windows", "Intel(R) UHD Graphics 620", 8.0, "forward_plus", 8, "Medium"],
		["Linux", "NVIDIA GeForce RTX 4070", 32.0, "mobile", 16, "Mobile Ultra"],
	]
	for c in cases:
		var d := DeviceTier.tier_from(c[0], c[1], c[2], c[3], c[4])
		ok(d.preset == c[5], "%s / %s / %.0f GB / %s -> %s (got %s)" % [c[0], c[1], c[2], c[3], c[5], d.preset])
	print("   this machine: ", DeviceTier.detect())
	print("== 5. Demo scene")
	var ps := load("res://demo/demo.tscn") as PackedScene
	ok(ps != null, "demo.tscn loads")
	if ps:
		demo = ps.instantiate()
		ok(demo != null, "demo.tscn instantiates")
		root.add_child(demo)
		current_scene = demo

func _process(_delta: float) -> bool:
	frame += 1
	if frame == 5 and demo:
		var Api: GDScript = load("res://addons/chomu_ultra/chomu_ultra.gd")
		ok(demo.get_node_or_null("WorldEnvironment") != null, "WorldEnvironment present")
		var grass := demo.get_node_or_null("Foliage/Grass") as MultiMeshInstance3D
		ok(grass != null and grass.multimesh != null and grass.multimesh.instance_count > 1000, "grass multimesh built (%d)" % (grass.multimesh.instance_count if grass and grass.multimesh else 0))
		for p in ["Low", "Medium", "Mobile Ultra", "PC Cinematic", "Auto"]:
			var r: Dictionary = Api.call("apply", p, demo)
			ok(r.preset in Presets.ORDER and r.applied.size() > 5, "apply(%s) -> %s, %d applied, skipped %s" % [p, r.preset, r.applied.size(), str(r.skipped)])
		var r2: Dictionary = Api.call("apply", "PC Cinematic", demo, {"gi": "voxelgi", "upscaler": "fsr2", "tonemapper": "AgX", "post": true})
		ok(r2.preset == "PC Cinematic", "apply(PC Cinematic, options) skipped %s" % str(r2.skipped))
		ok(str(Api.get("current_preset")) == "PC Cinematic", "static current_preset readable via script.get() (governor path)")
		var post := demo.get_node_or_null("ChomuPost")
		ok(post != null and post.get_node_or_null("Grade") != null and post.get_node_or_null("Flare") != null, "post layer has Grade + Flare passes")
		var Api2: GDScript = load("res://addons/chomu_ultra/chomu_ultra.gd")
		var gov: Node = Api2.call("enable_adaptive", 60.0)
		ok(gov != null, "adaptive governor created")
	if frame == 30:
		print("== RESULT: %d failures" % fails.size())
		for f in fails:
			print("   - ", f)
		return true
	return false
