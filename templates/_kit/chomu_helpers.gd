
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
