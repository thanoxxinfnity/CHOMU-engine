@tool
class_name ChomuAssetApply
extends RefCounted
## Turns downloaded / bundled Poly Haven files into Godot resources at runtime or in the editor.

## Loads a texture from res:// (imported) or from any file (user:// cache) at runtime.
static func load_texture(path: String, mipmaps := true) -> Texture2D:
	if path.begins_with("res://") and ResourceLoader.exists(path):
		var t = load(path)
		if t is Texture2D:
			return t
	if not FileAccess.file_exists(path):
		return null
	var img := Image.load_from_file(path)
	if img == null or img.is_empty():
		return null
	if mipmaps and not img.is_compressed():
		img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

## PBR StandardMaterial3D from a maps dict {albedo, normal, roughness, ao}.
## triplanar=true makes it work on boxes/buildings without UVs.
static func make_material(maps: Dictionary, triplanar := true, scale := 0.5) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	if maps.has("albedo"):
		m.albedo_texture = load_texture(maps["albedo"])
	if maps.has("normal"):
		m.normal_enabled = true
		m.normal_texture = load_texture(maps["normal"])
	if maps.has("roughness"):
		m.roughness_texture = load_texture(maps["roughness"])
		m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
		m.roughness = 1.0
	if maps.has("ao"):
		m.ao_enabled = true
		m.ao_texture = load_texture(maps["ao"])
		m.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	if triplanar:
		m.uv1_triplanar = true
		m.uv1_world_triplanar = true
		m.uv1_scale = Vector3(scale, scale, scale)
	return m

## Loads a glTF/GLB as a Node3D. Uses the imported scene when available (editor / bundled),
## otherwise GLTFDocument at runtime (works for user:// downloads on Android too).
static func load_model(path: String) -> Node3D:
	if path.begins_with("res://") and ResourceLoader.exists(path):
		var ps = load(path)
		if ps is PackedScene:
			return (ps as PackedScene).instantiate() as Node3D
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err := doc.append_from_file(path, state, 0, path.get_base_dir())
	if err != OK:
		push_warning("ChomuAssetApply: glTF load failed %s (%d)" % [path, err])
		return null
	return doc.generate_scene(state) as Node3D

## Maps dict for a bundled texture folder (assets/textures/<id>/<id>_diff_1k.jpg ...).
static func bundled_maps(id: String, res := "1k") -> Dictionary:
	var base := "res://addons/chomu_shaders/assets/textures/%s/%s_" % [id, id]
	var d := {}
	for pair in [["albedo", "diff"], ["normal", "nor_gl"], ["roughness", "rough"], ["ao", "ao"]]:
		var p: String = base + pair[1] + "_" + res + ".jpg"
		if ResourceLoader.exists(p) or FileAccess.file_exists(p):
			d[pair[0]] = p
	return d

## Applies a material to a mesh (all surfaces) via material_override.
static func apply_to_mesh(mesh: MeshInstance3D, mat: Material) -> void:
	if mesh:
		mesh.material_override = mat
